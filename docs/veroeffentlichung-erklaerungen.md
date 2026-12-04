# Texte zur Veröffentlichung der Erklärungen (Version 0.5.0)

## Play Store / App Store: „Neu in dieser Version“ (höchstens 500 Zeichen)

Steht in fastlane/metadata/android/de-DE/changelogs/42.txt (en-US daneben; 41.txt war 0.5.0).

## Längere Fassung (Website, Ankündigung)

### Woher kommen die Erklärungen?

Zu jeder der 1750 Prüfungsfragen gibt es jetzt eine Erklärung: warum die
richtige Antwort stimmt und warum die anderen nicht. Die Erklärungen sind von
einer KI (Claude von Anthropic) entworfen. Damit sie trotzdem verlässlich
sind, gelten feste Regeln:

- **Rechenaufgaben werden automatisch nachgerechnet.** Zu jeder Rechnung gehört
  ein kleines Programm, das das Ergebnis aus den Angaben der Frage berechnet
  und prüft, dass genau die richtige Antwort herauskommt und keine der
  falschen. Konstanten kommen aus den Hilfsmitteln der Bundesnetzagentur.
- **Jede Aussage hat eine Quelle.** Unter jeder Erklärung stehen die Quellen,
  meist der passende Abschnitt der Hilfsmittel oder ein Gesetz. Ein Tipp darauf
  springt an die Stelle.
- **Bestätigt ist eine Erklärung erst, wenn Lernende sie bestätigt haben.** Bis
  dahin steht dort „Entwurf · noch nicht bestätigt“.

### Warum wir dich um Hilfe bitten

1750 Erklärungen sind zu viele, um jede allein zu prüfen. Deshalb gibt es zwei
Wege mitzuhelfen:

- **Fehler melden:** Unter jeder Erklärung steht „Fehler gefunden?“. Schreib
  kurz, was nicht stimmt. Jede Meldung wird gelesen und an den Quellen geprüft;
  im Zweifel gilt der amtliche Fragenkatalog.
- **Erklärungen prüfen:** Im Menü unter „Erklärungen prüfen“ suchst du dir ein
  Thema oder einen Suchbegriff aus, beantwortest die Frage, liest die Erklärung
  und sagst, ob sie stimmt. Ab fünf Bestätigungen ohne offenen Einwand gilt
  eine Erklärung als bestätigt.

Die App bekommt dafür eine zufällige Kennung, erst wenn du zum ersten Mal
mitmachst. Wenn du möchtest, kannst du Namen oder Rufzeichen und eine
E-Mail-Adresse angeben, damit wir bei Rückfragen antworten können; genannt
wirst du nur, wenn du das ankreuzt. Dein Lernfortschritt bleibt in jedem Fall
auf deinem Gerät. Details: https://hamfisted.nhcham.org/datenschutz.html

## Hinweise zum Release (intern)

- Die Android-App braucht ab dieser Version die Berechtigung „Internet“
  (für die Abstimmung). Sie fehlte bisher in der Release-Version.
- Die Schrift Alegreya Sans wird jetzt mitgeliefert. Bisher konnte die
  Release-Version sie mangels Internet-Berechtigung nicht laden und zeigte
  die Systemschrift: Für Nutzerinnen und Nutzer sieht die App dadurch anders
  aus als gewohnt.
- Der Lernstand wird beim ersten Start in FSRS übernommen (alte Daten bleiben
  erhalten). Die Fortschrittsbalken verschieben sich dadurch etwas.
- Datenschutzerklärung: https://hamfisted.nhcham.org/datenschutz.html
  (web/datenschutz.html). In Play Console und App Store Connect als
  Datenschutz-URL eintragen. Play „Data safety“: erhoben werden optional Name
  und E-Mail-Adresse (Zweck: Kommunikation mit dem Entwickler), dazu
  App-Aktivität (Bewertungen, Begründungen) und eine zufällige Geräte-ID
  (Zweck: App-Funktionen, Schutz vor Missbrauch); verschlüsselt übertragen,
  nicht weitergegeben, Löschung auf Anfrage bzw. in der App.
- hamfisted.nhcham.org liefert nur API, Impressum und Datenschutzerklärung aus
  (backend/site); die Flutter-Web-App ist noch nicht fürs Web ausgearbeitet.
  Die alte Adresse nhcham.org/dse_hamfisted.html leitet auf die neue weiter.
