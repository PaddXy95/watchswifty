# Englische Oberfläche

Stand: 25.12.2026 · Status: freigegeben

Markierung: *(Nutzer)* = im Gespräch entschieden, *(Claude)* = Vorschlag, korrigierbar.

## Warum

WatchSwifty soll als Template im Arcane-Verzeichnis (`getarcaneapp/templates`) erscheinen. Das Publikum dort ist
international, die Oberfläche ist bisher nur deutsch. Vor dem Template soll sie deshalb vollständig auf Englisch
nutzbar sein *(Nutzer)*.

## Ziele

- Ein Server läuft komplett auf Deutsch oder komplett auf Englisch. Die Sprache gilt pro Server *(Nutzer)*.
- Auf einem englischen Server erscheint nirgends deutscher Text: Seiten, Login, Fehler, Mails, Webhooks, Meldungen der
  App API, Log und Befehle.
- Installationen mit `TMDB_LANGUAGE=de-DE` (Standard) verhalten sich nach dem Update genau wie vorher.
- Auf einem englischen Server ordnet der Netflix-Import Dateien aus englischen Netflix-Konten so gut zu wie heute
  deutsche Dateien auf einem deutschen Server.

## Nicht-Ziele

- Sprache pro Benutzer oder nach Browsersprache *(Nutzer)*. Der Zugriff auf die Sprache läuft aber über eine zentrale
  Stelle, damit das später möglich bleibt.
- Weitere Sprachen neben Deutsch und Englisch.
- Netflix-Dateien in einer anderen Sprache als der des Servers. Folgen mit eigenem Titel bleiben dort wie heute oft
  offen, weil der Katalog die Folgentitel nur in einer Sprache enthält.
- Die iOS-App. Ihre eigenen Texte bleiben deutsch; an einem englischen Server zeigt sie dessen englische
  Fehlermeldungen.
- Übersetzte Dokumentation. `docs/` bleibt englisch.
- Das Arcane-Template selbst. Es folgt nach dem Release.

## Anti-Ziele

- Seiten, auf denen beide Sprachen gemischt sind, weil eine Übersetzung vergessen wurde.
- Ein Update, das bei bestehenden deutschen Installationen ungefragt den ganzen TMDB-Katalog neu lädt oder bei
  bestehenden Benutzern das Land für die Verfügbarkeit ändert.

## Ansätze

**Wo die Sprache eingestellt wird**

- **`TMDB_LANGUAGE` bestimmt auch die Oberfläche – gewählt *(Nutzer)*.** Keine neue Einstellung, Oberfläche und
  TMDB-Texte passen immer zusammen. Nachteil: Deutsche Oberfläche mit englischen Titeln geht nicht mehr. Wer heute
  `TMDB_LANGUAGE=en-US` gesetzt hat, bekommt mit dem Update die englische Oberfläche.
- Eigene Variable oder Einstellung unter System: flexibler, aber eine Einstellung mehr und wieder gemischte Seiten.

**Wie die Texte im Code stehen** *(Claude)*

- **Beide Sprachen nebeneinander an der Fundstelle, `loc("Konto", "Account")` – gewählt.** Der Compiler erzwingt beide
  Fassungen, Interpolation und Einzahl/Mehrzahl bleiben normales Swift, und beim Ändern eines Textes sieht man die
  andere Sprache sofort. Nachteil: längere Zeilen, und eine dritte Sprache würde einen Umbau bedeuten.
- Übersetzungsdateien (`.strings`/JSON mit Schlüsseln): gut für viele Sprachen und externe Übersetzer. Fehlende
  Schlüssel fallen aber erst zur Laufzeit auf, Interpolation und Mehrzahl brauchen eigene Regeln, und die Dateien
  müssen zusätzlich ins Docker-Image.
- Ein Protokoll `Texts` mit je einer Implementierung pro Sprache: ebenfalls vom Compiler geprüft, verlangt aber für
  jeden der mehreren hundert Texte einen Namen und trennt ihn von der Seite, auf der er steht.

## 1. Sprache bestimmen

