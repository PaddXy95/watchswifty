# English UI Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A server with a non-German `TMDB_LANGUAGE` runs completely in English; a German one behaves exactly as before.

**Architecture:** Both languages stand side by side at the call site: `loc("Konto", "Account")`. `AppLanguage.current` is a
process default set by `entrypoint.swift`, overridable per task (`@TaskLocal`) so German and English apps can run in one
test process. A source scan test with a shrinking list of pending files drives the translation file by file; a page sweep
at the end proves that nothing German is left.

**Tech Stack:** Swift 6.3, Vapor 4, Fluent/SQLKit (SQLite), Elementary, swift-openapi-generator, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-25-english-ui-design.md` (§ numbers below refer to it)

## Global Constraints

- The helper is called `loc`, not `tr`: Elementary already exports `tr` as the table row element.
- German output stays byte-identical. Existing tests change only where they compare `MailError`/`NotifyError`/origin
  errors by text or call a signature this plan changes; a changed German expectation is a bug.
- English copy: the terms of §2, "you", American spelling, sentence case, short. Quotes are “…”. Say what the
  German text says, do not add or drop information.
- No text in `static let` (use a computed `static var`), no logic that inspects a text (§2).
- Dates, numbers, durations and sorting only through the functions of Task 2.
- Route paths, command and argument names, enum raw values, API codes and database values never change.
- Log lines keep the privacy rule: a username comes with counts only, never with titles.
- Every type and function gets a `///` doc comment in English; "German text/message" in existing comments becomes
  "localized" where you touch it. `any Protocol`, and import every module whose members a file uses.
- New migrations go at the end of the list in `configure.swift`; released ones are never edited.
- Work only in the worktree on `feature/english-ui`. Do not push or merge into `dev`.

## Review Focus

- `TMDB_LANGUAGE` written unusually (`de_DE`, `DE`, ` en `, `fr`, `zh-Hant-TW`): right UI language and country, and TMDB
  always gets a hyphen (tests in Task 1 and Task 11).
- Errors raised before the session is loaded (foreign origin, oversized upload, unknown path) are English too, with and
  without a session cookie (tests in Task 1).
- Counts of one: "1 episode", never "1 episodes", in pages, mails and log lines (tests in Tasks 3, 4, 7 and 9).
- A user without a TMDB token on a server whose language changed still opens their titles, without an error or a warning
  per page view (test in Task 10).
- TMDB fails for some titles during the language reload: they stay due, the hint keeps counting them, and the next pass
  tries again (test in Task 10).

## File Structure

| File | Responsibility |
|---|---|
| Create `Sources/App/Config/AppLanguage.swift` | the two languages, current language, `loc` |
| Create `Sources/App/Config/LocalFormats.swift` | all date, number, duration, list and sorting helpers |
| Create `Sources/App/Web/LanguageMiddleware.swift` | per-app language for requests, `sessioned` route group |
| Create `Sources/App/Catalog/LanguageMigrations.swift` | `titles.language`, frozen `users.watch_region` |
| Create `Tests/AppTests/Support/GermanText.swift` | source scanner and German word list, shared by both guards |
| Create `Tests/AppTests/{AppLanguage,LocalFormats,Localization,EnglishPages,CatalogLanguage}Tests.swift` | see tasks |
| Modify all files listed per task | texts wrapped in `loc` |

The scan's pending list is the work list: a task is complete when its files are off the list.

---

### Task 0: Bring the branch up to date

- [ ] **Step 1:** Check that the data export is in `dev`: `git merge-base --is-ancestor feature/data-export dev && echo merged`.
  Expected: `merged`. Otherwise stop and tell the user; nothing below starts before that (§10).
- [ ] **Step 2:** `git merge dev`. On conflicts run `git merge --abort` and ask the user.
- [ ] **Step 3:** `swift test`. Expected: all green. This is the baseline.

---

### Task 1: Language, middleware, shell and error pages

**Files:**
- Create: `Sources/App/Config/AppLanguage.swift`, `Sources/App/Web/LanguageMiddleware.swift`,
  `Tests/AppTests/Support/GermanText.swift`, `Tests/AppTests/AppLanguageTests.swift`, `Tests/AppTests/LocalizationTests.swift`
- Modify: `Config/AppConfig.swift`, `entrypoint.swift`, `configure.swift`, `routes.swift`, `Web/Layout.swift`,
  `Web/HTMLErrorMiddleware.swift`, `Web/Components/{SectionTabs,SiteFooter}.swift`, `Auth/OriginCheckMiddleware.swift`,
  `Auth/{AuthController,PasswordResetController}.swift`, `Auth/OIDC/OIDCController.swift`,
  `API/APIAuthorizeController.swift`, `Tests/AppTests/Support/TestApp.swift`

