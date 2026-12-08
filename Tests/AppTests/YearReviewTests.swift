@testable import App
import Fluent
import Foundation
import Testing
import VaporTesting

@Suite("YearReview")
struct YearReviewTests {
    func watch(_ app: Application, _ user: User, _ title: Title, _ episode: Episode? = nil, on date: String?,
               service: StreamingService? = nil) async throws {
        try await Watch(userID: user.requireID(), titleID: title.requireID(), episodeID: episode?.requireID(), watchedOn: date,
                        service: service, origin: .manual).save(on: app.db)
    }

    func review(_ app: Application, _ user: User, _ year: Int?) async throws -> YearReview {
        try await YearReviewService(db: app.db, today: "2026-11-07").review(userID: user.requireID(), year: year)
    }

    /// A series with `count` episodes in season 1 of `runtime` minutes each.
    func series(_ app: Application, _ tmdbID: Int, _ name: String, episodes count: Int, runtime: Int) async throws -> Title {
        try await seedSeries(app, tmdbID: tmdbID, name: name, seasons: [1: count], runtime: runtime)
    }

    // MARK: Task 1 – filter, totals, time distribution

    @Test func catchUpDayIsDropped() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let show = try await series(app, 1, "Nachtrag", episodes: 17, runtime: 60)
            let movie = try await seedMovie(app, tmdbID: 2, runtime: 120)
            for number in 1...17 { try await watch(app, user, show, try await episode(app, show, 1, number), on: "2026-03-01") }
            try await watch(app, user, movie, on: "2026-03-02")

            let result = try await review(app, user, 2026)
            #expect(result.period.episodes == 0)
            #expect(result.period.movies == 1)
            #expect(result.excludedViewings == 17)
            #expect(result.excludedDays == 1)
            #expect(result.months[2] == 120)
        }
    }

    @Test func exactlySixteenHoursStays() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let show = try await series(app, 1, "Lang", episodes: 16, runtime: 60)
            for number in 1...16 { try await watch(app, user, show, try await episode(app, show, 1, number), on: "2026-03-01") }

            let result = try await review(app, user, 2026)
            #expect(result.period.episodes == 16)
            #expect(result.excludedDays == 0)
            #expect(result.excludedViewings == 0)
        }
    }

    @Test func sameDayDuplicateCountsOnce() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let show = try await series(app, 1, "Doppelt", episodes: 1, runtime: 30)
            let first = try await episode(app, show, 1, 1)
            for _ in 1...3 { try await watch(app, user, show, first, on: "2026-02-01") }

            let result = try await review(app, user, 2026)
            #expect(result.period.episodes == 1)
            #expect(result.period.minutes == 30)
            #expect(result.excludedViewings == 2)
            #expect(result.excludedDays == 0)
        }
    }

    @Test func previousYearUsesFilter() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let movie = try await seedMovie(app, tmdbID: 2, runtime: 100)
            let show = try await series(app, 1, "Nachtrag", episodes: 17, runtime: 60)
            try await watch(app, user, movie, on: "2025-04-01")
            for number in 1...17 { try await watch(app, user, show, try await episode(app, show, 1, number), on: "2025-05-01") }
            try await watch(app, user, movie, on: "2026-01-01")

            #expect(try await review(app, user, 2026).previous?.minutes == 100)
        }
    }

    @Test func monthsWeekdaysActiveDays() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let short = try await seedMovie(app, tmdbID: 1, runtime: 30)
            let long = try await seedMovie(app, tmdbID: 2, runtime: 45)
            try await watch(app, user, short, on: "2026-01-05")   // Monday
            try await watch(app, user, long, on: "2026-01-10")    // Saturday

            let result = try await review(app, user, 2026)
            #expect(result.months.count == 12)
            #expect(result.months[0] == 75)
            #expect(result.weekdays == [30, 0, 0, 0, 0, 45, 0])
            #expect(result.activeDays == 2)
            #expect(result.asOf == "2026-11-07")
            #expect(result.year == 2026)
        }
    }

    @Test func recordDayAndStreak() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let a = try await series(app, 1, "A", episodes: 5, runtime: 30)
            let b = try await series(app, 2, "B", episodes: 1, runtime: 30)
            try await watch(app, user, a, try await episode(app, a, 1, 1), on: "2026-07-30")
            try await watch(app, user, a, try await episode(app, a, 1, 2), on: "2026-07-30")
            try await watch(app, user, b, try await episode(app, b, 1, 1), on: "2026-07-31")
            for number in 3...5 { try await watch(app, user, a, try await episode(app, a, 1, number), on: "2026-08-01") }
            try await watch(app, user, b, try await episode(app, b, 1, 1), on: "2026-08-01")

            let result = try await review(app, user, 2026)
            let day = try #require(result.recordDay)
            #expect(day.date == "2026-08-01")
            #expect(day.minutes == 120)
            #expect(day.episodes == 4)
            #expect(day.main.name == "A")
            #expect(day.mainCount == 3)
            #expect(day.others == ["B"])
            #expect(result.streak == ReviewStreak(days: 3, from: "2026-07-30", to: "2026-08-01"))
        }
    }

    @Test func singleDayHasNoStreak() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let movie = try await seedMovie(app, tmdbID: 1, runtime: 90)
            try await watch(app, user, movie, on: "2026-04-04")
            #expect(try await review(app, user, 2026).streak == nil)
        }
    }

    @Test func unknownRuntimeCountsZero() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let movie = try await seedMovie(app, tmdbID: 1, runtime: 0)
            let show = try await seedSeries(app, tmdbID: 2, seasons: [1: 1])
            try await watch(app, user, movie, on: "2026-02-01")
            try await watch(app, user, show, try await episode(app, show, 1, 1), on: "2026-02-01")

            let result = try await review(app, user, 2026)
            #expect(result.period.minutes == 0)
            #expect(result.period.unknownRuntime == 2)
            #expect(result.recordDay?.minutes == 0)
        }
    }

    @Test func otherUsersDoNotCount() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let other = try await createUser(app, "kim")
            let movie = try await seedMovie(app, tmdbID: 1, runtime: 90)
            try await watch(app, user, movie, on: "2025-02-01")
            try await watch(app, other, movie, on: "2026-02-01")

            let result = try await review(app, user, 2026)
            #expect(result.period.isEmpty)
            #expect(result.recordDay == nil)
            #expect(result.previous?.movies == 1)
        }
    }

    @Test func pastYearHasNoAsOf() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            #expect(try await review(app, user, 2025).asOf == nil)
            #expect(try await review(app, user, nil).year == 2026)
            #expect(try await review(app, user, 0).year == 2026)
        }
    }
}
