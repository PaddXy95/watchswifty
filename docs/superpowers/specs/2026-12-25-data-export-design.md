# Datenexport und -import (JSON)

Stand: 25.12.2026 · Status: Entwurf, wartet auf Freigabe

Markierung: *(Nutzer)* = im Gespräch entschieden, *(Claude)* = Vorschlag, korrigierbar.

## Warum

Ein Nutzer soll seine Daten mitnehmen können *(Nutzer)*: in ein anderes WatchSwifty oder einfach als eigene Kopie. Heute
gibt es nur den Import. An die eigenen Daten kommt man nur als Admin über die ganze SQLite-Datei.

## Ziele

- Jeder Nutzer lädt seine Tracking-Daten selbst als eine JSON-Datei herunter.
- Jedes WatchSwifty mit gleicher oder neuerer Formatversion liest die Datei wieder ein.
- In einem leeren Konto entsteht derselbe Stand: Sichtungen (auch mehrfache und undatierte), Bewertungen, Kommentare
  und Listen. „Weiterschauen“ macht an derselben Stelle weiter.

## Nicht-Ziele

- Getrennte Datenbanken pro Nutzer, im Gespräch verworfen: Der TMDB-Katalog ist gemeinsam, und die Trennung brächte
  kaum mehr Sicherheit.
- Ersatz für das Server-Backup. Das bleibt die SQLite-Datei.
- Export aller Nutzer durch den Admin, automatische oder geplante Exporte.
- Änderungen am CSV-Import für andere Tracker *(Nutzer)*.
- Die iOS-App. Sie bekommt den Export später als eigene Aufgabe.

## Anti-Ziele

- Geheimnisse in der Datei: Passwort, TMDB-Token, KNot-Schlüssel, E-Mail-Adresse, Geräte-Tokens.
- Ein Import, der vorhandene Sichtungen löscht oder beim zweiten Mal Duplikate anlegt.
- Eine Flut von Benachrichtigungen nach dem Import.

## Ansätze

**Dateiformat**

- **JSON – gewählt *(Nutzer)*.** Listen, Staffel-Kommentare und mehrfaches Sehen passen ohne Sonderfälle hinein. Nachteil:
  nicht in Excel bearbeitbar, für andere Tracker muss man umwandeln.
- Standard-CSV um Zeilenarten und eine Spalte erweitern: in Excel lesbar, braucht aber Sonderzeilen, weil jede
  `movie`-Zeile eine Sichtung ist.
- Standard-CSV unverändert: am wenigsten Arbeit, verliert aber Listen, Staffel-Kommentare und ungesehene Filme.

**Einlesen** *(Claude)*

- **Vorhandenen Standard-Import mitbenutzen – gewählt.** Die Datei wird zu `import_entries`. Zuordnung, Prüfansicht,
  Worker, „Erneut versuchen“ und API gelten unverändert.
- Eigener Importweg nur für JSON: unabhängiger, baut aber Zuordnung und Prüfansicht ein zweites Mal.

## 1. Das Format

```json
{
  "format": "watchswifty-export",
  "version": 1,
  "exported_on": "2026-12-25",
  "titles": [
    {
      "kind": "series", "title": "Severance", "year": 2022, "tmdb_id": 95396, "imdb_id": "tt11280740",
      "rating": 9, "comment": "Großartig", "following": true,
      "season_comments": [{ "season": 1, "comment": "Starkes Finale" }],
      "watches": [
        { "season": 1, "episode": 3, "watched_on": "2024-05-10", "service": "apple_tv",
          "recorded_at": "2024-05-11T18:30:00Z" },
        { "season": 1, "episode": 3, "recorded_at": "2025-01-02T20:00:00Z" }
      ]
    },
    { "kind": "movie", "title": "Dune", "year": 2021, "tmdb_id": 438631, "watch_later_since": "2026-12-01" }
  ]
}
```

| Feld | Bedeutung |
|---|---|
| `kind` | `series` oder `movie` |
| `title`, `year`, `tmdb_id`, `imdb_id` | Zuordnung; der Export schreibt `title` und `tmdb_id` immer |
| `rating`, `comment` | gelten für den Titel |
| `following` | „Beobachten“, nur bei Serien |
| `hidden` | „Ausgeblendet“, nur bei Serien |
| `watch_later_since` | Tag, an dem der Titel auf „Später ansehen“ kam |
| `season_comments` | Kommentare zu Staffeln |
| `watches` | je Eintrag eine Sichtung; bei Serien mit `season` und `episode` |
| `watched_on` | `YYYY-MM-DD`; fehlt bei Sichtungen ohne Datum |
| `service` | Schlüssel aus `StreamingService` |
| `recorded_at` | wann die Sichtung eingetragen wurde (UTC); fehlt bei datierten Sichtungen aus dem Netflix-Import |

