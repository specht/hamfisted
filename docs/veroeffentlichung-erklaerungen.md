# Entwurf: Texte zur Veröffentlichung der Erklärungen

Noch nicht veröffentlicht. Bitte vor dem Release prüfen und anpassen.

## Play Store / App Store: „Neu in dieser Version“ (höchstens 500 Zeichen)

> Neu: Erklärungen zu den Prüfungsfragen – zunächst zu Rechenaufgaben der
> Klasse A. Sie sind von einer KI entworfen; Rechnungen werden automatisch
> nachgerechnet, der Text ist noch nicht von Menschen geprüft. Nach dem
> Beantworten kannst du anonym abstimmen, ob eine Erklärung stimmt.
> Außerdem: Suche in den Hilfsmitteln, besseres Wiederholen (FSRS),
> Fortschritt sichern und laden, Tablet-Ansicht.

## Längere Fassung (Website, „Über diese App“, Ankündigung)

### Woher kommen die Erklärungen?

Zu vielen Prüfungsfragen gibt es jetzt eine Erklärung: warum die richtige
Antwort stimmt und warum die anderen nicht. Die Erklärungen sind von einer KI
(Claude von Anthropic) entworfen. Damit sie trotzdem verlässlich sind, gelten
feste Regeln:

- **Rechenaufgaben werden automatisch nachgerechnet.** Zu jeder Rechnung gehört
  ein kleines Programm, das das Ergebnis aus den Angaben der Frage berechnet
  und prüft, dass genau die richtige Antwort herauskommt und keine der
  falschen. Konstanten kommen aus den Hilfsmitteln der Bundesnetzagentur.
- **Jede Aussage hat eine Quelle.** Unter jeder Erklärung stehen die Quellen,
  meist der passende Abschnitt der Hilfsmittel. Ein Tipp darauf springt an die
  Stelle.
- **Als „geprüft“ gilt eine Erklärung erst, wenn Menschen sie gelesen und
  bestätigt haben.** Bis dahin steht dort „Entwurf“ bzw. „Rechnung
  nachgerechnet · Text Entwurf“.

### Warum wir dich um Hilfe bitten

Es sind über tausend Fragen – zu viele, um jede Erklärung allein zu prüfen.
Deshalb kannst du nach dem Beantworten einer Frage abstimmen: „Ja, stimmt“
oder „Nein, Fehler gefunden“ mit einer kurzen Begründung. Deine Stimme ist
anonym: Die App bekommt eine zufällige Kennung, wir speichern keine
IP-Adressen. Die Stimmen zeigen uns, wo wir genauer hinsehen müssen.
Entschieden wird am Ende trotzdem von Menschen, nicht durch Mehrheit.

Wenn du möchtest, kannst du nach dem Abstimmen deinen Namen und/oder dein
Rufzeichen und eine E-Mail-Adresse angeben. Die App merkt sich die Angaben
und schickt sie mit deinen Stimmen mit. Dann können wir dir antworten,
wenn wir eine Rückfrage haben oder einen Fehler korrigiert haben, und – nur
wenn du das ankreuzt – dir in der App namentlich danken. Die Angaben sind
freiwillig, werden nicht veröffentlicht und lassen sich jederzeit löschen.
Dein Lernfortschritt bleibt in jedem Fall auf deinem Gerät.

Wenn du einen Fehler findest, freuen wir uns besonders über eine Begründung,
an der wir die Korrektur nachvollziehen können.

## Hinweise zum Release (intern)

- Die Android-App braucht ab dieser Version die Berechtigung „Internet“
  (für die Abstimmung). Sie fehlte bisher in der Release-Version.
- Die Schrift Alegreya Sans wird jetzt mitgeliefert. Bisher konnte die
  Release-Version sie mangels Internet-Berechtigung nicht laden und zeigte
  die Systemschrift: Für Nutzerinnen und Nutzer sieht die App dadurch anders
  aus als gewohnt.
- Der Lernstand wird beim ersten Start in FSRS übernommen (alte Daten bleiben
  erhalten). Die Fortschrittsbalken verschieben sich dadurch etwas.
- Datenschutzerklärung um die Abstimmung ergänzen: anonyme Geräte-ID, Stimme
  und Begründung, IP-Adresse nur als täglich wechselnder Hash; freiwillig
  Name/Rufzeichen und E-Mail (Zweck: Rückfragen, Nennung nur mit
  Einverständnis; Löschen in der App). Play-Console-Datenschutzangaben
  („Data safety“) entsprechend anpassen: E-Mail-Adresse und Name, optional.
