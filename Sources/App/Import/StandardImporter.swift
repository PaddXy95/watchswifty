import Fluent
import Foundation
import Vapor

/// Matches standard import entries to TMDB titles and records their viewings, rating and comment
/// (spec `2026-11-19-standard-import-design.md` §3–§4).
struct StandardImporter {
    let db: any Database
    let tmdb: any TMDBClient
    let today: String
    /// The requesting user when they have no TMDB token: cached titles they do not use stay closed, as everywhere
    /// (security audit F14). nil for the worker, which always runs with the user's token.
    var tokenlessUser: UUID? = nil

    /// Matches a pending entry to a TMDB title and records it, or saves it for review or as not found.
    ///
    /// IDs first (with a plausibility check), then title and year; unclear entries go to review.
    ///
    /// A plausible ID hit is recorded; an implausible one goes to review together with the search results. Does
    /// nothing when the entry no longer exists.
    /// - Parameter entry: A pending entry.
    /// - Throws: `TMDBError` from TMDB calls, or a database error.
    func resolve(_ entry: ImportEntry) async throws {
        // A new upload may have replaced the list while the worker held this entry.
        guard let id = entry.id, try await ImportEntry.find(id, on: db) != nil else { return }
        let kind = entry.titleKind
        var idHit: TMDBSearchResult?
        if let hint = entry.tmdbHint {
            idHit = try await lookup(kind: kind, tmdbID: hint)
        }
        if idHit == nil, let imdbID = entry.imdbID {
            let found = try await tmdb.find(imdbID: imdbID)
            switch kind {
            case .movie:
                idHit = found.movies.first
            case .tv:
                if let series = found.series.first {
                    idHit = series
                } else if let showID = found.episodeShowIDs.first {
                    idHit = try await lookup(kind: .tv, tmdbID: showID)
                }
            }
        }
        if let idHit, plausibleIDMatch(title: entry.title, year: entry.year, found: idHit) {
            try await record(entry, tmdbID: idHit.id)
            return
        }
        let results = try await tmdb.search(entry.title, kind: kind)
        if let idHit {
            try await save(entry, status: .review, candidates: Array(([idHit] + results.filter { $0.id != idHit.id }).prefix(5)))
            return
        }
        switch chooseTitle(query: entry.title, year: entry.year, results: results) {
        case .match(let result):
            try await record(entry, tmdbID: result.id)
        case .review(let candidates):
            try await save(entry, status: .review, candidates: candidates)
        case .notFound:
            try await save(entry, status: .notFound, candidates: [])
        }
    }

    /// Search with the user's own words in the entry's kind: always shows the hits for picking.
    ///
    /// - Parameters:
    ///   - entry: The entry to search for.
    ///   - query: The user's search words.
    /// - Throws: `TMDBError` from the search, or a database error.
    func search(_ entry: ImportEntry, query: String) async throws {
        let results = try await tmdb.search(query, kind: entry.titleKind)
        try await save(entry, status: results.isEmpty ? .notFound : .review, candidates: Array(results.prefix(8)))
    }

