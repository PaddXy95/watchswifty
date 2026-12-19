import Fluent
import Foundation
import SQLKit
import Vapor

/// A title as the „Jahresrückblick“ (year in review) shows it: link target, name and poster.
struct ReviewTitle: Equatable, Sendable {
    let tmdbID: Int
    let kind: TitleKind
    let name: String
    let posterPath: String?
}

/// „Dein Rekordtag“: the day with the most watch time.
struct ReviewDay: Equatable, Sendable {
    /// The day (`YYYY-MM-DD`).
    let date: String
    let minutes: Int
    let episodes: Int
    let movies: Int
    /// The title with the most viewings that day.
    let main: ReviewTitle
    /// Viewings of `main` that day.
    let mainCount: Int
    /// Names of the other titles of the day, most viewings first.
    let others: [String]
}

/// The longest run of consecutive days with viewings.
struct ReviewStreak: Equatable, Sendable {
    let days: Int
    /// First day of the run (`YYYY-MM-DD`).
    let from: String
    /// Last day of the run (`YYYY-MM-DD`).
    let to: String
}

/// „Bewertet“: the user's ratings of the titles watched in the year.
struct ReviewRatings: Equatable, Sendable {
    /// Rated titles watched in the year.
    let count: Int
    /// Mean rating, rounded to one decimal.
    let average: Double
    /// The highest rating among them.
    let bestRating: Int
    /// Titles with `bestRating`, most minutes first (at most ``YearReviewService/bestLimit``).
    let best: [ReviewTitle]
}

/// Viewings of episodes and movies that had been watched on an earlier day.
struct ReviewRewatch: Equatable, Sendable {
    let count: Int
    let minutes: Int
    /// The title with the most such viewings (ties: more minutes).
    let top: ReviewTitle?
}

/// „Zeitreise“: the oldest title watched in the year.
struct ReviewOldest: Equatable, Sendable {
    let title: ReviewTitle
    /// Its release year.
    let year: Int
}

/// „Neu und fertig“: a number of series with up to ``YearReviewService/posterLimit`` of them for posters.
struct ReviewSeriesGroup: Equatable, Sendable {
    let count: Int
    let titles: [ReviewTitle]
}

/// „Binge des Jahres“: a season whose episodes were all watched within a few days.
struct ReviewBinge: Equatable, Sendable {
    let title: ReviewTitle
    let season: Int
    /// Episodes of the season.
    let episodes: Int
    /// Days from the first to the last episode, both included.
    let days: Int
    let from: String
    let to: String
}

/// „Immer am Ball“: episodes of the year watched on their air day or the day after.
struct ReviewFresh: Equatable, Sendable {
    let count: Int
    /// Episodes aired in the year and watched in it.
    let of: Int
    /// The series with the most of them (ties: name).
    let top: ReviewTitle?
    let topCount: Int
}

/// Everything the „Jahresrückblick“ shows for one year, computed from the year's viewings after the catch-up filter
/// (spec `2026-12-08-year-review-design.md`).
struct YearReview: Equatable, Sendable {
    let year: Int
    /// Today, when `year` is the current year (the review is still running); nil for past years.
    var asOf: String? = nil
    /// Movies, series, episodes and time of the year.
    var period = PeriodStats()
    /// The same figures for the year before (with the same filter); nil without viewings.
    var previous: PeriodStats? = nil
    /// Days with at least one viewing.
    var activeDays = 0
    /// Viewings left out: catch-up days and repeated clicks of the same episode or movie on one day.
    var excludedViewings = 0
    /// Catch-up days left out (more than 16 hours).
    var excludedDays = 0
    /// Of `excludedViewings`: repeated clicks of the same episode or movie on one day.
    var excludedDuplicates = 0
    /// Minutes per month, January first (12 entries).
    var months = Array(repeating: 0, count: 12)
    /// Minutes per weekday, Monday first (7 entries).
    var weekdays = Array(repeating: 0, count: 7)
    var recordDay: ReviewDay? = nil
    /// Longest run of consecutive days with viewings, from 2 days on.
    var streak: ReviewStreak? = nil
    /// Series by minutes (as „Längste Serien“), at most ``YearReviewService/listLimit``.
    var topSeries: [TopSeries] = []
    /// Movies by rating (unrated last), then minutes, at most ``YearReviewService/listLimit``.
    var movies: [MovieStat] = []
    /// Genres by minutes, at most ``YearReviewService/listLimit``.
    var genres: [GenreStat] = []
    /// Services by minutes, all of them.
    var services: [ServiceShare] = []
    /// Nil when no title watched in the year is rated.
    var ratings: ReviewRatings? = nil
    var rewatch = ReviewRewatch(count: 0, minutes: 0, top: nil)
    /// Nil when no watched title has a release year.
    var oldest: ReviewOldest? = nil
    /// The decade (e.g. 2010) whose titles got the most viewings; ties: the later decade.
    var topDecade: Int? = nil
    /// Series without a dated watch before the year, by first viewing.
    var newSeries = ReviewSeriesGroup(count: 0, titles: [])
    /// Series watched completely whose last dated watch lies in the year, by last watch.
    var finishedSeries = ReviewSeriesGroup(count: 0, titles: [])
    /// Fastest seasons, at most ``YearReviewService/bingeLimit``.
    var binges: [ReviewBinge] = []
    /// Nil when no episode aired in the year was watched in it.
    var fresh: ReviewFresh? = nil
}

