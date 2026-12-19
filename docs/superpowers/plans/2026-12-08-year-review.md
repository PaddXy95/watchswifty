# Jahresrückblick Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A per-year review page (`/stats/rueckblick?year=…`) and API endpoint (`GET /v1/stats/review`) built from the
year's viewings, with catch-up days (> 16 h) and same-day duplicate clicks filtered out.

**Architecture:** A new `YearReviewService` loads the user's dated watches (one SQL projection with episode runtime,
season, number and air date), applies the catch-up filter and computes a `YearReview` value. `StatsController` serves
the page (`YearReviewPage`, server-rendered scroll-snap cards); `APIHandler+Stats` maps the same value to the generated
`YearReview` schema.

**Tech Stack:** Swift 6.3, Vapor 4, Fluent/SQLKit (SQLite), Elementary, swift-openapi-generator, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-08-year-review-design.md` (mockup: `.dev/mockups/jahresrueckblick-2026.html`,
git-ignored, look reference only).

## Global Constraints

- UI text German; code identifiers, comments, OpenAPI descriptions English. Every type and function gets a `///` doc
  comment with `- Parameters:` / `- Returns:` / `- Throws:` like the surrounding code.
- Upcoming features `ExistentialAny`, `InternalImportsByDefault`, `MemberImportVisibility`: write `any Database`, import
  every module whose members a file uses (`Fluent`, `SQLKit`, `Foundation`, `Vapor`).
- "Today" comes from `AppConfig.today()` (tests: `2026-11-07`), never `Date()`.
- Catch-up threshold: a day whose summed known minutes (after de-duplication) are **> 960** (16 h) is a catch-up day;
  exactly 960 stays. Unknown runtime counts as 0.
- De-duplication: same `episodeID` (episodes) or same `titleID` (movies) on the same day counts once.
- Lists: top series 5, movies 5, genres 5, best-rated 4, posters in „Neu und fertig“ 8, binges 2.
- No new enum values in the API; `Service` and `Genre` reuse the existing open types.
- Statistics page numbers stay unchanged.

## Review Focus

- A year whose viewings all lie on catch-up days: the page shows the empty text **and** the filter note, not an empty
  dashboard (test in Task 4).
- Titles/episodes with runtime 0 or nil: no division by zero, they count 0 minutes everywhere (test in Task 1).
- `year` query `abc`, `0`, `99999`: treated as the current year, no 500 (test in Task 4).
- Current year: months after the current month render as open, not as zero bars; a past year has 12 regular bars
  (test in Task 4).
- Another user's watches on the same titles never count (test in Task 1).

---

### Task 1: YearReviewService – loading, filter, totals, time distribution

**Files:**
- Create: `Sources/App/Tracking/YearReviewService.swift`
- Modify: `Sources/App/Tracking/ContinueWatchingService.swift` (`TitleRow`: add `year: Int?`, read the `year` column in
  both the SQL projection and `init(_ title:)`; init parameter `year: Int? = nil` last)
- Test: `Tests/AppTests/YearReviewTests.swift`

**Interfaces:**
- Produces (all `Equatable, Sendable`, in `YearReviewService.swift`):
  - `struct ReviewTitle { let tmdbID: Int; let kind: TitleKind; let name: String; let posterPath: String? }`
  - `struct ReviewDay { let date: String; let minutes: Int; let episodes: Int; let movies: Int; let main: ReviewTitle; let mainCount: Int; let others: [String] }`
  - `struct ReviewStreak { let days: Int; let from: String; let to: String }`
  - `struct YearReview` with (filled in this task) `year: Int`, `asOf: String?` (today when `year` is the current year,
    else nil), `period: PeriodStats`, `previous: PeriodStats?`, `activeDays: Int`, `excludedViewings: Int`,
    `excludedDays: Int`, `months: [Int]` (12 entries, minutes), `weekdays: [Int]` (7 entries, Monday first, minutes),
    `recordDay: ReviewDay?`, `streak: ReviewStreak?`; the fields of Tasks 2–3 are `var` with empty defaults.
  - `struct YearReviewService { let db: any Database; let today: String; static let catchUpMinutes = 960; func review(userID: UUID, year: Int?) async throws -> YearReview }`
  - Internal `struct ReviewViewing { titleID, episodeID: UUID?, day: String, minutes: Int?, season: Int?, number: Int?, airDate: String?, service: StreamingService? }` — Tasks 2–3 compute from the kept array.

- [ ] **Step 1: Write the failing tests** in `YearReviewTests` (helpers like `StatsTests.watch`, `review(app, user, 2026)`
  calls `YearReviewService(db:today:"2026-11-07").review`):

