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

    // MARK: Task 2 – lists, ratings, rewatches, time travel

    func rate(_ app: Application, _ user: User, _ title: Title, _ rating: Int) async throws {
        try await WatchService(db: app.db).setRating(userID: user.requireID(), titleID: title.requireID(), rating: rating)
    }

    @Test func topSeriesAndMovies() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let nine = try await seedMovie(app, tmdbID: 1, name: "Neun", runtime: 100)
            let seven = try await seedMovie(app, tmdbID: 2, name: "Sieben", runtime: 200)
            let unrated = try await seedMovie(app, tmdbID: 3, name: "Ohne", runtime: 300)
            try await rate(app, user, nine, 9)
            try await rate(app, user, seven, 7)
            for (index, movie) in [nine, seven, unrated].enumerated() { try await watch(app, user, movie, on: "2026-02-0\(index + 1)") }
            var shows: [Title] = []
            for index in 1...6 { shows.append(try await series(app, 10 + index, "S\(index)", episodes: index, runtime: 30)) }
            for show in shows {
                let count = try await Episode.query(on: app.db).filter(\.$title.$id == show.requireID()).count()
                for number in 1...count { try await watch(app, user, show, try await episode(app, show, 1, number), on: "2026-03-0\(number)") }
            }

            let result = try await review(app, user, 2026)
            #expect(result.movies.map(\.name) == ["Neun", "Sieben", "Ohne"])
            #expect(result.movies.first?.rating == 9)
            #expect(result.topSeries.map(\.name) == ["S6", "S5", "S4", "S3", "S2"])
            #expect(result.topSeries.first?.minutes == 180)
            #expect(result.topSeries.first?.episodes == 6)
        }
    }

    @Test func genresAndServices() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let crime = try await seedMovie(app, tmdbID: 1, runtime: 100, genres: "drama,crime")
            let drama = try await seedMovie(app, tmdbID: 2, runtime: 50, genres: "drama")
            try await watch(app, user, crime, on: "2026-02-01", service: .netflix)
            try await watch(app, user, drama, on: "2026-02-02", service: .wow)

            let result = try await review(app, user, 2026)
            #expect(result.genres.map(\.genre) == [.drama, .crime])
            #expect(result.genres.first?.movieMinutes == 150)
            #expect(result.genres.first?.movies == 2)
            #expect(result.services.map(\.service) == [.netflix, .wow])
            #expect(result.services.first?.minutes == 100)
        }
    }

    @Test func ratingsAverage() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let a = try await seedMovie(app, tmdbID: 1, name: "A", runtime: 100)
            let b = try await seedMovie(app, tmdbID: 2, name: "B", runtime: 200)
            let c = try await seedMovie(app, tmdbID: 3, name: "C", runtime: 100)
            let old = try await seedMovie(app, tmdbID: 4, name: "Alt", runtime: 100)
            for (title, rating) in [(a, 10), (b, 10), (c, 7), (old, 1)] { try await rate(app, user, title, rating) }
            try await watch(app, user, a, on: "2026-01-01")
            try await watch(app, user, b, on: "2026-01-02")
            try await watch(app, user, c, on: "2026-01-03")
            try await watch(app, user, old, on: "2025-01-03")

            let ratings = try #require(try await review(app, user, 2026).ratings)
            #expect(ratings.count == 3)
            #expect(ratings.average == 9.0)
            #expect(ratings.bestRating == 10)
            #expect(ratings.best.map(\.name) == ["B", "A"])
        }
    }

    @Test func noRatingsNoCard() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            try await watch(app, user, try await seedMovie(app, tmdbID: 1, runtime: 90), on: "2026-01-01")
            #expect(try await review(app, user, 2026).ratings == nil)
        }
    }

    @Test func rewatchCountsEarlierDays() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let movie = try await seedMovie(app, tmdbID: 1, name: "Film", runtime: 100)
            let show = try await series(app, 2, "Serie", episodes: 2, runtime: 30)
            let first = try await episode(app, show, 1, 1)
            try await watch(app, user, movie, on: "2025-05-01")
            try await watch(app, user, movie, on: "2026-02-01")
            try await watch(app, user, show, first, on: "2026-03-01")
            try await watch(app, user, show, first, on: "2026-03-05")
            try await watch(app, user, show, try await episode(app, show, 1, 2), on: "2026-03-05")

            let rewatch = try await review(app, user, 2026).rewatch
            #expect(rewatch.count == 2)
            #expect(rewatch.minutes == 130)
            #expect(rewatch.top?.name == "Film")
        }
    }

    @Test func oldestAndDecade() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            for (tmdbID, year) in [(1, 1997), (2, 2012), (3, 2014)] {
                let movie = try await seedMovie(app, tmdbID: tmdbID, name: "F\(year)", runtime: 90)
                movie.year = year
                try await movie.save(on: app.db)
                try await watch(app, user, movie, on: "2026-0\(tmdbID)-01")
            }

            let result = try await review(app, user, 2026)
            #expect(result.oldest?.year == 1997)
            #expect(result.oldest?.title.name == "F1997")
            #expect(result.topDecade == 2010)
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