/// One viewing of the review: a dated watch with its runtime (nil = unknown) and episode details.
struct ReviewViewing: Sendable {
    let titleID: UUID
    let episodeID: UUID?
    /// The day watched (`YYYY-MM-DD`).
    let day: String
    let minutes: Int?
    let season: Int?
    let number: Int?
    /// The episode's air date; nil for movies.
    let airDate: String?
    let service: StreamingService?

    var isEpisode: Bool { episodeID != nil }
    /// The watched thing: the episode, or the movie.
    var item: UUID { episodeID ?? titleID }
}

/// Builds the „Jahresrückblick“ of one user and year.
///
/// Catch-up filter (spec, rule A): repeated clicks of the same episode or movie on one day count once; a day whose
/// known minutes then add up to more than ``catchUpMinutes`` is treated as entered afterwards and left out completely.
struct YearReviewService {
    let db: any Database
    /// The current day (`YYYY-MM-DD`), from `AppConfig.today()`.
    let today: String

    /// More than 16 hours on one day cannot have been watched that day.
    static let catchUpMinutes = 16 * 60
    /// Length of the top lists (series, movies, genres).
    static let listLimit = 5
    /// Titles shown with the best rating.
    static let bestLimit = 4
    /// Posters per group in „Neu und fertig“.
    static let posterLimit = 8
    /// Binge seasons shown.
    static let bingeLimit = 2
    /// A binge season has at least this many episodes …
    static let bingeMinEpisodes = 6
    /// … watched within this many days.
    static let bingeMaxDays = 7

