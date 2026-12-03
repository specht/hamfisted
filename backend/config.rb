#!/usr/bin/env ruby
# Erzeugt docker-compose.yaml und docker/nginx/default.conf aus env.rb und
# reicht alle Argumente an docker compose weiter, z. B.:
#   ./config.rb build
#   ./config.rb up -d
#   ./config.rb logs -f ruby
# HAMFISTED_ENV=env.test.rb ./config.rb … nutzt eine andere Umgebung
# (Teststack, siehe test.sh).

require 'fileutils'
require 'json'
require 'securerandom'
require 'yaml'

Dir.chdir(File.dirname(File.expand_path(__FILE__)))
require File.expand_path(ENV['HAMFISTED_ENV'] || './env.rb')

COMPOSE_FILE_PATH = defined?(COMPOSE_FILE) ? COMPOSE_FILE : 'docker-compose.yaml'
NGINX_CONFIG_PATH = defined?(NGINX_CONFIG_FILE) ? NGINX_CONFIG_FILE : 'docker/nginx/default.conf'
NEO4J_DATA_PATH = File.join(DATA_PATH, 'neo4j')
NEO4J_LOGS_PATH = File.join(LOGS_PATH, 'neo4j')
SECRETS_PATH = File.join(DATA_PATH, 'secrets')

FileUtils.mkpath(NEO4J_DATA_PATH)
FileUtils.mkpath(NEO4J_LOGS_PATH)
FileUtils.mkpath(SECRETS_PATH)
FileUtils.mkpath(File.join(LOGS_PATH, 'nginx'))

# Geheimnisse einmalig erzeugen: HMAC-Schlüssel für Geräte-Tokens und
# IP-Hashes, Token für den Abruf aller Stimmen
secrets_file = File.join(SECRETS_PATH, 'secrets.json')
unless File.exist?(secrets_file)
    File.write(secrets_file, JSON.pretty_generate({
        'hmac_key' => SecureRandom.hex(32),
        'admin_token' => SecureRandom.hex(24),
    }))
    File.chmod(0o600, secrets_file)
end

docker_compose = { :services => {} }

docker_compose[:services][:nginx] = {
    :build => './docker/nginx',
    :volumes => [
        "#{WEB_BUILD_PATH}:/usr/share/nginx/html:ro",
        "#{File.join(LOGS_PATH, 'nginx')}:/var/log/nginx",
    ],
    :depends_on => [:ruby],
}
unless DEVELOPMENT
    docker_compose[:services][:nginx][:environment] = [
        "VIRTUAL_HOST=#{WEBSITE_HOST}",
        "LETSENCRYPT_HOST=#{WEBSITE_HOST}",
        "LETSENCRYPT_EMAIL=#{LETSENCRYPT_EMAIL}",
    ]
    docker_compose[:services][:nginx][:expose] = ['80']
end

# Die echte Client-Adresse kommt nur von Docker-internen Proxys (nginx-proxy)
# im X-Forwarded-For an; davon nimmt nginx den letzten Eintrag.
nginx_config = <<~eos
    # Im Protokoll nur gekürzte Adressen (IPv4 ohne letztes Byte, IPv6 nur
    # die ersten 48 Bit), siehe Datenschutzerklärung. Die Begrenzung pro
    # Adresse unten arbeitet im Speicher mit der vollen Adresse.
    map $remote_addr $ip_gekuerzt {
        ~^(?<a>\\d+\\.\\d+\\.\\d+)\\.\\d+$ $a.0;
        ~^(?<a>[0-9a-fA-F]*:[0-9a-fA-F]*:[0-9a-fA-F]*): $a::;
        default -;
    }
    log_format custom '$ip_gekuerzt - [$time_local] "$request" $status '
                      '$body_bytes_sent "$http_user_agent" "$request_time"';

    set_real_ip_from 172.16.0.0/12;
    real_ip_header X-Forwarded-For;
    real_ip_recursive off;

    # Schutz gegen Massenabfragen: pro IP-Adresse
    limit_req_zone $binary_remote_addr zone=api:10m rate=30r/m;
    limit_req_zone $binary_remote_addr zone=device:10m rate=1r/m;
    limit_req_status 429;

    server {
        listen 80;
        server_name localhost;
        server_tokens off;
        client_max_body_size 16k;
        charset utf-8;

        access_log /var/log/nginx/access.log custom;
        # Fehlermeldungen nennen die volle Client-Adresse (z. B. bei
        # limit_req); deshalb nur kritische Fehler protokollieren
        error_log /var/log/nginx/error.log crit;

        gzip on;
        gzip_vary on;
        gzip_proxied any;
        gzip_comp_level 6;
        gzip_min_length 1000;
        gzip_types text/plain text/css application/json application/javascript
                   text/javascript application/wasm image/svg+xml;

        location = /api/device {
            limit_req zone=device burst=5 nodelay;
            include /etc/nginx/ruby_proxy.conf;
        }

        location /api/ {
            limit_req zone=api burst=30 nodelay;
            include /etc/nginx/ruby_proxy.conf;
        }

        # Statische Seiten: in Produktion backend/site (Startseite, Impressum,
        # Datenschutz), in der Entwicklung die Flutter-Web-App aus build/web
        location / {
            root /usr/share/nginx/html;
            try_files $uri $uri/ =404;
            # Code und Daten tragen keinen Hash im Namen: immer nachfragen
            # (ETag, meist nur 304), damit nach einem Update nicht alter und
            # neuer Code gemischt laufen.
            location ~* \\.(html|js|mjs|wasm|json)$ {
                add_header Cache-Control "no-cache";
            }
            location ~* \\.(png|jpg|ttf|otf|svg|pdf)$ {
                add_header Cache-Control "public, max-age=3600";
            }
        }
    }
