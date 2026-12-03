# Läuft im Teststack (../../test.sh), nie gegen echte Daten: löscht die
# Datenbank vor jedem Test.
ENV['RACK_ENV'] = 'test'
abort 'Nur im Teststack (HAMFISTED_TEST=1)!' unless ENV['HAMFISTED_TEST'] == '1'

require 'minitest/autorun'
require 'rack/test'
require_relative '../main'

Main.setup_database

class ApiTest < Minitest::Test
    include Rack::Test::Methods
    include Neo4jBolt

    QID = '2024_AB101'

    def app
        Main
    end

    def setup
        neo4j_query('MATCH (n) DETACH DELETE n')
        Main.settings.rate_limiter.reset!
        @hash = Main.settings.explanations.hashes[QID]
        header 'X-Real-IP', '203.0.113.7'
    end

    def body
        JSON.parse(last_response.body)
    end

    def new_device(ip = '203.0.113.7')
        header 'X-Real-IP', ip
        post '/api/device'
        assert_equal 200, last_response.status, last_response.body
        d = body
        header 'X-Device-Id', d['device_id']
        header 'X-Device-Token', d['token']
        d
    end

    def vote(vote, reason = nil, hash = @hash, answered: false)
        put "/api/explanation/#{QID}/vote", { vote: vote, reason: reason, hash: hash, answered: answered }.to_json,
            { 'CONTENT_TYPE' => 'application/json' }
    end

    def test_eigene_stimmen
        new_device
        get '/api/device/votes'
        assert_equal 200, last_response.status
        assert_equal [], body['votes']
        vote('falsch', 'Die Rechnung im zweiten Schritt stimmt nicht.')
        get '/api/device/votes'
        v = body['votes']
        assert_equal 1, v.size
        assert_equal QID, v[0]['qid']
        assert_equal 'falsch', v[0]['vote']
        assert_equal 'Die Rechnung im zweiten Schritt stimmt nicht.', v[0]['reason']
        assert_equal true, v[0]['current']
        # Erklärung inzwischen überarbeitet
        neo4j_query("MATCH ()-[v:VOTED]->() SET v.hash = 'alt'")
        get '/api/device/votes'
        assert_equal false, body['votes'][0]['current']
        # Andere Geräte sehen sie nicht
        new_device('198.51.100.2')
        get '/api/device/votes'
        assert_equal [], body['votes']
    end

    def test_uebersicht
        # Drei Geräte aus einem Netz, eines aus einem anderen: je Netz zählen
        # höchstens zwei; „stimmt“ ohne richtige Antwort zählt nicht.
        3.times { new_device; vote('ok', answered: true) }
        new_device('198.51.100.9'); vote('ok', answered: true)
        new_device('198.51.100.10'); vote('ok', answered: false)
        new_device('198.51.100.11'); vote('falsch', 'Die Einheit im letzten Schritt fehlt.')
        get '/api/explanations/summary'
        assert_equal 200, last_response.status, last_response.body
        assert_equal({ QID => { 'ok' => 3, 'falsch' => 1 } }, body['summary'])
        # Stimmen zu einer alten Fassung zählen nicht
        neo4j_query("MATCH ()-[v:VOTED]->() SET v.hash = 'alt'")
        get '/api/explanations/summary'
        assert_equal({}, body['summary'])
    end

    def test_uebersicht_braucht_geraet
        get '/api/explanations/summary'
        assert_equal 401, last_response.status
    end

    def test_eigene_stimmen_braucht_geraet
        get '/api/device/votes'
        assert_equal 401, last_response.status
    end

    def test_ping
        get '/api/ping'
        assert_equal 200, last_response.status
    end

    def test_abstimmen_und_aendern
        new_device
        get "/api/explanation/#{QID}"
        assert_equal 200, last_response.status
        assert_equal({ 'ok' => 0, 'falsch' => 0 }, body['counts'])
        assert_nil body['mine']

        vote('ok')
        assert_equal 200, last_response.status, last_response.body
        assert_equal 1, body['counts']['ok']

        vote('falsch', 'Der Widerstand ist 1,02 Ohm, nicht 1,08 Ohm.')
        assert_equal 200, last_response.status
        assert_equal({ 'ok' => 0, 'falsch' => 1 }, body['counts'])
        get "/api/explanation/#{QID}"
        assert_equal 'falsch', body['mine']['vote']

        delete "/api/explanation/#{QID}/vote"
        assert_equal({ 'ok' => 0, 'falsch' => 0 }, body['counts'])
    end

    def test_eine_stimme_pro_geraet
        new_device
        3.times { vote('ok') }
        new_device('198.51.100.1')
        vote('ok')
        assert_equal 2, body['counts']['ok']
    end

    def test_falsch_braucht_begruendung
        new_device
        vote('falsch')
        assert_equal 400, last_response.status
        assert_equal 'begruendung_fehlt', body['error']
        vote('falsch', 'kurz')
        assert_equal 400, last_response.status
        vote('falsch', 'x' * 2001)
        assert_equal 'begruendung_zu_lang', body['error']
    end

    def test_ungueltige_stimme
        new_device
        vote('vielleicht')
        assert_equal 400, last_response.status
        put "/api/explanation/#{QID}/vote", 'kein json', { 'CONTENT_TYPE' => 'application/json' }
        assert_equal 400, last_response.status
    end

    def test_veraltete_fassung
        new_device
        vote('ok', nil, '0000000000000000')
        assert_equal 409, last_response.status
        assert_equal 'erklaerung_geaendert', body['error']
    end

    def test_unbekannte_frage
        new_device
        get '/api/explanation/2024_XX999'
        assert_equal 404, last_response.status
    end

    def test_ohne_gueltiges_token
        d = new_device
        header 'X-Device-Token', '0' * 64
        vote('ok')
        assert_equal 401, last_response.status
        header 'X-Device-Id', 'abc'
        get "/api/explanation/#{QID}"
        assert_equal 401, last_response.status
        # Token eines anderen Geräts passt nicht
        other = new_device('198.51.100.2')
        header 'X-Device-Id', d['device_id']
        header 'X-Device-Token', other['token']
        vote('ok')
        assert_equal 401, last_response.status
    end

    def test_geraete_pro_ip_begrenzt
        5.times { new_device('192.0.2.50') }
        post '/api/device'
        assert_equal 429, last_response.status
        # andere Adresse nicht betroffen
        new_device('192.0.2.51')
    end

    def test_keine_ip_im_klartext
        new_device('192.0.2.99')
        stored = neo4j_query('MATCH (d:Device) RETURN properties(d) AS p').first['p']
        refute_includes stored.to_json, '192.0.2.99'
    end

    def put_contact(data)
        put '/api/device/contact', data.to_json, { 'CONTENT_TYPE' => 'application/json' }
    end

    def test_kontakt_freiwillig
        new_device
        get '/api/device/contact'
        assert_equal({ 'name' => '', 'email' => '', 'credit' => false }, body)

        put_contact({ name: 'Anna DO1XYZ', email: 'anna@example.org', credit: true })
        assert_equal 200, last_response.status, last_response.body
        get '/api/device/contact'
        assert_equal({ 'name' => 'Anna DO1XYZ', 'email' => 'anna@example.org', 'credit' => true }, body)

        # Nennung nur mit Namen
        put_contact({ name: '', email: 'anna@example.org', credit: true })
        assert_equal false, body['credit']

        put_contact({ email: 'keine-adresse' })
        assert_equal 400, last_response.status
        assert_equal 'email_ungueltig', body['error']
        put_contact({ name: 'x' * 81 })
        assert_equal 400, last_response.status

        # Leeren löscht alles
        put_contact({ name: '', email: '' })
        assert_equal 200, last_response.status
        row = neo4j_query('MATCH (d:Device) RETURN d.contact_email AS e, d.ts_contact AS ts').first
        assert_nil row['e']
        assert_nil row['ts']
    end

    def test_kontakt_braucht_geraet
        put_contact({ name: 'Anna' })
        assert_equal 401, last_response.status
    end

    def test_admin
        new_device
        vote('falsch', 'Begründung mit genug Zeichen', answered: true)
        put_contact({ name: 'Anna', email: 'anna@example.org', credit: true })
        get '/api/admin/votes'
        assert_equal 401, last_response.status
        header 'Authorization', "Bearer #{SECRETS['admin_token']}"
        get '/api/admin/votes'
        assert_equal 200, last_response.status
        rows = body
        assert_equal 1, rows.size
        assert_equal QID, rows[0]['qid']
        assert rows[0]['current']
        assert_equal 8, rows[0]['device'].size
        # Kontakt nur, weil freiwillig angegeben
        assert_equal true, rows[0]['answered']
        assert_equal 'anna@example.org', rows[0]['email']
        assert_equal true, rows[0]['credit']
    end
end

class RateLimiterTest < Minitest::Test
    def test_fenster
        r = RateLimiter.new
        assert r.allow?('a', 2, 10, 0)
        assert r.allow?('a', 2, 10, 1)
        refute r.allow?('a', 2, 10, 2)
        assert r.allow?('b', 2, 10, 2)
        assert r.allow?('a', 2, 10, 10.5)
    end
end
