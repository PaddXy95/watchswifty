# Automatische Aktionen im Log

Stand: 25.12.2026, freigegeben im Gespräch.

## Ziel

Im Container-Log (`docker compose logs`) steht bisher nur der Serverstart. Der Betreiber soll dort sehen, was
WatchSwifty von selbst tut: Titel aktualisieren, aufnehmen und löschen, Importe verarbeiten, Benachrichtigungen
verschicken, den täglichen Durchgang ausführen.

**Ursache:** Das Image startet mit `--env production`; Vapor zeigt dort erst ab `notice` an. Die vorhandenen
Zusammenfassungen sind `info` und bleiben unsichtbar.

**Nicht-Ziele:** keine Protokollseite in der App, keine Protokollierung einzelner Nutzeraktionen (abhaken, bewerten,
Eintrag löschen), kein Log einzelner HTTP-Anfragen.

**Datenschutz:** Zeilen mit Benutzername nennen nur Anzahlen, Zeilen mit Titel keinen Benutzer. Dateinamen von Uploads
erscheinen nicht.

## Lösungswege

- **Gewählt:** Meldungen bleiben `info`, das Image setzt `LOG_LEVEL=info` (überschreibbar, auch über Compose/`.env`).
- Verworfen: alle Meldungen auf `notice` heben. Dann ließen sie sich nicht mehr sinnvoll filtern.

## Meldungen (alle `info`)

| Auslöser | Meldung |
|---|---|
| `CatalogService.refresh`, Titel vorhanden | `TMDB: Serie „Dark“ aktualisiert, 2 neue Folgen` (ohne neue Folgen endet sie nach „aktualisiert“) |
| `CatalogService.refresh`, Titel neu | `TMDB: Film „Dune“ neu aufgenommen`, bei Serien mit `, 26 Folgen` |
| `maintainCatalog`, ungenutzt | `TMDB-Cache: Serie „Lost“ gelöscht (von niemandem mehr genutzt)` |
| `maintainCatalog`, 180 Tage | `TMDB-Cache: Texte von „Heat“ geleert (180 Tage nicht aktualisiert)` |
| `ImportService.ingest` | `Netflix-Import von anna: 120 Zeilen, 30 neu, 90 bekannt, 0 übersprungen` |
| `ImportEntryService.upload` | `Standard-Import von anna: 45 Titel, 2 Zeilen übersprungen` |
| `LibraryRefreshWorker` | `Alle Daten neu laden für anna: 210 von 210 Titeln, 1 fehlgeschlagen`; vorzeitig beendet mit `, abgebrochen` |
| `runNotifications` | `Benachrichtigung an anna verschickt` |
| `DeviceNoticeService` | `Geräte-Hinweis an anna verschickt` |
| `runDailyPass` | `Täglicher Durchgang gestartet` / `Täglicher Durchgang beendet (3 min)` bzw. `abgebrochen` |
| `UpdateCheckLifecycle`, nichts Neues | `Update-Prüfung: keine neuere Version` |

`CatalogService` schreibt über `db.logger`, damit jeder Weg (täglicher Durchgang, Import, Öffnen einer Serie) erfasst
ist. Meldungen erscheinen erst nach erfolgreichem Speichern. Vorhandene Summen und Fehlermeldungen bleiben; die
Zuordnung meldet sich nicht mehr, wenn nichts zu tun war.
