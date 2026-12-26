@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

/// Moving an account: export, upload elsewhere, same state (spec `2026-12-25-data-export-design.md` §6).
@Suite("DataRoundTrip")
struct DataRoundTripTests {
    static let comment = "Sagt „ja“ \"so\"\n\nZeile 2 🎬"

    func upload(_ app: Application, _ headers: HTTPHeaders, _ data: Data, path: String = "/import/standard") async throws -> (HTTPStatus, String) {
        var result: (HTTPStatus, String) = (.internalServerError, "")
        try await app.testing().test(.POST, path, headers: headers, beforeRequest: { req in
            try req.content.encode(UploadForm(file: File(data: ByteBuffer(bytes: Array(data)), filename: "export.json")), as: .formData)
        }, afterResponse: { res async in
            result = (res.status, res.body.string)
        })
        return result
    }

    func download(_ app: Application, _ headers: HTTPHeaders, path: String = "/export") async throws -> Data {
        var data = Data()
        try await app.testing().test(.GET, path, headers: headers) { res async in
            #expect(res.status == .ok)
            data = Data(res.body.string.utf8)
        }
        return data
    }

    /// The titles of a file without the times of Netflix viewings, which an import cannot know.
    func comparable(_ data: Data) throws -> [ExportTitle] {
        try JSONDecoder().decode(ExportFile.self, from: data).titles.map { title in
            var title = title
            title.watches = title.watches?.map { watch in
                var watch = watch
                if watch.service == "netflix" { watch.recordedAt = nil }
                return watch
            }
            return title
        }
    }

    /// Anna with every kind of data, and Ben with an empty account.
    func withAccounts(benToken: String? = "test-token", _ body: (Application, _ anna: User, _ ben: User) async throws -> Void) async throws {
        try await withTestApp { app in
            let anna = try await createUser(app, "anna")
            let ben = try await createUser(app, "ben", tmdbToken: benToken)
            let annaID = try anna.requireID()
            let service = WatchService(db: app.db, today: { "2026-11-07" })
            let series = try await seedSeries(app, tmdbID: 10, name: "Andor", seasons: [1: 3, 2: 3])
            let hidden = try await seedSeries(app, tmdbID: 11, name: "Lost", seasons: [1: 2])
            let movie = try await seedMovie(app, tmdbID: 12, name: "Dune")
            let seriesID = try series.requireID()
            // S1 marked long ago without dates, then on with season 2: continue at S2E2.
            try await DataExportTests.watch(app, anna, series, episode(app, series, 1, 1), recordedAt: "2023-01-01T10:00:00Z")
            try await DataExportTests.watch(app, anna, series, episode(app, series, 1, 2), recordedAt: "2023-01-01T10:00:01Z")
            try await DataExportTests.watch(app, anna, series, episode(app, series, 1, 2), recordedAt: "2023-02-01T10:00:00Z")
            try await DataExportTests.watch(app, anna, series, episode(app, series, 2, 1), day: "2024-05-01", service: .disneyPlus,
                                            recordedAt: "2024-05-01T20:00:00Z")
            try await DataExportTests.watch(app, anna, hidden, episode(app, hidden, 1, 1), day: "2022-03-03", service: .netflix, origin: .import,
                                            recordedAt: "2025-01-01T00:00:00Z")
            try await service.setRating(userID: annaID, titleID: seriesID, rating: 9)
            try await service.setComment(userID: annaID, titleID: seriesID, comment: Self.comment)
            try await service.setSeasonComment(userID: annaID, titleID: seriesID, season: 2, comment: "Besser")
            try await service.setFollowed(userID: annaID, titleID: seriesID, followed: true)
            try await service.setHidden(userID: annaID, titleID: hidden.requireID(), hidden: true)
            try await WatchLaterEntry(userID: annaID, titleID: movie.requireID(), addedAt: .now, addedOn: "2026-10-01").save(on: app.db)
            try await body(app, anna, ben)
        }
    }

    @Test func roundTrip() async throws {
        try await withAccounts { app, anna, ben in
            let file = try await download(app, login(app, "anna"))
            let headers = try await login(app, "ben")
            let (status, body) = try await upload(app, headers, file)
            #expect(status == .ok)
            #expect(body.contains("3 Titel übernommen"))
            _ = try await app.importWorker.processAll()

            let copy = try await download(app, headers)
            #expect(try comparable(copy) == comparable(file))
            #expect(try comparable(copy).count == 3)
            #expect(String(decoding: copy, as: UTF8.self).contains("🎬"))

            // „Weiterschauen“ goes on at the same place.
            let shelf = ContinueWatchingService(db: app.db)
            let original = try await shelf.cards(userID: anna.requireID(), today: "2026-11-07")
            let moved = try await shelf.cards(userID: ben.requireID(), today: "2026-11-07")
            #expect(original.map(\.next.code) == ["S02E02"])
            #expect(moved.map(\.next.code) == ["S02E02"])

            // The same file again changes nothing.
            _ = try await upload(app, headers, file)
            _ = try await app.importWorker.processAll()
            #expect(try await download(app, headers) == copy)
            let entries = try await ImportEntryService(db: app.db).entries(userID: ben.requireID())
            #expect(entries.map(\.addedWatches) == [0, 0, 0])
        }
    }