**Interfaces — Produces:**

```swift
enum AppLanguage: String, Sendable {
    case german = "de", english = "en"
    init(tmdbLanguage: String)                       // first subtag "de" (any case, "-" or "_") → german, else english
    @TaskLocal static var override: AppLanguage?
    static func setProcessDefault(_ language: AppLanguage)   // lock-protected; initially .german
    static var current: AppLanguage                  // override ?? process default
    var locale: Locale                               // de_DE / en_US
}
/// Evaluates and returns only the current language's text.
func loc(_ german: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String

extension AppConfig {
    var language: AppLanguage { get }                // from tmdbLanguage
    static var testingEnglish: AppConfig { get }     // .testing with tmdbLanguage "en-US"
}
struct LanguageMiddleware: AsyncMiddleware           // sets AppLanguage.$override from request.application.appConfig.language
extension RoutesBuilder { var sessioned: any RoutesBuilder { get } }  // User.sessionAuthenticator() + LanguageMiddleware()
enum OriginError: Error { case foreign, missing }    // 403
```

- [ ] **Step 1: Write the failing tests**

`AppLanguageTests`:
  - `readsTheFirstPart`: `de`, `de-DE`, `de_AT`, `DE` → `.german`; `en-US`, `fr`, `den`, `zh-Hant-TW` → `.english`.
  - `environmentNormalizesTheTag`: `AppConfig.fromEnvironment(["TMDB_LANGUAGE": " de_AT "]).tmdbLanguage == "de-AT"`; `""`
    and a missing variable give `"de-DE"`.
  - `locEvaluatesOnlyOneSide`: a counter in the unused autoclosure stays 0.
  - `englishAndGermanAppsRunSideBySide`: two `withTestApp` (one `.testingEnglish`) in a task group, `GET /login` 20 times
    each; every English body contains `<html lang="en">`, every German one `lang="de"`.

`LocalizationTests`:
  - `shellIsEnglishWithSessionCookie`: `.testingEnglish`, logged-in admin, `GET /` contains `Continue watching`,
    `Watch later`, `Library`, `Statistics`, `Search`, `Account`, `Sign out`, and none of `Weiterschauen`, `Abmelden`.
  - `errorsAreEnglish` (each with and without session cookie): `GET /nope` → 404 with `Error 404`, `Not found.`,
    `Go to the start page`; `POST /login` with a foreign `Origin` → 403 containing `origin` and `PUBLIC_ORIGIN`;
    htmx `POST /import` with 11 MB → 413 containing `The file is too large (10 MB at most).`
  - `germanOriginErrorIsUnchanged`: the two exact German sentences plus the `PUBLIC_ORIGIN` hint, as today.
  - `scannerFindsGermanLiterals`: `germanLiterals(in:)` returns `["Konto"]` for `p { "Konto" }`; returns `[]` for
    `loc("Konto", "Account")`, for `/// „Konto“`, for `"abc" // Konto`, and for
    `loc("\(n) \(n == 1 ? "Folge" : "Folgen")", "x")`; finds a multi-line `"""` literal.
  - `sourcesHaveNoGermanOutsideLoc`: every file in `Sources/App` not in `pendingFiles` has no `germanLiterals`; and every
    file in `pendingFiles` still has some (so the list cannot go stale).

- [ ] **Step 2:** `swift test --filter "AppLanguageTests|LocalizationTests"`. Expected: does not compile (`AppLanguage` missing).
- [ ] **Step 3: Implement `AppLanguage`, `loc`, `AppConfig.language`, `testingEnglish`** and the normalization of
  `tmdbLanguage` (trim, `_` → `-`) in `fromEnvironment`. `entrypoint.swift` calls `setProcessDefault` right after reading
  the environment. The language must be known when `fromEnvironment` itself throws, so set it from the raw variable first.
- [ ] **Step 4: Implement the middleware.** Vapor's session middleware and `User.sessionAuthenticator()` continue the chain
  from a future and lose task-local values, so it runs in three places: first in `configure` (before
  `FrameDenyMiddleware`), again right after `app.sessions.middleware`, and inside `sessioned`. Replace all five
  `grouped(User.sessionAuthenticator()…)` with `sessioned`. `withTestApp` runs `configure` and the test body inside
  `AppLanguage.$override.withValue(config.language)`.
- [ ] **Step 5: Implement `OriginError`** with `AbortError` conformance (status 403). Its text, including the
  `PUBLIC_ORIGIN` hint, is built in `HTMLErrorMiddleware.describe`, not where it is thrown: that code runs between two
  futures. Remove the `contains("Herkunft")` check.