    /// Records the entry for the given title. Viewings already known (same movie/episode on the same day ±1, or any
    /// viewing of it for an undated row) are not added again; episodes the catalog lacks are counted as missing, after
    /// one refresh of a series that was cached before.
    ///
    /// Viewings are saved as manual watches (a future or invalid date is stored as undated); new viewings unhide the
    /// title and may end a „Später ansehen“ (watch later) entry, the rating replaces the old one and the comment is
    /// appended when new. Nothing is written when a new upload replaced the entry meanwhile.
    ///
    /// Entries of a WatchSwifty export (`extras` set) follow spec `2026-12-25-data-export-design.md` §4 instead: repeated
    /// viewings are kept (`newViewings(planned:existing:)`) with their time of entry, and lists and season comments are
    /// taken over.
    /// - Parameters:
    ///   - entry: The entry to record.
    ///   - tmdbID: The TMDB ID of the chosen title (in the entry's kind).
    /// - Throws: `TMDBError` from fetching or refreshing the title, or a database error.
    func record(_ entry: ImportEntry, tmdbID: Int) async throws {
        let catalog = CatalogService(db: db, tmdb: tmdb, tokenlessUser: tokenlessUser)
        let kind = entry.titleKind
        let wasCached = try await cachedTitle(kind: kind, tmdbID: tmdbID) != nil
        let title = try await catalog.title(kind: kind, tmdbID: tmdbID)
        let titleID = try title.requireID()
        let userID = entry.$user.id
        let planned = entry.watchList
        let extras = entry.extrasValue

        var episodeIDs: [String: UUID] = [:]
        if kind == .tv {
            /// Lookup key of an episode by season and number.
            func key(_ season: Int, _ number: Int) -> String { "\(season)#\(number)" }
            /// Maps the title's cached episodes by season and number to their IDs.
            func index() async throws -> [String: UUID] {
                var ids: [String: UUID] = [:]
                for episode in try await catalog.episodes(of: titleID) where ids[key(episode.season, episode.number)] == nil {
                    ids[key(episode.season, episode.number)] = try episode.requireID()
                }
                return ids
            }
            episodeIDs = try await index()
            let lacking = planned.contains { watch in
                guard let season = watch.season, let number = watch.episode else { return false }
                return episodeIDs[key(season, number)] == nil
            }
            if lacking && wasCached {
                try await catalog.refresh(title)
                episodeIDs = try await index()
            }
        }

        // All writes in one transaction, after checking that a new upload has not replaced the list meanwhile
        // (TMDB calls above can take seconds).
        let today = today
        let entryID = try entry.requireID()
        let episodeByKey = episodeIDs
        try await db.transaction { db in
            // Write first: a SQLite transaction that starts by reading fails with „database is locked“ instead of waiting
            // when another connection (the upload's own request) writes at the same time.
            try await ImportEntry.query(on: db).filter(\.$id == entryID).set(\.$error, to: nil).update()
            guard try await ImportEntry.find(entryID, on: db) != nil else { return }
            // Before `userTitle` creates the library entry: whether the user knows the title already.
            let existing = try await Watch.query(on: db).filter(\.$user.$id == userID).filter(\.$title.$id == titleID).all()
            let known = try await UserTitle.query(on: db).filter(\.$user.$id == userID).filter(\.$title.$id == titleID).first()
            let isNew = known == nil && existing.isEmpty
            // Undated viewings entered by hand count on the day of entry, as everywhere (`ViewingMoment`).
            let seenBefore = existing.map { ViewingMoment($0).day }
            let userTitle = try await WatchService(db: db, today: { today }).userTitle(userID: userID, titleID: titleID)

            var viewings: [PlannedViewing] = []
            var missing = 0
            for (position, watch) in planned.enumerated() {
                var episodeID: UUID?
                if kind == .tv {
                    guard let season = watch.season, let number = watch.episode, let id = episodeByKey["\(season)#\(number)"] else {
                        missing += 1
                        continue
                    }
                    episodeID = id
                }
                let day = watch.day.flatMap { CalendarDay.isValid($0) && $0 <= today ? $0 : nil }
                viewings.append(PlannedViewing(key: ViewingKey(episodeID: episodeID, day: day), source: watch, position: position))
            }
            let fresh = extras == nil
                ? Self.unknownViewings(viewings, existing: existing)
                : newViewings(planned: viewings.map(\.key), existing: existing.map { ViewingKey(episodeID: $0.$episode.id, day: $0.watchedOn) })
                    .map { viewings[$0] }
            for viewing in fresh {
                let new = Watch(userID: userID, titleID: titleID, episodeID: viewing.key.episodeID, watchedOn: viewing.key.day,
                                service: viewing.source.service, origin: .manual)
                try await new.save(on: db)
                if extras != nil, let recordedAt = viewing.recordedAt {
                    new.createdAt = recordedAt   // Fluent sets it on create, so it takes a second save
                    try await new.save(on: db)
                }
            }
            // Imported history only ends a „Später ansehen“ entry when dated on or after the day of adding.
            if !fresh.isEmpty {
                try await WatchLaterService(db: db).removeAfterWatch(userID: userID, titleID: titleID,
                                                                     day: fresh.compactMap(\.key.day).max(), origin: .import)
            }

            if !fresh.isEmpty { userTitle.hidden = false }
            if let rating = entry.rating { userTitle.rating = rating }
            if let comment = entry.comment { userTitle.comment = Self.merged(userTitle.comment, with: comment) }
            if let extras, kind == .tv, isNew, extras.hidden { userTitle.hidden = true }
            try await userTitle.save(on: db)
            if let extras {
                let lastSeen = (seenBefore + fresh.compactMap(\.key.day)).max()
                try await Self.apply(extras, userID: userID, title: title, lastSeen: lastSeen, today: today, on: db)
            }

            entry.status = ImportEntryStatus.imported.rawValue
            entry.tmdbID = tmdbID
            entry.missingEpisodes = missing
            entry.addedWatches = fresh.count
            entry.setCandidates([])
            entry.error = nil
            try await entry.save(on: db)
        }
    }