`AppLanguage` hat die Fälle `german` und `english`. Entscheidend ist der erste Teil von `TMDB_LANGUAGE`, ohne Rücksicht
auf Groß-/Kleinschreibung und mit `-` oder `_` als Trenner: `de`, `de-DE`, `de_AT` ergeben Deutsch, alles andere
Englisch. Leer oder nicht gesetzt heißt wie bisher `de-DE`.

`AppLanguage.current` liefert die geltende Sprache:

1. den Wert der aktuellen Aufgabe (`@TaskLocal`), falls gesetzt,
2. sonst den Standard des Prozesses. Ihn setzt `entrypoint.swift` einmal, gleich nach dem Lesen der Umgebung und vor
   `configure`.

Im Betrieb reicht der Prozess-Standard; er gilt damit auch für Hintergrundarbeit, Log und Befehle. Den Aufgaben-Wert
brauchen die Tests, weil dort deutsche und englische Apps gleichzeitig im selben Prozess laufen. Eine
`LanguageMiddleware` setzt ihn aus der `AppConfig` der jeweiligen App.

**Achtung:** Vapors `SessionsMiddleware` und `User.sessionAuthenticator()` rufen den Rest der Kette aus Futures heraus
auf. Dabei geht der Aufgaben-Wert verloren. Die Middleware steht deshalb an drei Stellen: ganz außen (vor
`HTMLErrorMiddleware`, für Fehlerseiten), direkt nach der Session-Middleware und direkt nach jedem
`User.sessionAuthenticator()`. Letzterer kommt an fünf Stellen vor (`routes.swift` und vier Controller); ein
gemeinsamer Helfer bündelt beide, damit keine vergessen wird. Hintergrundarbeit, die in Tests auf Englisch laufen soll,
bekommt den Wert im Test mit `withValue`.

## 2. Texte

- `loc(_ german:, _ english:)` gibt die Fassung der geltenden Sprache zurück und wertet nur diese aus.
- Seiten werden schon beim Erzeugen von `HTMLResponse` fertig gerendert, `loc` funktioniert also in jedem
  Elementary-`body`. Passt die Wortstellung um einen Link herum nicht, bekommt der Absatz je Sprache einen eigenen Zweig.
- **Kein Text in `static let`.** Rund 45 Meldungen (`AccountValidation`, `OIDCSettings`, `APIError.unauthorized`,
  `StatsPage.monthNames`, …) würden sonst die Sprache des ersten Zugriffs behalten. Sie werden zu berechneten
  Eigenschaften.
- **Keine Logik an Texten.** `HTMLErrorMiddleware` erkennt die Herkunftsprüfung heute am Wort „Herkunft“; `MailError`
  und `NotifyError` werden über ihren Text verglichen. Beides wird auf eigene Fehlerfälle umgestellt.
- `<html lang>` ist `de` oder `en`. Links zur Doku bleiben gleich.
- Pfade wie `/stats/rueckblick` bleiben, damit Lesezeichen funktionieren.

**Begriffe** (dieselben, die die Doku schon verwendet):

| Deutsch | Englisch |
|---|---|
| Weiterschauen | Continue watching |
| Später ansehen | Watch later |
| Bibliothek / Verlauf | Library / History |
| Statistik / Jahresrückblick | Statistics / Year in review |
| Suche | Search |
| Konto / Geräte | Account / Devices |
| Benutzer | Users |
| Anmelden / Abmelden | Sign in / Sign out |
| Staffel / Folge | Season / Episode |
| Beobachten | Follow |
| Verfügbarkeit | Availability |
| Sichtung | Viewing |
| Kino / Gekauft / Sonstiges | Cinema / Purchased / Other |

Ton: direkt und knapp, „you“, amerikanische Schreibweise.

## 3. Datum, Zahlen, Sortierung

Alle Formate laufen über gemeinsame Funktionen; die einzeln angelegten `DateFormatter` mit `de_DE` entfallen.

| | Deutsch (wie bisher) | Englisch |
|---|---|---|
| Datum | 07.11.2026 | 7 Nov 2026 |
| mit Uhrzeit | 07.11.2026, 14:32 (Uhr) | 7 Nov 2026, 14:32 |
| mit Wochentag | Di., 10.11.2026 | Tue, 10 Nov 2026 |
| kurz | 07.11. | 7 Nov |
| Zahl | 1.240 / 4,5 | 1,240 / 4.5 |
| Dauer | 3 Std. 20 Min. | 3 h 20 min |

