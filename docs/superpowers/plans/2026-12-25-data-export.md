# Data Export and Import (JSON) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every user can download their tracking data as one JSON file and read it back into any WatchSwifty.

**Architecture:** A new `DataExportService` builds a versioned `ExportFile` from the user's rows; web (`GET /export`) and
API (`GET /api/v1/export`) return the same bytes. Reading back reuses the standard import: `ImportEntryService.upload`
detects JSON, turns it into `import_entries` (with a new `extras` column), and `StandardImporter.record` applies the
export rules whenever `extras` is set. CSV entries never have `extras` and keep today's behavior.

**Tech Stack:** Swift 6.3, Vapor 4, Fluent/SQLKit (SQLite), Elementary, swift-openapi-generator, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-25-data-export-design.md` (§ numbers below refer to it)

## Global Constraints

- UI text and log messages German; identifiers, comments, OpenAPI descriptions and `docs/*.md` English. Every type and
  function gets a `///` doc comment like the surrounding code.
- Write `any Database`; import every module whose members a file uses (`Fluent`, `Foundation`, `Vapor`, `SQLKit`).
- "Today" comes from `AppConfig.today()` (tests: `2026-11-07`), never `Date()`.
- The CSV import behaves exactly as before. Existing tests may change only where they assert the renamed page title.
- `format` is `watchswifty-export`, `version` is `1`.
- Limits: JSON 20 MB, CSV 5 MB, request bodies 21 MB, 20,000 titles.
- The file never contains password, TMDB token, KNot key, e-mail address or device tokens.
- New migrations go at the end of the list in `configure.swift`; released ones are never edited.
- User-owned rows are only loaded through the logged-in user.
- Work on branch `feature/data-export`. Do not push or merge.

## Review Focus

- An exported title that lands in **Zu prüfen** and is accepted by hand still gets its lists, season comments and
  repeated viewings (test in Task 4).
- A user without a TMDB token uploads an export: the entries wait with an error, and after a token is added „Erneut
  versuchen“ applies everything (test in Task 5).
- The file was opened and saved in an editor (BOM, indentation, reordered keys, CRLF): it reads the same (test in Task 3).
- An empty account exports a valid file with `"titles":[]` (test in Task 1); uploading it says „Die Datei enthält keine
  Titel.“ (test in Task 3).
- Comments with quotes, line breaks and emoji survive the round trip unchanged (test in Task 5).

## File Structure

| File | Responsibility |
|---|---|
| Create `Sources/App/Export/ExportFile.swift` | Codable format types, JSON encoding, time format |
| Create `Sources/App/Export/DataExportService.swift` | collects one user's data into an `ExportFile` |
| Create `Sources/App/Export/DataExportController.swift` | `GET /export` |
| Create `Sources/App/API/APIHandler+Export.swift` | `GET /api/v1/export` |
| Create `Sources/App/Import/ExportFileParser.swift` | uploaded JSON → import drafts, lenient per entry |
| Create `Sources/App/Import/ViewingMatcher.swift` | which viewings of a file are new (pure function) |
| Modify `Sources/App/Import/{StandardImportFormat,ImportEntry,StandardImporter,StandardImportController}.swift` | draft fields, storage, upload, recording |
| Modify `Sources/App/Web/Pages/{ImportPage,StandardImportPage}.swift` | section „Deine Daten“, renamed page |

---

### Task 1: Export format and service

**Files:**
- Create: `Sources/App/Export/ExportFile.swift`, `Sources/App/Export/DataExportService.swift`
- Test: `Tests/AppTests/DataExportTests.swift`

**Interfaces:**
- Consumes: `WatchRow.all(userID:on:)`, `Array.chunked()`, `User.logName(id:on:)`, `countLabel`
- Produces:

```swift
struct ExportFile: Codable, Sendable, Equatable {
    static let formatName = "watchswifty-export"
    static let currentVersion = 1
    var format, exportedOn: String
    var version: Int
    var titles: [ExportTitle]
    func encoded() throws -> Data                     // .sortedKeys, .withoutEscapingSlashes, no indentation
}
struct ExportTitle: Codable, Sendable, Equatable {
    var kind: String                                  // "series" | "movie"
    var title: String
    var year, tmdbID: Int?
    var imdbID: String?
    var rating: Int?
    var comment: String?
    var following, hidden: Bool?                      // only ever true or nil
    var watchLaterSince: String?
    var seasonComments: [ExportSeasonComment]?        // nil instead of []
    var watches: [ExportWatch]?                       // nil instead of []
}
struct ExportSeasonComment: Codable, Sendable, Equatable { var season: Int; var comment: String }
struct ExportWatch: Codable, Sendable, Equatable {
    var season, episode: Int?
    var watchedOn, service, recordedAt: String?
}
enum ExportTime { static func string(_ date: Date) -> String; static func date(_ text: String) -> Date? }
struct DataExportService { let db: any Database; let today: String
    func export(userID: UUID) async throws -> ExportFile }
extension Request { var dataExport: DataExportService { get } }
```

JSON keys are the snake_case names from §1 (`CodingKeys`). `ExportTime` writes UTC without fractions
(`2024-05-11T18:30:00Z`) and also reads fractions.

- [ ] **Step 1: Write the failing tests** (`@Suite("DataExport")`, `withTestApp`, `seedSeries`/`seedMovie`)

  - `exportsEverythingAUserTracks`: series 95396 „Severance“ (`seasons: [1: 3]`, year 2022, imdbID `tt11280740`) with
    rating 9, comment, follow, season comment 1, S1E3 dated `2024-05-10` on `.appleTV` and a second undated viewing of
    S1E3; movie 438631 „Dune“ only on „Später ansehen“ (`addedOn: "2026-12-01"`). Assert the decoded file equals the
    example of §1 (with `recorded_at` set through `createdAt` in the test) and `exportedOn == "2026-11-07"`.
  - `leavesOutEmptyFields`: a movie with an unrated library entry encodes to exactly
    `{"kind":"movie","title":"Film","tmdb_id":1}` inside `titles`; `imdb_id` stored as `""` is left out.
  - `netflixViewingsHaveNoRecordedAt`: dated watch with origin `.import` → `recordedAt == nil`; undated watch with origin
    `.import` and dated manual watch → set.
  - `hiddenAndFollowingOnlyForSeries`: hidden series → `hidden == true`; not hidden → nil.
  - `emptyAccount`: `#expect(text == #"{"exported_on":"2026-11-07","format":"watchswifty-export","titles":[],"version":1}"#)`.
  - `onlyOwnData`: a second user's watch, rating, season comment and list entry on the same titles do not appear.
  - `noSecretsInFile`: user with `tmdbToken`, `email`, `webhookKey` and `passwordHash` set to marker strings; none
    appears in the encoded text.
  - `sorted`: titles by kind (`movie`, `tv`), then name, then TMDB id; viewings by `watched_on` (undated first), season,
    episode, `created_at`.

- [ ] **Step 2: Run** `swift test --filter DataExportTests`. Expected: build fails, `DataExportService` is unknown.

- [ ] **Step 3: Implement both files.** Titles are the union of `user_titles`, `watches`, `watch_later` and
  `season_notes` of the user. Load titles and the referenced episodes (only `id`, `season`, `number`) in `chunked()` IN
  lists, never per title. No TMDB call. Log at the end, `info`: `Datenexport von anna: 210 Titel`.

- [ ] **Step 4: Run** `swift test --filter DataExportTests`. Expected: PASS.

- [ ] **Step 5: Commit** `feat(export): collect a user's tracking data as JSON`

---

### Task 2: Download in web UI and App API

**Files:**
- Create: `Sources/App/Export/DataExportController.swift`, `Sources/App/API/APIHandler+Export.swift`
- Modify: `Sources/App/routes.swift`, `Sources/WatchSwiftyAPI/openapi.yaml`, `Sources/App/Web/Pages/ImportPage.swift`
- Test: `Tests/AppTests/DataExportWebTests.swift`

**Interfaces:**
- Consumes: `req.dataExport.export(userID:)`, `ExportFile.encoded()`
- Produces: `GET /export`, operation `exportData` (`GET /v1/export`)

- [ ] **Step 1: Write the failing tests**

  - `webDownload`: logged in, `GET /export` → 200, `Content-Type: application/json; charset=utf-8`,
    `Content-Disposition: attachment; filename="watchswifty-export-2026-11-07.json"`, `Cache-Control: no-store`, body
    decodes as `ExportFile`.
  - `webDownloadNeedsLogin`: without a session → redirect to the login page, as for `/import`.
  - `apiReturnsSameBytes`: bearer token → 200, `Content-Type` starts with `application/octet-stream`, body equals the
    web body of the same user.
  - `apiNeedsToken`: without a token → 401 with code `unauthorized`.
  - `importPageOffersExport`: `/import` contains `Deine Daten`, `href="/export"` and `Daten exportieren`.

- [ ] **Step 2: Run** `swift test --filter DataExportWebTests`. Expected: FAIL (404, missing text).

- [ ] **Step 3: Add the API operation** to `openapi.yaml` before `/v1/imports/netflix`: tag `Account`, `operationId:
  exportData`, `security: [{ bearerAuth: [] }]`, 200 with content `application/octet-stream` (`type: string, format:
  binary`), 401 `Unauthorized`. The description says: the file is JSON in its own versioned format, see docs/import.md,
  and can be uploaded to `POST /v1/imports/standard`.

- [ ] **Step 4: Implement controller, handler and route**, and add the section to `ImportPage` directly after the upload
  section („Daten exportieren“ with class `button`, as on `StatsPage`; the second one is a plain link):

```
h2  Deine Daten
p   Lade Verlauf, Bewertungen, Kommentare und Listen als Datei herunter. In einem anderen WatchSwifty kannst du sie wieder einlesen.
a   Daten exportieren   → /export
a   Export einlesen     → /import/standard
```

- [ ] **Step 5: Run** `swift test --filter DataExportWebTests` and `swift test --filter WatchSwiftyClientTests`.
  Expected: PASS.

- [ ] **Step 6: Commit** `feat(export): download the data in the web UI and the App API`

---

### Task 3: Read an export into import entries

**Files:**
- Create: `Sources/App/Import/ExportFileParser.swift`, `Tests/AppTests/Fixtures/watchswifty-export-v1.json`
- Modify: `Sources/App/Import/StandardImportFormat.swift` (`ImportWatch`, `ImportDraft`),
  `Sources/App/Import/ImportEntry.swift`, `Sources/App/configure.swift`
- Test: `Tests/AppTests/ExportFileParserTests.swift`

**Interfaces:**
- Consumes: `ExportFile`, `ExportTime` (Task 1)
- Produces:

```swift
struct ImportExtras: Codable, Sendable, Equatable {
    struct SeasonComment: Codable, Sendable, Equatable { let season: Int; let comment: String }
    var following = false
    var hidden = false
    var watchLaterSince: String?
    var seasonComments: [SeasonComment] = []
}
// ImportWatch gains  var recordedAt: Date? = nil
// ImportDraft gains  var extras: ImportExtras? = nil
// ImportEntry gains  @OptionalField(key: "extras") var extras: String?   and   var extrasValue: ImportExtras?
struct AddImportEntryExtras: AsyncMigration          // optional string column, last in configure.swift
enum ExportFileError: Error, Equatable { case notAnExport, newerVersion }
func isExportFile(_ data: Data) -> Bool               // first byte after BOM and whitespace is "{"
func parseExportFile(_ data: Data) throws -> (drafts: [ImportDraft], skipped: Int)
// ImportUploadSummary gains  var isExport = false
extension ImportEntryService {
    static let maxCSVBytes = 5 * 1024 * 1024
    static let maxExportBytes = 20 * 1024 * 1024
    func upload(userID: UUID, data: Data) async throws -> ImportUploadSummary
}
```

- [ ] **Step 1: Write the failing tests**

  - `readsVersion1Fixture`: the fixture is the example of §1. Two drafts, 0 skipped; Severance is `.tv` with
    `tmdbHint 95396`, two watches (one with `day "2024-05-10"`, `.appleTV`, `recordedAt` 2024-05-11 18:30 UTC),
    `extras.following`, one season comment; Dune has `extras.watchLaterSince == "2026-12-01"`.
  - `everyDraftHasExtras`: a title without any list → `extras == ImportExtras()`, not nil.
  - `survivesEditors`: fixture with BOM, indentation, CRLF and reversed key order → same drafts; `isExportFile` true.
  - `detectsFormat`: `"type,title\n"` → false, empty data → false.
  - `rejectsOtherFiles`: `{"a":1}`, `{broken` and a wrong `format` → `.notAnExport`; `version: 2` whose `titles` is an
    object → `.newerVersion` (the version is checked before the titles are decoded).
  - `skipsBadEntriesOnly`: unknown `kind`, missing `title`, and a series watch without `episode` → `skipped == 3`, the
    good titles and watches stay.
  - `badOptionalValuesCountAsEmpty`: `rating: 11`, `rating: "x"`, `watched_on: "2024-13-01"`, `recorded_at: "x"`,
    `watch_later_since: "x"`, `imdb_id: "x"`, `tmdb_id: 0` → nil; `service: "neu"` → `.other`; a comment of 2,001
    characters is cut to 2,000.
  - `ignoresUnknownFields`: extra keys on every level → same drafts.
  - `uploadStoresEntries` (`withTestApp`): `upload(userID:data:)` with the fixture → `titles 2, skippedRows 0, isExport
    true`; the reloaded entry has equal `extrasValue` and `watchList`. The same call with CSV → `isExport false`,
    `extras == nil`.
  - `uploadErrors`: messages exactly „Die Datei ist kein WatchSwifty-Export.“, „Der Export stammt aus einer neueren
    WatchSwifty-Version. Bitte aktualisiere zuerst diesen Server.“, „Die Datei enthält keine Titel.“ (empty `titles`), as
    `APIError.validation`.
  - `uploadLimits`: CSV over 5 MB and JSON over 20 MB → `APIError.payloadTooLarge`; JSON of 6 MB is accepted.

- [ ] **Step 2: Run** `swift test --filter ExportFileParserTests`. Expected: build fails.

- [ ] **Step 3: Implement.** Decode a header (`format`, `version`) first. Decode `titles` and `watches` through a wrapper
  that turns a failing element into nil, and optional fields with `try?`, so one bad value never fails the file. Cut
  titles to `maxImportTitleLength`; years 1800…9999; seasons and episodes ≥ 0. `upload(userID:data:)` checks the size for
  the detected format, sends CSV through `uploadedText(_:allowLatin: true)` and the existing `upload(userID:text:)`, and
  JSON through `parseExportFile`, the `maxTitles` check and `replace`. Log for JSON: `Export-Import von anna: 45 Titel, 2
  Einträge übersprungen`.

- [ ] **Step 4: Run** `swift test --filter ExportFileParserTests`, `swift test --filter StandardImport` and `swift test
  --filter UpgradeTests`. Expected: PASS.

- [ ] **Step 5: Commit** `feat(import): read WatchSwifty exports into import entries`

---

### Task 4: Apply the export rules when recording

**Files:**
- Create: `Sources/App/Import/ViewingMatcher.swift`
- Modify: `Sources/App/Import/StandardImporter.swift` (`record`)
- Test: `Tests/AppTests/ViewingMatcherTests.swift`, `Tests/AppTests/ExportImportTests.swift`

**Interfaces:**
- Consumes: `ImportEntry.extrasValue`, `ImportWatch.recordedAt` (Task 3)
- Produces:

```swift
struct ViewingKey: Hashable, Sendable { let episodeID: UUID?; let day: String? }
/// Indices into `planned`, ascending, of the viewings no existing one stands for.
func newViewings(planned: [ViewingKey], existing: [ViewingKey]) -> [Int]
```

- [ ] **Step 1: Write the failing matcher tests.** Within one `episodeID`, each existing viewing is used at most once,
  in four passes over all planned viewings: same day; one day apart; undated with undated; undated with any left over.

| Test | planned | existing | result |
|---|---|---|---|
| `repeatedUndated` | nil, nil, nil | nil | `[1, 2]` |
| `secondImportAddsNothing` | 05-10, 05-11, nil, nil | the same four | `[]` |
| `exactDayBeforeNeighbour` | 05-10, 05-11 | 05-11 | `[0]` |
| `oneDayApartMatches` | 05-10 | 05-11 | `[]` |
| `twoDaysApartIsNew` | 05-10 | 05-12 | `[0]` |
| `undatedTakesLeftoverDated` | nil | 05-10 | `[]` |
| `datedDoesNotTakeUndated` | 05-10 | nil | `[0]` |
| `episodesAreSeparate` | A nil, B nil | A nil | `[1]` |

- [ ] **Step 2: Run** `swift test --filter ViewingMatcherTests`. Expected: build fails. Then implement `newViewings`
  (group by `episodeID` first, so long series stay fast) and run again. Expected: PASS.

- [ ] **Step 3: Write the failing recording tests** (helpers as in `StandardImportTests`: `fake()`, `replace`, `resolve`)

  - `keepsRepeatedViewings`: S1E1 twice undated in an empty account → 2 watches, `addedWatches == 2`; a second import → 0.
  - `recordedAtBecomesCreatedAt`: `recordedAt` 2023-01-01 12:00 UTC → the reloaded watch has that `createdAt`.
  - `datedWithoutRecordedAt`: two viewings on `2024-05-10` without `recordedAt` → `createdAt` is midnight UTC of that day
    plus the position in the file in seconds, so the later one in the file is later.
  - `undatedWithoutRecordedAt`: `createdAt` is within the last minute.
  - `watchesAreManual`: origin of all new watches is `.manual`.
  - `followingStartsNow`: `following` → `followed == true`, `followedOn == "2026-11-07"`, `followedAt` set. Already
    followed since `2026-01-01` → unchanged. `following == false` leaves an existing follow on.
  - `hiddenOnlyForNewTitles`: new series with viewings and `hidden` → hidden. Series already in the library, visible →
    stays visible. Series hidden in the library and new viewings without `hidden` → visible again.
  - `seasonCommentsMerge`: none → set; different text → appended after a blank line; contained → unchanged; result over
    2,000 characters → unchanged.
  - `watchLaterKeepsDate`: `2026-10-01` → entry with `addedOn == "2026-10-01"`, `addedAt` 12:00 UTC that day,
    `baselined == false`, also when the file has a viewing dated `2026-09-01` or an undated one.
  - `watchLaterSkippedWhenSeenLater`: the user has a viewing dated `2026-10-02` → no entry; dated `2026-10-01` → entry.
  - `watchLaterFutureIsToday`: `2027-01-01` → `addedOn == "2026-11-07"`. Existing entry → unchanged.
  - `movieIgnoresSeriesFields`: movie with `following`, `hidden` and season comments → none applied.
  - `acceptedByHandGetsExtras`: an entry in review recorded with `record(_:tmdbID:)` gets lists, season comments and both
    repeated viewings.
  - `csvStillCollapsesUndated`: draft with `extras == nil` and two undated viewings of S1E1 → 1 watch.

- [ ] **Step 4: Run** `swift test --filter ExportImportTests`. Expected: FAIL (extras not applied, repeated viewings lost).

- [ ] **Step 5: Implement in `record`**, inside the existing transaction and only when `entry.extrasValue != nil`. Read
  whether the title is new (no `UserTitle` and no watch of the user) **before** `userTitle(userID:titleID:)` creates the
  row. Map the planned viewings to `ViewingKey` (episode found, future or invalid day → nil), save those from
  `newViewings`, then write `createdAt` with a second save, because Fluent overwrites it on create. Order: viewings, the
  existing `removeAfterWatch` call, hidden/rating/comment, following, season comments, watch later. Put the new parts into
  private methods; the CSV branch stays as it is.

- [ ] **Step 6: Run** `swift test --filter ExportImportTests` and `swift test --filter StandardImport`. Expected: PASS.

- [ ] **Step 7: Commit** `feat(import): restore lists, season comments and repeated viewings from an export`

---

### Task 5: Upload in web UI and App API, round trip

**Files:**
- Modify: `Sources/App/Import/StandardImportController.swift`, `Sources/App/API/APIHandler+StandardImport.swift`,
  `Sources/App/API/BodyLimitMiddleware.swift`, `Sources/WatchSwiftyAPI/openapi.yaml`,
  `Sources/App/Web/Pages/StandardImportPage.swift`, `Sources/App/Web/Pages/ImportPage.swift`
- Test: `Tests/AppTests/DataRoundTripTests.swift`, `Tests/AppTests/StandardImportWebTests.swift` (page title)

**Interfaces:**
- Consumes: `ImportEntryService.upload(userID:data:)`, `maxExportBytes`, `ImportUploadSummary.isExport` (Task 3),
  `DataExportService` (Task 1)

- [ ] **Step 1: Write the failing tests**

  - `roundTrip`: anna has a series with S2E1 dated `2024-05-01`, S1E1 undated with `createdAt` 2023-01-01 and S1E2
    undated twice, a Netflix viewing (origin `.import`), rating, a comment `Sagt „ja“ \"so\"\n\nZeile 2 🎬`, follow, season
    comment, a hidden series, and a movie on „Später ansehen“. Export through `GET /export`, upload the bytes as ben to
    `POST /import/standard`, `processAll()`, export as ben. Both files are equal after setting `recordedAt` to nil on the
    Netflix viewing.
  - `continueWatchingStaysTheSame`: for the same data, `ContinueWatchingService.cards` returns the same `next` episodes
    for anna and ben (S2E2 for that series).
  - `secondUploadChangesNothing`: ben uploads the file again → export unchanged, all entries `addedWatches == 0`.
  - `apiUpload`: the bytes from `GET /api/v1/export` posted to `/api/v1/imports/standard` → 200 with `titles` and
    `skippedRows == 0`.
  - `withoutToken`: a user with `tmdbToken: nil` uploads; after `processAll()` the entries are pending with an error. Set
    a token, `POST /import/standard/retry`, `processAll()` → imported, including the follow.
  - `uploadLimits`: web and API accept 6 MB of JSON and answer 413 for a CSV over 5 MB and JSON over 20 MB.
  - `uploadNotice`: one bad entry → „1 Eintrag übersprungen“, not „Zeile“.
  - `newerVersionMessage`: `version: 2` → 422 and the message of Task 3 on the page.
  - `pageNamesBothFormats`: title `Aus Datei importieren`, `accept=".csv,.json,text/csv,application/json"`.

- [ ] **Step 2: Run** `swift test --filter DataRoundTripTests`. Expected: FAIL.

- [ ] **Step 3: Implement.** Both front doors pass the raw bytes to `upload(userID:data:)`; the web controller renders
  `APIError` as today, but turns `payloadTooLarge` into `Abort(.payloadTooLarge)`. Web route `collect(maxSize: "21mb")`,
  `BodyLimitMiddleware` 21 MB for `uploadStandardImport`, `uploadedFile` limit `maxExportBytes`; remove
  `StandardImportController.maxUploadBytes`. Notice for exports: `2 Titel übernommen – die Zuordnung zu TMDB läuft im
  Hintergrund. 1 Eintrag übersprungen (unvollständig oder unbekannt).` (plural `Einträge`). Update summary and description
  of `uploadStandardImport` in `openapi.yaml`: CSV up to 5 MB or a WatchSwifty export (JSON) up to 20 MB.

- [ ] **Step 4: Change the page texts.** Page and heading „Aus Datei importieren“, also as link text on `/import`. First
  paragraph: „Ein Export aus WatchSwifty (JSON) oder eine CSV im WatchSwifty-Format, zum Beispiel aus Letterboxd, IMDb oder
  Trakt umgebaut. In der CSV sind die Spalten type und title Pflicht, alles andere ist optional.“ Add the list item „Ein
  Export bringt auch Listen, Staffel-Kommentare und mehrfaches Sehen mit.“ and a `DocsLink` to
  `import.md#watchswifty-export` labelled „Export und Umzug“. Adapt `pageShowsFormatHelp`.

- [ ] **Step 5: Run** `swift test`. Expected: the whole suite passes.

- [ ] **Step 6: Commit** `feat(import): upload WatchSwifty exports in the web UI and the App API`

---

### Task 6: Documentation

**Files:**
- Modify: `docs/import.md`, `docs/operations.md`, `docs/app-api.md`, `docs/releases.md`, `README.md`, `CHANGELOG.md`,
  `CLAUDE.md`

- [ ] **Step 1: `docs/import.md`**: new section `## WatchSwifty export` before „Other trackers“ with how to export and read
  back (**Konto → Import → Daten exportieren** (export data)), a table of all fields from §1, what is not included, the
  merge rules of §4 in plain words, that the target server needs a TMDB token, and the 20 MB limit. Replace the old page
  name by **Aus Datei importieren** (import from a file).
- [ ] **Step 2: Other pages.** `operations.md#backup-and-restore`: the export is per user and no server backup.
  `app-api.md#scope`: data export and its upload. `releases.md#compatibility`: exports of version 1 stay readable; new
  optional fields do not raise the version. README: one feature line and the link text. CLAUDE.md: `Export` in the list of
  feature folders, and that a new per-user tracking table must be considered in `DataExportService`.
- [ ] **Step 3: `CHANGELOG.md`** under `## [Unreleased]` → `### Added`: data export and import; `### Changed`: the renamed
  page. `VERSION` stays; the release is a separate step.
- [ ] **Step 4: Check** that `docs/import.md` contains the heading `## WatchSwifty export` (anchor of the UI link) and that
  `grep -rn "Aus anderen Trackern importieren" Sources docs/*.md README.md` finds nothing.
- [ ] **Step 5: Commit** `docs: describe the data export`
- [ ] **Step 6: Try it in the running app** (preview server `watchswifty`): export, upload the same file, no new viewings,
  page texts and layout fine on desktop and mobile width.
