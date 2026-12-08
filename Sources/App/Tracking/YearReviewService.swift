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
    /// Minutes per month, January first (12 entries).
    var months = Array(repeating: 0, count: 12)
    /// Minutes per weekday, Monday first (7 entries).
    var weekdays = Array(repeating: 0, count: 7)
    var recordDay: ReviewDay? = nil
    /// Longest run of consecutive days with viewings, from 2 days on.
    var streak: ReviewStreak? = nil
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
        review.excludedDays = current.excludedDays
        let days = Set(kept.map(\.day))
        review.activeDays = days.count
        for viewing in kept {
            let minutes = viewing.minutes ?? 0
            if let month = Int(viewing.day.dropFirst(5).prefix(2)), (1...12).contains(month) { review.months[month - 1] += minutes }
            if let weekday = CalendarDay.weekday(viewing.day) { review.weekdays[weekday] += minutes }
        }
        review.recordDay = Self.recordDay(kept, titleByID: titleByID)
        review.streak = Self.streak(days)
        return review
    }

    // MARK: Filter and totals

    /// Same-day duplicates removed and catch-up days dropped, for one year.
    /// - Parameters:
    ///   - viewings: All dated viewings of the user.
    ///   - year: The year to keep.
    /// - Returns: The kept viewings, the number of viewings of the year left out and the number of catch-up days.
    static func filtered(_ viewings: [ReviewViewing], year: Int) -> (kept: [ReviewViewing], excludedViewings: Int, excludedDays: Int) {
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
        return (kept, inYear.count - kept.count, catchUpDays.count)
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