```swift
@Test func catchUpDayIsDropped()        // 17 × 60-min episodes on 2026-03-01 + 1 movie 120 on 2026-03-02
    // → period.episodes == 0, period.movies == 1, excludedViewings == 17, excludedDays == 1, months[2] == 120
@Test func exactlySixteenHoursStays()   // 16 × 60 on one day → period.episodes == 16, excludedDays == 0
@Test func sameDayDuplicateCountsOnce() // same episode 3× on 2026-02-01 → period.episodes == 1, excludedViewings == 2
@Test func previousYearUsesFilter()     // 2025: 1 movie 100 + catch-up day 17 × 60 → previous?.minutes == 100
@Test func monthsWeekdaysActiveDays()   // 2026-01-05 (Mon) 30, 2026-01-10 (Sat) 45, 2026-12-? none
    // → months[0] == 75, weekdays[0] == 30, weekdays[5] == 45, activeDays == 2, asOf == "2026-11-07"
@Test func recordDayAndStreak()         // 2026-07-30 2×A eps, 2026-07-31 1×B ep, 2026-08-01 3×A eps (30 min each)
    // → recordDay?.date == "2026-08-01", recordDay?.main.name == "A", mainCount == 3, streak == ReviewStreak(days: 3, from: "2026-07-30", to: "2026-08-01")
@Test func unknownRuntimeCountsZero()   // movie runtime 0 + episode without runtime → period.minutes == 0, unknownRuntime == 2, no crash
@Test func otherUsersDoNotCount()       // second user watches same title → first user's review empty
@Test func pastYearHasNoAsOf()          // review(…, 2025).asOf == nil
```

- [ ] **Step 2: Run** `swift test --filter YearReviewTests` — expected: build failure (types missing).

- [ ] **Step 3: Implement.** Year outside 1…9999 or nil → year of `today`. Load the user's watches with non-nil
  `watched_on` via one SQLKit select (`watches w` left join `episodes e`: title_id, episode_id, watched_on, service,
  e.runtime, e.season_number, e.episode_number, e.air_date; Fluent fallback like `StatsService.statsWatches`), titles
  via `TitleRow.all`. Minutes rule as in `StatsService.stats` (episode runtime > 0, else series runtime > 0, movies
  title runtime > 0; series watch without episode skipped). Filter per year:

```swift
// 1. de-duplicate by (day, episodeID ?? titleID); 2. sum known minutes per day;
// 3. drop days with sum > catchUpMinutes; excludedViewings = raw count in year − kept count.
```

  Weekday from `CalendarDay.date(day)` with a Gregorian UTC calendar (`(weekday + 5) % 7` → Monday 0). Record day: max
  minutes, then more viewings, then earlier date; `main` = title with most viewings that day (tie: more minutes, then
  name), `others` = the remaining titles' names by viewings. Streak: longest run of consecutive kept days
  (`CalendarDay.adding(days: 1, to:)`), only if ≥ 2, ties → earlier. `previous`: same filter on `year − 1`, nil without
  kept viewings.

- [ ] **Step 4: Run** `swift test --filter YearReviewTests` — expected: all pass. Run `swift test --filter StatsTests`
  (TitleRow change) — pass.

- [ ] **Step 5: Commit** `feat(stats): year review service with catch-up filter`

### Task 2: Lists – series, movies, genres, services, ratings, rewatches, time travel

**Files:** Modify `Sources/App/Tracking/YearReviewService.swift`; Test `Tests/AppTests/YearReviewTests.swift`

**Interfaces:**
- Consumes: kept `[ReviewViewing]`, `TitleRow` (with `year`), `EntryRow.all` for ratings.
- Produces on `YearReview`: `topSeries: [TopSeries]`, `movies: [MovieStat]`, `genres: [GenreStat]`,
  `services: [ServiceShare]` (existing types from `StatsService.swift`), `ratings: ReviewRatings?`,
  `rewatch: ReviewRewatch`, `oldest: ReviewOldest?`, `topDecade: Int?` with
  - `struct ReviewRatings { let count: Int; let average: Double; let bestRating: Int; let best: [ReviewTitle] }`
  - `struct ReviewRewatch { let count: Int; let minutes: Int; let top: ReviewTitle? }`
  - `struct ReviewOldest { let title: ReviewTitle; let year: Int }`

- [ ] **Step 1: Write the failing tests:**

```swift
@Test func topSeriesAndMovies()   // series order by minutes like StatsService; movies: ★9 (100) , ★7 (200), unrated (300)
    // → movies.map(\.name) == ["Neun", "Sieben", "Ohne"]; topSeries.count <= 5
@Test func genresAndServices()    // genres "drama,crime" → genres.first?.genre == .drama; services sorted by minutes
@Test func ratingsAverage()       // rated 10, 10, 7 in year, one rated title only watched 2025
    // → ratings == ReviewRatings(count: 3, average: 9.0, bestRating: 10, best: [two titles by minutes desc])
@Test func rewatchCountsEarlierDays()  // movie 2025-05-01 and 2026-02-01; episode 2026-03-01 and 2026-03-05
    // → rewatch.count == 2, rewatch.top?.name == movie or series by count (tie: minutes)
@Test func oldestAndDecade()      // titles year 1997, 2012, 2014 → oldest?.year == 1997, topDecade == 2010
```

