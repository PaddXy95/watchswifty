@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite("DataExportWeb")
struct DataExportWebTests {
    /// Anna with one rated movie.
    func withAnna(_ body: (Application, User) async throws -> Void) async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "anna")
            let movie = try await seedMovie(app, tmdbID: 1, name: "Dune")
            try await WatchService(db: app.db, today: { "2026-11-07" }).setRating(userID: user.requireID(), titleID: movie.requireID(), rating: 8)
            try await body(app, user)
        }
    }

    @Test func webDownload() async throws {
        try await withAnna { app, _ in
            let headers = try await login(app, "anna")
            try await app.testing().test(.GET, "/export", headers: headers) { res async throws in
                #expect(res.status == .ok)
                #expect(res.headers.first(name: .contentType) == "application/json; charset=utf-8")
                #expect(res.headers.first(name: .contentDisposition) == #"attachment; filename="watchswifty-export-2026-11-07.json""#)
                #expect(res.headers.first(name: .cacheControl) == "no-store")
                let file = try JSONDecoder().decode(ExportFile.self, from: Data(res.body.string.utf8))
                #expect(file.titles.map(\.rating) == [8])
            }
        }
    }

    @Test func webDownloadNeedsLogin() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "/export") { res async in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location)?.hasPrefix("/login") == true)
            }
        }
    }

    @Test func apiReturnsSameBytes() async throws {
        try await withAnna { app, user in
            let headers = try await login(app, "anna")
            let token = try await apiToken(app, user)
            var web = ""
            try await app.testing().test(.GET, "/export", headers: headers) { res async in web = res.body.string }
            try await app.testing().test(.GET, "/api/v1/export", headers: .bearer(token)) { res async in
                #expect(res.status == .ok)
                #expect(res.headers.first(name: .contentType)?.hasPrefix("application/octet-stream") == true)
                #expect(res.body.string == web)
                #expect(web.contains("Dune"))
            }
        }
    }

    @Test func apiNeedsToken() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "/api/v1/export") { res async in
                #expect(res.status == .unauthorized)
                #expect(res.body.string.contains(#""code":"unauthorized""#))
            }
        }
    }

    @Test func importPageOffersExport() async throws {
        try await withAnna { app, _ in
            let headers = try await login(app, "anna")
            try await app.testing().test(.GET, "/import", headers: headers) { res async in
                #expect(res.body.string.contains("Deine Daten"))
                #expect(res.body.string.contains(#"href="/export""#))
                #expect(res.body.string.contains("Daten exportieren"))
            }
        }
    }
}
