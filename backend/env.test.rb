# Isolierter Teststack für test.sh: eigene Container, eigene Daten
DEVELOPMENT = true
PROJECT_NAME = 'hamfistedtest'
UID = Process::UID.eid
WEBSITE_HOST = 'localhost'
LETSENCRYPT_EMAIL = 'admin@example.org'
DEV_NGINX_ADDRESS = '127.0.0.1'
DEV_NGINX_PORT = 8049
DATA_PATH = './data-test'
LOGS_PATH = './logs-test'
WEB_BUILD_PATH = './src/ruby/test'
EXPLANATIONS_PATH = '../data/explanations.json'
DOCKER_NETWORK_NAME = 'hamfistedtest'
DOCKER_NETWORK_EXTERNAL = false
COMPOSE_FILE = 'docker-compose.test.yaml'
NGINX_CONFIG_FILE = 'docker/nginx/default.test.conf'
