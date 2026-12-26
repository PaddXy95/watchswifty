@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

/// Requests every page of an English server with English data: whatever German is left on one comes from the app.
@Suite("EnglishPages")
struct EnglishPagesTests {
    static let authorizePath = "/api/auth/authorize?redirect_uri=dev.patmei.watchswifty:/auth&state=xyz&code_challenge="
        + pkceChallenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk-verifier-1234567890") + "&code_challenge_method=S256&device_name=iPhone"

    static let userPages = [
        "/", "/?all=1", "/watch-later", "/library", "/library?filter=hidden", "/history", "/history?q=matrix", "/stats", "/stats?year=2026",
        "/stats/rueckblick?year=2026", "/search", "/search/results?q=dark", "/search/results?q=nothing", "/tv/1", "/tv/1/availability",
        "/movie/2", "/movie/2/availability", "/import", "/import/progress", "/import/standard", "/import/standard/status", "/account", "/account?open=streaming", "/account?open=notifications",
        "/account/tmdb-refresh", "/account/streaming/providers?region=DE", "/admin/system", "/admin/users", "/api", authorizePath,
    ]
    static let signedOutPages = ["/login", "/login?next=/stats", "/forgot-password", "/reset-password?token=x", authorizePath]

    /// Requests the pages and reports every German word with its page.
    func sweep(_ app: Application, _ paths: [String], _ headers: HTTPHeaders) async throws {
        for path in paths {
            try await app.testing().test(.GET, path, headers: headers) { res async in
                #expect(res.status.code < 400 || path.hasPrefix("/reset-password"), "\(path): \(res.status)")
                let text = readableText(of: res.body.string)
                let words = germanWords(in: text)
                #expect(words.isEmpty, "\(path): \(words)")
            }
        }
    }

    static func tmdb() -> FakeTMDBClient {
        let tmdb = FakeTMDBClient()
        tmdb.catalogLanguage = "en"
        tmdb.setRegions([TMDBRegion(code: "DE", name: "Germany"), TMDBRegion(code: "US", name: "United States of America")])
        for region in ["DE", "US"] {
            tmdb.setProviders(kind: .movie, region: region, [TMDBProviderInfo(providerID: 8, name: "Netflix", logoPath: nil, displayPriority: 1)])
        }
        let hits = [TMDBSearchResult(id: 1, kind: .tv, name: "Dark", originalName: nil, year: 2017, posterPath: nil),
                    TMDBSearchResult(id: 7, kind: .movie, name: "Dark City", originalName: "Dark City", year: 1998, posterPath: nil)]
        tmdb.setSearch("multi", "dark", hits)
        return tmdb
    }

    static func config() -> AppConfig {
        var config = AppConfig.testingOIDC
        config.tmdbLanguage = "en-US"
        return config
    }

