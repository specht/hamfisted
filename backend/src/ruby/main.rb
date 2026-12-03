# Hamfisted-Backend: Nutzerinnen und Nutzer der App stimmen ab, ob eine
# Erklärung zu einer Prüfungsfrage stimmt („ok“) oder nicht („falsch“, mit
# Begründung). Anonym: ein Gerät bekommt eine zufällige ID und ein
# HMAC-signiertes Token, IP-Adressen werden nur als täglich wechselnder Hash
# gespeichert. Nur wer will, hinterlegt Name und/oder E-Mail-Adresse (für
# Rückfragen und, mit Einverständnis, eine Nennung in der App).

require 'digest'
require 'json'
require 'neo4j_bolt'
require 'openssl'
require 'securerandom'
require 'set'
require 'sinatra/base'

Neo4jBolt.bolt_host = ENV['NEO4J_HOST'] || 'neo4j'
Neo4jBolt.bolt_port = 7687

SECRETS = JSON.parse(File.read(ENV['HAMFISTED_SECRETS'] || '/secrets/secrets.json'))

# Gleitendes Zeitfenster im Speicher (ein Prozess, mehrere Threads).
class RateLimiter
    def initialize
        @mutex = Mutex.new
        @hits = Hash.new { |h, k| h[k] = [] }
    end

    # true, wenn die Aktion erlaubt ist (und zählt sie dann mit)
    def allow?(key, limit, seconds, now = Time.now.to_f)
        @mutex.synchronize do
            list = @hits[key]
            list.shift while list.first && list.first < now - seconds
            return false if list.size >= limit
            list << now
            @hits.delete_if { |_, v| v.empty? } if @hits.size > 100_000
            true
        end
    end

    def reset!
        @mutex.synchronize { @hits.clear }
    end
end

# Die aktuellen Erklärungen (data/explanations.json). Abgestimmt wird immer
# über eine bestimmte Fassung, erkennbar am Hash ihres Textes.
class Explanations
    def initialize(path)
        @path = path
        @mtime = nil
        @hashes = {}
        @mutex = Mutex.new
    end

    def self.text_hash(md)
        Digest::SHA256.hexdigest(md)[0, 16]
    end

    # qid -> Hash der aktuellen Fassung
    def hashes
        @mutex.synchronize do
            mtime = File.mtime(@path) rescue nil
            if mtime != @mtime
                data = JSON.parse(File.read(@path))
                @hashes = data.transform_values { |e| Explanations.text_hash(e['md']) }
                @mtime = mtime
            end
            @hashes
        end
    end
end

