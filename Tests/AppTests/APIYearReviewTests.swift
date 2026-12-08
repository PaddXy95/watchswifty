@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite("APIYearReview")
struct APIYearReviewTests {
    struct ReviewBody: Codable {
        struct Title: Codable { let tmdbId: Int; let kind: String; let name: String }
        struct Day: Codable { let date: String; let minutes: Int; let main: Title; let mainCount: Int }
        struct Period: Codable { let episodes: Int; let movies: Int; let minutes: Int }
        let year: Int
        let asOf: String?
        let period: Period
        let excludedViewings: Int
        let excludedDays: Int
        let excludedDuplicates: Int
        let months: [Int]
        let weekdays: [Int]
        let recordDay: Day?
        let topSeries: [TopSeriesBody]
        struct TopSeriesBody: Codable { let name: String; let episodes: Int }
    }

    @Test func yearReviewInAPI() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let token = try await apiToken(app, user)
            let show = try await seedSeries(app, tmdbID: 7, name: "Dark", seasons: [1: 17], runtime: 60)
            for number in 1...3 {
                try await Watch(userID: user.requireID(), titleID: show.requireID(), episodeID: try await episode(app, show, 1, number).requireID(),
                                watchedOn: "2026-03-18", service: .netflix, origin: .manual).save(on: app.db)
            }
            for number in 4...17 {   // catch-up day: these 14 plus the 3 below are 17 h on 2026-04-01
                try await Watch(userID: user.requireID(), titleID: show.requireID(), episodeID: try await episode(app, show, 1, number).requireID(),
                                watchedOn: "2026-04-01", service: nil, origin: .manual).save(on: app.db)
            }
            for number in 1...3 {
                try await Watch(userID: user.requireID(), titleID: show.requireID(), episodeID: try await episode(app, show, 1, number).requireID(),
                                watchedOn: "2026-04-01", service: nil, origin: .manual).save(on: app.db)
            }

            var body: ReviewBody?
            try await app.testing().test(.GET, "/api/v1/stats/review?year=2026", headers: .bearer(token)) { res async in
                #expect(res.status == .ok)
                body = try? res.content.decode(ReviewBody.self)
            }
            let review = try #require(body)
            #expect(review.year == 2026)
            #expect(review.asOf == "2026-11-07")
            #expect(review.period.episodes == 3)
            #expect(review.period.minutes == 180)
            #expect(review.excludedViewings == 17)
            #expect(review.excludedDays == 1)
            #expect(review.excludedDuplicates == 0)
            #expect(review.months.count == 12)
            #expect(review.weekdays.count == 7)
            #expect(review.recordDay?.date == "2026-03-18")
            #expect(review.recordDay?.main.kind == "tv")
            #expect(review.recordDay?.main.tmdbId == 7)
            #expect(review.topSeries.first?.name == "Dark")
        }
    }

    @Test func yearReviewDefaultsToCurrentYear() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let token = try await apiToken(app, user)
            try await app.testing().test(.GET, "/api/v1/stats/review", headers: .bearer(token)) { res async in
                #expect(res.status == .ok)
                #expect((try? res.content.decode(ReviewBody.self))?.year == 2026)
            }
        }
    }

    @Test func yearReviewNeedsToken() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "/api/v1/stats/review?year=2026") { res async in
                #expect(res.status == .unauthorized)
            }
        }
    }
}
