import Foundation

/// A lightweight, value-type snapshot of an episode, used by the progress calculations and view models.
struct EpisodeInfo: Sendable, Equatable {
    let id: UUID
    let season: Int
    let number: Int
    let name: String
    let airDate: String?
    var overview: String?
    /// Minutes; nil or 0 = unknown.
    var runtime: Int?

    /// Creates an episode snapshot from its parts.
    /// - Parameters:
    ///   - id: The episode's ID.
    ///   - season: The season number (0 = specials).
    ///   - number: The episode number within the season.
    ///   - name: The episode name.
    ///   - airDate: The air date (`YYYY-MM-DD`), or nil when unknown.
    ///   - overview: The TMDB overview, if loaded.
    ///   - runtime: The runtime in minutes, if known.
    init(id: UUID, season: Int, number: Int, name: String, airDate: String?, overview: String? = nil, runtime: Int? = nil) {
        self.id = id
        self.season = season
        self.number = number
        self.name = name
        self.airDate = airDate
        self.overview = overview
        self.runtime = runtime
    }

    /// Creates a snapshot of a stored episode.
    /// - Parameter episode: A saved episode (its ID must be set).
    init(_ episode: Episode) {
        self.init(id: episode.id!, season: episode.season, number: episode.number, name: episode.name, airDate: episode.airDate,
                  overview: episode.overview, runtime: episode.runtime)
    }

    /// The episode code, e.g. `S01E05`.
    var code: String { String(format: "S%02dE%02d", season, number) }

    /// Whether the episode has aired by `today`; episodes without an air date count as not aired.
    /// - Parameter today: The current day (`YYYY-MM-DD`, see `AppConfig.today()`).
    /// - Returns: True when the air date is on or before `today`.
    func isAired(today: String) -> Bool {
        guard let airDate else { return false }
        return airDate <= today
    }
}

/// When an episode was watched, as far as known; later viewings compare greater.
struct ViewingMoment: Sendable, Comparable {
    /// The day watched. An undated watch entered by hand counts on the day it was entered, an undated import before all.
    let day: String
    /// The order within a day: when a watch was entered by hand. Imports follow the file order, which says nothing.
    let recordedAt: Date

    /// Creates the moment of a watch.
    /// - Parameters:
    ///   - watchedOn: The day watched (`YYYY-MM-DD`), or nil for an undated watch.
    ///   - createdAt: When the watch was recorded.
    ///   - origin: Whether the watch was entered by hand or imported.
    init(watchedOn: String?, createdAt: Date?, origin: WatchOrigin) {
        let entered = origin == .import ? nil : createdAt
        day = watchedOn ?? entered.map { CalendarDay.today(now: $0) } ?? ""
        recordedAt = entered ?? .distantPast
    }

    /// Creates the moment of a stored watch.
    /// - Parameter watch: The watch.
    init(_ watch: Watch) {
        self.init(watchedOn: watch.watchedOn, createdAt: watch.createdAt, origin: watch.watchOrigin)
    }

    static func < (a: ViewingMoment, b: ViewingMoment) -> Bool { (a.day, a.recordedAt) < (b.day, b.recordedAt) }
}

/// The current round of a series, see ``currentRound(in:viewings:today:)``.
struct WatchRound: Sendable, Equatable {
    /// IDs of the episodes watched in this round.
    let watched: Set<UUID>
    /// The regular episode watched last in this round; nil when there is none.
    let last: UUID?
}

/// The episodes watched in the current round: those watched more often than the aired regular episode watched least.
///
/// While an aired regular episode is still unwatched that is every watched episode (the first round). Once all of them
/// are watched, watching some again („Erneut gesehen“) starts a new round, and only those count, so the series is
/// continued like one watched for the first time. Empty when every round is complete.
///
/// `last` goes by the viewing that brought an episode into the round, so watching one of them again does not change it.
/// - Parameters:
///   - episodes: All episodes of the series, in any order.
///   - viewings: The user's viewings per episode ID, in any order; missing = unwatched.
///   - today: The current day (`YYYY-MM-DD`).
/// - Returns: The round, to pass to ``nextEpisode(in:round:today:)``.
func currentRound(in episodes: [EpisodeInfo], viewings: [UUID: [ViewingMoment]], today: String) -> WatchRound {
    let regular = episodes.filter { $0.season >= 1 }
    let completed = regular.filter { $0.isAired(today: today) }.map { viewings[$0.id]?.count ?? 0 }.min() ?? 0
    let entered = viewings.filter { $0.value.count > completed }.mapValues { $0.sorted()[completed] }
    let last = regular.filter { entered[$0.id] != nil }.max { a, b in
        let (x, y) = (entered[a.id]!, entered[b.id]!)
        return x == y ? (a.season, a.number) < (b.season, b.number) : x < y
    }
    return WatchRound(watched: Set(entered.keys), last: last?.id)
}

/// The first aired, unwatched regular episode after the regular episode watched last
/// (specials and gaps before that episode are ignored). Nil = nothing watched or caught up.
///
/// The last one, not the highest one: who starts season 10 after season 11 continues in season 10.
/// - Parameters:
///   - episodes: All episodes of the series, in any order.
///   - round: The episodes watched in the current round.
///   - today: The current day (`YYYY-MM-DD`).
/// - Returns: The next episode to watch, or nil.
func nextEpisode(in episodes: [EpisodeInfo], round: WatchRound, today: String) -> EpisodeInfo? {
    let regular = episodes.filter { $0.season >= 1 }.sorted { ($0.season, $0.number) < ($1.season, $1.number) }
    guard let last = regular.firstIndex(where: { $0.id == round.last }) else { return nil }
    return regular[(last + 1)...].first { !round.watched.contains($0.id) && $0.isAired(today: today) }
}

/// Aired, unwatched regular episodes from `next` onwards (including `next`).
/// - Parameters:
///   - episodes: All episodes of the series, in any order.
///   - next: The first episode to count, usually the result of ``nextEpisode(in:round:today:)``.
///   - watched: IDs of the episodes the user has watched.
///   - today: The current day (`YYYY-MM-DD`).
/// - Returns: The number of episodes still to watch.
func remainingAiredCount(in episodes: [EpisodeInfo], from next: EpisodeInfo, watched: Set<UUID>, today: String) -> Int {
    episodes.filter { e in
        e.season >= 1 && (e.season, e.number) >= (next.season, next.number) && !watched.contains(e.id) && e.isAired(today: today)
    }.count
}