- [ ] **Step 2: Run** `swift test --filter YearReviewTests` — new tests fail.
- [ ] **Step 3: Implement** as the spec's cards 3, 4, 9 (rewatch), 10, 11 describe. Rewatch = kept viewing whose item
  (episode or movie) has any dated watch (unfiltered) on an earlier day. `average` rounded to one decimal
  (`(x * 10).rounded() / 10`). Ratings/oldest nil when nothing qualifies; decade tie → later decade.
- [ ] **Step 4: Run** `swift test --filter YearReviewTests` — pass.
- [ ] **Step 5: Commit** `feat(stats): year review lists, ratings and rewatches`

### Task 3: Series progress – new, finished, binge, fresh

**Files:** Modify `Sources/App/Tracking/YearReviewService.swift`; Test `Tests/AppTests/YearReviewTests.swift`

**Interfaces:**
- Produces on `YearReview`: `newSeries: ReviewSeriesGroup`, `finishedSeries: ReviewSeriesGroup`,
  `binges: [ReviewBinge]`, `fresh: ReviewFresh?` with
  - `struct ReviewSeriesGroup { let count: Int; let titles: [ReviewTitle] }` (titles ≤ 8, by first/last date)
  - `struct ReviewBinge { let title: ReviewTitle; let season: Int; let episodes: Int; let days: Int; let from: String; let to: String }`
  - `struct ReviewFresh { let count: Int; let of: Int; let top: ReviewTitle?; let topCount: Int }`

- [ ] **Step 1: Write the failing tests** (`seedSeries(…, airDates:)`):

```swift
@Test func newSeriesHaveNoEarlierWatch()   // A first watched 2026, B watched 2025 and 2026 → newSeries.count == 1
@Test func finishedSeriesNeedAllAiredEpisodes()
    // C: 3 aired eps all watched, last 2026-05-01 → counted; D: 1x3 unaired (2999) → counts if 1x1, 1x2 watched;
    // E: one aired ep unwatched → not counted; F: complete but last watch 2025 → not counted
@Test func bingeNeedsSixEpisodesWithinSevenDays()
    // S1 6 eps over 2026-07-01…07-02 → binges.first == (days 2, from "2026-07-01", to "2026-07-02");
    // S2 5 eps in one day → not a binge; S3 6 eps over 8 days → not a binge
@Test func freshCountsWithinOneDayOfAirDate()
    // eps aired 2026-04-01 watched 04-01 and 04-02 → fresh; aired 04-01 watched 04-03 → not → ReviewFresh(count: 2, of: 3, …)
```

- [ ] **Step 2: Run** — fail.
- [ ] **Step 3: Implement.** One query for regular episodes (season ≥ 1, air_date not null, ≤ `today`, `isCurrent`) of
  the series with kept viewings in the year — the same conditions as `StatsService.completedSeries`; plus all the
  user's watches of those series (any date, `WatchRow.all(titleIDs:)`) for completeness and last dated watch. New: no
  dated watch (unfiltered) before `year-01-01`. Finished: every counted episode watched at least once and last dated
  watch within the year. Binge: per (series, season) with ≥ 6 counted episodes all among the year's kept viewings; span
  = `CalendarDay.daysBetween(first, last) + 1` over each episode's earliest kept day; span ≤ 7; sort span asc,
  episodes desc, name. Fresh: distinct episodes with `airDate` in the year and a kept viewing; fresh when a kept
  viewing is 0…1 days after `airDate`; nil when `of == 0`.
- [ ] **Step 4: Run** `swift test --filter YearReviewTests` — pass.
- [ ] **Step 5: Commit** `feat(stats): year review series progress, binges and fresh episodes`

### Task 4: Web page, route, link, styles

**Files:**
- Create: `Sources/App/Web/Pages/YearReviewPage.swift`
- Modify: `Sources/App/Tracking/StatsController.swift` (route `protected.get("stats", "rueckblick", use: review)`),
  `Sources/App/Web/Pages/StatsPage.swift` (link), `Public/css/app.css` (`.review…` block at the end)
- Test: `Tests/AppTests/YearReviewPageTests.swift`

**Interfaces:** Consumes `YearReview` (Tasks 1–3), `formatDuration`, `groupedThousands`, `formatDelta`, `countLabel`,
`Poster`, `PageLayout`, `StatsPage.monthNames`, `CalendarDay.display`.

- [ ] **Step 1: Write the failing tests** (seed a few viewings in 2026, `login`):