    @Test func apiRoundTrip() async throws {
        try await withAccounts { app, anna, ben in
            let file = try await download(app, .bearer(apiToken(app, anna)), path: "/api/v1/export")
            let headers = HTTPHeaders.bearer(try await apiToken(app, ben))
            let (status, body) = try await upload(app, headers, file, path: "/api/v1/imports/standard")
            #expect(status == .ok)
            let summary = try JSONDecoder().decode(ImportUploadBody.self, from: Data(body.utf8))
            #expect(summary.titles == 3)
            #expect(summary.skippedRows == 0)
            _ = try await app.importWorker.processAll()
            #expect(try comparable(await download(app, headers, path: "/api/v1/export")) == comparable(file))
        }
    }

    @Test func withoutTokenItWaits() async throws {
        try await withAccounts(benToken: nil) { app, _, ben in
            let file = try await download(app, login(app, "anna"))
            let headers = try await login(app, "ben")
            _ = try await upload(app, headers, file)
            _ = try await app.importWorker.processAll()
            let service = ImportEntryService(db: app.db)
            let waiting = try await service.entries(userID: ben.requireID())
            #expect(waiting.count == 3)
            #expect(waiting.allSatisfy { $0.entryStatus == .pending && $0.error != nil })

            ben.tmdbToken = "test-token"
            try await ben.save(on: app.db)
            try await app.testing().test(.POST, "/import/standard/retry", headers: headers) { res async in
                #expect(res.status == .ok)
            }
            _ = try await app.importWorker.processAll()
            #expect(try comparable(await download(app, headers)) == comparable(file))
        }
    }

    // MARK: Upload

    @Test func uploadMessages() async throws {
        try await withTestApp { app in
            _ = try await createUser(app, "ben")
            let headers = try await login(app, "ben")
            let (_, one) = try await upload(app, headers, ExportFileParserTests.file(#"[{"kind":"movie","title":"Dune"},{"kind":"movie"}]"#))
            #expect(one.contains("1 Titel übernommen"))
            #expect(one.contains("1 Eintrag übersprungen (unvollständig oder unbekannt)."))
            let (_, two) = try await upload(app, headers, ExportFileParserTests.file(#"[{"kind":"movie","title":"Dune"},{},{}]"#))
            #expect(two.contains("2 Einträge übersprungen"))
            let (status, newer) = try await upload(app, headers, ExportFileParserTests.file("[]", version: 2))
            #expect(status == .unprocessableEntity)
            #expect(newer.contains(ImportEntryService.newerExportMessage))
        }
    }

    @Test(arguments: ["/import/standard", "/api/v1/imports/standard"])
    func uploadLimits(path: String) async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "ben")
            let headers = path.hasPrefix("/api") ? HTTPHeaders.bearer(try await apiToken(app, user)) : try await login(app, "ben")
            /// An export padded with an ignored field.
            func padded(_ bytes: Int) -> Data {
                ExportFileParserTests.file(#"[{"kind":"movie","title":"Dune","pad":"\#(String(repeating: "x", count: bytes))"}]"#)
            }
            // The multipart parser is slow in debug builds; the exact 20 MB limit is checked in `ExportFileParserTests`.
            #expect(try await upload(app, headers, padded(7 * 1024 * 1024), path: path).0 == .ok)
            let (status, body) = try await upload(app, headers, padded(22 * 1024 * 1024), path: path)
            #expect(status == .payloadTooLarge)
            #expect(!body.contains("NetflixViewingHistory"))
            if !path.hasPrefix("/api") {
                #expect(body.contains("Die Datei ist zu groß (Export höchstens 20 MB, CSV höchstens 5 MB)."))
            }
            let csv = Data(("type,title\n" + String(repeating: "x", count: 5 * 1024 * 1024)).utf8)
            #expect(try await upload(app, headers, csv, path: path).0 == .payloadTooLarge)
        }
    }

    @Test func pageNamesBothFormats() async throws {
        try await withTestApp { app in
            _ = try await createUser(app, "ben")
            let headers = try await login(app, "ben")
            try await app.testing().test(.GET, "/import/standard", headers: headers) { res async in
                #expect(res.body.string.contains("<h1>Aus Datei importieren</h1>"))
                #expect(res.body.string.contains(#"accept=".csv,.json,text/csv,application/json""#))
                #expect(res.body.string.contains("docs/import.md#watchswifty-export"))
            }
            try await app.testing().test(.GET, "/import", headers: headers) { res async in
                #expect(res.body.string.contains("Aus Datei importieren"))
                #expect(!res.body.string.contains("Aus anderen Trackern importieren"))
            }
        }
    }
}