- [ ] **Step 6: Implement `germanLiterals(in source: String) -> [String]`** in `GermanText.swift`: a character scanner that
  skips comments and whole `loc(…)` calls (balanced parentheses, aware of strings and interpolation) and returns the
  remaining string literals that contain `äöüßÄÖÜ„“` or a whole word of `germanWords`. `germanWords` holds the function
  words (der, die, das, und, nicht, ist, ein, eine, mit, für, wird, noch, kein, keine, bitte, von, zu, im, auf, aus, bei,
  ohne, nie, alle, neu) and the UI nouns and verbs (Konto, Suche, Folge(n), Staffel, Serie(n), Film(e), Dienst(e),
  Speichern, Entfernen, Anmelden, Abmelden, Fehler, Verlauf, Bibliothek, Statistik, Benutzer, Passwort, Datum, Jahr,
  Stand, Land, Uhr, Tag(e), Heute, Gerät(e), Weiter, Zurück). Fill `pendingFiles` with the files it reports.
- [ ] **Step 7: Translate** the files of this task (`lang` in `Layout` becomes `AppLanguage.current.rawValue`) and take them off
  `pendingFiles`.
- [ ] **Step 8:** `swift test`. Expected: all green.
- [ ] **Step 9: Commit** `feat(i18n): choose the UI language from TMDB_LANGUAGE`

---

### Task 2: Dates, numbers and sorting

**Files:**
- Create: `Sources/App/Config/LocalFormats.swift`, `Tests/AppTests/LocalFormatsTests.swift`
- Modify: `Config/CalendarDay.swift`, `Tracking/{StatsService,LibraryService,NewEpisodesService}.swift`,
  `Web/Pages/{SystemPage,StatsPage,YearReviewPage,WatchLaterPage}.swift`, `Web/Components/AvailabilityBlock.swift`,
  `Notify/{NotificationTexts,EpisodeNoticeService}.swift`, `Availability/{ProviderCatalog,AvailabilityNoticeService}.swift`,
  `Catalog/Genre.swift`, `Import/{ImportEntry,ImportStateService}.swift`

**Interfaces — Produces** (move existing functions here, keep their names; remove every other `de_DE` except in
`normalizeTitle`):

| Function | German | English |
|---|---|---|
| `CalendarDay.display(_ iso: String) -> String` | `07.11.2026` | `7 Nov 2026` |
| `formatDate(_ date: Date) -> String` (was `availabilityDate`) | `07.11.2026` | `7 Nov 2026` |
| `formatDateTime(_ date: Date) -> String` | `07.11.2026, 14:32` | `7 Nov 2026, 14:32` |
| `weekdayDate(_ iso: String) -> String` | `Di., 10.11.2026` | `Tue, 10 Nov 2026` |
| `dayMonth(_ date: Date) -> String` | `07.11.` | `7 Nov` |
| `longDate(_ iso: String, weekday: Bool = false) -> String` | `Samstag, 7. November` | `Saturday, 7 November` |
| `groupedThousands(_ value: Int) -> String` | `1.240` | `1,240` |
| `formatDecimal(_ value: Double) -> String` (was `decimal`) | `4,5` | `4.5` |
| `formatDuration(minutes: Int) -> String` | `45 Min.` / `3 Std. 20 Min.` / `1.240 Std.` | `45 min` / `3 h 20 min` / `1,240 h` |
| `nameList(_ names: [String]) -> String` (was `YearReviewPage.list`) | `A, B, C und 2 weitere` | `A, B, C and 2 more` |
| `inNameOrder(_ a: String, _ b: String) -> ComparisonResult` | case-insensitive, `AppLanguage.current.locale` | same |
| `monthNames`, `weekdayNames`, `weekdayShort: [String]` (computed) | as today | `January`…, `Monday`…, `Mo`→`Mon`… |

- [ ] **Step 1: Write the failing tests:** one test per table row, asserting both columns inside
  `AppLanguage.$override.withValue(_:)`; malformed ISO days come back unchanged in both languages; `Genre.sortedByLabel`
  puts „Komödie“ before „Krimi“ in German.
- [ ] **Step 2:** `swift test --filter LocalFormatsTests`. Expected: does not compile.
- [ ] **Step 3: Implement.** Month and weekday names come from the arrays, not from `DateFormatter`, so the server's locale
  data does not matter. „Uhr“ after a time stays at the call sites as `loc("… Uhr", "…")`.
- [ ] **Step 4:** `swift test`. Expected: all green, German output unchanged.
- [ ] **Step 5: Commit** `feat(i18n): format dates and numbers in the server's language`