```swift
@Test func reviewPageRenders()      // GET /stats/rueckblick?year=2026 → 200, contains "Dein Jahr 2026", "Serie des Jahres",
                                    // "Stand 7. November" (CalendarDay.display style), nav link Statistik active
@Test func reviewEmptyYear()        // GET ?year=2019 → contains "Für 2019 gibt es nichts zurückzublicken."
@Test func reviewAllCatchUp()       // only a 17 h day in 2026 → empty text and "Sichtungen sind nicht enthalten"
@Test func reviewBadYear()          // ?year=abc, 0, 99999 → 200, "Dein Jahr 2026"
@Test func reviewOpenMonths()       // 2026 → 1 element with class "review-col open" for Dez; ?year=2025 → none
@Test func statsPageLinksReview()   // GET /stats?year=2026 contains href="/stats/rueckblick?year=2026"; /stats (all years) does not
@Test func reviewNeedsLogin()       // GET without session → redirect to login
```

- [ ] **Step 2: Run** `swift test --filter YearReviewPageTests` — fail.
- [ ] **Step 3: Implement** `YearReviewPage(navContext: NavContext, review: YearReview): HTML` with
  `PageLayout(title: "Jahresrückblick \(year)", nav:)` wrapping `div.review` of `section.review-card` cards in the
  spec's order; card texts as in the mockup, without the yellow mockup notes. Filter note (when
  `excludedViewings > 0`), muted on the first card: „\(n) Sichtungen sind nicht enthalten: Nachträge (Tage mit mehr
  als 16 Std.) und doppelt abgehakte Folgen.“ Month and weekday columns as HTML/CSS bars (`review-col`, `hi`, `open`),
  heights as percent of the maximum. Last card: back link to `/stats?year=…` and, if the previous year has viewings,
  „Rückblick \(year − 1)“. CSS: copy the mockup's card, tile, ranked-list, column, bar, strip and summary rules under a
  `.review` prefix, using the existing tokens; `html:has(.review) { scroll-snap-type: y proximity; }`; cards
  `min-height: 85svh`; phone rules at `max-width: 34rem`. `StatsPage`: after the year chips, when `stats.year` is set,
  `a(.href("/stats/rueckblick?year=\(year)"), .class("button review-link")) { "Jahresrückblick \(year) ansehen" }`.
- [ ] **Step 4: Run** `swift test --filter "YearReviewPageTests|StatsTests|APILibraryStatsTests"` — pass.
- [ ] **Step 5: Commit** `feat(stats): year review page`

### Task 5: App API `GET /v1/stats/review`

**Files:**
- Modify: `Sources/WatchSwiftyAPI/openapi.yaml` (path after `/v1/stats`, schemas after `Stats`),
  `Sources/App/API/APIHandler+Stats.swift`
- Test: `Tests/AppTests/APIYearReviewTests.swift`

**Interfaces:** operationId `getYearReview`, tag `Statistics`, query `year` (integer, optional, missing = current
year), 200 → `YearReview`, 401 → `Unauthorized`. Schemas `YearReview`, `ReviewTitle` (tmdbId, kind: string
`tv`/`movie` as plain string, name, posterPath), `ReviewDay`, `ReviewStreak`, `ReviewBinge`, `ReviewSeriesGroup`,
`ReviewRatings`, `ReviewRewatch`, `ReviewFresh`, `ReviewOldest`; reuse `Period`, `TopSeries`, `MovieStat`,
`GenreStat`, `ServiceShare`. Field names camelCase of the Swift properties.

- [ ] **Step 1: Write the failing tests:** `yearReviewInAPI` (token, seeded 2026 data → `period.episodes`,
  `recordDay.date`, `months.count == 12`, `excludedViewings`), `yearReviewNeedsToken` (401).
- [ ] **Step 2: Run** `swift test --filter APIYearReviewTests` — fail.
- [ ] **Step 3: Implement** spec entries and `getYearReview` mapping `YearReview` (same pattern as `getStats`).
- [ ] **Step 4: Run** `swift test --filter "APIYearReviewTests|APIDocsTests|WatchSwiftyClientTests"` — pass.
- [ ] **Step 5: Commit** `feat(api): year review endpoint`

### Task 6: Docs and full verification

**Files:** Modify `README.md` feature list if it lists the statistics page; `docs/app-api.md` if it lists endpoints.

- [ ] **Step 1:** Add one line each where statistics/endpoints are listed (English, UI label quoted:
  **Jahresrückblick** (year in review)).
- [ ] **Step 2: Run** `swift test` — all pass.
- [ ] **Step 3:** Start the `watchswifty` preview, open `/stats/rueckblick?year=2026` with the dev DB, check the
  cards, the filter note (11.11. and 7.11. filtered), phone width and the link on `/stats?year=2026`.
- [ ] **Step 4: Commit** `docs: year review`
