#!/bin/sh
# LicenseVault All-in-One: bereitet /data vor, startet bei Bedarf ein eingebettetes PostgreSQL,
# führt Migrationen aus und übergibt an supervisord (nginx + PHP-FPM + Scheduler [+ PostgreSQL]).
set -eu

DATA=/data
APP=/var/www/html
log() { echo "[licensevault] $*"; }
die() { echo "[licensevault] FEHLER: $*" >&2; exit 1; }

# Optional: ohne Vorgabe leer (sonst bricht "set -u" beim Prüfen der Länge ab).
: "${BACKUP_PASSPHRASE:=}"

[ -d "$DATA" ] || die "Das Volume /data fehlt (Pfad im Template/Container zuordnen)."

# ---- Verzeichnisse: alles Persistente liegt unter /data ------------------------------------
mkdir -p "$DATA/config" "$DATA/storage" "$DATA/uploads" "$DATA/exports" "$DATA/backups"
for d in app/private/tmp framework/cache framework/sessions framework/views logs; do mkdir -p "$DATA/storage/$d"; done
rm -rf "$APP/storage" && ln -s "$DATA/storage" "$APP/storage"
for d in uploads exports backups; do
  t="$DATA/storage/app/private/$d"
  if [ -d "$t" ] && [ ! -L "$t" ]; then rmdir "$t" 2>/dev/null || true; fi
  ln -sfn "$DATA/$d" "$t"
done
for d in storage uploads exports backups; do
  [ "$(stat -c %u "$DATA/$d")" = "$(id -u app)" ] || chown -R app:"$(id -gn app)" "$DATA/$d"
done
chmod 700 "$DATA/config"

# ---- APP_KEY: übernehmen oder einmalig erzeugen --------------------------------------------
if [ -z "${APP_KEY:-}" ]; then
  if [ ! -s "$DATA/config/app.key" ]; then
    (umask 077; php -r 'echo "base64:".base64_encode(random_bytes(32));' > "$DATA/config/app.key")
    log "APP_KEY wurde erzeugt und in $DATA/config/app.key gespeichert."
    log ">>> SICHERE DIESEN SCHLÜSSEL ZUSÄTZLICH getrennt (Passwort-Manager): $(cat "$DATA/config/app.key")"
    log ">>> Ohne ihn sind verschlüsselte Daten nach einem Verlust von /data nicht wiederherstellbar."
  fi
  APP_KEY="$(cat "$DATA/config/app.key")"
fi
export APP_KEY

# ---- Datenbank: eingebettet (Standard) oder extern -----------------------------------------
if [ "${EMBEDDED_DB:-true}" = "true" ]; then
  EMBEDDED_DB=true
else
  EMBEDDED_DB=false
fi
export EMBEDDED_DB
FRESH=false

# Aktuelle Hauptversion und die bisherige (nur zum Übernehmen alter Daten), passend zum Dockerfile.
PG_MAJOR=19
PG_PREVIOUS=16
PGBIN="/usr/lib/postgresql/$PG_MAJOR/bin"
PGDATA="$DATA/pg$PG_MAJOR"   # Datenordner je Hauptversion
OLD_DATA="$DATA/postgres"    # bis Version 0.8: PostgreSQL 16; bleibt unverändert als Sicherung liegen
export PGBIN PGDATA
PGOPTS="-c listen_addresses= -c unix_socket_directories=/run/postgresql"

pg_start() { # $1 = bin-Verzeichnis, $2 = Datenordner
  rm -f /run/postgresql/start.log
  gosu postgres "$1/pg_ctl" -D "$2" -o "$PGOPTS" -l /run/postgresql/start.log -w -t 120 start >/dev/null \
    || { cat /run/postgresql/start.log >&2; die "PostgreSQL startet nicht ($2)."; }
}
pg_stop() { gosu postgres "$1/pg_ctl" -D "$2" -m fast -w -t 120 stop >/dev/null; }
pg_query() { gosu postgres "$PGBIN/psql" -h /run/postgresql -d "$1" -v ON_ERROR_STOP=1 -qtA -c "$2"; }
TABLE_COUNT="SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public'"

