# ------------------------------------------------------
# Kopieren nach env.rb und anpassen. Nach Änderungen:
# ./config.rb up -d   (erzeugt docker-compose.yaml und die nginx-Konfiguration neu)
# ./config.rb build nginx, wenn sich die nginx-Konfiguration geändert hat.
# ------------------------------------------------------

# für Produktionsumgebungen bitte auf false setzen
DEVELOPMENT = true

# Präfix für Docker-Container-Namen
PROJECT_NAME = 'hamfisted' + (DEVELOPMENT ? 'dev' : '')

# UID für Prozesse
UID = Process::UID.eid

# Domain, auf der Web-App und API laufen
WEBSITE_HOST = 'hamfisted.nhcham.org'

# E-Mail für Letsencrypt (nur Produktion, über nginx-proxy + acme-companion)
LETSENCRYPT_EMAIL = 'admin@example.org'

# Entwicklung: nginx auf diesem Rechner, aus dem LAN erreichbar (Handy-Test),
# z. B. http://192.168.106.2:8040/api/ping
DEV_NGINX_ADDRESS = '0.0.0.0'
DEV_NGINX_PORT = 8040

# Daten (Neo4j, Schlüssel) und Logs
DATA_PATH = './data'
LOGS_PATH = './logs'

# Statische Web-App (Ergebnis von `flutter build web` im Hauptverzeichnis)
WEB_BUILD_PATH = '../build/web'

# Erklärungen, zu denen abgestimmt werden kann (vom Prüfskript erzeugt)
EXPLANATIONS_PATH = '../data/explanations.json'

# Name des Docker-Netzwerks (in Produktion das Netzwerk von nginx-proxy)
DOCKER_NETWORK_NAME = 'hamfisted'
DOCKER_NETWORK_EXTERNAL = false