    /// A viewing of the file whose episode is known.
    private struct PlannedViewing {
        let key: ViewingKey
        let source: ImportWatch
        /// Position among the title's viewings in the file.
        let position: Int

        /// The time of entry to store: as in the file, else the start of the day watched (in file order within a day),
        /// else nil for the time of the import.
        var recordedAt: Date? {
            source.recordedAt ?? key.day.flatMap(CalendarDay.date)?.addingTimeInterval(TimeInterval(position))
        }
    }

    /// The CSV rule: a viewing is new unless the same movie/episode was seen within ±1 day or, for an undated one, at
    /// all; viewings of the file count as well, so repeated undated rows give one viewing.
    /// - Parameters:
    ///   - viewings: The viewings of the file.
    ///   - existing: The user's viewings of the title.
    /// - Returns: The viewings to add.
    private static func unknownViewings(_ viewings: [PlannedViewing], existing: [Watch]) -> [PlannedViewing] {
        var known = existing.map { ViewingKey(episodeID: $0.$episode.id, day: $0.watchedOn) }
        return viewings.filter { viewing in
            let isKnown = known.contains { other in
                guard other.episodeID == viewing.key.episodeID else { return false }
                guard let day = viewing.key.day else { return true }
                return other.day.map { abs(CalendarDay.daysBetween($0, day)) <= 1 } ?? false
            }
            if !isKnown { known.append(viewing.key) }
            return !isKnown
        }
    }

    /// Adds an imported comment to the stored one: appended after a blank line unless already contained or too long.
    /// - Parameters:
    ///   - current: The stored comment.
    ///   - comment: The comment of the file.
    /// - Returns: The comment to store.
    private static func merged(_ current: String?, with comment: String) -> String {
        guard let current, !current.isEmpty else { return comment }
        guard !current.contains(comment) else { return current }
        let merged = current + "\n\n" + comment
        return merged.count <= WatchService.maxCommentLength ? merged : current
    }

    /// Takes over the lists and season comments of a WatchSwifty export; only adds, never removes.
    ///
    /// Following starts now, so episodes announced earlier are not reported. The title goes on „Später ansehen“ (watch
    /// later) with the day of the file unless it is listed already or was watched on a later day; its offers are fetched by
    /// the next daily pass, which records them as known.
    /// - Parameters:
    ///   - extras: The extras of the entry.
    ///   - userID: The user.
    ///   - title: The matched title.
    ///   - lastSeen: The newest day the user watched the title, dated viewings of the file included.
    ///   - today: Today as `YYYY-MM-DD`.
    ///   - db: The transaction.
    /// - Throws: `TrackingError` or a database error.
    private static func apply(_ extras: ImportExtras, userID: UUID, title: Title, lastSeen: String?, today: String,
                              on db: any Database) async throws {
        let titleID = try title.requireID()
        if title.titleKind == .tv {
            let tracking = WatchService(db: db, today: { today })
            if extras.following { try await tracking.setFollowed(userID: userID, titleID: titleID, followed: true) }
            if !extras.seasonComments.isEmpty {
                var stored = try await tracking.seasonComments(userID: userID, titleID: titleID)
                for note in extras.seasonComments {
                    let comment = merged(stored[note.season], with: note.comment)
                    guard comment != stored[note.season] else { continue }
                    stored[note.season] = comment
                    try await tracking.setSeasonComment(userID: userID, titleID: titleID, season: note.season, comment: comment)
                }
            }
        }
        if let since = extras.watchLaterSince.map({ min($0, today) }), (lastSeen ?? "") <= since,
           try await !WatchLaterService(db: db).contains(userID: userID, titleID: titleID), let day = CalendarDay.date(since) {
            // Noon UTC, so the day shown is the same in (almost) every time zone.
            try await WatchLaterEntry(userID: userID, titleID: titleID, addedAt: day.addingTimeInterval(12 * 3600), addedOn: since)
                .create(on: db)
        }
    }

