@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

/// The version 1 example of the spec. Never change the file: it must stay readable forever.
func exportFixture() throws -> Data {
    try Data(contentsOf: #require(Bundle.module.url(forResource: "watchswifty-export-v1", withExtension: "json", subdirectory: "Fixtures")))
}

@Suite("ExportFileParser")
struct ExportFileParserTests {
    /// A file with the given titles array.
    static func file(_ titles: String, version: Int = 1) -> Data {
        Data(#"{"format":"watchswifty-export","version":\#(version),"exported_on":"2026-11-07","titles":\#(titles)}"#.utf8)
    }

    @Test func readsVersion1Fixture() throws {
        let (drafts, skipped) = try parseExportFile(exportFixture())
        #expect(skipped == 0)
        #expect(drafts == [
            ImportDraft(kind: .tv, title: "Severance", year: 2022, tmdbHint: 95396, imdbID: "tt11280740", watches: [
                ImportWatch(season: 1, episode: 3, day: "2024-05-10", service: .appleTV, recordedAt: ExportTime.date("2024-05-11T18:30:00Z")),
                ImportWatch(season: 1, episode: 3, day: nil, service: nil, recordedAt: ExportTime.date("2025-01-02T20:00:00Z")),
            ], rating: 9, comment: "Großartig",
               extras: ImportExtras(following: true, seasonComments: [.init(season: 1, comment: "Starkes Finale")])),
            ImportDraft(kind: .movie, title: "Dune", year: 2021, tmdbHint: 438631, imdbID: nil, watches: [], rating: nil, comment: nil,
                        extras: ImportExtras(watchLaterSince: "2026-12-01")),
        ])
    }

    @Test func everyDraftHasExtras() throws {
        let drafts = try parseExportFile(Self.file(#"[{"kind":"movie","title":"Dune"}]"#)).drafts
        #expect(drafts.map(\.extras) == [ImportExtras()])
    }

    @Test func survivesEditors() throws {
        let original = try parseExportFile(exportFixture()).drafts
        let object = try JSONSerialization.jsonObject(with: exportFixture())
        let pretty = String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self)
        let edited = Data(("\u{FEFF}\r\n" + pretty.replacingOccurrences(of: "\n", with: "\r\n")).utf8)
        #expect(isExportFile(edited))
        #expect(try parseExportFile(edited).drafts == original)
    }

    @Test func detectsFormat() throws {
        #expect(isExportFile(try exportFixture()))
        #expect(isExportFile(Data(" \n\t{".utf8)))
        #expect(!isExportFile(Data("type,title\n".utf8)))
        #expect(!isExportFile(Data()))
        #expect(!isExportFile(Data("\u{FEFF}".utf8)))
    }

    @Test(arguments: [#"{"a":1}"#, "{broken", #"{"format":"other","version":1,"titles":[]}"#, #"{"format":"watchswifty-export","titles":[]}"#])
    func rejectsOtherFiles(_ text: String) {
        #expect(throws: ExportFileError.notAnExport) { try parseExportFile(Data(text.utf8)) }
    }

    @Test func rejectsNewerVersionBeforeReadingTitles() {
        #expect(throws: ExportFileError.newerVersion) { try parseExportFile(Self.file(#"{"new":"shape"}"#, version: 2)) }
    }

    @Test func skipsBadEntriesOnly() throws {
        let (drafts, skipped) = try parseExportFile(Self.file("""
            [{"kind":"podcast","title":"X"}, {"kind":"movie"}, {"kind":"movie","title":"Dune"},
             {"kind":"series","title":"Severance","watches":[{"season":1},{"season":1,"episode":2}]}]
            """))
        #expect(skipped == 3)
        #expect(drafts.map(\.title) == ["Dune", "Severance"])
        #expect(drafts[1].watches == [ImportWatch(season: 1, episode: 2, day: nil, service: nil)])
    }

    @Test func badOptionalValuesCountAsEmpty() throws {
        let long = String(repeating: "x", count: 2001)
        let (drafts, skipped) = try parseExportFile(Self.file("""
            [{"kind":"movie","title":"A","rating":11,"tmdb_id":0,"imdb_id":"x","watch_later_since":"x","comment":"\(long)",
              "watches":[{"watched_on":"2024-13-01","recorded_at":"x","service":"neu"}]},
             {"kind":"movie","title":"B","rating":"x","following":"x","season_comments":"x","comment":"  "}]
            """))
        #expect(skipped == 0)
        #expect(drafts == [
            ImportDraft(kind: .movie, title: "A", year: nil, tmdbHint: nil, imdbID: nil,
                        watches: [ImportWatch(season: nil, episode: nil, day: nil, service: .other)], rating: nil,
                        comment: String(repeating: "x", count: 2000), extras: ImportExtras()),
            ImportDraft(kind: .movie, title: "B", year: nil, tmdbHint: nil, imdbID: nil, watches: [], rating: nil, comment: nil,
                        extras: ImportExtras()),
        ])
    }

    @Test func ignoresUnknownFields() throws {
        let text = String(decoding: try exportFixture(), as: UTF8.self)
        let extended = text.replacingOccurrences(of: #""season": 1"#, with: #""new": [1], "season": 1"#)
            .replacingOccurrences(of: #""kind""#, with: #""new": {"a": 1}, "kind""#)
            .replacingOccurrences(of: #""version""#, with: #""new": null, "version""#)
        #expect(try parseExportFile(Data(extended.utf8)).drafts == parseExportFile(exportFixture()).drafts)
    }

    // MARK: Upload

    @Test func uploadStoresEntries() async throws {
        try await withTestApp { app in
            let userID = try await createUser(app, "anna").requireID()
            let service = ImportEntryService(db: app.db)
            let summary = try await service.upload(userID: userID, data: exportFixture())
            #expect(summary == ImportUploadSummary(titles: 2, skippedRows: 0, isExport: true))
            let drafts = try parseExportFile(exportFixture()).drafts
            let entries = try await service.entries(userID: userID)
            #expect(entries.map(\.extrasValue) == drafts.map(\.extras))
            #expect(entries.map(\.watchList) == drafts.map(\.watches))

            let csv = try await service.upload(userID: userID, data: Data("type,title\nmovie,Dune\n".utf8))
            #expect(csv == ImportUploadSummary(titles: 1, skippedRows: 0))
            #expect(try await service.entries(userID: userID).map(\.extras) == [nil])
        }
    }

    @Test func uploadErrors() async throws {
        try await withTestApp { app in
            let userID = try await createUser(app, "anna").requireID()
            let service = ImportEntryService(db: app.db, maxTitles: 1)
            for (data, message) in [
                (Data("{}".utf8), "Die Datei ist kein WatchSwifty-Export."),
                (Self.file("[]", version: 2),
                 "Der Export stammt aus einer neueren WatchSwifty-Version. Bitte aktualisiere zuerst diesen Server."),
                (Self.file("[]"), "Die Datei enthält keine Titel."),
                (try exportFixture(), ImportEntryService.tooManyTitlesMessage(limit: 1)),
            ] {
                await #expect(throws: APIError.validation(message)) { try await service.upload(userID: userID, data: data) }
            }
        }
    }

    @Test func uploadLimits() async throws {
        try await withTestApp { app in
            let userID = try await createUser(app, "anna").requireID()
            let service = ImportEntryService(db: app.db)
            /// An export padded with an ignored field.
            func padded(_ megabytes: Int) -> Data {
                Self.file(#"[{"kind":"movie","title":"Dune","pad":"\#(String(repeating: "x", count: megabytes * 1024 * 1024))"}]"#)
            }
            #expect(try await service.upload(userID: userID, data: padded(6)).titles == 1)
            await #expect(throws: APIError.payloadTooLarge) { try await service.upload(userID: userID, data: padded(20)) }
            let csv = Data(("type,title\n" + String(repeating: "x", count: 5 * 1024 * 1024)).utf8)
            await #expect(throws: APIError.payloadTooLarge) { try await service.upload(userID: userID, data: csv) }
        }
    }
}
