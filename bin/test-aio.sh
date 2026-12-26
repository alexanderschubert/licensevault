#!/usr/bin/env bash
# Prüft das All-in-One-Image: frischer Start, Neustart, Sicherung → Löschen → Wiederherstellung,
# Übernahme alter PostgreSQL-16-Daten, Datenbank nicht von außen erreichbar, externe PostgreSQL 16.
# Aufruf: bin/test-aio.sh <neues-image> [altes-image]   – nutzt nur eigene Test-Container und -Volumes.
set -euo pipefail

NEW="$1"
OLD="${2:-ghcr.io/alexanderschubert/licensevault:0.7.0}"
C=lv-aiotest; V=lv-aiotest-data; DB=lv-aiotest-db; NET=lv-aiotest-net
KEY="base64:MDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTIzNDU2Nzg5MDE="
ENVS=(-e APP_KEY="$KEY" -e BACKUP_PASSPHRASE=nur-ein-test-passwort-123)

cleanup() {
  docker rm -f "$C" "$DB" >/dev/null 2>&1 || true
  docker volume rm "$V" >/dev/null 2>&1 || true
  docker network rm "$NET" >/dev/null 2>&1 || true
}
trap cleanup EXIT
cleanup

step() { echo "== $*"; }
fail() { echo "FEHLER: $*" >&2; docker logs "$C" 2>&1 | tail -40 >&2; exit 1; }

start() { # $1 = Image, Rest = weitere docker-Optionen
  local image="$1"; shift
  docker rm -f "$C" >/dev/null 2>&1 || true
  docker run -d --name "$C" -v "$V:/data" "${ENVS[@]}" "$@" "$image" >/dev/null
  for _ in $(seq 1 90); do
    [ "$(docker inspect -f '{{.State.Running}}' "$C")" = true ] || fail "Container beendet"
    docker exec "$C" sh -c 'curl -fsS -o /dev/null http://127.0.0.1:8080/up 2>/dev/null || wget -q -O /dev/null http://127.0.0.1:8080/up 2>/dev/null' && return 0
    sleep 2
  done
  fail "Start dauert zu lange"
}
# PHP als App-Benutzer im Container (altes Image: su-exec, neues: gosu)
tinker() {
  docker exec "$C" sh -c 'export APP_KEY; [ -s /data/config/db.pass ] && export DB_PASSWORD="$(cat /data/config/db.pass)"; cd /var/www/html; s=$(command -v gosu || command -v su-exec); "$s" app php artisan tinker --execute="$1"' sh "$1"
}
seed() { tinker "\$l=App\Models\License::create(['name'=>'$1','license_type'=>'perpetual','currency'=>'EUR','billing_interval'=>'once']); \$l->keys()->create(['secret'=>'KEY-$1']);" >/dev/null; }
names() { tinker "echo App\Models\License::orderBy('name')->get()->map(fn(\$l)=>\$l->name.'='.\$l->keys->first()->secret)->implode(',');"; }
expect() { local got; got="$(names)"; [ "$got" = "$1" ] || fail "erwartet '$1', erhalten '$got'"; }
artisan() { docker exec "$C" sh -c 'cd /var/www/html; gosu app php artisan "$@"' sh "$@"; }

step "Frischer Start"
start "$NEW"
docker exec "$C" sh -c 'grep -qx 19 /data/pg19/PG_VERSION' || fail "kein PostgreSQL-19-Datenordner"
seed A; expect "A=KEY-A"

step "Datenbank nicht von außen erreichbar"
ip="$(docker inspect -f '{{.NetworkSettings.Networks.bridge.IPAddress}}' "$C")"
if docker run --rm --entrypoint pg_isready "$NEW" -h "$ip" -t 3 >/dev/null; then fail "PostgreSQL ist von außen erreichbar"; fi

step "Neustart"
start "$NEW"; expect "A=KEY-A"

step "Sicherung → Löschen → Wiederherstellung"
artisan licensevault:backup >/dev/null
file="$(docker exec "$C" sh -c 'ls -t /data/backups | head -1')"
tinker "App\Models\License::query()->delete();" >/dev/null; expect ""
artisan licensevault:restore "$file" --force >/dev/null; expect "A=KEY-A"

step "Übernahme alter Daten aus $OLD"
docker rm -f "$C" >/dev/null; docker volume rm "$V" >/dev/null
start "$OLD"; seed ALT
start "$NEW"; expect "ALT=KEY-ALT"
docker logs "$C" 2>&1 | grep "Datenbank übernommen" >/dev/null || fail "keine Übernahme protokolliert"
docker exec "$C" sh -c 'grep -qx 16 /data/postgres/PG_VERSION && [ ! -e /data/pg16.tmp ] && [ ! -e /data/pg19.new ]' || fail "Ordner nach Übernahme falsch"
seed NEU; start "$NEW"; expect "ALT=KEY-ALT,NEU=KEY-NEU"

step "Abgebrochene Übernahme wird wiederholt"
docker exec "$C" sh -c 'rm -rf /data/pg19 && mkdir -p /data/pg19.new && touch /data/pg19.new/halb'
start "$NEW"; expect "ALT=KEY-ALT"

step "Zurück auf das alte Image (alter Ordner unverändert)"
start "$OLD"; expect "ALT=KEY-ALT"

step "Externe PostgreSQL 16"
docker rm -f "$C" >/dev/null; docker volume rm "$V" >/dev/null
docker network create "$NET" >/dev/null
docker run -d --name "$DB" --network "$NET" -e POSTGRES_DB=licensevault -e POSTGRES_USER=licensevault -e POSTGRES_PASSWORD=nur-test-extern postgres:16-alpine >/dev/null
EXT=(--network "$NET" -e EMBEDDED_DB=false -e DB_HOST="$DB" -e DB_DATABASE=licensevault -e DB_USERNAME=licensevault -e DB_PASSWORD=nur-test-extern -e DB_SSLMODE=disable)
start "$NEW" "${EXT[@]}"
extern() { docker exec "$C" sh -c 'cd /var/www/html; gosu app php artisan "$@"' sh "$@"; }
extern tinker --execute="App\Models\Category::create(['name'=>'X']);" >/dev/null
extern licensevault:backup >/dev/null
file="$(docker exec "$C" sh -c 'ls -t /data/backups | head -1')"
extern tinker --execute="App\Models\Category::query()->delete();" >/dev/null
extern licensevault:restore "$file" --force >/dev/null
[ "$(extern tinker --execute="echo App\Models\Category::count();")" = 1 ] || fail "Restore gegen externe PostgreSQL 16"

echo "Alle Prüfungen bestanden."