---

### Task 3: Tracking pages

**Files:**
- Modify: `Web/Pages/{ContinuePage,WatchLaterPage,LibraryPage,HistoryPage,SearchPage,SeriesPage,MoviePage}.swift`,
  `Web/Components/{AvailabilityBlock,CommentBox,ContinueCardView,ExternalLinks,FollowToggle,HiddenToggle,HistoryRow,NewEpisodesBox,Poster,RatingControl,SeasonSection,WatchForm,WatchLaterToggle,WatchList}.swift`,
  `Tracking/*.swift` (except stats and year review), `Availability/{StreamingSettingsService,WatchLaterService}.swift`,
  `Catalog/Genre.swift`, `TMDB/TMDBClient.swift`
- Test: `Tests/AppTests/LocalizationTests.swift`

- [ ] **Step 1: Write the failing tests** and take the files off `pendingFiles`
  - `seriesPageInEnglish`: seeded series with seasons `[0: 1, 1: 2]` shows `Season 1`, `Specials`, `Follow`,
    `Availability`; after marking one of two episodes the start page shows `1 episode left`, with two left `2 episodes left`.
  - `trackingErrorsInEnglish`: a future date → `The date is in the future.`; rating 11 →
    `The rating must be between 1 and 10.`
  - `enumLabelsInEnglish`: `StreamingService` cinema/purchased/other → `Cinema`, `Purchased`, `Other`; `Genre` comedy,
    crime, romance, tvMovie → `Comedy`, `Crime`, `Romance`, `TV movie`.
- [ ] **Step 2:** `swift test --filter LocalizationTests`. Expected: the new tests and the scan fail.
- [ ] **Step 3: Translate.** Where a link sits inside a sentence and the word order differs, branch on
  `AppLanguage.current` for the whole paragraph. `static let` messages become computed.
- [ ] **Step 4:** `swift test`. Expected: all green.
- [ ] **Step 5: Commit** `feat(i18n): translate the tracking pages`

---

### Task 4: Statistics and year in review

**Files:**
- Modify: `Web/Pages/{StatsPage,YearReviewPage}.swift`, `Web/Components/StatsCharts.swift`,
  `Tracking/{StatsService,YearReviewService,StatsController}.swift`
- Test: `Tests/AppTests/LocalizationTests.swift`

- [ ] **Step 1: Write the failing tests** and take the files off `pendingFiles`
  - `statsInEnglish`: `/stats?year=2026` with one seeded viewing shows `Statistics`, `1 episode`, `November`, and a link
    `View year in review 2026`; an unknown runtime gives `1 viewing without a known runtime is not included.`
  - `yearReviewInEnglish`: title `Year in review 2026`; with one and with two active days `on 1 day` / `on 2 days`;
    `Saturday is your TV day`; an empty year says `There is nothing to look back on for 2026.`
- [ ] **Step 2:** `swift test --filter LocalizationTests`. Expected: FAIL.
- [ ] **Step 3: Translate.** Phrases built for German cases (`dayCount`: „einem Tag“) get a plain English form.
- [ ] **Step 4:** `swift test`. Expected: all green.
- [ ] **Step 5: Commit** `feat(i18n): translate statistics and year in review`

---

### Task 5: Imports, export and English Netflix titles

**Files:**
- Modify: `Web/Pages/{ImportPage,StandardImportPage}.swift`, `Web/Components/ImportComponents.swift`, `Import/*.swift`,
  `Export/*.swift`; `NetflixCSVError.germanMessage` becomes `message`
- Test: `NetflixTitleParserTests.swift`, `MatchingHelpersTests.swift`, `LocalizationTests.swift`

- [ ] **Step 1: Write the failing tests** and take the files off `pendingFiles`
  - `parsesEnglishMarkers`: `Show: Chapter 2: Title` → season 2; `Show: Book 3: Title` → 3;
    `Show: Miniseries: Title` → season nil; a movie `The Book 3` stays a movie.
  - `matchesEnglishNumbers`: `Episode 4` in season 1 → episode 4; `Episode 4` without season and with two seasons → `[]`.
  - `matchesEnglishDoubleEpisodes`: `The End: Part 1 and 2`, `The End: Part 1 & 2` and `Das Ende – Teil 1 und 2` each match
    the two episodes that start with that name.
  - `importPagesInEnglish`: a wrong header on `POST /import` names `NetflixViewingHistory.csv` and contains no German;
    `/import/standard` shows `Download sample file`.
