# Hamfisted-Backend

Sammelt Stimmen von App-Nutzerinnen und -Nutzern, ob eine Erklärung zu einer
Prüfungsfrage stimmt. Liefert außerdem unter hamfisted.nhcham.org die
statischen Seiten aus `backend/site/` aus: Startseite, Impressum und
Datenschutzerklärung (auf die die Stores verweisen). In der Entwicklung steht
dort stattdessen die Flutter-Web-App (`build/web`).

Aufbau wie beim Dashboard: `config.rb` erzeugt aus `env.rb` die
`docker-compose.yaml` und die nginx-Konfiguration und reicht Argumente an
`docker compose` weiter. Dienste: nginx, ruby (Sinatra + Puma), neo4j.

## Starten (Entwicklung)

```sh
cp env.template.rb env.rb      # einmalig, dann anpassen
./config.rb build
./config.rb up -d
curl http://192.168.106.2:8040/api/ping
```

Beim ersten Aufruf legt `config.rb` unter `data/secrets/secrets.json` einen
HMAC-Schlüssel und ein Admin-Token an. Die Datei nicht weitergeben und nicht
einchecken (`data/` ist ausgeschlossen).

Tests laufen in einem eigenen Stack mit eigener Datenbank (`data-test/`):

```sh
./test.sh
```

## Produktion

Läuft auf het2 (hamfisted.nhcham.org) hinter nginx-proxy mit acme-companion.
Einmalig auf dem Server unter `~/hamfisted/backend/` eine `env.rb` aus
`env.template.rb` anlegen: `DEVELOPMENT = false`, `LETSENCRYPT_EMAIL` setzen,
`DOCKER_NETWORK_NAME` auf das Netzwerk von nginx-proxy und
`DOCKER_NETWORK_EXTERNAL = true`. Dann vom Entwicklungsrechner aus:

```sh
backend/deploy.sh
```

Das überträgt Backend, `backend/site/` und `data/explanations.json` und
startet die Dienste. Für neue Erklärungen reicht es auch, nur die JSON-Datei
zu kopieren: Das Backend liest sie ein, sobald sie sich ändert.

Was die Datenschutzerklärung zusagt, hängt an dieser Konfiguration: nginx
protokolliert nur gekürzte IP-Adressen und nur kritische Fehler, die App
meldet ein Gerät erst beim Mitmachen an. Wer neue Daten erhebt oder die
Protokollierung ändert, passt `backend/site/datenschutz.html` mit an.

Nur nginx hängt im Netz von nginx-proxy und bekommt `VIRTUAL_HOST`,
`LETSENCRYPT_HOST` und `LETSENCRYPT_EMAIL`; ruby und neo4j sind nur im
projekteigenen Netz erreichbar, damit gleichnamige Dienste anderer Projekte
nicht verwechselt werden.

Die Stimmen liegen in `data/neo4j`, Schlüssel und Admin-Token in
`data/secrets/secrets.json`. Beides sichern; geht der HMAC-Schlüssel
verloren, sind alle Geräte-Tokens ungültig.

## API

Alle Antworten sind JSON. Fehler: `{"error": "<code>"}` mit HTTP-Status.

| Methode und Pfad | Zweck |
|---|---|
| `POST /api/device` | neues anonymes Gerät: `{device_id, token}` |
| `GET /api/explanation/<qid>` | `{hash, counts: {ok, falsch}, mine}` zur aktuellen Fassung |
| `PUT /api/explanation/<qid>/vote` | Body `{hash, vote: "ok"\|"falsch", reason}`; abstimmen oder ändern |
| `DELETE /api/explanation/<qid>/vote` | eigene Stimme zurücknehmen |
| `GET /api/admin/votes` | alle Stimmen, `Authorization: Bearer <admin_token>` |

Geräte-Anfragen tragen `X-Device-Id` und `X-Device-Token`.

`hash` kennzeichnet die Fassung einer Erklärung (SHA-256 des Textes, 16
Zeichen). Ändert sich der Text, zählen Stimmen zur alten Fassung nicht mehr
mit, und die App muss neu abstimmen lassen (`409 erklaerung_geaendert`).

## Schutz gegen Missbrauch

- Eine Stimme pro Gerät und Frage, änderbar. „falsch“ nur mit Begründung
  (10 bis 2000 Zeichen).
- Geräte-IDs vergibt der Server, das Token ist ein HMAC der ID: Geräte lassen
  sich nicht ausdenken.
- Neue Geräte pro IP-Adresse: höchstens 5 pro Stunde und 20 pro Tag; Stimmen:
  120 pro Gerät und 600 pro IP-Adresse und Stunde. Dazu Ratenbegrenzung in
  nginx.
- IP-Adressen werden nicht gespeichert, nur ein Hash mit täglich wechselndem
  Salz (am Gerät, zum Erkennen von Massenanmeldungen an einem Tag).
- Die Auswertung (`/api/admin/votes`) zeigt Geräte nur gekürzt und
  pseudonymisiert.

Ob eine Erklärung als geprüft gilt, entscheiden weiterhin Menschen: Die
Stimmen sind ein Hinweis, wo nachgesehen werden muss, kein Automatismus.