    /// Saves a review or not-found result and clears the entry's error.
    /// - Parameters:
    ///   - entry: The entry.
    ///   - status: The new status.
    ///   - candidates: The candidates to show (empty clears them).
    /// - Throws: A database error.
    private func save(_ entry: ImportEntry, status: ImportEntryStatus, candidates: [TMDBSearchResult]) async throws {
        entry.status = status.rawValue
        entry.setCandidates(candidates)
        entry.error = nil
        try await entry.save(on: db)
    }

    /// The cached title for a TMDB ID, if any.
    /// - Parameters:
    ///   - kind: Series or movie.
    ///   - tmdbID: The TMDB ID.
    /// - Returns: The cached title, or nil.
    /// - Throws: A database error.
    private func cachedTitle(kind: TitleKind, tmdbID: Int) async throws -> Title? {
        try await Title.query(on: db).filter(\.$kind == kind.rawValue).filter(\.$tmdbID == tmdbID).first()
    }

    /// The title behind an ID from the file (cache first); nil when TMDB does not know it.
    ///
    /// - Parameters:
    ///   - kind: Series or movie.
    ///   - tmdbID: The TMDB ID from the file.
    /// - Returns: The title as a search result, or nil.
    /// - Throws: `TMDBError` other than `notFound`, or a database error.
    private func lookup(kind: TitleKind, tmdbID: Int) async throws -> TMDBSearchResult? {
        if let cached = try await cachedTitle(kind: kind, tmdbID: tmdbID) {
            return TMDBSearchResult(id: tmdbID, kind: kind, name: cached.name, originalName: cached.originalName,
                                    year: cached.year, posterPath: cached.posterPath)
        }
        do {
            switch kind {
            case .movie:
                let movie = try await tmdb.movie(id: tmdbID)
                return TMDBSearchResult(id: movie.id, kind: .movie, name: movie.name, originalName: movie.originalName,
                                        year: movie.year, posterPath: movie.posterPath)
            case .tv:
                let series = try await tmdb.series(id: tmdbID)
                return TMDBSearchResult(id: series.id, kind: .tv, name: series.name, originalName: series.originalName,
                                        year: series.year, posterPath: series.posterPath)
            }
        } catch TMDBError.notFound {
            return nil
        }
    }
}