class Main < Sinatra::Base
    include Neo4jBolt

    CONSTRAINTS_LIST = ['Device/id', 'Question/qid']
    INDEX_LIST = []

    NAME_MAX = 80
    EMAIL_MAX = 200
    EMAIL_RE = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/
    VOTES = %w(ok falsch)
    REASON_MIN = 10
    REASON_MAX = 2000

    # Grenzen pro Gerät bzw. pro IP-Hash (Anzahl, Sekunden)
    LIMITS = {
        :device_per_ip_hour => [5, 3600],
        :device_per_ip_day => [20, 86400],
        :vote_per_device_hour => [120, 3600],
        :vote_per_ip_hour => [600, 3600],
        :summary_per_device_hour => [60, 3600],
    }

    # Wie scripts/stimmen.py: je Netz zählen höchstens so viele Geräte
    MAX_PER_NETWORK = 2

    configure do
        set :show_exceptions, false
        set :raise_errors, false
        set :explanations, Explanations.new(ENV['HAMFISTED_EXPLANATIONS'] || '/explanations/explanations.json')
        set :rate_limiter, RateLimiter.new
        set :hmac_key, SECRETS.fetch('hmac_key')
        set :admin_token, SECRETS.fetch('admin_token')
    end

    def self.setup_database
        db = Object.new.extend(Neo4jBolt)
        db.wait_for_neo4j
        db.setup_constraints_and_indexes(CONSTRAINTS_LIST, INDEX_LIST)
    end

    helpers do
        def hmac(text)
            OpenSSL::HMAC.hexdigest('SHA256', settings.hmac_key, text)
        end

        def device_token(id)
            hmac("device:#{id}")
        end

        def client_ip
            request.env['HTTP_X_REAL_IP'] || request.ip
        end

        # Ändert sich täglich: erlaubt, Massenanmeldungen eines Tages zu
        # erkennen, ohne Adressen dauerhaft zuordnen zu können.
        def ip_hash
            hmac("ip:#{Time.now.utc.strftime('%Y-%m-%d')}:#{client_ip}")[0, 16]
        end

        def limit!(name, key)
            count, seconds = LIMITS[name]
            unless settings.rate_limiter.allow?("#{name}:#{key}", count, seconds)
                halt_json 429, 'zu_viele_anfragen'
            end
        end

        def halt_json(status, error)
            halt status, { 'Content-Type' => 'application/json' }, { :error => error }.to_json
        end

        def json(data)
            content_type :json
            data.to_json
        end

        def request_data
            body = request.body.read(16 * 1024 + 1).to_s
            halt_json 413, 'zu_gross' if body.bytesize > 16 * 1024
            data = body.empty? ? {} : JSON.parse(body)
            halt_json 400, 'ungueltig' unless data.is_a?(Hash)
            data
        rescue JSON::ParserError
            halt_json 400, 'ungueltig'
        end

        # Gerät aus den Kopfzeilen X-Device-Id / X-Device-Token
        def require_device!
            id = request.env['HTTP_X_DEVICE_ID'].to_s
            token = request.env['HTTP_X_DEVICE_TOKEN'].to_s
            unless id =~ /\A[0-9a-f-]{36}\z/ && Rack::Utils.secure_compare(device_token(id), token)
                halt_json 401, 'geraet_unbekannt'
            end
            id
        end

        def require_question!(qid)
            current = settings.explanations.hashes[qid]
            halt_json 404, 'keine_erklaerung' if current.nil?
            current
        end

        def counts(qid, hash)
            rows = neo4j_query(<<~END_OF_QUERY, { :qid => qid, :hash => hash })
                MATCH (:Device)-[v:VOTED]->(:Question {qid: $qid})
                WHERE v.hash = $hash
                RETURN v.vote AS vote, count(*) AS n
            END_OF_QUERY
            result = { 'ok' => 0, 'falsch' => 0 }
            rows.each { |r| result[r['vote']] = r['n'] }
            result
        end
    end

    error do
        halt_json 500, 'serverfehler'
    end

    not_found do
        content_type :json
        { :error => 'nicht_gefunden' }.to_json
    end

    get '/api/ping' do
        json({ :ok => true })
    end

    # Neues anonymes Gerät
    post '/api/device' do
        limit!(:device_per_ip_hour, ip_hash)
        limit!(:device_per_ip_day, ip_hash)
        id = SecureRandom.uuid
        neo4j_query(<<~END_OF_QUERY, { :id => id, :ts => Time.now.to_i, :ip_hash => ip_hash })
            CREATE (:Device {id: $id, ts_created: $ts, ip_hash: $ip_hash})
        END_OF_QUERY
        json({ :device_id => id, :token => device_token(id) })
    end

    # Stand der Abstimmung zur aktuellen Fassung und die eigene Stimme
    get '/api/explanation/:qid' do
        device = require_device!
        qid = params[:qid]
        hash = require_question!(qid)
        mine = neo4j_query(<<~END_OF_QUERY, { :device => device, :qid => qid }).first
            MATCH (:Device {id: $device})-[v:VOTED]->(:Question {qid: $qid})
            RETURN v.vote AS vote, v.reason AS reason, v.hash AS hash
        END_OF_QUERY
        json({
            :hash => hash,
            :counts => counts(qid, hash),
            :mine => mine && mine['hash'] == hash ? { :vote => mine['vote'], :reason => mine['reason'] } : nil,
        })
    end

    # Abstimmen oder die eigene Stimme ändern
    put '/api/explanation/:qid/vote' do
        device = require_device!
        limit!(:vote_per_device_hour, device)
        limit!(:vote_per_ip_hour, ip_hash)
        qid = params[:qid]
        current = require_question!(qid)
        data = request_data
        vote = data['vote']
        reason = data['reason'].to_s.strip
        # Hinweis für die Auswertung: Frage war schon richtig beantwortet
        answered = data['answered'] == true
        halt_json 400, 'ungueltige_stimme' unless VOTES.include?(vote)
        halt_json 409, 'erklaerung_geaendert' unless data['hash'] == current
        if vote == 'falsch' && reason.size < REASON_MIN
            halt_json 400, 'begruendung_fehlt'
        end
        halt_json 400, 'begruendung_zu_lang' if reason.size > REASON_MAX
        ts = Time.now.to_i
        neo4j_query_expect_one(<<~END_OF_QUERY, { :device => device, :qid => qid, :vote => vote, :reason => reason, :hash => current, :answered => answered, :ts => ts })
            MATCH (d:Device {id: $device})
            MERGE (q:Question {qid: $qid})
            MERGE (d)-[v:VOTED]->(q)
            ON CREATE SET v.ts_created = $ts
            SET v.vote = $vote, v.reason = $reason, v.hash = $hash, v.answered = $answered, v.ts_updated = $ts
            RETURN v.vote AS vote
        END_OF_QUERY
        json({ :hash => current, :counts => counts(qid, current), :mine => { :vote => vote, :reason => reason } })
    end

    delete '/api/explanation/:qid/vote' do
        device = require_device!
        qid = params[:qid]
        current = require_question!(qid)
        neo4j_query(<<~END_OF_QUERY, { :device => device, :qid => qid })
            MATCH (:Device {id: $device})-[v:VOTED]->(:Question {qid: $qid})
            DELETE v
        END_OF_QUERY
        json({ :hash => current, :counts => counts(qid, current), :mine => nil })
    end

    # Stand aller Erklärungen zur aktuellen Fassung, für die Prüfübersicht in
    # der App. ok: gültige „stimmt“ nach der Annahmeregel von
    # scripts/stimmen.py (nur nach richtiger Antwort, höchstens
    # MAX_PER_NETWORK Geräte je Netz), falsch: Einwände. Nur Fragen mit
    # Stimmen; ohne Geräte-IDs.
    get '/api/explanations/summary' do
        device = require_device!
        limit!(:summary_per_device_hour, device)
        rows = neo4j_query(<<~END_OF_QUERY)
            MATCH (d:Device)-[v:VOTED]->(q:Question)
            RETURN q.qid AS qid, v.hash AS hash, v.vote AS vote,
                   v.answered AS answered, d.id AS device, d.ip_hash AS ip_hash
        END_OF_QUERY
        current = settings.explanations.hashes
        networks = Hash.new { |h, k| h[k] = Hash.new { |h2, k2| h2[k2] = Set.new } }
        falsch = Hash.new(0)
        rows.each do |r|
            next unless current[r['qid']] == r['hash']
            if r['vote'] == 'ok' && r['answered'] == true
                networks[r['qid']][r['ip_hash'] || r['device']] << r['device']
            elsif r['vote'] == 'falsch'
                falsch[r['qid']] += 1
            end
        end
        summary = {}
        (networks.keys | falsch.keys).each do |qid|
            ok = networks[qid].values.sum { |devices| [devices.size, MAX_PER_NETWORK].min }
            summary[qid] = { :ok => ok, :falsch => falsch[qid] }
        end
        json({ :summary => summary })
    end

    # Alle Stimmen dieses Geräts, neueste zuerst, damit man sie in der App
    # noch einmal durchsehen und ändern kann. current: false, wenn die
    # Erklärung seitdem überarbeitet wurde (die Stimme zählt dann nicht mehr).
    get '/api/device/votes' do
        device = require_device!
        rows = neo4j_query(<<~END_OF_QUERY, { :device => device })
            MATCH (:Device {id: $device})-[v:VOTED]->(q:Question)
            RETURN q.qid AS qid, v.vote AS vote, v.reason AS reason, v.hash AS hash, v.ts_updated AS ts
            ORDER BY v.ts_updated DESC
        END_OF_QUERY
        votes = rows.map do |r|
            current = settings.explanations.hashes[r['qid']]
            next nil if current.nil?
            { :qid => r['qid'], :vote => r['vote'], :reason => r['reason'] || '', :ts => r['ts'], :current => r['hash'] == current }
        end.compact
        json({ :votes => votes })
    end

    # Freiwillige Kontaktangaben des Geräts: Name, E-Mail, Nennung erlaubt
    get '/api/device/contact' do
        device = require_device!
        row = neo4j_query_expect_one(<<~END_OF_QUERY, { :device => device })
            MATCH (d:Device {id: $device})
            RETURN d.contact_name AS name, d.contact_email AS email, d.credit AS credit
        END_OF_QUERY
        json({ :name => row['name'] || '', :email => row['email'] || '', :credit => row['credit'] == true })
    end

    put '/api/device/contact' do
        device = require_device!
        limit!(:vote_per_device_hour, device)
        data = request_data
        name = data['name'].to_s.strip
        email = data['email'].to_s.strip
        credit = data['credit'] == true
        halt_json 400, 'name_zu_lang' if name.size > NAME_MAX
        halt_json 400, 'email_ungueltig' if email.size > EMAIL_MAX || (!email.empty? && email !~ EMAIL_RE)
        # Nennung nur mit Namen
        credit = false if name.empty?
        if name.empty? && email.empty?
            neo4j_query(<<~END_OF_QUERY, { :device => device })
                MATCH (d:Device {id: $device})
                REMOVE d.contact_name, d.contact_email, d.credit, d.ts_contact
            END_OF_QUERY
        else
            neo4j_query_expect_one(<<~END_OF_QUERY, { :device => device, :name => name, :email => email, :credit => credit, :ts => Time.now.to_i })
                MATCH (d:Device {id: $device})
                SET d.contact_name = $name, d.contact_email = $email, d.credit = $credit, d.ts_contact = $ts
                RETURN d.id AS id
            END_OF_QUERY
        end
        json({ :name => name, :email => email, :credit => credit })
    end

    # Alle Stimmen zur Auswertung (Authorization: Bearer <admin_token>)
    get '/api/admin/votes' do
        expected = "Bearer #{settings.admin_token}"
        unless Rack::Utils.secure_compare(request.env['HTTP_AUTHORIZATION'].to_s, expected)
            halt_json 401, 'nicht_berechtigt'
        end
        rows = neo4j_query(<<~END_OF_QUERY)
            MATCH (d:Device)-[v:VOTED]->(q:Question)
            RETURN q.qid AS qid, v.hash AS hash, v.vote AS vote, v.reason AS reason,
                   v.answered AS answered,
                   v.ts_updated AS ts, d.id AS device, d.ts_created AS device_created,
                   d.ip_hash AS device_ip_hash, d.contact_name AS name,
                   d.contact_email AS email, d.credit AS credit
            ORDER BY qid, ts
        END_OF_QUERY
        current = settings.explanations.hashes
        json(rows.map do |r|
            r.merge({
                # Geräte-ID nur gekürzt herausgeben
                'device' => hmac("anon:#{r['device']}")[0, 8],
                'current' => current[r['qid']] == r['hash'],
            })
        end)
    end
end