- [ ] **Step 2:** `swift test --filter "NetflixTitleParserTests|MatchingHelpersTests|LocalizationTests"`. Expected: FAIL.
- [ ] **Step 3: Implement** the markers (§7) and translate. The markers and `normalizeTitle` stay outside `loc`; the
  affected files go into a second list `allowedLiterals: [file: Set<String>]` that names exactly these strings. The
  English instructions follow the same steps as the German ones with Netflix's English labels (“Viewing activity”,
  “Download all”).
- [ ] **Step 4:** `swift test`. Expected: all green, including the unchanged `netflix-sample.csv` tests.
- [ ] **Step 5: Commit** `feat(i18n): translate the imports and match English Netflix titles`

---

### Task 6: Account, admin and sign-in

**Files:**
- Modify: `Web/Pages/{AccountPage,AdminUsersPage,SystemPage,LoginPage,ForgotPasswordPage,ResetPasswordPage,NewAccountPage,LinkConfirmPage,AuthorizePage,APIDocsPage}.swift`,
  `Web/Components/{LibraryRefreshStatus,StreamingProviders,Messages}.swift`, `Account/*.swift`, `Admin/*.swift`,
  `Auth/*.swift` and `Auth/OIDC/*.swift` without commands, bootstrap and log lines (Task 9), `Mail/MailSettingsService.swift`,
  `Mail/EmailAddress.swift`, `Notify/{NotificationPrefsService,NotificationSettingsService}.swift`,
  `Catalog/LibraryRefresh.swift`
- Test: `Tests/AppTests/LocalizationTests.swift`

- [ ] **Step 1: Write the failing tests** and take the finished files off `pendingFiles`
  - `signInInEnglish`: a wrong password → `Wrong username or password.`; the forgot-password answer →
    `If the account exists and has an e-mail address, a mail is on its way. The link is valid for one hour.`
  - `accountInEnglish`: `/account` shows the block titles `TMDB token`, `Followed series`, `Streaming services`,
    `Notifications`, `Devices`, `Change password`.
  - `adminInEnglish`: `/admin/system` and `/admin/users` as admin; creating a user with a 3-character password →
    `The password must have at least 8 characters.`
  - `messagesFollowTheLanguage`: `AccountValidation.passwordMessage` read in German, then in English, then in German gives
    the matching text each time.
- [ ] **Step 2:** `swift test --filter LocalizationTests`. Expected: FAIL.
- [ ] **Step 3: Translate.** All `static let …Message` become computed (about 35 in this task).
- [ ] **Step 4:** `swift test`. Expected: all green.
- [ ] **Step 5: Commit** `feat(i18n): translate account, administration and sign-in`

---

### Task 7: Mails and notifications

**Files:**
- Modify: `Mail/{MailTexts,MailSender,MailSettings}.swift`, `Notify/{NotificationTexts,NotificationService,WebhookSender}.swift`,
  `API/{APIError,DeviceNoticeService}.swift`, `Account/AccountController.swift`
- Test: `NotificationTextsTests.swift`, `MailSenderTests.swift`, `LocalizationTests.swift`

**Interfaces — Produces:** `MailError`, `NotifyError` and `WebhookError` get `let code: Code` with
`enum Code: Sendable { case notConfigured, timeout, failed }` and `init(message: String, code: Code = .failed)`.
Callers compare `error.code == .notConfigured`, never the error or its text.

- [ ] **Step 1: Write the failing tests** and take the files off `pendingFiles`
  - `englishDigest`: one episode today, two in the next days, one available title → subject
    `WatchSwifty: 1 episode today, 2 episodes in the next few days, 1 title now available`; body with `Hello anna,`,
    `Today:`, `In the next few days:`, `(tomorrow)`, `(in 3 days)`, `Now on your services:`,
    `Turn this off under “Account → Notifications”.`, `Best regards`.
  - `englishMails`: reset, invitation, SSO link, new device and test mail contain the link or device name and no
    `germanWords`; the device name is still flattened to one line.
  - `notConfiguredIsRecognizedInBothLanguages`: `APIError.from(MailError.notConfigured)` and
    `APIError.from(NotifyError.notConfigured)` give 422 in both languages; `MailError.timeout` gives 503.
- [ ] **Step 2:** `swift test --filter "NotificationTextsTests|MailSenderTests|LocalizationTests"`. Expected: FAIL.
- [ ] **Step 3: Implement and translate.**
- [ ] **Step 4:** `swift test`. Expected: all green.
- [ ] **Step 5: Commit** `feat(i18n): translate mails and notifications`

---

### Task 8: App API and country names

**Files:**
- Modify: `API/*.swift`, `Sources/WatchSwiftyAPI/openapi.yaml`, `Availability/ProviderCatalog.swift`,
  `Web/Components/AvailabilityBlock.swift`, `Account/AccountController.swift`
