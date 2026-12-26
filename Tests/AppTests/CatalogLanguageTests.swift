@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

/// Titles loaded in another language than the server's current one (spec 2026-12-25-english-ui-design.md §5).
@Suite("CatalogLanguage")
struct CatalogLanguageTests {
    static let day: TimeInterval = 86_400

    /// TMDB answering in English: series 1 (“Dark EN”) and movies 2 and 3 (“Movie 2”, “Movie 3”).
    func english() -> FakeTMDBClient {
        let tmdb = FakeTMDBClient()
        tmdb.catalogLanguage = "en"
        tmdb.addSeries(TMDBSeries(id: 1, name: "Dark EN", originalName: nil, year: 2017, posterPath: nil, status: "Returning Series",
                                  seasonNumbers: [1], overview: "New.", genreIDs: [18]), episodes: [1: ["Secrets"]])
        for id in [2, 3] {
            tmdb.addMovie(TMDBMovie(id: id, name: "Movie \(id)", originalName: nil, year: 1999, posterPath: nil, overview: "New.", runtime: 90))
        }
        return tmdb
    }

    /// Marks a cached title as completely loaded in `language`, `age` ago.
    @discardableResult
    func loaded(_ app: Application, _ title: Title, _ language: String?, age: TimeInterval = day) async throws -> Title {
        title.language = language
        title.overview = "Alt."
        title.runtime = 50
        title.genres = "drama"
        title.refreshedAt = Date().addingTimeInterval(-age)
        try await title.save(on: app.db)
        for episode in try await Episode.query(on: app.db).filter(\.$title.$id == title.requireID()).all() {
            episode.overview = ""
            try await episode.save(on: app.db)
        }
        return title
    }

    func watch(_ app: Application, _ user: User, _ title: Title) async throws {
        try await RefreshSeed.watch(app, user, title)
    }

    func tokenUser(_ app: Application, _ name: String = "anna") async throws -> User {
        try await createUser(app, name, tmdbToken: try app.tokenCipher.seal("tok"))
    }

    func maintain(_ app: Application, limit: Int = 200) async -> MaintenanceResult {
        await maintainCatalog(db: app.db, provider: app.tmdbProvider, cipher: app.tokenCipher, logger: app.logger, refreshLimit: limit)
    }

    func language(_ app: Application, _ title: Title) async throws -> String? {
        try await Title.find(title.requireID(), on: app.db)?.language
    }

    @Test(arguments: [("en-US", "en"), ("de_AT", "de"), ("FR", "fr")])
    func liveClientUsesTheFirstSubtag(tag: String, expected: String) async throws {
        try await withTestApp { app in
            #expect(LiveTMDBClient(client: app.client, token: "t", language: tag, limiter: RateLimiter()).catalogLanguage == expected)
        }
    }

    @Test func refreshStoresTheLanguage() async throws {
        let tmdb = english()
        try await withTestApp(tmdb: tmdb) { app in
            let catalog = CatalogService(db: app.db, tmdb: tmdb)
            let series = try await catalog.title(kind: .tv, tmdbID: 1), movie = try await catalog.title(kind: .movie, tmdbID: 2)
            #expect(try await language(app, series) == "en")
            #expect(try await language(app, movie) == "en")
            tmdb.catalogLanguage = nil
            try await catalog.refresh(movie)
            #expect(try await language(app, movie) == "en")
        }
    }

