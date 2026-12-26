@testable import App
import NIOConcurrencyHelpers
import Vapor

/// In-memory TMDB used by tests. Every call is logged in `calls`.
final class FakeTMDBClient: TMDBClient, @unchecked Sendable {
    struct State {
        var searchResults: [String: [TMDBSearchResult]] = [:]   // "tv:query", "movie:query", "multi:query"
        var seriesByID: [Int: TMDBSeries] = [:]
        var seasons: [String: [TMDBEpisode]] = [:]              // "seriesID/season"
        var moviesByID: [Int: TMDBMovie] = [:]
        var imdbIDs: [Int: String] = [:]
        var finds: [String: TMDBFindResult] = [:]
        var watchProviders: [String: TMDBWatchProviders] = [:]  // "tv:1"
        var providerLists: [String: [TMDBProviderInfo]] = [:]   // "movie:DE"
        var regions: [TMDBRegion] = []
        var callFailures: [String: TMDBError] = [:]
        var callHooks: [String: @Sendable () async throws -> Void] = [:]
        var failure: TMDBError?
        var genericFailure = false
        var delay: Duration?
        var calls: [String] = []
        var catalogLanguage: String?
    }

    let state = NIOLockedValueBox(State())

    var calls: [String] { state.withLockedValue { $0.calls } }
    var failure: TMDBError? {
        get { state.withLockedValue { $0.failure } }
        set { state.withLockedValue { $0.failure = newValue } }
    }

    /// Language of the answers as the real client reports it; nil = unknown. Set it before `withTestApp`.
    var catalogLanguage: String? {
        get { state.withLockedValue { $0.catalogLanguage } }
        set { state.withLockedValue { $0.catalogLanguage = newValue } }
    }

    /// Makes every call wait this long (to observe a run while it is going).
    var delay: Duration? {
        get { state.withLockedValue { $0.delay } }
        set { state.withLockedValue { $0.delay = newValue } }
    }

    struct Boom: Error {}

    /// Makes every call throw a non-TMDB error (e.g. a database or decoding problem).
    var genericFailure: Bool {
        get { state.withLockedValue { $0.genericFailure } }
        set { state.withLockedValue { $0.genericFailure = newValue } }
    }

    func setSearch(_ kind: String, _ query: String, _ results: [TMDBSearchResult]) {
        state.withLockedValue { $0.searchResults["\(kind):\(query)"] = results }
    }

    /// Registers a series with seasons; `episodes[n]` are the episode names of season n.
    func addSeries(_ series: TMDBSeries, episodes: [Int: [String]], airDate: String = "2020-01-01") {
        state.withLockedValue { s in
            s.seriesByID[series.id] = series
            for (season, names) in episodes {
                s.seasons["\(series.id)/\(season)"] = names.enumerated().map { index, name in
                    TMDBEpisode(id: series.id * 10_000 + season * 100 + index + 1, season: season, number: index + 1, name: name, airDate: airDate)
                }
            }
        }
    }

    func setSeason(seriesID: Int, number: Int, _ episodes: [TMDBEpisode]) {
        state.withLockedValue { $0.seasons["\(seriesID)/\(number)"] = episodes }
    }

    func setIMDbID(seriesID: Int, _ imdbID: String) {
        state.withLockedValue { $0.imdbIDs[seriesID] = imdbID }
    }

    func seriesIMDbID(id: Int) async throws -> String? {
        try await record("external_ids:\(id)")
        return state.withLockedValue { $0.imdbIDs[id] }
    }

    /// Makes only this call (as recorded in `calls`, e.g. "search:movie:X") fail.
    func fail(_ call: String, with error: TMDBError) {
        state.withLockedValue { $0.callFailures[call] = error }
    }

    /// Ends `fail(_:with:)` for this call.
    func succeed(_ call: String) {
        state.withLockedValue { $0.callFailures[call] = nil }
    }

    /// Runs `hook` when this call is made, before it answers (to change the database mid-operation).
    func onCall(_ call: String, _ hook: @escaping @Sendable () async throws -> Void) {
        state.withLockedValue { $0.callHooks[call] = hook }
    }

    func setFind(_ imdbID: String, _ result: TMDBFindResult) {
        state.withLockedValue { $0.finds[imdbID] = result }
    }

    func find(imdbID: String) async throws -> TMDBFindResult {
        try await record("find:\(imdbID)")
        return state.withLockedValue { $0.finds[imdbID] } ?? TMDBFindResult()
    }

    func setWatchProviders(kind: TitleKind, id: Int, _ providers: TMDBWatchProviders) {
        state.withLockedValue { $0.watchProviders["\(kind.rawValue):\(id)"] = providers }
    }

    func setProviders(kind: TitleKind, region: String, _ providers: [TMDBProviderInfo]) {
        state.withLockedValue { $0.providerLists["\(kind.rawValue):\(region)"] = providers }
    }

    func setRegions(_ regions: [TMDBRegion]) {
        state.withLockedValue { $0.regions = regions }
    }

    func watchProviders(kind: TitleKind, id: Int) async throws -> TMDBWatchProviders {
        try await record("watch_providers:\(kind.rawValue):\(id)")
        return state.withLockedValue { $0.watchProviders["\(kind.rawValue):\(id)"] } ?? TMDBWatchProviders()
    }

    func providers(kind: TitleKind, region: String) async throws -> [TMDBProviderInfo] {
        try await record("providers:\(kind.rawValue):\(region)")
        return state.withLockedValue { $0.providerLists["\(kind.rawValue):\(region)"] } ?? []
    }

    func providerRegions() async throws -> [TMDBRegion] {
        try await record("regions")
        return state.withLockedValue { $0.regions }
    }

    func addMovie(_ movie: TMDBMovie) {
        state.withLockedValue { $0.moviesByID[movie.id] = movie }
    }

    private func record(_ call: String) async throws {
        let (failure, generic, delay, hook) = state.withLockedValue { s -> (TMDBError?, Bool, Duration?, (@Sendable () async throws -> Void)?) in
            s.calls.append(call)
            return (s.failure ?? s.callFailures[call], s.genericFailure, s.delay, s.callHooks[call])
        }
        if let hook { try await hook() }
        if let delay { try await Task.sleep(for: delay) }
        if generic { throw Boom() }
        if let failure { throw failure }
    }

    func validate() async throws {
        try await record("validate")
    }

    func search(_ query: String, kind: TitleKind) async throws -> [TMDBSearchResult] {
        try await record("search:\(kind.rawValue):\(query)")
        return state.withLockedValue { $0.searchResults["\(kind.rawValue):\(query)"] ?? [] }
    }

    func searchMulti(_ query: String) async throws -> [TMDBSearchResult] {
        try await record("multi:\(query)")
        return state.withLockedValue { $0.searchResults["multi:\(query)"] ?? [] }
    }

    func series(id: Int) async throws -> TMDBSeries {
        try await record("series:\(id)")
        guard let series = state.withLockedValue({ $0.seriesByID[id] }) else { throw TMDBError.notFound }
        return series
    }

    func season(seriesID: Int, number: Int) async throws -> [TMDBEpisode] {
        try await record("season:\(seriesID)/\(number)")
        guard let episodes = state.withLockedValue({ $0.seasons["\(seriesID)/\(number)"] }) else { throw TMDBError.notFound }
        return episodes
    }

    func movie(id: Int) async throws -> TMDBMovie {
        try await record("movie:\(id)")
        guard let movie = state.withLockedValue({ $0.moviesByID[id] }) else { throw TMDBError.notFound }
        return movie
    }
}