Der ausgeschriebene Monat vermeidet die Verwechslung von 7/11 und 11/7 *(Claude)*. Die Woche beginnt in beiden
Sprachen am Montag. Genres, Ländernamen und Titel sortieren nach den Regeln der geltenden Sprache.
`normalizeTitle` (Vergleich beim Import) bleibt unverändert, damit bestehende Zuordnungen gleich ausfallen.

## 4. Mails, Webhooks, App API, Log und Befehle

- **Mails und Webhooks:** alle Texte in `MailTexts` und `NotificationTexts`.
- **App API:** `message` und Ländernamen (`/v1/streaming-regions`) kommen in der Sprache des Servers. Die Ländernamen
  bildet WatchSwifty dafür selbst aus dem Ländercode, hier und unter **Konto**. Bisher kamen sie von TMDB, bei `fr-FR`
  stünden sie sonst französisch in der englischen Oberfläche. Codes, Felder und
  Enum-Werte ändern sich nicht. Die Spec sagt dann „in the server's language“ statt „German“. Das ist mit `/api/v1`
  verträglich: Clients werten `code` aus, nicht den Text.
- **Log und Befehle** (`reset-password`, `link-oidc`, `oidc-move-issuer`, Startfehler, Meldungen in
  `docker-entrypoint.sh`) folgen ebenfalls der Sprache *(Claude)*. Namen von Befehlen und Argumenten bleiben.
- **Gespeicherte Meldungen** (`app_settings.check_error`, `import_entries.error`) bleiben nach einem Sprachwechsel in
  der alten Sprache, bis der nächste Versuch sie ersetzt. Das wird in Kauf genommen.

## 5. Katalog nach einem Sprachwechsel

Heute blieben Titel nach dem Ändern von `TMDB_LANGUAGE` bis zu 60 Tage in der alten Sprache. Neu *(Claude)*:

- `titles` bekommt eine Spalte `language` mit dem Sprachteil von `TMDB_LANGUAGE` (`de`, `en`, `fr`), den jedes Laden von
  TMDB neu schreibt. Verglichen wird nur dieser Teil: Ein Wechsel von `en-US` zu `en-GB` lädt nichts neu.
- Die Migration trägt bei vorhandenen Titeln `de` ein. So lädt eine deutsche Installation (`de`, `de-DE`, `de-AT`) nach
  dem Update nichts zusätzlich. Wer schon länger eine andere Sprache nutzt, dessen Katalog wird einmal neu geladen.
  Dafür funktioniert es auch, wenn jemand beim Update gleichzeitig die Sprache umstellt.
- Benutzte Titel in einer anderen Sprache gelten als veraltet: Der tägliche Durchgang lädt sie neu (mit dem Token eines
  Benutzers und dem vorhandenen Limit von 200 Titeln pro Durchgang), ebenso das Öffnen der Titelseite. Die Löschregeln
  nach 60 und 180 Tagen bleiben unverändert.
- Solange ein Benutzer mit Token noch solche Titel hat, steht im Block **TMDB-Token** unter **Konto** ein Hinweis mit
  ihrer Anzahl. Er zählt genau die Titel, die der vorhandene Knopf „Alle Daten von TMDB neu laden“ erfasst (gesehen,
  bewertet, ausgeblendet, beobachtet), und ist danach weg. Die übrigen, etwa von „Später ansehen“, holt der tägliche
  Durchgang nach.
- Das Neuladen erzeugt keine Benachrichtigungen, weil bekannte Folgen ihren `first_seen_at` behalten.

## 6. Voreingestelltes Land

Ohne eigene Wahl gilt für die Verfügbarkeit heute Deutschland. Künftig gilt das Land aus `TMDB_LANGUAGE` (`en-US` →
`US`, `de-AT` → `AT`), ohne Landesteil `DE` bei Deutsch und `US` bei Englisch *(Claude)*.

Damit sich für bestehende Benutzer nichts ändert, schreibt eine Migration bei allen ohne eigene Wahl `DE` fest. Nur neu
angelegte Benutzer bekommen den neuen Standard.