# Neuen Datenordner zuerst als "….new" aufbauen und erst bei Erfolg umbenennen:
# ein abgebrochener Start wird beim nächsten Mal einfach wiederholt.
create_cluster() {
  dump=""
  if [ -s "$OLD_DATA/PG_VERSION" ]; then
    [ "$(cat "$OLD_DATA/PG_VERSION")" = "$PG_PREVIOUS" ] || die "$OLD_DATA hat eine unerwartete PostgreSQL-Version."
    log "Übernehme Daten aus PostgreSQL $PG_PREVIOUS nach $PG_MAJOR (alter Ordner bleibt unverändert) …"
    # Mit einer Kopie arbeiten, damit das Original auch für ein älteres Image nutzbar bleibt.
    copy="$DATA/pg$PG_PREVIOUS.tmp"; dump="/run/postgresql/upgrade.dump"
    rm -rf "$copy"; cp -a "$OLD_DATA" "$copy"; rm -f "$copy/postmaster.pid"
    chown -R postgres:postgres "$copy"; chmod 700 "$copy"
    pg_start "/usr/lib/postgresql/$PG_PREVIOUS/bin" "$copy"
    old_tables="$(pg_query licensevault "$TABLE_COUNT")"
    gosu postgres "$PGBIN/pg_dump" -h /run/postgresql --format=custom --no-owner --no-privileges --file="$dump" licensevault
    pg_stop "/usr/lib/postgresql/$PG_PREVIOUS/bin" "$copy"
    rm -rf "$copy"
  elif [ -e "$DATA/config/db.initialized" ]; then
    die "Kein Datenbankordner gefunden, obwohl LicenseVault schon eingerichtet war. Bitte $DATA prüfen."
  else
    log "Initialisiere eingebettetes PostgreSQL $PG_MAJOR …"
    FRESH=true
  fi

  new="$PGDATA.new"
  rm -rf "$new"; mkdir -p "$new"; chown postgres:postgres "$new"; chmod 700 "$new"
  gosu postgres "$PGBIN/initdb" -D "$new" -E UTF8 --locale=C.UTF-8 --auth-local=trust --auth-host=scram-sha-256 >/dev/null
  pg_start "$PGBIN" "$new"
  pg_query postgres "CREATE ROLE licensevault LOGIN PASSWORD '$DB_PASSWORD'"
  pg_query postgres "CREATE DATABASE licensevault OWNER licensevault ENCODING 'UTF8' TEMPLATE template0"
  if [ -n "$dump" ]; then
    gosu postgres "$PGBIN/pg_restore" -h /run/postgresql -U licensevault -d licensevault \
      --no-owner --no-privileges --single-transaction --exit-on-error "$dump"
    [ "$(pg_query licensevault "$TABLE_COUNT")" = "$old_tables" ] || die "Nach dem Übernehmen fehlen Tabellen."
    rm -f "$dump"
    log "Datenbank übernommen ($old_tables Tabellen). Der alte Ordner $OLD_DATA kann nach einer Prüfung gelöscht werden."
  fi
  pg_stop "$PGBIN" "$new"
  mv "$new" "$PGDATA"
}

if [ "$EMBEDDED_DB" = "true" ]; then
  export DB_CONNECTION=pgsql DB_HOST=127.0.0.1 DB_PORT=5432 DB_DATABASE=licensevault DB_USERNAME=licensevault DB_SSLMODE=disable
  if [ ! -s "$DATA/config/db.pass" ]; then
    (umask 077; head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$DATA/config/db.pass")
  fi
  DB_PASSWORD="$(cat "$DATA/config/db.pass")"; export DB_PASSWORD

  mkdir -p /run/postgresql; chown postgres:postgres /run/postgresql
  if [ ! -s "$PGDATA/PG_VERSION" ]; then
    create_cluster
  fi
  : > "$DATA/config/db.initialized"
  # Gehören die Dateien einem anderen Benutzer (z. B. kopierter Ordner), Besitzer angleichen.
  [ "$(stat -c %u "$PGDATA/PG_VERSION")" = "$(id -u postgres)" ] || chown -R postgres:postgres "$PGDATA"
  # Für die Migrationen temporär mit lokalem TCP starten (supervisord übernimmt danach).
  PGOPTS="-c listen_addresses=127.0.0.1 -c unix_socket_directories=/run/postgresql"
  pg_start "$PGBIN" "$PGDATA"
else
  [ -n "${DB_HOST:-}" ] && [ -n "${DB_PASSWORD:-}" ] || die "EMBEDDED_DB=false braucht DB_HOST, DB_DATABASE, DB_USERNAME und DB_PASSWORD."
  export DB_CONNECTION=pgsql
  case "$DB_PASSWORD" in CHANGE_ME*) die "DB_PASSWORD ist noch der Platzhalter";; esac
  i=0
  until pg_isready -h "$DB_HOST" -p "${DB_PORT:-5432}" -t 3 >/dev/null 2>&1; do
    i=$((i + 1)); [ "$i" -le 40 ] || die "Datenbank $DB_HOST:${DB_PORT:-5432} nicht erreichbar."
    sleep 3
  done
fi

# ---- Migrationen (bei frischer DB immer, sonst nach RUN_MIGRATIONS) ------------------------
cd "$APP"
if [ "$FRESH" = "true" ] || [ "${RUN_MIGRATIONS:-true}" = "true" ]; then
  if [ "$FRESH" != "true" ] && [ "${#BACKUP_PASSPHRASE}" -ge 12 ] 2>/dev/null \
     && gosu app php artisan migrate:status --pending --no-ansi 2>/dev/null | grep -q "Pending"; then
    log "Ausstehende Migrationen gefunden – erstelle vorher eine Sicherung …"
    gosu app php artisan licensevault:backup || log "WARNUNG: Sicherung vor der Migration fehlgeschlagen."
  fi
  gosu app php artisan migrate --force --no-interaction
fi

# ---- Administrator beim ersten Start aus Variablen anlegen ---------------------------------
if [ -n "${ADMIN_EMAIL:-}" ] && [ -n "${ADMIN_PASSWORD:-}" ]; then
  if gosu app php artisan licensevault:create-admin --name="${ADMIN_NAME:-Admin}" --email="$ADMIN_EMAIL" --password-env=ADMIN_PASSWORD; then
    log "Administrator angelegt. Entferne jetzt ADMIN_PASSWORD aus der Container-Konfiguration."
  fi
fi

[ "${#BACKUP_PASSPHRASE}" -ge 12 ] 2>/dev/null || log "Hinweis: BACKUP_PASSPHRASE fehlt/zu kurz – automatische Sicherungen sind deaktiviert."

gosu app php artisan config:cache >/dev/null
gosu app php artisan route:cache >/dev/null
gosu app php artisan view:cache >/dev/null

# Eingebettetes PostgreSQL: temporäre Instanz beenden, supervisord startet die dauerhafte
if [ "$EMBEDDED_DB" = "true" ]; then
  pg_stop "$PGBIN" "$PGDATA"
fi

log "Starte LicenseVault (Port 8080) …"
exec supervisord -c /etc/supervisord.conf
