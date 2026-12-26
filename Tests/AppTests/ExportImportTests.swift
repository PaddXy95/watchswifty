@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

/// Recording entries of a WatchSwifty export (spec `2026-12-25-data-export-design.md` §4).
@Suite("ExportImport")
struct ExportImportTests {
    static let today = "2026-11-07"

    /// A user with an empty library and the two titles of `StandardImportTests.fake()` in reach.
    struct World {
        let app: Application
        let user: User
        let userID: UUID
        let tmdb: FakeTMDBClient

        var tracking: WatchService { WatchService(db: app.db, today: { ExportImportTests.today }) }

        /// Uploads one title and records it; returns the reloaded entry.
        @discardableResult
        func record(_ kind: TitleKind = .tv, _ watches: [ImportWatch] = [], comment: String? = nil,
                    extras: ImportExtras? = ImportExtras()) async throws -> ImportEntry {
            let service = ImportEntryService(db: app.db)
            let isSeries = kind == .tv
            try await service.replace(userID: userID, drafts: [
                ImportDraft(kind: kind, title: isSeries ? "Severance" : "Dune", year: isSeries ? 2022 : 2021,
                            tmdbHint: isSeries ? 95396 : 438631, imdbID: nil, watches: watches, rating: nil, comment: comment, extras: extras),
            ])
            let entry = try await service.entries(userID: userID)[0]
            try await StandardImporter(db: app.db, tmdb: tmdb, today: ExportImportTests.today).resolve(entry)
            return try #require(try await ImportEntry.find(entry.requireID(), on: app.db))
        }

        /// The cached title, fetched when missing.
        func title(_ kind: TitleKind = .tv) async throws -> Title {
            try await CatalogService(db: app.db, tmdb: tmdb).title(kind: kind, tmdbID: kind == .tv ? 95396 : 438631)
        }

        func watches() async throws -> [Watch] {
            try await Watch.query(on: app.db).filter(\.$user.$id == userID).sort(\.$createdAt).all()
        }

        func library() async throws -> UserTitle? {
            try await UserTitle.query(on: app.db).filter(\.$user.$id == userID).first()
        }

        func later() async throws -> WatchLaterEntry? {
            try await WatchLaterEntry.query(on: app.db).filter(\.$user.$id == userID).first()
        }
    }

    func withWorld(_ body: (World) async throws -> Void) async throws {
        let tmdb = StandardImportTests.fake()
        try await withTestApp(tmdb: tmdb) { app in
            let user = try await createUser(app, "ben")
            try await body(World(app: app, user: user, userID: user.requireID(), tmdb: tmdb))
        }
    }

    /// A viewing of S1E1.
    static func watch(_ day: String? = nil, episode: Int = 1, recordedAt: String? = nil) -> ImportWatch {
        ImportWatch(season: 1, episode: episode, day: day, service: nil, recordedAt: recordedAt.flatMap(ExportTime.date))
    }

    static func movieWatch(_ day: String?) -> ImportWatch {
        ImportWatch(season: nil, episode: nil, day: day, service: nil)
    }

    // MARK: Viewings

    @Test func keepsRepeatedViewings() async throws {
        try await withWorld { (world: World) async throws in
            #expect(try await world.record(.tv, [Self.watch(), Self.watch()]).addedWatches == 2)
            #expect(try await world.watches().count == 2)
            #expect(try await world.record(.tv, [Self.watch(), Self.watch()]).addedWatches == 0)
            #expect(try await world.watches().count == 2)
        }
    }

    @Test func csvStillCollapsesUndated() async throws {
        try await withWorld { (world: World) async throws in
            #expect(try await world.record(.tv, [Self.watch(), Self.watch()], extras: nil).addedWatches == 1)
        }
    }

    @Test func recordedAtBecomesCreatedAt() async throws {
        try await withWorld { (world: World) async throws in
            try await world.record(.tv, [Self.watch(recordedAt: "2023-01-01T12:00:00Z")])
            let watch = try #require(try await world.watches().first)
            #expect(watch.createdAt == ExportTime.date("2023-01-01T12:00:00Z"))
            #expect(watch.watchOrigin == .manual)
        }
    }

    @Test func datedWithoutRecordedAt() async throws {
        try await withWorld { (world: World) async throws in
            try await world.record(.tv, [Self.watch("2024-05-10", episode: 2), Self.watch("2024-05-10", episode: 1)])
            let start = try #require(ExportTime.date("2024-05-10T00:00:00Z"))
            #expect(try await world.watches().map(\.createdAt) == [start, start.addingTimeInterval(1)])
        }
    }

    @Test func undatedWithoutRecordedAt() async throws {
        try await withWorld { (world: World) async throws in
            try await world.record(.tv, [Self.watch()])
            let created = try #require(try await world.watches().first?.createdAt)
            #expect(abs(created.timeIntervalSinceNow) < 60)
        }
    }

    @Test func missingEpisodesAreCounted() async throws {
        try await withWorld { (world: World) async throws in
            let entry = try await world.record(.tv, [Self.watch(episode: 1), Self.watch(episode: 99)])
            #expect(entry.addedWatches == 1)
            #expect(entry.missingEpisodes == 1)
        }
    }

    // MARK: Lists

    @Test func followingStartsNow() async throws {
        try await withWorld { (world: World) async throws in
            try await world.record(extras: ImportExtras(following: true))
            let entry = try #require(try await world.library())
            #expect(entry.isFollowed)
            #expect(entry.followedOn == Self.today)
            #expect(entry.followedAt != nil)

            entry.followedOn = "2026-01-01"
            try await entry.save(on: world.app.db)
            try await world.record(extras: ImportExtras(following: true))
            #expect(try await world.library()?.followedOn == "2026-01-01")
            try await world.record()
            #expect(try await world.library()?.isFollowed == true)
        }
    }