- Leere Felder, `false` und leere Listen entfallen. Die Datei ist kompakt (ohne Einrückung) und UTF-8.
- **`recorded_at` ist nötig**, weil „Weiterschauen“ undatierte Sichtungen am Tag des Eintragens einordnet
  (`ViewingMoment`). Ohne das Feld gälten sie nach dem Umzug als heute gesehen, und Serien könnten an der falschen Stelle
  weitergehen. Bei Netflix-Sichtungen sagt der Zeitpunkt nichts aus, deshalb fehlt er dort.
- **Versionen:** Neue, ohne Schaden ignorierbare Felder ändern `version` nicht. Sie steigt nur, wenn ein älterer Server
  die Datei falsch lesen würde. Neuere Server lesen alle älteren Versionen. Das Format kommt in die Liste der stabilen
  Schnittstellen (`docs/releases.md#compatibility`).

## 2. Export

- Enthalten ist jeder Titel, zu dem der Nutzer einen Bibliothekseintrag, eine Sichtung, einen Eintrag auf „Später
  ansehen“ oder einen Staffel-Kommentar hat. Sortiert wird nach Art und Name, Sichtungen nach Datum, Staffel und Episode.
- Nicht enthalten: Konto und Einstellungen, Netflix-Zeilen und -Zuordnungen, offene Import-Einträge, Klappentexte,
  Poster und andere TMDB-Daten.
- Der Export liest nur die Datenbank. Er braucht keinen TMDB-Token.
- Ein neuer `DataExportService` erzeugt die Datei für Web und API. Er lädt ausschließlich über den angemeldeten Nutzer.
- **Web:** `GET /export` liefert `watchswifty-export-2026-12-25.json` als Download, mit `Cache-Control: no-store`.
- **API:** `GET /api/v1/export` liefert dieselben Bytes als `application/octet-stream` *(Claude: Das Format hat seine
  eigene Version und wird so nicht Teil des API-Schemas)*.
- Log (`info`): `Datenexport von anna: 210 Titel`.

## 3. Hochladen

- Die vorhandene Upload-Stelle des Standard-Imports nimmt beides an, im Web und in der API. Beginnt der Inhalt (nach BOM
  und Leerraum) mit `{`, ist es JSON, sonst CSV.
- **Größe:** JSON bis 20 MB, CSV weiter bis 5 MB. Ein Konto darf 200.000 Netflix-Zeilen haben, das ergibt rund 15 MB. Die
  Grenzen der Web-Route und der `BodyLimitMiddleware` steigen auf 21 MB. Höchstens 20.000 Titel, wie bisher.
- **Fehler (422):**
  - kein lesbares JSON oder falsches `format`: „Die Datei ist kein WatchSwifty-Export.“
  - `version` zu hoch: „Der Export stammt aus einer neueren WatchSwifty-Version. Bitte aktualisiere zuerst diesen
    Server.“
  - kein brauchbarer Titel: „Die Datei enthält keine Titel.“
- **Einzelne fehlerhafte Einträge** brechen den Import nicht ab. Titel ohne gültige `kind` oder ohne `title` und
  Serien-Sichtungen ohne Staffel oder Episode werden übersprungen und gezählt (API: `skippedRows`). Eine ungültige
  Bewertung oder ein ungültiges Datum gilt als leer, ein unbekannter Dienst als `other`.
- Wie bisher ersetzt ein neuer Upload die Liste auf der Seite. Schon angelegte Sichtungen bleiben.

**Speicherung:** `import_entries` bekommt per neuer Migration eine optionale Textspalte `extras` (JSON) mit `following`,
`hidden`, `watch_later_since` und `season_comments`. Bei Einträgen aus einem Export ist sie immer gesetzt, bei CSV nie.
Daran erkennt der Import, welche Regeln aus Abschnitt 4 gelten. `ImportWatch` bekommt ein optionales `recordedAt`.

## 4. Übernehmen

Die Zuordnung zu TMDB läuft wie beim CSV-Import, mit dem Token des Nutzers. Durch `tmdb_id` ist sie fast immer eindeutig,
sonst landet der Titel unter **Zu prüfen**. Danach gilt für Einträge aus einem Export:

- **Sichtungen:** Jede vorhandene Sichtung gleicht höchstens **eine** Sichtung der Datei ab. So bleibt mehrfaches Sehen
  erhalten. Abgeglichen wird je Film oder Episode in dieser Reihenfolge:
  1. gleicher Tag
  2. ein Tag Abstand
  3. Sichtung ohne Datum mit einer vorhandenen ohne Datum
  4. Sichtung ohne Datum mit irgendeiner noch freien

  Jeder Schritt läuft über alle Sichtungen, bevor der nächste beginnt. Was übrig bleibt, wird angelegt.
- **Zeitpunkt:** Neue Sichtungen bekommen `recorded_at` als `created_at`. Fehlt es, zählt der Beginn von `watched_on`,
  innerhalb eines Tages in Dateireihenfolge. Fehlt beides, zählt der Import. Fluent setzt `created_at` beim Anlegen
  selbst, der Wert muss also danach geschrieben werden.
- **Herkunft:** `manual`, wie beim CSV-Import. Nur so erkennt ein späterer Netflix-Import die Sichtungen wieder und legt
  sie nicht doppelt an.
- **Bewertung:** Die der Datei ersetzt die vorhandene.
- **Kommentare** (Titel und Staffel): gesetzt, wenn keiner da ist. Sonst angehängt, wenn der Text noch nicht enthalten
  ist und in 2.000 Zeichen passt.
- **Beobachten:** wird eingeschaltet, falls noch nicht aktiv, und gilt ab dem Import. Alte Folgen werden nicht als neu
  gemeldet. Ein fehlendes `following` schaltet nichts aus.
- **Ausgeblendet:** nur übernommen, wenn der Titel vorher nicht in der Bibliothek war. Sonst gilt die vorhandene Regel:
  Neue Sichtungen blenden ihn wieder ein.
- **Später ansehen:** Der Titel kommt mit dem Tag aus der Datei auf die Liste, wenn er dort fehlt und der Nutzer ihn
  nicht an einem späteren Tag gesehen hat. Ein Datum in der Zukunft zählt als heute. Der Eintrag wird nach den Sichtungen
  angelegt, damit diese ihn nicht gleich entfernen. Angebote holt der nächste tägliche Durchgang, was dann schon läuft,
  gilt als bekannt (`baselined = false`).
- Alles geschieht pro Titel in einer Transaktion. Episoden, die TMDB nicht kennt, werden wie bisher gezählt und angezeigt.

## 5. Oberfläche

Unter **Konto → Import** kommt ein eigener Abschnitt dazu:

```
Deine Daten
Lade Verlauf, Bewertungen, Kommentare und Listen als Datei herunter.
In einem anderen WatchSwifty kannst du sie wieder einlesen.
[Daten exportieren]   Export einlesen →
```

- „Export einlesen“ führt zur Seite des Standard-Imports. Sie heißt künftig **Aus Datei importieren**, nennt beide
  Formate und erlaubt `.csv` und `.json`.
- Die Meldung nach dem Upload spricht bei JSON von „Einträgen“ statt „Zeilen“.

## 6. Tests

- **Rundreise:** Konto mit allen Datenarten exportieren, in ein leeres Konto importieren, erneut exportieren. Beide
  Dateien sind gleich, außer bei `recorded_at` von Netflix-Sichtungen. „Weiterschauen“ zeigt dieselbe nächste Folge.
- Zweiter Import derselben Datei legt nichts an. Mehrfache undatierte Sichtungen bleiben mehrfach.
- Import in ein Konto mit vorhandenen Daten: jede Regel aus Abschnitt 4 einzeln.
- Fehlerfälle aus Abschnitt 3, Größengrenzen, CSV-Verhalten unverändert.
- `IsolationTests`: Der Export enthält nur eigene Daten. Kein Geheimnis steht in der Datei.
- Eine feste Beispieldatei der Version 1 bleibt als Fixture und muss immer lesbar sein.

## 7. Doku

`docs/import.md` (Format, Export, Umzug), `docs/operations.md` (Abgrenzung zum Backup), `docs/app-api.md`,
`docs/releases.md` (stabile Schnittstelle), README und CHANGELOG unter „Unreleased“.

## Offen für die Umsetzung

Aufteilung der Dateien und Typen, Abfragen des Exports (in Blöcken statt pro Titel) und wie `created_at` am günstigsten
geschrieben wird.
