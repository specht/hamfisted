#!/bin/sh
# Bringt Web-App, Backend und Erklärungen auf den Produktionsserver und
# startet die Dienste neu, wenn sich etwas geändert hat.
#
#   backend/deploy.sh             Web-App bauen, alles übertragen, starten
#   backend/deploy.sh --no-build  vorhandenes build/web übertragen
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

if [ "${1:-}" != "--no-build" ]; then
    # Ohne CDN: sonst lädt der Browser CanvasKit und Schriften von Google
    # (gstatic.com), also mit Weitergabe der IP-Adresse.
    flutter build web --release --no-web-resources-cdn
fi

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
rsync -az --delete build/web/ "$HOST:$DIR/build/web/"
# Das Backend liest die Datei neu ein, sobald sie sich ändert.
# Der Ruby-Code ist nur eingebunden (src/ruby:/app): ohne Neustart liefe der
# alte weiter, deshalb unten immer „restart ruby“.
rsync -az data/explanations.json "$HOST:$DIR/data/explanations.json"

ssh "$HOST" "cd $DIR/backend && test -f env.rb || { echo 'env.rb fehlt auf dem Server' >&2; exit 1; }; ./config.rb build && ./config.rb up -d && ./config.rb restart ruby && sleep 20 && curl -fsS https://\$(ruby -e 'require \"./env.rb\"; print WEBSITE_HOST')/api/ping && echo"