/// Resolves pending import entries in the background, one user after another with that user's token.
actor ImportWorker {
    private let db: any Database
    private let provider: TMDBProvider
    private let cipher: TokenCipher
    private let logger: Logger
    private let today: @Sendable () -> String
    private let enabled: Bool
    private var running = false
    private var rerun = false

    /// Creates the worker; passes only start via `kick()` when `enabled` is true.
    /// - Parameters:
    ///   - db: The database.
    ///   - provider: Builds a TMDB client from a user's token.
    ///   - cipher: Opens the users' encrypted TMDB tokens.
    ///   - logger: Logger for pass summaries and stops.
    ///   - today: The current day (`AppConfig.today()`), so viewings are never dated in the future.
    ///   - enabled: Whether `kick()` starts passes; `processAll()` works regardless.
    init(db: any Database, provider: TMDBProvider, cipher: TokenCipher, logger: Logger,
         today: @escaping @Sendable () -> String, enabled: Bool) {
        self.db = db
        self.provider = provider
        self.cipher = cipher
        self.logger = logger
        self.today = today
        self.enabled = enabled
    }

    /// Starts a pass in the background (no-op when disabled).
    func kick() {
        guard enabled else { return }
        Task {
            do { _ = try await self.processAll() } catch { logger.error(.loc("Standard-Import fehlgeschlagen: \(error)", "Standard import failed: \(error)")) }
        }
    }

    /// One pass over all pending entries; returns how many were resolved. A call during a pass schedules another pass.
    ///
    /// A user without a TMDB token gets the error on every entry. Any error is stored on its entry; a TMDB error for
    /// which `stopsPass(_:)` is true also ends the user's pass (the rest stays pending), otherwise the next entry follows.
    /// - Returns: The number of resolved entries (0 when another pass was running).
    /// - Throws: A database error.
    func processAll() async throws -> Int {
        if running {
            rerun = true
            return 0
        }
        running = true
        defer { running = false }
        var resolved = 0
        repeat {
            rerun = false
            let pending = try await ImportEntry.query(on: db).filter(\.$status == ImportEntryStatus.pending.rawValue)
                .sort(\.$position).all()
            for (userID, entries) in Dictionary(grouping: pending, by: { $0.$user.id }) {
                guard let token = cipher.open(try await User.find(userID, on: db)?.tmdbToken) else {
                    for entry in entries {
                        entry.error = TMDBError.missingToken.description
                        try await entry.save(on: db)
                    }
                    continue
                }
                let importer = StandardImporter(db: db, tmdb: provider.make(token), today: today())
                for entry in entries.sorted(by: { $0.position < $1.position }) {
                    do {
                        try await importer.resolve(entry)
                        resolved += 1
                    } catch let error as TMDBError {
                        entry.error = error.description
                        try await entry.save(on: db)
                        // Token, rate limit or TMDB down: the rest would fail too. Anything else concerns this entry
                        // only, which must not keep the user's other entries waiting.
                        guard Self.stopsPass(error) else { continue }
                        logger.warning(.loc("Standard-Import: TMDB-Fehler, Rest folgt beim nächsten Versuch: \(error)",
                                           "Standard import: TMDB error, the rest follows on the next try: \(error)"))
                        break
                    } catch {
                        entry.error = loc("Fehler: \(error)", "Error: \(error)")
                        try await entry.save(on: db)
                    }
                }
            }
        } while rerun
        if resolved > 0 { logger.info(.loc("Standard-Import: \(resolved) Titel verarbeitet", "Standard import: \(countLabel(resolved, "title", "titles")) processed")) }
        return resolved
    }
}

extension ImportWorker {
    /// Whether a TMDB error makes the rest of a user's entries fail too (token, rate limit, network, server error).
    /// - Parameter error: The error of one entry.
    /// - Returns: true when the user's remaining entries should wait for the next pass.
    static func stopsPass(_ error: TMDBError) -> Bool {
        switch error {
        case .missingToken, .unauthorized, .rateLimited, .network: true
        case .http(let code): code >= 500
        case .notFound, .invalidResponse: false
        }
    }
}

extension Application {
    /// Storage key of the app-wide `ImportWorker`.
    private struct ImportWorkerKey: StorageKey { typealias Value = ImportWorker }

    /// The app-wide standard import worker; reading it before it is set traps.
    var importWorker: ImportWorker {
        get {
            guard let worker = storage[ImportWorkerKey.self] else { fatalError("Import worker not configured") }
            return worker
        }
        set { storage[ImportWorkerKey.self] = newValue }
    }
}

/// Resumes entries left pending by a restart.
struct ImportWorkerLifecycle: LifecycleHandler {
    /// Kicks the import worker once the application has booted.
    func didBootAsync(_ application: Application) async throws {
        await application.importWorker.kick()
    }
}