Die Liste der Streamingdienste unter **Konto → Streamingdienste** richtet sich nach dem eingestellten Land *(Nutzer)*: Neue
Benutzer sehen gleich die Dienste ihres voreingestellten Landes, ein Wechsel des Landes lädt die Liste neu. Das ist
heute schon so gebaut und wird mit Tests abgesichert.

## 7. Netflix-Import

Der Parser kennt schon `Season`, `Part`, `Volume` und `Limited Series`. Dazu kommen:

- `Chapter`, `Book` und `Miniseries` als Staffel-Kennzeichen,
- `Episode N` neben `Folge N` für die Zuordnung über die Nummer,
- `Part 1 and 2` und `Part 1 & 2` neben `Teil 1 und 2` für Doppelfolgen.

Die Kennzeichen gelten in beiden Serversprachen. Folgen mit eigenem Titel vergleicht der Import weiter mit den
Folgentiteln im Katalog, also in der Sprache des Servers (siehe Nicht-Ziele). Datumsangaben mit
Schrägstrich liest der Import weiter als Monat/Tag/Jahr. Anleitungen nennen auf Englisch die englischen
Netflix-Bezeichnungen; der Dateiname `NetflixViewingHistory.csv` ist gleich.

## 8. Vollständigkeit sichern

Zwei Tests verhindern, dass deutsche Texte übrig bleiben oder später neu dazukommen:

1. **Quelltext-Test:** durchsucht `Sources/App` nach Zeichenketten mit Umlauten, „…“ oder typischen deutschen Wörtern
   außerhalb von `loc(…)`. Kommentare zählen nicht. Bewusste Ausnahmen (Netflix-Kennzeichen, Titelvergleich) stehen in
   einer kurzen Liste im Test.
2. **Seiten-Test:** ruft auf einem englischen Server mit Beispieldaten jede Seite, typische Fehler und jede Mail ab und
   prüft den sichtbaren Text gegen eine Liste deutscher Wörter. Er findet kurze Wörter wie „Konto“ oder „Suche“, die
   dem ersten Test entgehen.

Die vorhandenen Tests laufen unverändert auf Deutsch weiter und belegen damit, dass sich dort nichts ändert. Neue
Tests decken ab: Bestimmen der Sprache, alle Formate, Sprache mit und ohne Session-Cookie, Katalog nach Sprachwechsel,
beide Migrationen (auch über `UpgradeTests`), voreingestelltes Land und die englischen Netflix-Titel.

Zum Schluss werden alle Seiten einmal im Browser auf Englisch durchgesehen, auch in Handybreite. Längere oder kürzere
Wörter dürfen Navigation, Knöpfe und Jahresrückblick nicht verschieben.

## 9. Doku und Release

- `docs/configuration.md`: `TMDB_LANGUAGE` bestimmt Oberfläche, TMDB-Daten und voreingestelltes Land. `docs/tmdb.md`:
  was nach einem Sprachwechsel passiert. `docs/operations.md`: Sprache des Logs.
- README und `docs/` nennen künftig die englische Bezeichnung zuerst und die deutsche in Klammern: **Account** (Konto).
  Der Satz „The web UI is in German“ entfällt. Die Sprachregeln in `CLAUDE.md` werden angepasst.
- `.env.example` und `docker-compose.yml` erklären `TMDB_LANGUAGE`; der Standard bleibt `de-DE`.
- CHANGELOG unter `### Added` und `### Changed`, mit deutlichem Hinweis für alle, die heute eine andere Sprache als
  Deutsch gesetzt haben.
- Neue Minor-Version, und zwar **vor 1.0.0**: Ab 1.0.0 gilt die Bedeutung der Umgebungsvariablen als stabil
  (`docs/releases.md`), dann bräuchte dieselbe Änderung eine neue Hauptversion.

## 10. Reihenfolge

Die Umsetzung beginnt erst, wenn `feature/data-export` in `dev` gemergt ist. Der Branch wird dann auf den neuen Stand
von `dev` gebracht, und die Texte des Datenexports werden mit übersetzt.

## Dem Umsetzenden überlassen

Dateiaufteilung, Namen der Hilfsfunktionen, die genaue Wortliste der Tests und die einzelnen englischen Formulierungen
im Rahmen der Begriffstabelle.
