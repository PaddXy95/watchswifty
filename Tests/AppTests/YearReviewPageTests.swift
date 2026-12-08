@testable import App
import Elementary
import Fluent
import Testing
import VaporTesting

@Suite("YearReviewPage")
struct YearReviewPageTests {
    func watch(_ app: Application, _ user: User, _ title: Title, _ episode: Episode? = nil, on date: String?) async throws {
        try await Watch(userID: user.requireID(), titleID: title.requireID(), episodeID: episode?.requireID(), watchedOn: date,
                        service: nil, origin: .manual).save(on: app.db)
    }

    /// GETs `path` as the logged-in user and returns status and body.
    func page(_ app: Application, _ headers: HTTPHeaders, _ path: String) async throws -> (HTTPStatus, String) {
        var result: (HTTPStatus, String) = (.internalServerError, "")
        try await app.testing().test(.GET, path, headers: headers) { res async in result = (res.status, res.body.string) }
        return result
    }

    @Test func reviewPageRenders() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            let show = try await seedSeries(app, tmdbID: 1, name: "Dark", seasons: [1: 3], runtime: 50)
            let movie = try await seedMovie(app, tmdbID: 2, name: "Matrix", runtime: 120)
            for number in 1...3 { try await watch(app, user, show, try await episode(app, show, 1, number), on: "2026-03-18") }
            try await watch(app, user, movie, on: "2026-03-19")