    @Test(arguments: [("de", true), ("en", false), (nil, false)])
    func openingATitleReloadsIt(stored: String?, reloads: Bool) async throws {
        let tmdb = english()
        try await withTestApp(config: .testingEnglish, tmdb: tmdb) { app in
            _ = try await tokenUser(app)
            try await loaded(app, try await seedSeries(app, tmdbID: 1, name: "Dark DE", seasons: [1: 1]), stored)
            try await app.testing().test(.GET, "/tv/1", headers: try await login(app, "anna")) { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("Dark EN") == reloads)
            }
            #expect(tmdb.calls.contains("series:1") == reloads)
        }
    }

    @Test func withoutTokenTheOldTitleStays() async throws {
        let tmdb = english()
        try await withTestApp(config: .testingEnglish, tmdb: tmdb) { app in
            let log = LogRecorder()
            app.logger = log.logger
            let user = try await createUser(app, "anna", tmdbToken: nil)
            let title = try await loaded(app, try await seedSeries(app, tmdbID: 1, name: "Dark DE", seasons: [1: 1]), "de")
            try await watch(app, user, title)
            try await app.testing().test(.GET, "/tv/1", headers: try await login(app, "anna")) { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("Dark DE"))
            }
            #expect(tmdb.calls.isEmpty)
            #expect(log.warnings.isEmpty)
        }
    }

    @Test func dailyPassReloadsUsedTitles() async throws {
        let tmdb = english()
        try await withTestApp(tmdb: tmdb) { app in
            let user = try await tokenUser(app)
            let used = try await loaded(app, try await seedMovie(app, tmdbID: 2), "de")
            let unused = try await loaded(app, try await seedMovie(app, tmdbID: 3), "de")
            try await watch(app, user, used)
            #expect(await maintain(app) == MaintenanceResult(refreshed: 1))
            #expect(try await language(app, used) == "en")
            #expect(try await language(app, unused) == "de")
            #expect(await maintain(app) == MaintenanceResult())
        }
    }

    @Test func expiredTitlesComeFirst() async throws {
        let tmdb = english()
        try await withTestApp(tmdb: tmdb) { app in
            let user = try await tokenUser(app)
            let other = try await loaded(app, try await seedMovie(app, tmdbID: 2), "de")
            let expired = try await loaded(app, try await seedMovie(app, tmdbID: 3), "en", age: 61 * Self.day)
            try await watch(app, user, other)
            try await watch(app, user, expired)
            #expect(await maintain(app, limit: 1) == MaintenanceResult(refreshed: 1))
            #expect(try await Title.find(expired.requireID(), on: app.db)?.name == "Movie 3")
            #expect(try await language(app, other) == "de")
        }
    }

    @Test func failedTitlesStayDue() async throws {
        let tmdb = english()
        tmdb.fail("movie:3", with: .http(500))
        try await withTestApp(tmdb: tmdb) { app in
            let user = try await tokenUser(app)
            for id in [2, 3] { try await watch(app, user, try await loaded(app, try await seedMovie(app, tmdbID: id), "de")) }
            let count = { try await titlesInOtherLanguage(userID: user.requireID(), current: "en", on: app.db) }
            #expect(try await count() == 2)
            #expect(await maintain(app) == MaintenanceResult(refreshed: 1))
            #expect(try await count() == 1)
            tmdb.succeed("movie:3")
            #expect(await maintain(app) == MaintenanceResult(refreshed: 1))
            #expect(try await count() == 0)
        }
    }

    /// While TMDB is down, a pass must not try the whole catalog, only as many titles as it may load.
    @Test func failedAttemptsCountTowardsTheLimit() async throws {
        let tmdb = english()
        tmdb.failure = .http(503)
        try await withTestApp(tmdb: tmdb) { app in
            let user = try await tokenUser(app)
            for id in 10..<15 { try await watch(app, user, try await loaded(app, try await seedMovie(app, tmdbID: id), "de")) }
            #expect(await maintain(app, limit: 2) == MaintenanceResult())
            #expect(tmdb.calls.count == 2)
        }
    }

    /// A revoked token is tried once per pass and uses up none of the attempts of the other users' titles.
    @Test func rejectedTokenDoesNotUseUpTheLimit() async throws {
        let good = english(), revoked = english()
        revoked.failure = .unauthorized
        try await withTestApp { app in
            let log = LogRecorder()
            app.logger = log.logger
            app.tmdbProvider = TMDBProvider(catalogLanguage: "en") { $0 == "revoked" ? revoked : good }
            let anna = try await createUser(app, "anna", tmdbToken: try app.tokenCipher.seal("revoked"))
            let ben = try await tokenUser(app, "ben")
            for id in 10..<15 {
                try await watch(app, anna, try await loaded(app, try await seedMovie(app, tmdbID: id), "de", age: 5 * Self.day))
            }
            let bens = try await loaded(app, try await seedMovie(app, tmdbID: 2), "de")
            try await watch(app, ben, bens)
            #expect(await maintain(app, limit: 1) == MaintenanceResult(refreshed: 1))
            #expect(try await language(app, bens) == "en")
            #expect(revoked.calls.count == 1)
            #expect(log.warnings.count == 1)
        }
    }

    @Test func hintCountsWhatTheButtonLoads() async throws {
        let tmdb = english()
        try await withTestApp(config: .testingEnglish, tmdb: tmdb) { app in
            let user = try await tokenUser(app)
            try await watch(app, user, try await loaded(app, try await seedMovie(app, tmdbID: 2), "de"))
            let later = try await loaded(app, try await seedMovie(app, tmdbID: 3), "de")
            try await WatchLaterEntry(userID: user.requireID(), titleID: later.requireID(), addedAt: .now, addedOn: "2026-11-01").save(on: app.db)
            let headers = try await login(app, "anna")
            try await app.testing().test(.GET, "/account", headers: headers) { res async in
                #expect(res.body.string.contains("1 title is still in another language."))
            }
            try await app.testing().test(.POST, "/account/tmdb-refresh", headers: headers) { res async in #expect(res.status == .ok) }
            await app.libraryRefresh.wait(userID: try user.requireID())
            try await app.testing().test(.GET, "/account/tmdb-refresh", headers: headers) { res async in
                #expect(res.body.string.contains("Done: 1 title reloaded"))
                #expect(!res.body.string.contains("another language"))
            }
        }
    }

    @Test func germanServerWithGermanTitlesShowsNoHint() async throws {
        let tmdb = FakeTMDBClient()
        tmdb.catalogLanguage = "de"
        try await withTestApp(tmdb: tmdb) { app in
            let user = try await tokenUser(app)
            try await watch(app, user, try await loaded(app, try await seedMovie(app, tmdbID: 2), "de"))
            try await app.testing().test(.GET, "/account", headers: try await login(app, "anna")) { res async in
                #expect(res.body.string.contains("Alle Daten von TMDB neu laden"))
                #expect(!res.body.string.contains("anderen Sprache"))
            }
        }
    }

    @Test func reloadCausesNoNotices() async throws {
        let tmdb = english()
        try await withTestApp(tmdb: tmdb) { app in
            let user = try await tokenUser(app)
            let show = try await loaded(app, try await seedSeries(app, tmdbID: 1, seasons: [1: 1], noAirDate: ["1x1"]), "de")
            try await NoticeFixture.follow(app, user, show)
            try await NoticeFixture.prefs(app, user, announced: true, soon: true, today: true)
            #expect(await maintain(app) == MaintenanceResult(refreshed: 1))
            #expect(try await episode(app, show, 1, 1).name == "Secrets")
            #expect(try await NoticeFixture.due(app, user).isEmpty)
        }
    }
}