    /// The review of `year`.
    /// - Parameters:
    ///   - userID: The user.
    ///   - rawYear: The year; nil or a value outside 1…9999 means the current year.
    /// - Returns: The review, empty when the year has no viewings.
    /// - Throws: Database errors.
    func review(userID: UUID, year rawYear: Int?) async throws -> YearReview {
        let currentYear = Int(today.prefix(4)) ?? 1
        let year = rawYear.flatMap { (1...9999).contains($0) ? $0 : nil } ?? currentYear
        let watches = try await datedWatches(userID: userID)
        let titles = try await TitleRow.all(Array(Set(watches.map(\.titleID))), on: db)
        let titleByID = Dictionary(titles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let all = watches.compactMap { Self.viewing($0, title: titleByID[$0.titleID]) }

        let current = Self.filtered(all, year: year)
        let kept = current.kept
        var review = YearReview(year: year)
        review.asOf = year == currentYear ? today : nil
        review.period = Self.period(kept)
        if year > 1 {
            let previous = Self.filtered(all, year: year - 1).kept
            if !previous.isEmpty { review.previous = Self.period(previous) }
        }
        review.excludedViewings = current.excludedViewings
        review.excludedDuplicates = current.excludedDuplicates
        review.excludedDays = current.catchUpDays.count
        let days = Set(kept.map(\.day))
        review.activeDays = days.count
        for viewing in kept {
            let minutes = viewing.minutes ?? 0
            if let month = Int(viewing.day.dropFirst(5).prefix(2)), (1...12).contains(month) { review.months[month - 1] += minutes }
            if let weekday = CalendarDay.weekday(viewing.day) { review.weekdays[weekday] += minutes }
        }
        review.recordDay = Self.recordDay(kept, titleByID: titleByID)
        review.streak = Self.streak(days)
        let ratingByTitle = try await EntryRow.all(userID: userID, titleIDs: Array(Set(kept.map(\.titleID))), on: db)
            .compactMapValues(\.rating)
        Self.addLists(to: &review, kept: kept, titleByID: titleByID, ratingByTitle: ratingByTitle)
        review.rewatch = Self.rewatch(kept, all: all, titleByID: titleByID)
        try await addSeriesProgress(to: &review, kept: kept, all: all, catchUpDays: current.catchUpDays, titleByID: titleByID,
                                    userID: userID)
        review.fresh = Self.fresh(kept, year: year, titleByID: titleByID)
        return review
    }

    // MARK: Series progress

    /// Fills new and finished series and the binge seasons.
    ///
    /// Counted episodes follow `StatsService.completedSeries`: regular (season ≥ 1), aired by the end of the year (or
    /// today), still returned by the title's latest refresh – so a past year's review does not change when a new season
    /// airs. A series is new when it has no undated watch, no dated watch before the year and none on a catch-up day of
    /// the year (all of which mean it was seen before). It is finished in the year when the day it became complete
    /// (the latest first watch of its counted episodes; undated watches count as earlier) lies in the year and is not a
    /// catch-up day.
    /// - Parameters:
    ///   - review: The review to fill.
    ///   - kept: The kept viewings of the year.
    ///   - all: All dated viewings of the user.
    ///   - catchUpDays: The year's catch-up days.
    ///   - titleByID: The watched titles.
    ///   - userID: The user.
    /// - Throws: Database errors.
    private func addSeriesProgress(to review: inout YearReview, kept: [ReviewViewing], all: [ReviewViewing],
                                   catchUpDays: Set<String>, titleByID: [UUID: TitleRow], userID: UUID) async throws {
        let yearStart = String(format: "%04d-01-01", review.year)
        let keptEpisodes = kept.filter(\.isEpisode)
        let seriesIDs = Array(Set(keptEpisodes.map(\.titleID)))
        guard !seriesIDs.isEmpty else { return }

        let yearEnd = String(format: "%04d-12-31", review.year)
        let seriesWatches = try await WatchRow.all(userID: userID, episodesOnly: true, titleIDs: seriesIDs, on: db)
        var firstDay: [UUID: String] = [:]
        var seenBefore: Set<UUID> = []
        for watch in seriesWatches {
            guard let day = watch.watchedOn else { seenBefore.insert(watch.titleID); continue }
            if catchUpDays.contains(day) { seenBefore.insert(watch.titleID) }
            if firstDay[watch.titleID].map({ day < $0 }) ?? true { firstDay[watch.titleID] = day }
        }
        let newIDs = seriesIDs.filter { !seenBefore.contains($0) && (firstDay[$0] ?? yearStart) >= yearStart }
            .sorted { (firstDay[$0] ?? "", titleByID[$0]?.name ?? "") < (firstDay[$1] ?? "", titleByID[$1]?.name ?? "") }
        review.newSeries = Self.group(newIDs, titleByID: titleByID)

        let counted = try await countedEpisodes(of: seriesIDs, airedBy: min(today, yearEnd))
        let countedBySeries = Dictionary(grouping: counted, by: \.titleID)
        // First watch per episode; "" for an undated one (earlier than any day).
        var firstWatch: [UUID: String] = [:]
        for watch in seriesWatches {
            guard let episodeID = watch.episodeID else { continue }
            let day = watch.watchedOn ?? ""
            if firstWatch[episodeID].map({ day < $0 }) ?? true { firstWatch[episodeID] = day }
        }
        var completedOn: [UUID: String] = [:]
        for (id, episodes) in countedBySeries where !episodes.isEmpty {
            let days = episodes.compactMap { firstWatch[$0.id] }
            if days.count == episodes.count, let day = days.max() { completedOn[id] = day }
        }
        let finishedIDs = completedOn.filter { $0.value >= yearStart && $0.value <= yearEnd && !catchUpDays.contains($0.value) }.keys
            .sorted { (completedOn[$0] ?? "", titleByID[$0]?.name ?? "") < (completedOn[$1] ?? "", titleByID[$1]?.name ?? "") }
        review.finishedSeries = Self.group(finishedIDs, titleByID: titleByID)

        var earliestKept: [UUID: String] = [:]
        for viewing in keptEpisodes where earliestKept[viewing.item].map({ viewing.day < $0 }) ?? true {
            earliestKept[viewing.item] = viewing.day
        }
        var binges: [ReviewBinge] = []
        for (seriesID, episodes) in countedBySeries {
            guard let title = titleByID[seriesID] else { continue }
            for (season, seasonEpisodes) in Dictionary(grouping: episodes, by: \.season) where seasonEpisodes.count >= Self.bingeMinEpisodes {
                let days = seasonEpisodes.compactMap { earliestKept[$0.id] }
                guard days.count == seasonEpisodes.count, let from = days.min(), let to = days.max() else { continue }
                let span = CalendarDay.daysBetween(from, to) + 1
                guard span <= Self.bingeMaxDays else { continue }
                binges.append(ReviewBinge(title: Self.reviewTitle(title), season: season, episodes: seasonEpisodes.count,
                                          days: span, from: from, to: to))
            }
        }
        review.binges = binges.sorted { ($0.days, $1.episodes, $0.title.name, $0.season) < ($1.days, $0.episodes, $1.title.name, $1.season) }
            .prefix(Self.bingeLimit).map { $0 }
    }

    /// An episode that counts for „komplett“ and „Binge“.
    struct CountedEpisode: Sendable {
        let id: UUID
        let titleID: UUID
        let season: Int
    }

    /// The regular episodes (season ≥ 1) of the series aired by `day` and still returned by the title's latest refresh
    /// (`Episode.isCurrent`), as in `StatsService.completedSeries`; one SQL projection instead of Fluent models.
    /// - Parameters:
    ///   - seriesIDs: The series.
    ///   - day: The last air day that counts (`YYYY-MM-DD`).
    /// - Returns: The counted episodes, in no particular order.
    /// - Throws: Database errors.
    private func countedEpisodes(of seriesIDs: [UUID], airedBy day: String) async throws -> [CountedEpisode] {
        guard !seriesIDs.isEmpty else { return [] }
        guard let sql = db as? any SQLDatabase else {
            let refreshedAt = Dictionary(try await Title.query(on: db).filter(\.$id ~~ seriesIDs).all()
                .compactMap { title in title.id.map { ($0, title.refreshedAt) } }, uniquingKeysWith: { a, _ in a })
            return try await Episode.query(on: db).filter(\.$title.$id ~~ seriesIDs).filter(\.$season >= 1).all()
                .filter { ($0.airDate.map { $0 <= day } ?? false) && $0.isCurrent(titleRefreshedAt: refreshedAt[$0.$title.id] ?? nil) }
                .compactMap { episode in episode.id.map { CountedEpisode(id: $0, titleID: episode.$title.id, season: episode.season) } }
        }
        /// The raw SQL row, with column names as stored.
        struct Row: Decodable {
            let id: UUID
            let title_id: UUID
            let season_number: Int
        }
        return try await sql.select()
            .column(SQLColumn("id", table: "e"), as: "id")
            .column(SQLColumn("title_id", table: "e"), as: "title_id")
            .column(SQLColumn("season_number", table: "e"), as: "season_number")
            .from(Episode.schema, as: "e")
            .join(SQLAlias(SQLIdentifier(Title.schema), as: SQLIdentifier("t")), method: SQLJoinMethod.inner,
                  on: SQLColumn("id", table: "t"), .equal, SQLColumn("title_id", table: "e"))
            .where(SQLColumn("title_id", table: "e"), .in, SQLBind.group(seriesIDs))
            .where(SQLColumn("season_number", table: "e"), .greaterThanOrEqual, SQLBind(1))
            .where(SQLColumn("air_date", table: "e"), .isNot, SQLLiteral.null)
            .where(SQLColumn("air_date", table: "e"), .lessThanOrEqual, SQLBind(day))
            // Episode.isCurrent: still returned by the title's latest refresh.
            .where(group: { $0
                .where(SQLColumn("last_seen_at", table: "e"), .is, SQLLiteral.null)
                .orWhere(SQLColumn("refreshed_at", table: "t"), .is, SQLLiteral.null)
                .orWhere(SQLColumn("last_seen_at", table: "e"), .greaterThanOrEqual, SQLColumn("refreshed_at", table: "t"))
            })
            .all(decoding: Row.self)
            .map { CountedEpisode(id: $0.id, titleID: $0.title_id, season: $0.season_number) }
    }

    /// A count of series with the first ``posterLimit`` of them.
    /// - Parameters:
    ///   - ids: The series, in display order.
    ///   - titleByID: The watched titles.
    /// - Returns: The group.
    static func group(_ ids: [UUID], titleByID: [UUID: TitleRow]) -> ReviewSeriesGroup {
        ReviewSeriesGroup(count: ids.count, titles: ids.prefix(posterLimit).compactMap { titleByID[$0] }.map(reviewTitle))
    }

    /// Episodes aired in the year and watched in it; fresh when watched on the air day or the day after.
    /// - Parameters:
    ///   - kept: The kept viewings of the year.
    ///   - year: The year.
    ///   - titleByID: The watched titles.
    /// - Returns: The counts, or nil when no such episode was watched.
    static func fresh(_ kept: [ReviewViewing], year: Int, titleByID: [UUID: TitleRow]) -> ReviewFresh? {
        let prefix = String(format: "%04d-", year)
        let ofYear = Dictionary(grouping: kept.filter { $0.isEpisode && ($0.airDate?.hasPrefix(prefix) ?? false) }, by: \.item)
        guard !ofYear.isEmpty else { return nil }
        let fresh = ofYear.values.compactMap { viewings in
            viewings.first { viewing in
                viewing.airDate.map { (0...1).contains(CalendarDay.daysBetween($0, viewing.day)) } ?? false
            }
        }
        let bySeries = Dictionary(grouping: fresh, by: \.titleID).compactMap { id, list in titleByID[id].map { ($0, list.count) } }
        let top = bySeries.max { ($0.1, $1.0.name) < ($1.1, $0.0.name) }
        return ReviewFresh(count: fresh.count, of: ofYear.count, top: top.map { reviewTitle($0.0) }, topCount: top?.1 ?? 0)
    }

    // MARK: Lists

    /// Fills top series, movies, genres, services, ratings, oldest title and top decade.
    /// - Parameters:
    ///   - review: The review to fill.
    ///   - kept: The kept viewings of the year.
    ///   - titleByID: The watched titles.
    ///   - ratingByTitle: The user's ratings of the watched titles.
    static func addLists(to review: inout YearReview, kept: [ReviewViewing], titleByID: [UUID: TitleRow],
                         ratingByTitle: [UUID: Int]) {
        var minutesByTitle: [UUID: Int] = [:]
        var countByTitle: [UUID: Int] = [:]
        var services: [StreamingService?: ServiceShare] = [:]
        var genres: [Genre: (stat: GenreStat, series: Set<UUID>, movies: Set<UUID>)] = [:]
        var decades: [Int: Int] = [:]
        for viewing in kept {
            let minutes = viewing.minutes ?? 0
            minutesByTitle[viewing.titleID, default: 0] += minutes
            countByTitle[viewing.titleID, default: 0] += 1
            let share = services[viewing.service] ?? ServiceShare(service: viewing.service, minutes: 0)
            services[viewing.service] = ServiceShare(service: viewing.service, minutes: share.minutes + minutes,
                                                     episodes: share.episodes + (viewing.isEpisode ? 1 : 0),
                                                     movies: share.movies + (viewing.isEpisode ? 0 : 1))
            guard let title = titleByID[viewing.titleID] else { continue }
            for genre in title.genreList ?? [] {
                var entry = genres[genre] ?? (GenreStat(genre: genre), [], [])
                if viewing.isEpisode {
                    entry.stat.seriesMinutes += minutes
                    entry.series.insert(viewing.titleID)
                } else {
                    entry.stat.movieMinutes += minutes
                    entry.movies.insert(viewing.titleID)
                }
                genres[genre] = entry
            }
            if let year = title.year { decades[year / 10 * 10, default: 0] += 1 }
        }
        let watched = minutesByTitle.keys.compactMap { titleByID[$0] }
        review.topSeries = watched.filter { $0.kind == .tv }.map { title in
            TopSeries(tmdbID: title.tmdbID, name: title.name, posterPath: title.posterPath, episodes: countByTitle[title.id] ?? 0,
                      minutes: minutesByTitle[title.id] ?? 0, rating: ratingByTitle[title.id])
        }.sorted { ($0.minutes, $0.episodes, $1.name, $1.tmdbID) > ($1.minutes, $1.episodes, $0.name, $0.tmdbID) }
            .prefix(listLimit).map { $0 }
        review.movies = watched.filter { $0.kind == .movie }.map { title in
            MovieStat(tmdbID: title.tmdbID, name: title.name, posterPath: title.posterPath, watches: countByTitle[title.id] ?? 0,
                      minutes: minutesByTitle[title.id] ?? 0, rating: ratingByTitle[title.id])
        }.sorted { ($0.rating ?? 0, $0.minutes, $1.name, $1.tmdbID) > ($1.rating ?? 0, $1.minutes, $0.name, $0.tmdbID) }
            .prefix(listLimit).map { $0 }
        review.genres = genres.values.map { entry in
            var stat = entry.stat
            stat.series = entry.series.count
            stat.movies = entry.movies.count
            return stat
        }.sorted { ($0.seriesMinutes + $0.movieMinutes, $1.genre.label) > ($1.seriesMinutes + $1.movieMinutes, $0.genre.label) }
            .prefix(listLimit).map { $0 }
        review.services = services.values
            .sorted { ($0.minutes, $0.episodes + $0.movies, $1.service?.label ?? "") > ($1.minutes, $1.episodes + $1.movies, $0.service?.label ?? "") }

        let rated = watched.compactMap { title in ratingByTitle[title.id].map { (title: title, rating: $0) } }
        if let bestRating = rated.map(\.rating).max() {
            let average = Double(rated.reduce(0) { $0 + $1.rating }) / Double(rated.count)
            review.ratings = ReviewRatings(
                count: rated.count, average: (average * 10).rounded() / 10, bestRating: bestRating,
                best: rated.filter { $0.rating == bestRating }.map(\.title)
                    .sorted { (minutesByTitle[$0.id] ?? 0, $1.name) > (minutesByTitle[$1.id] ?? 0, $0.name) }
                    .prefix(bestLimit).map(reviewTitle))
        }
        if let oldest = watched.filter({ $0.year != nil }).min(by: { ($0.year ?? 0, $0.name) < ($1.year ?? 0, $1.name) }),
           let year = oldest.year {
            review.oldest = ReviewOldest(title: reviewTitle(oldest), year: year)
        }
        review.topDecade = decades.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }

    /// Kept viewings of an episode or movie that had a dated watch on an earlier day (any year, before the filter).
    /// - Parameters:
    ///   - kept: The kept viewings of the year.
    ///   - all: All dated viewings of the user.
    ///   - titleByID: The watched titles.
    /// - Returns: Count, minutes and the title with the most rewatches (ties: more minutes, then the name).
    static func rewatch(_ kept: [ReviewViewing], all: [ReviewViewing], titleByID: [UUID: TitleRow]) -> ReviewRewatch {
        var firstDay: [UUID: String] = [:]
        for viewing in all where firstDay[viewing.item].map({ viewing.day < $0 }) ?? true { firstDay[viewing.item] = viewing.day }
        let rewatched = kept.filter { viewing in firstDay[viewing.item].map { $0 < viewing.day } ?? false }
        let byTitle = Dictionary(grouping: rewatched, by: \.titleID).map { titleID, list in
            (titleID: titleID, count: list.count, minutes: list.reduce(0) { $0 + ($1.minutes ?? 0) })
        }
        // Ties: more minutes, then the name, so web and API name the same title.
        let top = byTitle.compactMap { entry in titleByID[entry.titleID].map { (title: $0, count: entry.count, minutes: entry.minutes) } }
            .max { ($0.count, $0.minutes, $1.title.name) < ($1.count, $1.minutes, $0.title.name) }?.title
        return ReviewRewatch(count: rewatched.count, minutes: rewatched.reduce(0) { $0 + ($1.minutes ?? 0) },
                             top: top.map(reviewTitle))
    }

    // MARK: Filter and totals

    /// Same-day duplicates removed and catch-up days dropped, for one year.
    /// - Parameters:
    ///   - viewings: All dated viewings of the user.
    ///   - year: The year to keep.
    /// - Returns: The kept viewings, the viewings of the year left out, how many of those were same-day repeats, and the catch-up days.
    static func filtered(_ viewings: [ReviewViewing], year: Int)
        -> (kept: [ReviewViewing], excludedViewings: Int, excludedDuplicates: Int, catchUpDays: Set<String>) {
        let prefix = String(format: "%04d-", year)
        let inYear = viewings.filter { $0.day.hasPrefix(prefix) }
        /// A watched thing on one day.
        struct DayItem: Hashable {
            let day: String
            let item: UUID
        }
        var seen: Set<DayItem> = []
        let unique = inYear.filter { seen.insert(DayItem(day: $0.day, item: $0.item)).inserted }
        var minutesByDay: [String: Int] = [:]
        for viewing in unique { minutesByDay[viewing.day, default: 0] += viewing.minutes ?? 0 }
        let catchUpDays = Set(minutesByDay.filter { $0.value > catchUpMinutes }.keys)
        let kept = unique.filter { !catchUpDays.contains($0.day) }
        return (kept, inYear.count - kept.count, inYear.count - unique.count, catchUpDays)
    }

    /// Distinct movies and series, episode viewings and minutes (unknown runtimes counted apart).
    /// - Parameter viewings: The viewings to count.
    /// - Returns: The totals.
    static func period(_ viewings: [ReviewViewing]) -> PeriodStats {
        var stats = PeriodStats()
        stats.movies = Set(viewings.filter { !$0.isEpisode }.map(\.titleID)).count
        stats.series = Set(viewings.filter(\.isEpisode).map(\.titleID)).count
        stats.episodes = viewings.filter(\.isEpisode).count
        stats.minutes = viewings.reduce(0) { $0 + ($1.minutes ?? 0) }
        stats.unknownRuntime = viewings.filter { $0.minutes == nil }.count
        return stats
    }

    // MARK: Records

    /// The day with the most minutes; ties: more viewings, then the earlier day.
    /// - Parameters:
    ///   - viewings: The kept viewings of the year.
    ///   - titleByID: The watched titles.
    /// - Returns: The record day, or nil without viewings.
    static func recordDay(_ viewings: [ReviewViewing], titleByID: [UUID: TitleRow]) -> ReviewDay? {
        let byDay = Dictionary(grouping: viewings, by: \.day)
        let best = byDay.map { day, list in (day: day, list: list, minutes: list.reduce(0) { $0 + ($1.minutes ?? 0) }) }
            .min { ($1.minutes, $1.list.count, $0.day) < ($0.minutes, $0.list.count, $1.day) }
        guard let best else { return nil }
        let perTitle = Dictionary(grouping: best.list, by: \.titleID).compactMap { titleID, list -> (title: TitleRow, count: Int, minutes: Int)? in
            guard let title = titleByID[titleID] else { return nil }
            return (title, list.count, list.reduce(0) { $0 + ($1.minutes ?? 0) })
        }.sorted { ($0.count, $0.minutes, $1.title.name) > ($1.count, $1.minutes, $0.title.name) }
        guard let main = perTitle.first else { return nil }
        return ReviewDay(date: best.day, minutes: best.minutes, episodes: best.list.filter(\.isEpisode).count,
                         movies: best.list.filter { !$0.isEpisode }.count, main: reviewTitle(main.title), mainCount: main.count,
                         others: perTitle.dropFirst().map(\.title.name))
    }

    /// The longest run of consecutive days, from 2 days on; ties: the earlier run.
    /// - Parameter days: The days with viewings.
    /// - Returns: The run, or nil when no two days follow each other.
    static func streak(_ days: Set<String>) -> ReviewStreak? {
        var best: ReviewStreak?
        for start in days.sorted() where !days.contains(CalendarDay.adding(days: -1, to: start)) {
            var end = start, length = 1
            while days.contains(CalendarDay.adding(days: 1, to: end)) {
                end = CalendarDay.adding(days: 1, to: end)
                length += 1
            }
            if length >= 2, length > (best?.days ?? 0) { best = ReviewStreak(days: length, from: start, to: end) }
        }
        return best
    }

    /// The review's view of a title.
    /// - Parameter title: The title row.
    /// - Returns: Link target, name and poster.
    static func reviewTitle(_ title: TitleRow) -> ReviewTitle {
        ReviewTitle(tmdbID: title.tmdbID, kind: title.kind, name: title.name, posterPath: title.posterPath)
    }

    // MARK: Loading

    /// A dated watch with its episode's runtime, position and air date.
    struct DatedWatch: Sendable {
        let titleID: UUID
        let episodeID: UUID?
        let day: String
        let service: StreamingService?
        /// The episode's own runtime (nil or 0 = unknown); nil for movies.
        let episodeRuntime: Int?
        let season: Int?
        let number: Int?
        let airDate: String?
    }

    /// A watch as the review counts it; minutes follow `StatsService.stats` (episode runtime, else the series' runtime).
    /// - Parameters:
    ///   - watch: The dated watch.
    ///   - title: Its title, nil when missing.
    /// - Returns: The viewing, or nil for a missing title or a series watch without an episode.
    static func viewing(_ watch: DatedWatch, title: TitleRow?) -> ReviewViewing? {
        guard let title else { return nil }
        let titleRuntime = (title.runtime ?? 0) > 0 ? title.runtime : nil
        let minutes: Int?
        if watch.episodeID != nil {
            minutes = (watch.episodeRuntime ?? 0) > 0 ? watch.episodeRuntime : titleRuntime
        } else if title.kind == .movie {
            minutes = titleRuntime
        } else {
            return nil
        }
        return ReviewViewing(titleID: watch.titleID, episodeID: watch.episodeID, day: watch.day, minutes: minutes,
                             season: watch.season, number: watch.number, airDate: watch.airDate, service: watch.service)
    }

    /// All dated watches of the user (every year: earlier years decide rewatches and new series).
    /// - Parameter userID: The user.
    /// - Returns: One entry per dated watch, in no particular order.
    /// - Throws: Database errors.
    private func datedWatches(userID: UUID) async throws -> [DatedWatch] {
        guard let sql = db as? any SQLDatabase else {
            let watches = try await Watch.query(on: db).filter(\.$user.$id == userID).filter(\.$watchedOn != nil).all()
            let episodeIDs = Array(Set(watches.compactMap { $0.$episode.id }))
            let episodes = episodeIDs.isEmpty ? [] : try await Episode.query(on: db).filter(\.$id ~~ episodeIDs).all()
            let episodeByID = Dictionary(episodes.compactMap { episode in episode.id.map { ($0, episode) } }, uniquingKeysWith: { a, _ in a })
            return watches.compactMap { watch in
                guard let day = watch.watchedOn else { return nil }
                let episode = watch.$episode.id.flatMap { episodeByID[$0] }
                return DatedWatch(titleID: watch.$title.id, episodeID: watch.$episode.id, day: day, service: watch.streamingService,
                                  episodeRuntime: episode?.runtime, season: episode?.season, number: episode?.number,
                                  airDate: episode?.airDate)
            }
        }
        /// The raw SQL row: watch columns plus the joined episode columns.
        struct Row: Decodable {
            let title_id: UUID
            let episode_id: UUID?
            let watched_on: String
            let service: String?
            let runtime: Int?
            let season_number: Int?
            let episode_number: Int?
            let air_date: String?
        }
        return try await sql.select()
            .column(SQLColumn("title_id", table: "w"), as: "title_id")
            .column(SQLColumn("episode_id", table: "w"), as: "episode_id")
            .column(SQLColumn("watched_on", table: "w"), as: "watched_on")
            .column(SQLColumn("service", table: "w"), as: "service")
            .column(SQLColumn("runtime", table: "e"), as: "runtime")
            .column(SQLColumn("season_number", table: "e"), as: "season_number")
            .column(SQLColumn("episode_number", table: "e"), as: "episode_number")
            .column(SQLColumn("air_date", table: "e"), as: "air_date")
            .from(SQLAlias(SQLIdentifier(Watch.schema), as: SQLIdentifier("w")))
            .join(SQLAlias(SQLIdentifier(Episode.schema), as: SQLIdentifier("e")), method: SQLJoinMethod.left,
                  on: SQLColumn("id", table: "e"), .equal, SQLColumn("episode_id", table: "w"))
            .where(SQLColumn("user_id", table: "w"), .equal, SQLBind(userID))
            .where(SQLColumn("watched_on", table: "w"), .isNot, SQLLiteral.null)
            .all(decoding: Row.self).map { row in
                DatedWatch(titleID: row.title_id, episodeID: row.episode_id, day: row.watched_on,
                           service: row.service.flatMap(StreamingService.init(rawValue:)), episodeRuntime: row.runtime,
                           season: row.season_number, number: row.episode_number, airDate: row.air_date)
            }
    }
}
