#!/bin/sh
# Bringt Backend, Erklärungen und die statische Website (backend/site:
# Startseite, Impressum, Datenschutzerklärung) auf den Produktionsserver und
# startet die Dienste neu.
#
#   backend/deploy.sh
#
# Die Flutter-Web-App wird bewusst nicht ausgeliefert (noch nicht fürs Web
# ausgearbeitet); nginx liefert unter / nur backend/site aus.
#
# Einmalig auf dem Server: im Zielverzeichnis backend/env.rb aus
# env.template.rb anlegen (DEVELOPMENT = false, LETSENCRYPT_EMAIL,
# DOCKER_NETWORK_NAME = Netz von nginx-proxy, DOCKER_NETWORK_EXTERNAL = true).
# Stimmen und Schlüssel liegen dort unter backend/data/ und werden nie
# überschrieben.
set -eu

HOST=${HAMFISTED_HOST:-het2}
DIR=${HAMFISTED_DIR:-services/hamfisted}

cd "$(dirname "$0")/.."

ssh "$HOST" "mkdir -p $DIR/backend $DIR/build/web $DIR/data"

# Ohne Daten, Logs, env.rb und erzeugte Dateien; --delete lässt
# ausgeschlossene Dateien auf dem Server stehen.
rsync -az --delete \
    --exclude '/data/' --exclude '/data-test/' \
    --exclude '/logs/' --exclude '/logs-test/' \
    --exclude '/env.rb' --exclude '/docker-compose*.yaml' \
    --exclude '/docker/nginx/default*.conf' \
    --exclude '/docker/nginx/ruby_proxy.conf' \
    backend/ "$HOST:$DIR/backend/"
# Ziel heißt aus historischen Gründen build/web (WEB_BUILD_PATH in env.rb)
rsync -az --delete backend/site/ "$HOST:$DIR/build/web/"
# Das Backend liest die Datei neu ein, sobald sie sich ändert.
# Der Ruby-Code ist nur eingebunden (src/ruby:/app): ohne Neustart liefe der
# alte weiter, deshalb unten immer „restart ruby“.
rsync -az data/explanations.json "$HOST:$DIR/data/explanations.json"

ssh "$HOST" "cd $DIR/backend && test -f env.rb || { echo 'env.rb fehlt auf dem Server' >&2; exit 1; }; ./config.rb build && ./config.rb up -d && ./config.rb restart ruby && sleep 20 && curl -fsS https://\$(ruby -e 'require \"./env.rb\"; print WEBSITE_HOST')/api/ping && echo"