- Test: `APIAvailabilityTests.swift`, `AccountStreamingTests.swift`, `LocalizationTests.swift`

- [ ] **Step 1: Write the failing tests** and take the files off `pendingFiles`
  - `apiMessagesInEnglish`: no token → 401 `{"code":"unauthorized","message":"Not signed in – please reconnect the app."}`;
    the codes of three further errors equal those of a German server.
  - `regionsAreNamedInTheServersLanguage`: TMDB returns `DE`/`Allemagne`, `AT`/`Autriche` (as for `fr-FR`) → API and account
    page say `Austria`, `Germany` in that order; on a German server `Deutschland`, `Österreich`; an unknown code `XX`
    keeps TMDB's name.
- [ ] **Step 2:** `swift test --filter "APIAvailabilityTests|AccountStreamingTests|LocalizationTests"`. Expected: FAIL.
- [ ] **Step 3: Implement.** `ProviderCatalog.regions` replaces each name with `countryName(code)` (TMDB's name when there is
  none) and sorts with `inNameOrder`. In the spec: "German message, as shown in the web UI" → "Message in the server's
  language, as shown in the web UI"; same for the watch link label and "Countries with streaming data".
- [ ] **Step 4:** `swift test`. Expected: all green, including `WatchSwiftyClientTests`.
- [ ] **Step 5: Commit** `feat(i18n): answer API errors and country names in the server's language`

---

### Task 9: Log, commands and startup

**Files:**
- Modify: every remaining file on `pendingFiles`: `configure.swift`, `Config/{AppConfig,DataDirectory}.swift`,
  `Auth/{AdminBootstrap,TokenCipher,ResetPasswordCommand,ForgotPasswordService,PasswordTokenService}.swift`,
  `Auth/OIDC/OIDCCommands.swift`, log lines in `Catalog`, `Import`, `Notify`, `Availability`, `Admin`, `Web/AssetVersion.swift`,
  `scripts/docker-entrypoint.sh`
- Test: `ActivityLogTests.swift`, `ResetPasswordCommandTests.swift`, `ConfigTests.swift`, `LocalizationTests.swift`

- [ ] **Step 1: Write the failing tests** and empty `pendingFiles`
  - `englishLog` (with `LogRecorder`): refreshing a new series with one and then with 26 episodes logs
    `TMDB: series “Dark” added, 1 episode` and `…, 26 episodes`; the import line is
    `Netflix import by anna: 120 rows, 30 new, 90 known, 0 skipped` for such an upload.
  - `englishCommands`: `reset-password` for an unknown user fails with `User “x” not found.`
  - `englishStartupErrors`: an invalid `TOKEN_KEY` on `.testingEnglish` gives a `ConfigError` without `germanWords`.
- [ ] **Step 2:** `swift test --filter "ActivityLogTests|ResetPasswordCommandTests|LocalizationTests"`. Expected: FAIL.
- [ ] **Step 3: Translate.** The shell script chooses with
  `case "${TMDB_LANGUAGE:-de-DE}" in [dD][eE]|[dD][eE][-_]*) … ;; *) … ;; esac`. Remove `pendingFiles` and its staleness
  check from the scan test; `allowedLiterals` stays.
- [ ] **Step 4:** `swift test` and `sh -n scripts/docker-entrypoint.sh`. Expected: all green, no output from `sh -n`.
- [ ] **Step 5: Commit** `feat(i18n): translate log lines, commands and startup messages`

---

### Task 10: Reload the catalog after a language change

**Files:**
- Create: `Sources/App/Catalog/LanguageMigrations.swift`, `Tests/AppTests/CatalogLanguageTests.swift`
- Modify: `Catalog/{Title,CatalogService,CatalogMaintenance,LibraryRefresh}.swift`, `TMDB/{TMDBClient,LiveTMDBClient}.swift`,
  `Import/MatchingWorker.swift`, `Web/Components/LibraryRefreshStatus.swift`, `Web/Pages/AccountPage.swift`,
  `Account/AccountController.swift`, `entrypoint.swift`, `configure.swift`, `Tests/AppTests/Support/FakeTMDBClient.swift`
- Test: also `UpgradeTests.swift`

**Interfaces — Produces:**

