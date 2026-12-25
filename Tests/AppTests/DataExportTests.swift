@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite("DataExport")
struct DataExportTests {
    static let today = "2026-11-07"

    func export(_ app: Application, _ user: User) async throws -> ExportFile {
        try await DataExportService(db: app.db, today: Self.today).export(userID: user.requireID())
    }

    func text(_ file: ExportFile) throws -> String {
        String(decoding: try file.encoded(), as: UTF8.self)
    }

    /// Saves a watch recorded at the given time (Fluent sets `created_at` itself on create).
    @discardableResult
    static func watch(_ app: Application, _ user: User, _ title: Title, _ episode: Episode? = nil, day: String? = nil,
                      service: StreamingService? = nil, origin: WatchOrigin = .manual, recordedAt: String) async throws -> Watch {
        let watch = Watch(userID: try user.requireID(), titleID: try title.requireID(), episodeID: try episode?.requireID(),
                          watchedOn: day, service: service, origin: origin)
        try await watch.save(on: app.db)
        watch.createdAt = try #require(ExportTime.date(recordedAt))
        try await watch.save(on: app.db)
        return watch
    }

    @Test func exportsEverythingAUserTracks() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "anna")
            let userID = try user.requireID()
            let series = try await seedSeries(app, tmdbID: 95396, name: "Severance", seasons: [1: 3])
            series.year = 2022
            series.imdbID = "tt11280740"
            try await series.save(on: app.db)
            let movie = try await seedMovie(app, tmdbID: 438631, name: "Dune")
            movie.year = 2021
            try await movie.save(on: app.db)
            let service = WatchService(db: app.db, today: { Self.today })
            try await service.setRating(userID: userID, titleID: series.requireID(), rating: 9)
            try await service.setComment(userID: userID, titleID: series.requireID(), comment: "Großartig")
            try await service.setFollowed(userID: userID, titleID: series.requireID(), followed: true)
            try await service.setSeasonComment(userID: userID, titleID: series.requireID(), season: 1, comment: "Starkes Finale")
            let third = try await episode(app, series, 1, 3)
            try await Self.watch(app, user, series, third, day: "2024-05-10", service: .appleTV, recordedAt: "2024-05-11T18:30:00Z")
            try await Self.watch(app, user, series, third, recordedAt: "2025-01-02T20:00:00Z")
            try await WatchLaterEntry(userID: userID, titleID: movie.requireID(), addedAt: .now, addedOn: "2026-12-01").save(on: app.db)

            let file = try await export(app, user)
            #expect(file == ExportFile(exportedOn: "2026-11-07", titles: [
                ExportTitle(kind: "movie", title: "Dune", year: 2021, tmdbID: 438631, watchLaterSince: "2026-12-01"),
                ExportTitle(kind: "series", title: "Severance", year: 2022, tmdbID: 95396, imdbID: "tt11280740", rating: 9,
                            comment: "Großartig", following: true,
                            seasonComments: [ExportSeasonComment(season: 1, comment: "Starkes Finale")],
                            watches: [
                                ExportWatch(season: 1, episode: 3, recordedAt: "2025-01-02T20:00:00Z"),
                                ExportWatch(season: 1, episode: 3, watchedOn: "2024-05-10", service: "apple_tv",
                                            recordedAt: "2024-05-11T18:30:00Z"),
                            ]),
            ]))
            #expect(try JSONDecoder().decode(ExportFile.self, from: file.encoded()) == file)
            let json = try text(file)
            for key in ["exported_on", "tmdb_id", "imdb_id", "season_comments", "watched_on", "recorded_at", "watch_later_since"] {
                #expect(json.contains("\"\(key)\":"))
            }
        }
    }

    @Test func leavesOutEmptyFields() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "anna")
            let movie = try await seedMovie(app, tmdbID: 1)
            movie.imdbID = ""
            try await movie.save(on: app.db)
            try await UserTitle(userID: user.requireID(), titleID: movie.requireID()).save(on: app.db)
            #expect(try text(await export(app, user)).contains(#""titles":[{"kind":"movie","title":"Film","tmdb_id":1}]"#))
        }
    }

    @Test func netflixViewingsHaveNoRecordedAt() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "anna")
            let movie = try await seedMovie(app, tmdbID: 1)
            let time = "2025-01-02T20:00:00Z"
            try await Self.watch(app, user, movie, day: "2024-01-01", service: .netflix, origin: .import, recordedAt: time)
            try await Self.watch(app, user, movie, day: "2024-01-02", recordedAt: time)
            try await Self.watch(app, user, movie, origin: .import, recordedAt: time)
            let watches = try #require(try await export(app, user).titles.first?.watches)
            #expect(watches.map(\.watchedOn) == [nil, "2024-01-01", "2024-01-02"])
            #expect(watches.map(\.recordedAt) == [time, nil, time])
        }
    }

    @Test func hiddenAndFollowingOnlyForSeries() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "anna")
            let shown = try await seedSeries(app, tmdbID: 1, name: "A", seasons: [:])
            let hidden = try await seedSeries(app, tmdbID: 2, name: "B", seasons: [:])
            let movie = try await seedMovie(app, tmdbID: 3)
            for title in [shown, hidden, movie] {
                let entry = UserTitle(userID: try user.requireID(), titleID: try title.requireID())
                entry.hidden = title.tmdbID != 1
                entry.followed = title.tmdbID == 3
                try await entry.save(on: app.db)
            }
            let titles = try await export(app, user).titles
            #expect(titles.map(\.tmdbID) == [3, 1, 2])
            #expect(titles.map(\.hidden) == [nil, nil, true])
            #expect(titles.map(\.following) == [nil, nil, nil])
        }
    }

    @Test func emptyAccount() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "anna")
            #expect(try text(await export(app, user))
                == #"{"exported_on":"2026-11-07","format":"watchswifty-export","titles":[],"version":1}"#)
        }
    }

    @Test func onlyOwnData() async throws {
        try await withTestApp { app in
            let anna = try await createUser(app, "anna")
            let ben = try await createUser(app, "ben")
            let series = try await seedSeries(app, tmdbID: 1, seasons: [1: 2])
            let movie = try await seedMovie(app, tmdbID: 2)
            let seriesID = try series.requireID()
            let service = WatchService(db: app.db, today: { Self.today })
            _ = try await service.markEpisode(userID: anna.requireID(), episodeID: episode(app, series, 1, 1).requireID(),
                                              day: "2026-01-01", service: nil)
            _ = try await service.markEpisode(userID: ben.requireID(), episodeID: episode(app, series, 1, 2).requireID(),
                                              day: "2026-02-02", service: nil)
            try await service.setRating(userID: ben.requireID(), titleID: seriesID, rating: 3)
            try await service.setSeasonComment(userID: ben.requireID(), titleID: seriesID, season: 1, comment: "Von Ben")
            try await WatchLaterEntry(userID: ben.requireID(), titleID: movie.requireID(), addedAt: .now, addedOn: Self.today)
                .save(on: app.db)
            let titles = try await export(app, anna).titles
            #expect(titles.count == 1)
            #expect(titles.first?.watches?.map(\.watchedOn) == ["2026-01-01"])
            #expect(titles.first?.rating == nil)
            #expect(titles.first?.seasonComments == nil)
        }
    }

    @Test func noSecretsInFile() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "anna", tmdbToken: "SECRET-token")
            user.email = "SECRET-mail"
            user.webhookKey = "SECRET-key"
            user.passwordHash = "SECRET-hash"
            try await user.save(on: app.db)
            let movie = try await seedMovie(app, tmdbID: 1)
            try await UserTitle(userID: user.requireID(), titleID: movie.requireID()).save(on: app.db)
            let json = try text(await export(app, user))
            #expect(!json.contains("SECRET"))
            #expect(!json.contains("anna"))
        }
    }

    @Test func sorted() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "anna")
            let time = "2025-01-02T20:00:00Z"
            let series = try await seedSeries(app, tmdbID: 9, name: "A", seasons: [1: 2, 2: 1])
            for tmdbID in [5, 4] {
                try await UserTitle(userID: user.requireID(), titleID: seedMovie(app, tmdbID: tmdbID, name: "B").requireID()).save(on: app.db)
            }
            try await UserTitle(userID: user.requireID(), titleID: seedMovie(app, tmdbID: 7, name: "A").requireID()).save(on: app.db)
            for (season, number, day) in [(2, 1, "2024-01-01"), (1, 2, "2024-01-01"), (1, 1, "2024-01-02"), (1, 1, nil)] as [(Int, Int, String?)] {
                try await Self.watch(app, user, series, episode(app, series, season, number), day: day, recordedAt: time)
            }
            let titles = try await export(app, user).titles
            #expect(titles.map(\.tmdbID) == [7, 4, 5, 9])
            #expect(titles.last?.watches?.map { "\($0.season!)x\($0.episode!) \($0.watchedOn ?? "-")" }
                == ["1x1 -", "1x2 2024-01-01", "2x1 2024-01-01", "1x1 2024-01-02"])
        }
    }
}