            let (status, body) = try await page(app, headers, "/stats/rueckblick?year=2026")
            #expect(status == .ok)
            #expect(body.contains("Dein Jahr 2026"))
            #expect(body.contains("Serie des Jahres"))
            #expect(body.contains("Dark"))
            #expect(body.contains("Matrix"))
            #expect(body.contains("Stand 7. November"))
            #expect(body.contains("Mittwoch, 18. März"))
            #expect(body.contains(#"<a href="/stats" class="active" aria-current="page">Statistik</a>"#))
            #expect(!body.contains("nicht enthalten"))
        }
    }

    @Test func reviewEmptyYear() async throws {
        try await withTestApp { app in
            _ = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            let (status, body) = try await page(app, headers, "/stats/rueckblick?year=2019")
            #expect(status == .ok)
            #expect(body.contains("Für 2019 gibt es nichts zurückzublicken."))
            #expect(!body.contains("Serie des Jahres"))
        }
    }

    @Test func reviewAllCatchUp() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            let show = try await seedSeries(app, tmdbID: 1, seasons: [1: 17], runtime: 60)
            for number in 1...17 { try await watch(app, user, show, try await episode(app, show, 1, number), on: "2026-03-01") }

            let (_, body) = try await page(app, headers, "/stats/rueckblick?year=2026")
            #expect(body.contains("Für 2026 gibt es nichts zurückzublicken."))
            #expect(body.contains("Nicht enthalten: 17 Sichtungen an 1 Tag"))
        }
    }

    @Test func reviewBadYear() async throws {
        try await withTestApp { app in
            _ = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            for query in ["abc", "0", "99999"] {
                let (status, body) = try await page(app, headers, "/stats/rueckblick?year=\(query)")
                #expect(status == .ok)
                #expect(body.contains("Für 2026 gibt es nichts zurückzublicken."))
            }
            let (_, body) = try await page(app, headers, "/stats/rueckblick")
            #expect(body.contains("Jahresrückblick 2026"))
        }
    }

    @Test func reviewOpenMonths() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            let movie = try await seedMovie(app, tmdbID: 1, runtime: 90)
            try await watch(app, user, movie, on: "2025-02-01")
            try await watch(app, user, movie, on: "2026-02-01")

            let (_, current) = try await page(app, headers, "/stats/rueckblick?year=2026")
            #expect(current.components(separatedBy: "review-col open").count - 1 == 1)   // December
            let (_, past) = try await page(app, headers, "/stats/rueckblick?year=2025")
            #expect(!past.contains("review-col open"))
            #expect(past.contains(#"href="/stats/rueckblick?year=2024""#) == false)
            #expect(current.contains(#"href="/stats/rueckblick?year=2025""#))
        }
    }

    @Test func reviewSentencesAndRunningMonth() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            let long = try await seedSeries(app, tmdbID: 1, name: "Lang", seasons: [1: 2], runtime: 600)
            let short = try await seedSeries(app, tmdbID: 2, name: "Kurz", seasons: [1: 1], runtime: 30)
            try await watch(app, user, long, try await episode(app, long, 1, 1), on: "2026-02-01")
            try await watch(app, user, long, try await episode(app, long, 1, 2), on: "2026-01-01")
            try await watch(app, user, short, try await episode(app, short, 1, 1), on: "2026-11-02")   // running month

            let (_, body) = try await page(app, headers, "/stats/rueckblick?year=2026")
            #expect(!body.contains("Std.."))
            #expect(body.contains("am ruhigsten war der März"))
            #expect(!body.contains("am ruhigsten war der November"))
        }
    }

    @Test func filterNoteNamesDaysAndCauses() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            let show = try await seedSeries(app, tmdbID: 1, seasons: [1: 17], runtime: 60)
            let movie = try await seedMovie(app, tmdbID: 2, runtime: 90)
            for number in 1...17 { try await watch(app, user, show, try await episode(app, show, 1, number), on: "2026-03-01") }
            try await watch(app, user, movie, on: "2026-03-05")

            let (_, catchUp) = try await page(app, headers, "/stats/rueckblick?year=2026")
            #expect(catchUp.contains("Nicht enthalten: 17 Sichtungen an 1 Tag mit mehr als 16 Std. (Nachträge)."))
            #expect(!catchUp.contains("doppelt"))

            try await watch(app, user, movie, on: "2026-03-05")
            let (_, both) = try await page(app, headers, "/stats/rueckblick?year=2026")
            #expect(both.contains("Nicht enthalten: 17 Sichtungen an 1 Tag mit mehr als 16 Std. (Nachträge) und 1 doppelt abgehakte Sichtung."))
        }
    }

    @Test func introShowsTimeChange() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            let movie = try await seedMovie(app, tmdbID: 1, runtime: 100)
            let long = try await seedMovie(app, tmdbID: 2, runtime: 150)
            try await watch(app, user, movie, on: "2025-02-01")
            try await watch(app, user, long, on: "2026-02-01")

            let (_, body) = try await page(app, headers, "/stats/rueckblick?year=2026")
            #expect(body.contains(#"<p class="review-delta up">+50 % Zeit ggü. 2025</p>"#))
        }
    }

    @Test func quietestMonthIsNotTheBestMonth() {
        var review = YearReview(year: 2026)
        review.asOf = "2026-02-10"
        review.period = PeriodStats(movies: 1, series: 0, episodes: 0, minutes: 630, unknownRuntime: 0)
        review.months[0] = 600
        review.months[1] = 30
        let html = YearReviewPage(navContext: NavContext(username: "pat", isAdmin: false, active: .stats), review: review).render()
        #expect(html.contains("Im Januar hast du am meisten geschaut"))
        #expect(!html.contains("am ruhigsten"))
    }

    /// Renders the page for a review without a request.
    func render(_ review: YearReview) -> String {
        YearReviewPage(navContext: NavContext(username: "pat", isAdmin: false, active: .stats), review: review).render()
    }

    @Test func unknownRuntimeHint() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            try await watch(app, user, try await seedMovie(app, tmdbID: 1, runtime: 0), on: "2026-02-01")
            let (_, body) = try await page(app, headers, "/stats/rueckblick?year=2026")
            #expect(body.contains("1 Sichtung ohne bekannte Laufzeit ist in der Zeit nicht enthalten."))
        }
    }

    @Test func singleMovieHeading() {
        var review = YearReview(year: 2026)
        review.period = PeriodStats(movies: 1, series: 0, episodes: 0, minutes: 90, unknownRuntime: 0)
        review.movies = [MovieStat(tmdbID: 1, name: "Matrix", posterPath: nil, watches: 1, minutes: 90, rating: nil)]
        let html = render(review)
        #expect(html.contains("Dein Film 2026"))
        #expect(!html.contains("Deine besten Filme"))
    }

    @Test func namedServiceIsTheMainService() {
        var review = YearReview(year: 2026)
        review.period = PeriodStats(movies: 2, series: 0, episodes: 0, minutes: 1000, unknownRuntime: 0)
        review.services = [ServiceShare(service: nil, minutes: 800, movies: 1), ServiceShare(service: .netflix, minutes: 200, movies: 1)]
        let html = render(review)
        #expect(html.contains("<h2>20 % Netflix</h2>"))
        #expect(html.contains("<strong>Netflix (20 %)</strong>"))
        #expect(!html.contains("<strong>ohne Dienst"))
    }

    @Test func recordDayPosterLinksToTitle() {
        var review = YearReview(year: 2026)
        review.period = PeriodStats(movies: 0, series: 1, episodes: 2, minutes: 60, unknownRuntime: 0)
        review.recordDay = ReviewDay(date: "2026-03-18", minutes: 60, episodes: 2, movies: 0,
                                     main: ReviewTitle(tmdbID: 7, kind: .tv, name: "Dark", posterPath: "/p.jpg"), mainCount: 2, others: [])
        #expect(render(review).contains(#"<a href="/tv/7"><img class="poster""#))
    }

    @Test func statsPageLinksReview() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, "pat")
            let headers = try await login(app, "pat")
            try await watch(app, user, try await seedMovie(app, tmdbID: 1, runtime: 90), on: "2026-02-01")

            let (_, year) = try await page(app, headers, "/stats?year=2026")
            #expect(year.contains(#"href="/stats/rueckblick?year=2026""#))
            let (_, all) = try await page(app, headers, "/stats")
            #expect(!all.contains("/stats/rueckblick"))
        }
    }

    @Test func reviewNeedsLogin() async throws {
        try await withTestApp { app in
            try await app.testing().test(.GET, "/stats/rueckblick?year=2026") { res async in
                #expect(res.status != .ok)
                #expect(res.headers.first(name: .location)?.contains("/login") == true)
            }
        }
    }
}