```swift
struct AddTitleLanguage: AsyncMigration              // titles.language (string, nullable); existing rows = "de"
extension Title { @OptionalField(key: "language") var language: String? }   // first subtag, lowercased; nil = unknown
extension TMDBClient { var catalogLanguage: String? { nil } }  // protocol requirement; Live returns its first subtag
struct TMDBProvider { let catalogLanguage: String?
    init(catalogLanguage: String? = nil, make: @escaping @Sendable (String) -> any TMDBClient) }
extension Title { func isInOtherLanguage(than current: String?) -> Bool }   // false when either side is nil
func titlesInOtherLanguage(userID: UUID, current: String?, on db: any Database) async throws -> Int  // of libraryRefreshTitles
struct LibraryRefreshStatus { var otherLanguage: Int = 0 }
```

- [ ] **Step 1: Write the failing tests** (`FakeTMDBClient.catalogLanguage` settable; provider with `"en"`)
  - `refreshStoresTheLanguage`: after `refresh` the title has `language == "en"`; a client without a language keeps the old one.
  - `openingATitleReloadsIt`: a series refreshed yesterday with `language "de"` is reloaded by `GET /tv/1`, one with `"en"` is not.
  - `withoutTokenTheOldTitleStays`: a user without token opens their `"de"` title: 200, old name, no `calls`, no warning logged.
  - `dailyPassReloadsUsedTitles`: `maintainCatalog` reloads a used `"de"` title refreshed yesterday; an unused one of the
    same age is neither reloaded nor deleted; `refreshLimit: 1` with an expired and a `"de"` title takes the expired one.
  - `failedTitlesStayDue`: TMDB fails for one of two titles → the hint counts 1, and the next pass reloads it.
  - `hintCountsWhatTheButtonLoads`: one watched and one „Später ansehen“ title in `"de"` → `/account` shows
    `1 title is still in another language.`; after the reload finished, `/account/tmdb-refresh` shows no hint; a German
    server with only `"de"` titles never shows it.
  - `reloadCausesNoNotices`: a followed series reloaded in another language creates no due episode notice.
  - `UpgradeTests`: all titles of `v0.1.0` have `language == "de"`, and a German server reloads none of them for it.
- [ ] **Step 2:** `swift test --filter "CatalogLanguageTests|UpgradeTests"`. Expected: does not compile.
- [ ] **Step 3: Implement.** `refreshIfStale` and the stale check in `MatchingWorker` also reload when
  `isInOtherLanguage`. In `maintainCatalog` the query additionally selects titles whose `language` is another one, still
  oldest first; deleting and clearing keep looking only at the age. `entrypoint` passes the first subtag of
  `tmdbLanguage` to the provider.
- [ ] **Step 4:** `swift test`. Expected: all green.
- [ ] **Step 5: Commit** `feat(catalog): reload titles after the language changed`

---

### Task 11: Default country

**Files:**
- Modify: `Config/AppConfig.swift`, `Catalog/LanguageMigrations.swift`, `configure.swift`, `Auth/{User,AdminBootstrap}.swift`,
  `Auth/OIDC/OIDCLoginService.swift`, `Admin/UserAdminService.swift`
- Test: `ConfigTests.swift`, `StreamingSettingsTests.swift`, `AccountStreamingTests.swift`, `UpgradeTests.swift`

**Interfaces — Produces:** `AppConfig.defaultRegion: String`; `var defaultRegion = "DE"` on `OIDCLoginService` and
`UserAdminService`, filled from the config in their `Request`/`Application` accessors; `struct FreezeWatchRegion: AsyncMigration`.

- [ ] **Step 1: Write the failing tests**
  - `defaultRegionFromTheTag`: `en-US` → `US`, `de-AT` → `AT`, `en-gb` → `GB`, `zh-Hant-TW` → `TW`, `de` → `DE`, `en` and `fr` → `US`.
  - `newAccountsGetTheDefault`: on `.testingEnglish`, the bootstrapped admin, an account created by the admin and one created
    through SSO have `region == "US"`; on `.testing` all have `DE`.
  - `servicesFollowTheCountry`: TMDB lists `Hulu` for `US` and `WOW` for `DE`; a new account on `.testingEnglish` sees `Hulu` and
    not `WOW` on `/account?open=streaming`; `GET /account/streaming/providers?region=DE` returns `WOW` and not `Hulu`; after
    saving `DE` the account page shows `WOW`. `GET /api/v1/streaming-providers` does the same per `region`. (The app already
    works this way; the test pins it together with the new default.)
  - `UpgradeTests`: every user of `v0.1.0` without a choice has `watchRegion == "DE"`, also with `tmdbLanguage "en-US"`.
- [ ] **Step 2:** `swift test --filter "ConfigTests|StreamingSettingsTests|AccountStreamingTests|UpgradeTests"`. Expected: FAIL.
- [ ] **Step 3: Implement.** The region is the first two-letter subtag after the language. The three places that create a
  `User` set `watchRegion`; the fallback in `User.region` stays. The migration sets `watch_region = 'DE'` where it is null;
  a new installation has no users yet at that point.
