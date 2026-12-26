# syntax=docker/dockerfile:1.7
# Reproduzierbare, fixierte Tags – kein "latest".

# ---- Frontend-Assets (Vite/Tailwind) ----
FROM node:22-alpine AS assets
WORKDIR /build
COPY package.json package-lock.json* ./
RUN if [ -f package-lock.json ]; then npm ci; else npm install; fi
COPY vite.config.js ./
COPY resources ./resources
COPY public ./public
RUN npm run build

# ---- PHP-Abhängigkeiten ----
FROM composer:2.10 AS vendor
WORKDIR /build
COPY composer.json composer.lock ./
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist --no-interaction --ignore-platform-req=ext-pdo_pgsql
COPY . .
RUN composer dump-autoload --no-dev --classmap-authoritative --no-scripts

# ---- App (PHP-FPM) ----
# Debian, weil dort die offizielle Paketquelle apt.postgresql.org die aktuelle PostgreSQL-Hauptversion
# (PG_MAJOR) und zum Aktualisieren alter Datenordner auch die bisherige (PG_PREVIOUS) liefert.
# Neue Hauptversion: PG_MAJOR/PG_PREVIOUS hier und in docker/aio/entrypoint.sh anheben.
FROM php:8.5-fpm-trixie AS app
ARG UID=99
ARG GID=100
ARG PG_MAJOR=19
# Feste ID für postgres (Datenordner im Volume); kein Standard-Cluster anlegen.
RUN groupadd -r -g 999 postgres \
 && useradd -r -u 999 -g postgres -d /var/lib/postgresql -s /bin/bash postgres \
 && mkdir -p /etc/postgresql-common && echo 'create_main_cluster = false' > /etc/postgresql-common/createcluster.conf
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl gnupg ca-certificates \
 && install -d /usr/share/postgresql-common/pgdg \
 && curl -fsSL --max-time 60 -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc https://www.postgresql.org/media/keys/ACCC4CF8.asc \
 && gpg --show-keys --with-colons /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc | grep -q '^fpr:.*B97B0AFCAA1A47F044F244A07FCC7D46ACCC4CF8:' \
 && echo "deb [signed-by=/usr/share/postgresql-common/pgdg/apt.postgresql.org.asc] https://apt.postgresql.org/pub/repos/apt trixie-pgdg main" > /etc/apt/sources.list.d/pgdg.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends gosu "postgresql-client-${PG_MAJOR}" libpq5 libicu76 libzip5 libpng16-16t64 libjpeg62-turbo libwebp7 libfreetype6 \
      libpq-dev libicu-dev libzip-dev libpng-dev libjpeg62-turbo-dev libwebp-dev libfreetype-dev \
 && docker-php-ext-configure gd --with-jpeg --with-webp --with-freetype \
 && docker-php-ext-install -j"$(nproc)" pdo_pgsql intl zip pcntl bcmath gd \
 && apt-get purge -y --auto-remove gnupg libpq-dev libicu-dev libzip-dev libpng-dev libjpeg62-turbo-dev libwebp-dev libfreetype-dev \
 && rm -rf /var/lib/apt/lists/*
# GID/UID können schon vergeben sein (z. B. 100 = users) – dann vorhandene Gruppe nutzen.
RUN getent group ${GID} >/dev/null || groupadd -g ${GID} app; \
    useradd -o -u ${UID} -g ${GID} -m -s /usr/sbin/nologin app
COPY docker/php/php.ini /usr/local/etc/php/conf.d/zz-licensevault.ini
COPY docker/php/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh
WORKDIR /var/www/html
COPY --from=vendor --chown=${UID}:${GID} /build ./
COPY --from=assets --chown=${UID}:${GID} /build/public/build ./public/build
RUN mkdir -p storage/framework/{cache,sessions,views} storage/logs storage/app/private bootstrap/cache \
 && chown -R ${UID}:${GID} storage bootstrap/cache
# PHP-FPM-Worker laufen als Benutzer "app" (Gruppe = GID, Name kann abweichen)
RUN printf "[www]\nuser = app\ngroup = %s\nclear_env = no\n" "$(awk -F: -v i=${GID} '$3==i{print $1}' /etc/group)" > /usr/local/etc/php-fpm.d/zz-licensevault.conf
ENTRYPOINT ["entrypoint.sh"]
CMD ["php-fpm"]

# ---- Webserver (Nginx, nur statische Assets + Proxy zu PHP-FPM) ----
FROM nginx:1.28-alpine AS web
COPY docker/nginx/default.conf /etc/nginx/conf.d/default.conf
COPY --from=app /var/www/html/public /var/www/html/public
# Dateirechte vom Host (z. B. SMB-Share mit 0700) normalisieren, damit nginx statische Dateien lesen darf
RUN chmod -R a+rX /var/www/html/public

# ---- All-in-One: EIN Container (nginx + PHP-FPM + Scheduler + optional eingebettetes PostgreSQL) ----
# Für Unraid & Co.: ein Volume (/data), ein Port (8080). Persistent unter /data: storage, uploads, exports,
# backups, postgres und config (automatisch erzeugte Schlüssel).
FROM app AS aio
ARG PG_MAJOR=19
ARG PG_PREVIOUS=16
RUN apt-get update \
 && apt-get install -y --no-install-recommends nginx supervisor "postgresql-${PG_MAJOR}" "postgresql-${PG_PREVIOUS}" \
 && test -x "/usr/lib/postgresql/${PG_MAJOR}/bin/postgres" && test -x "/usr/lib/postgresql/${PG_PREVIOUS}/bin/postgres" \
 && test "$(id -u postgres)" = "999" \
 && rm -rf /var/lib/apt/lists/* /etc/nginx/sites-enabled/default \
 && mkdir -p /run/postgresql /run/nginx /tmp/nginx && chown postgres:postgres /run/postgresql
COPY docker/aio/nginx.conf /etc/nginx/nginx.conf
COPY docker/aio/supervisord.conf /etc/supervisord.conf
COPY docker/aio/pool.conf /usr/local/etc/php-fpm.d/zzz-aio.conf
COPY docker/aio/entrypoint.sh /usr/local/bin/aio-entrypoint.sh
RUN chmod +x /usr/local/bin/aio-entrypoint.sh && chmod -R a+rX /var/www/html/public
ENV APP_ENV=production APP_DEBUG=false APP_LOCALE=de APP_FALLBACK_LOCALE=en APP_TIMEZONE=Europe/Berlin \
    LOG_CHANNEL=stderr LOG_LEVEL=warning SESSION_DRIVER=database CACHE_STORE=database QUEUE_CONNECTION=sync \
    FILESYSTEM_DISK=local SESSION_SECURE_COOKIE=false EMBEDDED_DB=true
VOLUME ["/data"]
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=90s --retries=5 CMD curl -fsS -o /dev/null http://127.0.0.1:8080/up || exit 1
ENTRYPOINT ["aio-entrypoint.sh"]
CMD []