eos
File.write(NGINX_CONFIG_PATH, nginx_config)
File.write(File.join(File.dirname(NGINX_CONFIG_PATH), 'ruby_proxy.conf'), <<~eos)
    proxy_pass http://hamfisted-ruby:3000;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_http_version 1.1;
eos
if NGINX_CONFIG_PATH != 'docker/nginx/default.conf'
    docker_compose[:services][:nginx][:volumes] << "./#{NGINX_CONFIG_PATH}:/etc/nginx/conf.d/default.conf:ro"
end

env = ["HAMFISTED_SECRETS=/secrets/secrets.json",
       "HAMFISTED_EXPLANATIONS=/explanations/explanations.json"]
env << 'DEVELOPMENT=1' if DEVELOPMENT
rackup = 'rackup config.ru --server puma --env production --host 0.0.0.0 --port 3000'
docker_compose[:services][:ruby] = {
    :build => './docker/ruby',
    :volumes => [
        './src/ruby:/app:ro',
        "#{SECRETS_PATH}:/secrets:ro",
        "#{File.dirname(File.expand_path(EXPLANATIONS_PATH))}:/explanations:ro",
    ],
    :environment => env,
    :working_dir => '/app',
    :user => "#{UID}",
    :entrypoint => DEVELOPMENT ? "rerun -b --dir /app -s SIGTERM -- #{rackup}" : rackup,
    :depends_on => [:neo4j],
}

docker_compose[:services][:neo4j] = {
    :build => './docker/neo4j',
    :volumes => ["#{NEO4J_DATA_PATH}:/data", "#{NEO4J_LOGS_PATH}:/logs"],
    :environment => ['NEO4J_AUTH=none'],
    :user => "#{UID}",
    :stop_grace_period => '120s',
}

if DEVELOPMENT
    docker_compose[:services][:nginx][:ports] = ["#{DEV_NGINX_ADDRESS}:#{DEV_NGINX_PORT}:80"]
else
    docker_compose[:services].each_value { |s| s[:restart] = :always }
end

# Die Dienste sprechen über das projekteigene Netz miteinander. Ins Netz von
# nginx-proxy (in Produktion geteilt mit anderen Projekten) kommt nur nginx,
# sonst könnten Namen wie „ruby“ oder „neo4j“ auf fremde Container zeigen.
# Deshalb auch der eindeutige Name hamfisted-ruby für den Proxy.
docker_compose[:services].each_pair do |name, service|
    aliases = [name.to_s]
    aliases << 'hamfisted-ruby' if name == :ruby
    service[:networks] = { 'default' => { :aliases => aliases } }
end
docker_compose[:networks] = { 'default' => {} }
# Docker-Standardnetz „bridge“ (nginx-proxy auf het2): Compose kann dort nicht
# anschließen (keine Aliasse möglich), deshalb verbindet config.rb nginx nach
# jedem „up“ selbst (siehe unten).
NGINX_JOINS_BRIDGE = DOCKER_NETWORK_EXTERNAL && DOCKER_NETWORK_NAME == 'bridge'
if DOCKER_NETWORK_EXTERNAL && !NGINX_JOINS_BRIDGE
    docker_compose[:services][:nginx][:networks][DOCKER_NETWORK_NAME] = {}
    docker_compose[:networks][DOCKER_NETWORK_NAME] = { :external => true }
end

File.write(COMPOSE_FILE_PATH, JSON.parse(docker_compose.to_json).to_yaml)

`docker compose version 2> /dev/null`
DOCKER_COMPOSE = ($? == 0) ? 'docker compose' : 'docker-compose'
exit if ARGV.empty?
compose_file_arg = COMPOSE_FILE_PATH == 'docker-compose.yaml' ? '' : " -f #{COMPOSE_FILE_PATH}"
compose = "#{DOCKER_COMPOSE}#{compose_file_arg} --project-name #{PROJECT_NAME}"
system("#{compose} #{ARGV.map { |x| '"' + x + '"' }.join(' ')}")
status = $?.exitstatus || 1
if status == 0 && NGINX_JOINS_BRIDGE && ['up', 'restart', 'start'].include?(ARGV.first)
    nginx_id = `#{compose} ps -q nginx`.strip
    unless nginx_id.empty?
        networks = `docker inspect -f '{{json .NetworkSettings.Networks}}' #{nginx_id}`
        unless JSON.parse(networks).key?('bridge')
            system("docker network connect bridge #{nginx_id}")
            status = $?.exitstatus || 1
        end
    end
end
exit(status)