- [ ] **Step 4:** `swift test`. Expected: all green.
- [ ] **Step 5: Commit** `feat(availability): take the default country from TMDB_LANGUAGE`

---

### Task 12: Prove that nothing German is left

**Files:**
- Create: `Tests/AppTests/EnglishPagesTests.swift`

- [ ] **Step 1: Write the sweep.** On `.testingEnglish` with an admin, mail, webhook and OIDC set up, and English sample data
  (a series with specials, unaired and unnamed episodes, a movie, ratings, a comment, a watch later title with offers, a
  followed series with new episodes, a Netflix import with an unclear and an unmatched row, a standard import in every
  state, a device), request:
  `/`, `/?all=1`, `/watch-later`, `/library`, `/history`, `/stats`, `/stats?year=2026`, `/stats/rueckblick?year=2026`, `/search`,
  `/search/results?q=dark`, `/tv/1`, `/tv/1/availability`, `/movie/2`, `/movie/2/availability`, `/import`, `/import/standard`,
  `/account`, `/account/tmdb-refresh`, `/admin/system`, `/admin/users`, `/api`, and signed out `/login`, `/forgot-password`,
  `/reset-password?token=x`, `/auth/oidc/new-account`, `/api/auth/authorize` with valid parameters; then the same pages
  for an empty account. Strip tags, but keep `title`, `placeholder`, `aria-label`, `alt`, `value` and `hx-confirm`; assert that
  the text contains no umlaut, „ or `germanWords`. The failure names the page and the word.
- [ ] **Step 2: Prove the sweep works:** temporarily change one `loc` in `AccountPage` to return German on both sides; the
  test must fail naming `/account`. Undo it.
- [ ] **Step 3:** `swift test --filter EnglishPagesTests`, then fix what it finds. Expected: PASS.
- [ ] **Step 4: Look at it.** Run the preview server with `TMDB_LANGUAGE=en-US` on a copy of the `.dev` database and go through
  all pages at desktop width and at 375 px: navigation, buttons, tabs, charts and every year in review card must not wrap
  badly or overflow. Read the English text once in full for tone and terms. Then check start page, account and year in
  review in German against `dev`: no difference.
- [ ] **Step 5:** `swift test`, then **commit** `test(i18n): check every page for leftover German`

---

### Task 13: Documentation

**Files:**
- Modify: `README.md`, `docs/{configuration,tmdb,operations,installation,accounts,sso,email,notifications,import,app-api,development}.md`,
  `CLAUDE.md`, `.env.example`, `docker-compose.yml`, `CHANGELOG.md`

- [ ] **Step 1:** `docs/configuration.md`: `TMDB_LANGUAGE` sets the language of UI, mails, log and TMDB data (`de…` German, everything
  else English) and the default country of new accounts. `docs/tmdb.md`: what happens after a change (daily pass, 200 titles
  a day, button under Account, existing accounts keep their country). `docs/operations.md`: the log follows the language.
  `docs/import.md`: a Netflix file should be in the server's language. `docs/app-api.md`: `message` is in the server's
  language, clients should use `code`.
- [ ] **Step 2:** Turn the labels around everywhere: `**Konto** (account)` → `**Account** (Konto)`, „…“ labels likewise. Remove
  "The web UI is in German" from the README. Leave `docs/superpowers/`, `docs/datenschutz-ios-app.md` and released CHANGELOG
  sections alone.
- [ ] **Step 3:** `CLAUDE.md`: the language rules (German and English through `loc`, no text in `static let`, no logic on texts,
  `sessioned` instead of `sessionAuthenticator()`, the two guards) and `testingEnglish` under Tests.
- [ ] **Step 4:** `CHANGELOG.md` under `## [Unreleased]`: `### Added` English UI; matching of English Netflix titles. `### Changed`
  with a clear note: servers with a `TMDB_LANGUAGE` other than German switch to English and reload their catalog once;
  new accounts get their country from it.
- [ ] **Step 5:** `grep -rnE '\*\*(Konto|Bibliothek|Statistik|Später ansehen|Weiterschauen|Verfügbarkeit)\*\*' README.md docs/*.md`.
  Expected: only `docs/datenschutz-ios-app.md`, if anything. Then `swift test`. Expected: all green.
- [ ] **Step 6: Commit** `docs: describe the English UI`

The release itself (`VERSION`, dated CHANGELOG section, merge to `main`) is not part of this plan; it has to happen before
1.0.0 (§9) and needs the user's go-ahead.
