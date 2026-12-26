@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

/// What the server log says about automatic actions (spec 2026-12-25-log-automatic-actions-design.md).
@Suite("ActivityLog")
struct ActivityLogTests {
    /// Runs `test` with an app whose log is recorded.
    func withLog(tmdb: FakeTMDBClient = FakeTMDBClient(), mail: FakeMailSender = FakeMailSender(),
                 _ test: (Application, LogRecorder) async throws -> Void) async throws {
        try await withTestApp(tmdb: tmdb, mail: mail) { app in
            let log = LogRecorder()
            app.logger = log.logger
            try await test(app, log)
        }
    }

    @Test func newTitlesAreLogged() async throws {
        let tmdb = FakeTMDBClient()
        tmdb.addSeries(RefreshSeed.series(1), episodes: [1: ["Pilot", "Zwei"]])
        tmdb.addMovie(RefreshSeed.movie(2))
        try await withLog(tmdb: tmdb) { app, log in
            let catalog = CatalogService(db: app.db, tmdb: tmdb)
            _ = try await catalog.title(kind: .tv, tmdbID: 1)
            _ = try await catalog.title(kind: .movie, tmdbID: 2)
            _ = try await catalog.title(kind: .movie, tmdbID: 2)   // cached: nothing happens
            #expect(log.infos == ["TMDB: Serie „Serie 1“ neu aufgenommen, 2 Folgen", "TMDB: Film „Film 2“ neu aufgenommen"])
        }
    }