    /// Fills the account of `user` with something in every state the pages know.
    func seed(_ app: Application, _ user: User) async throws {
        user.watchRegion = "US"
        try await user.save(on: app.db)
        let userID = try user.requireID(), db = app.db
        let dark = try await seedSeries(app, tmdbID: 1, name: "Dark", seasons: [0: 2, 1: 4, 2: 3], unaired: ["2x3"], noAirDate: ["2x2"],
                                        airDates: ["1x4": "2026-11-05", "2x1": "2026-11-09"], runtime: 50, genres: "drama,crime")
        let bosch = try await seedSeries(app, tmdbID: 3, name: "Bosch", seasons: [1: 2], status: "Ended", runtime: 45, genres: "crime")
        let gone = try await seedSeries(app, tmdbID: 4, name: "Lost", seasons: [1: 2], runtime: 45, genres: "drama")
        let matrix = try await seedMovie(app, tmdbID: 2, name: "Matrix", runtime: 136, genres: "action")
        let heat = try await seedMovie(app, tmdbID: 5, name: "Heat")
        for title in [dark, bosch, gone, matrix, heat] {
            title.overview = ""
            try await title.save(on: db)
            for episode in try await Episode.query(on: db).filter(\.$title.$id == title.requireID()).all() {
                episode.name = episode.number == 2 ? "" : "Secrets \(episode.season)-\(episode.number)"
                episode.overview = "They meet."
                try await episode.save(on: db)
            }
        }
        for (title, season, number, day) in [(dark, 1, 1, "2025-03-01"), (dark, 1, 1, "2026-01-02"), (dark, 1, 2, "2026-01-02"), (dark, 0, 1, "2026-01-03"),
                                             (bosch, 1, 1, "2026-03-01"), (bosch, 1, 2, "2026-03-01"), (gone, 1, 1, "2026-05-01")] {
            try await Watch(userID: userID, titleID: title.requireID(), episodeID: try await episode(app, title, season, number).requireID(),
                            watchedOn: day, service: .netflix, origin: .manual).save(on: db)
        }
        for day in ["2024-12-24", "2026-02-01"] {
            try await Watch(userID: userID, titleID: matrix.requireID(), episodeID: nil, watchedOn: day, service: nil, origin: .manual).save(on: db)
        }
        for (title, rating, hidden) in [(dark, 9, false), (matrix, 10, false), (bosch, 4, false), (gone, 2, true)] {
            let entry = UserTitle(userID: userID, titleID: try title.requireID())
            entry.rating = rating
            entry.hidden = hidden
            entry.comment = "Great."
            try await entry.save(on: db)
        }
        try await SeasonNote(userID: userID, titleID: dark.requireID(), season: 1, comment: "Best season.").save(on: db)
        try await NoticeFixture.follow(app, user, dark, at: Date(timeIntervalSince1970: 1_700_000_000))
        try await NoticeFixture.prefs(app, user, announced: true, soon: true, today: true)

        try await UserStreamingService(userID: userID, providerID: 8).save(on: db)
        for title in [heat, dark] {
            let id = try title.requireID()
            try await WatchLaterEntry(userID: userID, titleID: id, addedAt: .now, addedOn: "2026-11-01", baselined: true).save(on: db)
            try await TitleAvailability(titleID: id, fetchedAt: .now, regions: ["DE", "US"], tmdbLink: nil).save(on: db)
        }
        for (index, kind) in [OfferKind.flatrate, .free, .ads, .rent, .buy].enumerated() {
            try await TitleProvider(titleID: heat.requireID(), region: "US", offer: TMDBOffer(
                providerID: 8 + index, name: "Service \(index)", logoPath: nil, displayPriority: index, kind: kind)).save(on: db)
        }

        // Netflix: one row to review, one not matched, one ignored.
        _ = try await ImportService(db: db).ingest(
            text: "Title,Date\n\"Dark: Season 1: Nowhere\",\"11/7/26\"\n\"Heat\",\"11/6/26\"\n\"Bosch: Season 1: Away\",\"11/5/26\"\n",
            filename: "NetflixViewingHistory.csv", userID: userID)
        let states: [(MappingStatus, RowStatus, Title?)] = [(.auto, .unmatched, dark), (.review, .pending, nil), (.ignored, .ignored, nil)]
        for (row, state) in zip(try await NetflixRow.query(on: db).sort(\.$watchedOn, .descending).all(), states) {
            let mapping = NetflixMapping(userID: userID, netflixName: row.showName ?? row.rawTitle, kind: row.showName == nil ? .movie : .tv)
            mapping.status = state.0.rawValue
            mapping.$title.id = state.2?.id
            if state.0 == .review {
                mapping.candidateResults = [TMDBSearchResult(id: 5, kind: .movie, name: "Heat", originalName: nil, year: 1995, posterPath: nil)]
            }
            try await mapping.save(on: db)
            row.$mapping.id = try mapping.requireID()
            row.status = state.1.rawValue
            try await row.save(on: db)
        }

        // Standard import: one entry per state.
        for (index, status) in [ImportEntryStatus.pending, .imported, .review, .notFound, .skipped].enumerated() {
            let draft = ImportDraft(kind: index.isMultiple(of: 2) ? .movie : .tv, title: "Entry \(index)", year: 2000, tmdbHint: nil, imdbID: nil,
                                    watches: [ImportWatch(season: nil, episode: nil, day: "2026-11-01", service: nil)], rating: 7, comment: "Fine.")
            let entry = ImportEntry(userID: userID, position: index, draft: draft)
            entry.status = status.rawValue
            entry.missingEpisodes = status == .imported ? 2 : 0
            entry.addedWatches = status == .imported ? 3 : 0
            if status == .imported { entry.tmdbID = 1 }
            try await entry.save(on: db)
        }
        _ = try await apiToken(app, user)
    }

    /// Runs `test` on an English server with mail, webhook and OIDC set up.
    func withServer(_ test: (Application) async throws -> Void) async throws {
        try await withTestApp(config: Self.config(), tmdb: Self.tmdb(), oidc: FakeOIDCProvider()) { app in
            try await AppLanguage.$override.withValue(nil) {
                try await configureMail(app)
                _ = try await app.notificationSettings.save(dailyRunTime: "07:00", webhookURL: "https://knot.example.org/hook")
                try await test(app)
            }
        }
    }

    @Test func pagesWithDataAreEnglish() async throws {
        try await withServer { app in
            let user = try await createUser(app, "anna", isAdmin: true, tmdbToken: try app.tokenCipher.seal("tok"))
            user.email = try app.tokenCipher.seal("anna@example.org")
            try await user.save(on: app.db)
            try await seed(app, user)
            _ = try await createUser(app, "ben", tmdbToken: nil)
            let headers = try await login(app, "anna")
            let row = try #require(try await NetflixRow.query(on: app.db).filter(\.$status == RowStatus.unmatched.rawValue).first()?.id)
            let mapping = try #require(try await NetflixMapping.query(on: app.db).filter(\.$status == MappingStatus.review.rawValue).first()?.id)
            try await sweep(app, Self.userPages + ["/import/rows/\(row)/options", "/import/mappings/\(mapping)/search?q=dark"], headers)
        }
    }

    @Test func pagesOfAnEmptyAccountAreEnglish() async throws {
        try await withServer { app in
            _ = try await createUser(app, "anna", isAdmin: true, tmdbToken: nil)
            let cached = Set(["/tv/1", "/tv/1/availability", "/movie/2", "/movie/2/availability", "/search/results?q=dark", "/search/results?q=nothing",
                              "/account/streaming/providers?region=DE"])
            try await sweep(app, Self.userPages.filter { !cached.contains($0) }, try await login(app, "anna"))
        }
    }

    @Test func signedOutPagesAreEnglish() async throws {
        let oidc = FakeOIDCProvider()
        try await withTestApp(config: Self.config(), oidc: oidc) { app in
            try await AppLanguage.$override.withValue(nil) {
                try await configureMail(app)
                try await sweep(app, Self.signedOutPages, [:])
                let page = try await newAccountPage(app, oidc)
                #expect(page.status == .ok)
                #expect(germanWords(in: readableText(of: page.body)).isEmpty, "new account: \(germanWords(in: readableText(of: page.body)))")
            }
        }
    }
}