    @Test func hiddenAppliesToNewTitle() async throws {
        try await withWorld { (world: World) async throws in
            try await world.record(.tv, [Self.watch()], extras: ImportExtras(hidden: true))
            #expect(try await world.library()?.hidden == true)
            // The same file again: nothing new, still hidden.
            try await world.record(.tv, [Self.watch()], extras: ImportExtras(hidden: true))
            #expect(try await world.library()?.hidden == true)
            // New viewings of a title that is not hidden in the file show it again.
            try await world.record(.tv, [Self.watch(episode: 2)])
            #expect(try await world.library()?.hidden == false)
        }
    }

    @Test func hiddenKeepsKnownTitleVisible() async throws {
        try await withWorld { (world: World) async throws in
            try await world.tracking.setRating(userID: world.userID, titleID: world.title().requireID(), rating: 5)
            try await world.record(.tv, [Self.watch()], extras: ImportExtras(hidden: true))
            #expect(try await world.library()?.hidden == false)
        }
    }

    @Test func seasonCommentsMerge() async throws {
        try await withWorld { (world: World) async throws in
            /// Records season comments and returns what is stored for season 1.
            func stored(_ comment: String) async throws -> String? {
                try await world.record(extras: ImportExtras(seasonComments: [.init(season: 1, comment: comment)]))
                return try await world.tracking.seasonComments(userID: world.userID, titleID: world.title().requireID())[1]
            }
            #expect(try await stored("Gut") == "Gut")
            #expect(try await stored("Gut") == "Gut")
            #expect(try await stored("Lang") == "Gut\n\nLang")
            #expect(try await stored(String(repeating: "x", count: 1995)) == "Gut\n\nLang")
        }
    }

    @Test(arguments: [nil, "2026-09-01"] as [String?])
    func watchLaterKeepsDate(viewing: String?) async throws {
        try await withWorld { (world: World) async throws in
            try await world.record(.movie, [Self.movieWatch(viewing)], extras: ImportExtras(watchLaterSince: "2026-10-01"))
            let entry = try #require(try await world.later())
            #expect(entry.addedOn == "2026-10-01")
            #expect(entry.addedAt == ExportTime.date("2026-10-01T12:00:00Z"))
            #expect(!entry.baselined)
            #expect(try await world.watches().count == 1)
        }
    }

    @Test(arguments: [("2026-10-01", true), ("2026-10-02", false)])
    func watchLaterDependsOnLaterViewings(seen: String, listed: Bool) async throws {
        try await withWorld { (world: World) async throws in
            _ = try await world.tracking.markMovie(userID: world.userID, titleID: world.title(.movie).requireID(), day: seen, service: nil)
            try await world.record(.movie, extras: ImportExtras(watchLaterSince: "2026-10-01"))
            #expect((try await world.later() != nil) == listed)
        }
    }

    /// An undated viewing entered after the day of the list keeps the title off it when the same file is read again.
    @Test func watchLaterStaysOffAfterUndatedViewing() async throws {
        try await withWorld { (world: World) async throws in
            let extras = ImportExtras(watchLaterSince: "2026-10-01")
            try await world.record(.movie, extras: extras)
            #expect(try await world.later() != nil)
            let watch = try await world.tracking.markMovie(userID: world.userID, titleID: world.title(.movie).requireID(), day: nil, service: nil)
            try await world.tracking.editWatch(userID: world.userID, watchID: watch.requireID(), day: nil, service: nil)
            #expect(try await world.later() == nil)
            try await world.record(.movie, extras: extras)
            #expect(try await world.later() == nil)
        }
    }

    @Test func watchLaterFutureIsToday() async throws {
        try await withWorld { (world: World) async throws in
            try await world.record(.movie, extras: ImportExtras(watchLaterSince: "2027-01-01"))
            #expect(try await world.later()?.addedOn == Self.today)
            try await world.record(.movie, extras: ImportExtras(watchLaterSince: "2026-01-01"))
            #expect(try await world.later()?.addedOn == Self.today)
        }
    }

    @Test func movieIgnoresSeriesFields() async throws {
        try await withWorld { (world: World) async throws in
            try await world.record(.movie, extras: ImportExtras(following: true, hidden: true, seasonComments: [.init(season: 1, comment: "x")]))
            let entry = try #require(try await world.library())
            #expect(!entry.isFollowed)
            #expect(!entry.hidden)
            #expect(try await SeasonNote.query(on: world.app.db).count() == 0)
        }
    }

    @Test func acceptedByHandGetsExtras() async throws {
        try await withWorld { (world: World) async throws in
            let service = ImportEntryService(db: world.app.db)
            try await service.replace(userID: world.userID, drafts: [
                ImportDraft(kind: .tv, title: "Unklar", year: 1990, tmdbHint: 95396, imdbID: nil, watches: [Self.watch(), Self.watch()],
                            rating: nil, comment: nil,
                            extras: ImportExtras(following: true, watchLaterSince: "2026-10-01", seasonComments: [.init(season: 1, comment: "Gut")])),
            ])
            let entry = try await service.entries(userID: world.userID)[0]
            let importer = StandardImporter(db: world.app.db, tmdb: world.tmdb, today: Self.today)
            try await importer.resolve(entry)
            #expect(entry.entryStatus == .review)
            try await importer.record(entry, tmdbID: 95396)
            #expect(try await world.watches().count == 2)
            #expect(try await world.library()?.isFollowed == true)
            #expect(try await world.later() != nil)
            #expect(try await SeasonNote.query(on: world.app.db).count() == 1)
        }
    }
}