    @Test func refreshLogsNewEpisodes() async throws {
        let tmdb = FakeTMDBClient()
        tmdb.addMovie(RefreshSeed.movie(2))
        try await withLog(tmdb: tmdb) { app, log in
            let catalog = CatalogService(db: app.db, tmdb: tmdb)
            tmdb.addSeries(RefreshSeed.series(1), episodes: [1: ["A"]])
            let series = try await catalog.title(kind: .tv, tmdbID: 1)
            let movie = try await seedMovie(app, tmdbID: 2)
            let before = log.infos.count
            try await catalog.refresh(series)
            tmdb.addSeries(RefreshSeed.series(1), episodes: [1: ["A", "B"]])
            try await catalog.refresh(series)
            tmdb.addSeries(RefreshSeed.series(1), episodes: [1: ["A", "B", "C", "D"]])
            try await catalog.refresh(series)
            try await catalog.refresh(movie)
            #expect(Array(log.infos.dropFirst(before)) == [
                "TMDB: Serie „Serie 1“ aktualisiert", "TMDB: Serie „Serie 1“ aktualisiert, 1 neue Folge",
                "TMDB: Serie „Serie 1“ aktualisiert, 2 neue Folgen", "TMDB: Film „Film 2“ aktualisiert",
            ])
        }
    }

    @Test func failedRefreshIsNotLoggedAsDone() async throws {
        let tmdb = FakeTMDBClient()
        tmdb.failure = .network("offline")
        try await withLog(tmdb: tmdb) { app, log in
            let movie = try await seedMovie(app, tmdbID: 2)
            await #expect(throws: TMDBError.self) { try await CatalogService(db: app.db, tmdb: tmdb).refresh(movie) }
            #expect(log.infos.isEmpty)
        }
    }

    @Test func cacheMaintenanceNamesDeletedAndClearedTitles() async throws {
        try await withLog { app, log in
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let user = try await createUser(app, "anna", tmdbToken: nil)
            let unused = try await seedSeries(app, tmdbID: 1, name: "Lost", seasons: [1: 1])
            let kept = try await seedMovie(app, tmdbID: 2, name: "Heat")
            kept.overview = "Text"
            for title in [unused, kept] {
                title.refreshedAt = now.addingTimeInterval(-181 * 86_400)
                try await title.save(on: app.db)
            }
            try await RefreshSeed.watch(app, user, kept)
            _ = await maintainCatalog(db: app.db, provider: app.tmdbProvider, cipher: app.tokenCipher, logger: app.logger, now: now)
            #expect(Set(log.infos) == ["TMDB-Cache: Serie „Lost“ gelöscht (von niemandem mehr genutzt)",
                                       "TMDB-Cache: Texte von „Heat“ geleert (180 Tage nicht aktualisiert)"])
        }
    }

    @Test func importsLogUserAndCountsButNoTitles() async throws {
        try await withLog { app, log in
            let userID = try await createUser(app, "anna").requireID()
            let service = ImportService(db: app.db)
            _ = try await service.ingest(text: "Title,Date\n\"A\",\"11/7/26\"\n\"B\",\"11/7/26\"\n", filename: "geheim.csv", userID: userID)
            _ = try await service.ingest(text: "Title,Date\n\"A\",\"11/7/26\"\n\"C\",\"11/7/26\"\n", filename: "geheim.csv", userID: userID)
            _ = try await ImportEntryService(db: app.db).upload(userID: userID, text: "type,title\nmovie,Heat\n")
            #expect(log.infos == [
                "Netflix-Import von anna: 2 Zeilen, 2 neu, 0 bekannt, 0 übersprungen",
                "Netflix-Import von anna: 2 Zeilen, 1 neu, 1 bekannt, 0 übersprungen",
                "Standard-Import von anna: 1 Titel, 0 Zeilen übersprungen",
            ])
        }
    }

    @Test func libraryReloadLogsItsResult() async throws {
        let tmdb = FakeTMDBClient()
        tmdb.addMovie(RefreshSeed.movie(1))   // movie 2 unknown to TMDB → failed
        try await withLog(tmdb: tmdb) { app, log in
            let user = try await createUser(app, "anna")
            try await RefreshSeed.watch(app, user, try await seedMovie(app, tmdbID: 1))
            try await RefreshSeed.watch(app, user, try await seedMovie(app, tmdbID: 2))
            let userID = try user.requireID()
            let worker = LibraryRefreshWorker(db: app.db, provider: app.tmdbProvider, logger: app.logger, matching: app.matchingWorker)
            _ = try await worker.start(userID: userID, token: "test-token")
            await worker.wait(userID: userID)
            #expect(log.infos.last == "Alle Daten neu laden für anna: 2 von 2 Titeln, 1 fehlgeschlagen")

            tmdb.failure = .unauthorized
            _ = try await worker.start(userID: userID, token: "test-token")
            await worker.wait(userID: userID)
            #expect(log.infos.last == "Alle Daten neu laden für anna: 0 von 2 Titeln, 0 fehlgeschlagen, abgebrochen")
        }
    }

    @Test func dailyPassLogsStartNotificationsAndEnd() async throws {
        try await withLog { app, log in
            try await configureMail(app)
            try await NotificationPassTests().seedPat(app)
            await runDailyPass(app, now: NoticeFixture.t2)
            #expect(log.infos.first == "Täglicher Durchgang gestartet")
            #expect(log.infos.contains("Benachrichtigung an pat verschickt"))
            #expect(log.infos.last?.hasPrefix("Täglicher Durchgang beendet (") == true)
        }
    }

    @Test func cancelledDailyPassIsLoggedAsSuch() async throws {
        try await withLog { app, log in
            let task = Task {
                while !Task.isCancelled { await Task.yield() }
                await runDailyPass(app, now: NoticeFixture.t2)
            }
            task.cancel()
            await task.value
            #expect(log.infos.last == "Täglicher Durchgang abgebrochen")
        }
    }

    @Test func deviceNoticeIsLogged() async throws {
        try await withLog { app, log in
            try await configureMail(app)
            let pat = try await notifyUser(app, "pat", email: "pat@x.de")
            await app.deviceNotice.handle(userID: try pat.requireID(), deviceName: "iPhone")
            #expect(log.infos == ["Geräte-Hinweis an pat verschickt"])
        }
    }

    @Test func englishLog() async throws {
        let tmdb = FakeTMDBClient()
        tmdb.addSeries(RefreshSeed.series(1), episodes: [1: ["A"]])
        tmdb.addSeries(RefreshSeed.series(2), episodes: [1: (1...26).map { "E\($0)" }])
        try await withTestApp(config: .testingEnglish, tmdb: tmdb) { app in
            let log = LogRecorder()
            app.logger = log.logger
            let catalog = CatalogService(db: app.db, tmdb: tmdb)
            let first = try await catalog.title(kind: .tv, tmdbID: 1)
            _ = try await catalog.title(kind: .tv, tmdbID: 2)
            tmdb.addSeries(RefreshSeed.series(1), episodes: [1: ["A", "B"]])
            try await catalog.refresh(first)
            let userID = try await createUser(app, "anna").requireID()
            let rows = { (range: ClosedRange<Int>) in "Title,Date\n" + range.map { "\"T\($0)\",\"11/7/26\"\n" }.joined() }
            _ = try await ImportService(db: app.db).ingest(text: rows(1...90), filename: "x.csv", userID: userID)
            _ = try await ImportService(db: app.db).ingest(text: rows(1...120), filename: "x.csv", userID: userID)
            #expect(log.infos == [
                "TMDB: series “Serie 1” added, 1 episode", "TMDB: series “Serie 2” added, 26 episodes",
                "TMDB: series “Serie 1” updated, 1 new episode",
                "Netflix import by anna: 90 rows, 90 new, 0 known, 0 skipped", "Netflix import by anna: 120 rows, 30 new, 90 known, 0 skipped",
            ])
            await runDailyPass(app, now: NoticeFixture.t2)
            #expect(log.infos.contains("Daily run started"))
            #expect(log.infos.last?.hasPrefix("Daily run finished (") == true)
        }
    }

    @Test func durationsAreShort() {
        #expect(shortDuration(.milliseconds(400)) == "0 s")
        #expect(shortDuration(.seconds(59)) == "59 s")
        #expect(shortDuration(.seconds(200)) == "3 min")
    }
}
