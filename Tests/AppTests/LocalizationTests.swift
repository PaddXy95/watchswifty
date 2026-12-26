@testable import App
import Fluent
import Testing
import VaporTesting

/// English server with a logged-in user; requests run without the test's own language, so they prove the middleware.
/// - Parameter isAdmin: Whether the user is an admin.
/// - Returns: Whatever `test` checks with the app and the login headers.
func withEnglishUser(isAdmin: Bool = false, tmdb: FakeTMDBClient = FakeTMDBClient(),
                     _ test: (Application, User, HTTPHeaders) async throws -> Void) async throws {
    try await withTestApp(config: .testingEnglish, tmdb: tmdb) { app in
        try await AppLanguage.$override.withValue(nil) {
            let user = try await createUser(app, "anna", isAdmin: isAdmin)
            try await test(app, user, login(app, "anna"))
        }
    }
}

@Suite("Localization")
struct LocalizationTests {
    /// German text that is right on every server, with the reason. Everything else goes through `loc`.
    static let allowedLiterals: [String: Set<String>] = [
        // Chosen by language as whole lists.
        "Config/LocalFormats.swift": ["Januar", "Februar", "März", "Mai", "Juni", "Juli", "Oktober", "Dezember",
                                      "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"],
        // How Netflix writes seasons and episodes; matched on every server.
        "Import/EpisodeMatcher.swift": ["Teil 1 und 2"],
        "Import/NetflixTitleParser.swift": ["Staffel", "Teil", "Kapitel", "Ausgabe", "Buch", "Miniserie", "Limitierte Serie", " – Staffel "],
        "Import/TitleNormalizer.swift": ["ß"],
        // Command arguments keep their names.
        "Auth/ResetPasswordCommand.swift": ["benutzer"],
        "Auth/OIDC/OIDCCommands.swift": ["benutzer", "neu"],
        "Config/AppVersion.swift": [#"https://github.com/PaddXy95/watchswifty/releases/tag/v\()"#],
        // CSS classes, element IDs and table names.
        "Import/FilmListMigrations.swift": ["film_list_entries"],
        "Web/Pages/StandardImportPage.swift": ["film-imported", "film-status", "card film-entry", "film-entry-body", "closest .film-entry"],
        "Web/Pages/StatsPage.swift": ["bewertung"],
    ]

    @Test func shellIsEnglishWithSessionCookie() async throws {
        try await withEnglishUser(isAdmin: true) { app, _, headers in
            try await app.testing().test(.GET, "/", headers: headers) { res async in
                let html = res.body.string
                #expect(res.status == .ok)
                for text in ["Continue watching", "Watch later", "Library", "Statistics", "Search", "Account", "Sign out"] {
                    #expect(html.contains(">\(text)<"), "\(text)")
                }
                #expect(!html.contains("Weiterschauen"))
                #expect(!html.contains("Abmelden"))
            }
        }
    }

    @Test(arguments: [false, true]) func errorsAreEnglish(signedIn: Bool) async throws {
        try await withEnglishUser { app, _, cookie in
            let headers = signedIn ? cookie : .sameOrigin
            try await app.testing().test(.GET, "/nope", headers: headers) { res async in
                #expect(res.status == .notFound)
                #expect(res.body.string.contains("Error 404"))
                #expect(res.body.string.contains("Not found."))
                #expect(res.body.string.contains("Go to the start page"))
            }
            try await app.testing().test(.POST, "/login", headers: headers.adding(["Origin": "http://evil.example"])) { res async in
                #expect(res.status == .forbidden)
                #expect(res.body.string.contains("origin"))
                #expect(res.body.string.contains("PUBLIC_ORIGIN"))
                #expect(!res.body.string.contains("Herkunft"))
            }
        }
    }

    @Test func oversizedUploadIsEnglish() async throws {
        try await withEnglishUser { app, _, headers in
            let big = ByteBuffer(repeating: UInt8(ascii: "a"), count: 11_000_000)
            try await app.testing(method: .running(port: 0)).test(.POST, "/import", headers: headers.adding(.htmx), body: big) { res async in
                #expect(res.status == .payloadTooLarge)
                #expect(res.body.string.contains("The file is too large (10 MB at most)."))
            }
        }
    }

    @Test func germanOriginErrorIsUnchanged() {
        let hint = " Läuft WatchSwifty hinter einem Reverse-Proxy? Dann PUBLIC_ORIGIN setzen (siehe docs/installation.md, „Reverse proxy“)."
        let foreign = HTMLErrorMiddleware.describe(OriginError.foreign, path: "/x")
        #expect(foreign.0 == .forbidden)
        #expect(foreign.1 == "Anfrage abgelehnt: Herkunft passt nicht zur Adresse." + hint)
        #expect(HTMLErrorMiddleware.describe(OriginError.missing, path: "/x").1 == "Anfrage abgelehnt: Herkunft fehlt." + hint)
    }

    // MARK: Tracking

    /// Body of a GET request of the English user.
    func page(_ app: Application, _ path: String, _ headers: HTTPHeaders) async throws -> String {
        var body = ""
        try await app.testing().test(.GET, path, headers: headers) { res async in
            #expect(res.status == .ok, "\(path)")
            body = res.body.string
        }
        return body
    }

    @Test func seriesPageInEnglish() async throws {
        try await withEnglishUser { app, _, headers in
            let title = try await seedSeries(app, tmdbID: 1, name: "Dark", seasons: [0: 1, 1: 3])
            let series = try await page(app, "/tv/1", headers)
            for text in ["Season 1 · 0/3 watched", "Specials · 0/1 watched", "🔔 Follow", "Availability", "Watched whole series"] {
                #expect(series.contains(text), "\(text)")
            }
            for (number, left) in [(1, "2 episodes left"), (2, "1 episode left")] {
                let id = try await episode(app, title, 1, number).requireID()
                try await app.testing().test(.POST, "/tv/1/episodes/1/\(number)/watch", headers: headers.adding(.htmx)) { res async in
                    #expect(res.status == .ok, "\(id)")
                }
                let home = try await page(app, "/", headers)
                #expect(home.contains(left))
                #expect(home.contains("Up next: S01E0\(number + 1) · “Folge 1x\(number + 1)”"))
            }
        }
    }

    @Test func trackingErrorsInEnglish() async throws {
        try await withEnglishUser { app, _, headers in
            try await seedMovie(app, tmdbID: 2)
            for (path, form, message) in [("/movie/2/watch", "day=2999-01-01", "The date is in the future."),
                                          ("/movie/2/rating", "rating=11", "The rating must be between 1 and 10.")] {
                var headers = headers.adding(.htmx)
                headers.contentType = .urlEncodedForm
                try await app.testing().test(.POST, path, headers: headers, body: ByteBuffer(string: form)) { res async in
                    #expect(res.status == .unprocessableEntity)
                    #expect(res.body.string.contains(message))
                }
            }
        }
    }

    @Test func labelsInEnglish() {
        AppLanguage.$override.withValue(.english) {
            #expect([StreamingService.cinema, .purchased, .other].map(\.label) == ["Cinema", "Purchased", "Other"])
            #expect([Genre.comedy, .crime, .romance, .tvMovie].map(\.label) == ["Comedy", "Crime", "Romance", "TV movie"])
            #expect(StreamingService.primeVideo.watchLink(for: "Dark")?.url.hasPrefix("https://www.amazon.com/") == true)
            #expect(TMDBError.unauthorized.description == "invalid token (HTTP 401)")
            #expect(StreamingSettingsService.regionMessage == "Unknown country.")
        }
        #expect(StreamingSettingsService.regionMessage == "Unbekanntes Land.")
    }

    // MARK: Statistics

    /// Adds a dated viewing.
    func watch(_ app: Application, _ user: User, _ title: Title, _ episode: Episode? = nil, on date: String?) async throws {
        try await Watch(userID: user.requireID(), titleID: title.requireID(), episodeID: episode?.requireID(), watchedOn: date,
                        service: nil, origin: .manual).save(on: app.db)
    }

    @Test func statsInEnglish() async throws {
        try await withEnglishUser { app, user, headers in
            let show = try await seedSeries(app, tmdbID: 1, name: "Dark", seasons: [1: 2], runtime: 50)
            try await watch(app, user, show, try await episode(app, show, 1, 1), on: "2026-11-06")
            try await watch(app, user, try await seedMovie(app, tmdbID: 2, name: "Matrix"), on: "2026-11-06")
            try await watch(app, user, show, try await episode(app, show, 1, 2), on: "2025-11-06")
            let stats = try await page(app, "/stats?year=2026", headers)
            for text in ["<h1>Statistics</h1>", "1 episode · 50 min", "Nov: 50 min · 1 episode (50 min), 1 movie (0 min)", "November",
                         "1 viewing without a known runtime is not included in the time.", "±0% vs. 2025", "View year in review 2026 →"] {
                #expect(stats.contains(text), "\(text)")
            }
        }
    }

    @Test func yearReviewInEnglish() async throws {
        try await withEnglishUser { app, user, headers in
            let show = try await seedSeries(app, tmdbID: 1, name: "Dark", seasons: [1: 3], runtime: 50)
            try await watch(app, user, show, try await episode(app, show, 1, 1), on: "2026-11-07")
            let oneDay = try await page(app, "/stats/rueckblick?year=2026", headers)
            #expect(oneDay.contains("Year in review 2026"))
            #expect(oneDay.contains("spread over 1 day on which you watched something."))
            #expect(oneDay.contains("Saturday is your TV day"))
            #expect(oneDay.contains("You watched the most in November"))
            try await watch(app, user, show, try await episode(app, show, 1, 2), on: "2026-11-06")
            #expect(try await page(app, "/stats/rueckblick?year=2026", headers).contains("spread over 2 days on which"))
            #expect(try await page(app, "/stats/rueckblick?year=2019", headers).contains("There is nothing to look back on for 2019."))
        }
    }

    // MARK: Imports

    /// Uploads `text` as the file `name` to `path` and returns the page.
    func upload(_ app: Application, _ path: String, _ text: String, name: String, _ headers: HTTPHeaders,
                status: HTTPStatus = .ok) async throws -> String {
        struct Form: Content { var file: File }
        var body = ""
        try await app.testing().test(.POST, path, headers: headers, beforeRequest: { req in
            try req.content.encode(Form(file: File(data: ByteBuffer(string: text), filename: name)), as: .formData)
        }, afterResponse: { res async in
            #expect(res.status == status)
            body = res.body.string
        })
        return body
    }

    @Test func importPagesInEnglish() async throws {
        try await withEnglishUser { app, _, headers in
            let netflix = try await upload(app, "/import", "a,b\n1,2\n", name: "x.csv", headers, status: .unprocessableEntity)
            #expect(netflix.contains("This is not a Netflix viewing history"))
            #expect(netflix.contains("NetflixViewingHistory.csv"))
            #expect(netflix.contains("Download all"))
            #expect(germanWords(in: readableText(of: netflix)).isEmpty, "\(germanWords(in: readableText(of: netflix)))")

            #expect(try await page(app, "/import/standard", headers).contains("Download sample file"))
            let standard = try await upload(app, "/import/standard", "type,title\nmovie,Matrix\nnonsense,X\n", name: "x.csv", headers)
            #expect(standard.contains("1 title added"))
            #expect(standard.contains("1 row skipped"))
            #expect(germanWords(in: readableText(of: standard)).isEmpty, "\(germanWords(in: readableText(of: standard)))")
        }
    }

    // MARK: Account, administration and sign-in

    /// Sends a form and returns the page.
    func submit(_ app: Application, _ path: String, _ fields: [String: String], _ headers: HTTPHeaders, status: HTTPStatus) async throws -> String {
        var body = ""
        try await app.testing().test(.POST, path, headers: headers, beforeRequest: { req in
            try req.content.encode(fields, as: .urlEncodedForm)
        }, afterResponse: { res async in
            #expect(res.status == status, "\(path)")
            body = res.body.string
        })
        return body
    }

    @Test func signInInEnglish() async throws {
        try await withTestApp(config: .testingEnglish, mail: FakeMailSender()) { app in
            try await AppLanguage.$override.withValue(nil) {
                _ = try await createUser(app, "anna")
                let wrong = try await submit(app, "/login", ["username": "anna", "password": "nope"], .sameOrigin, status: .ok)
                #expect(wrong.contains("Wrong username or password."))
                #expect(germanWords(in: readableText(of: wrong)).isEmpty)
                try await configureMail(app)
                #expect(try await page(app, "/login", [:]).contains("Forgot password?"))
                let answer = try await submit(app, "/forgot-password", ["username": "anna"], .sameOrigin, status: .ok)
                #expect(answer.contains("If the account exists and has an e-mail address, a mail is on its way. The link is valid for one hour."))
                #expect(germanWords(in: readableText(of: answer)).isEmpty)
            }
        }
    }

    @Test func accountInEnglish() async throws {
        try await withEnglishUser { app, _, headers in
            let account = try await page(app, "/account", headers)
            for title in ["TMDB token", "Followed series", "Streaming services", "Notifications", "Devices", "Change password"] {
                #expect(account.contains(title), "\(title)")
            }
            #expect(germanWords(in: readableText(of: account)).isEmpty, "\(germanWords(in: readableText(of: account)))")
        }
    }

    @Test func adminInEnglish() async throws {
        try await withEnglishUser(isAdmin: true) { app, _, headers in
            let system = try await page(app, "/admin/system", headers)
            #expect(system.contains("Installed: "))
            #expect(germanWords(in: readableText(of: system)).isEmpty, "\(germanWords(in: readableText(of: system)))")
            #expect(try await page(app, "/admin/users", headers).contains("<h1>Users</h1>"))
            let users = try await submit(app, "/admin/users", ["username": "ben", "password": "abc"], headers, status: .unprocessableEntity)
            #expect(users.contains("The password must have at least 8 characters."))
            #expect(germanWords(in: readableText(of: users)).isEmpty, "\(germanWords(in: readableText(of: users)))")
        }
    }

    @Test func messagesFollowTheLanguage() {
        for (language, text) in [(AppLanguage.german, "Passwort muss mindestens 8 Zeichen haben."),
                                 (.english, "The password must have at least 8 characters."),
                                 (.german, "Passwort muss mindestens 8 Zeichen haben.")] {
            AppLanguage.$override.withValue(language) { #expect(AccountValidation.passwordMessage == text) }
        }
    }

    // MARK: App API

    /// Status, code and message of an API error.
    struct APIFailure: Content, Equatable { var code: String; var message: String }

    /// The same failing requests on a server of each language.
    func apiFailures(_ config: AppConfig) async throws -> [APIFailure] {
        var failures: [APIFailure] = []
        try await withTestApp(config: config) { app in
            try await AppLanguage.$override.withValue(nil) {
                let user = try await createUser(app, "anna")
                let token = try await apiToken(app, user)
                for (path, headers) in [("/api/v1/me", HTTPHeaders()), ("/api/v1/series/1", .bearer(token)), ("/api/v1/nope", .bearer(token)),
                                        ("/api/v1/admin/users", .bearer(token))] {
                    try await app.testing().test(.GET, path, headers: headers) { res async throws in
                        failures.append(try res.content.decode(APIFailure.self))
                    }
                }
            }
        }
        return failures
    }

    @Test func apiMessagesInEnglish() async throws {
        let german = try await apiFailures(.testing), english = try await apiFailures(.testingEnglish)
        #expect(english.first == APIFailure(code: "unauthorized", message: "Not signed in – please reconnect the app."))
        #expect(english.map(\.code) == german.map(\.code))
        #expect(zip(english, german).allSatisfy { $0.message != $1.message }, "\(english) \(german)")
        for failure in english { #expect(germanWords(in: failure.message).isEmpty, "\(failure)") }
    }

    @Test(arguments: [(AppConfig.testing, ["Deutschland", "Österreich", "Zzyland"], ["DE", "AT", "XX"]),
                      (.testingEnglish, ["Austria", "Germany", "Zzyland"], ["AT", "DE", "XX"])])
    func regionsAreNamedInTheServersLanguage(config: AppConfig, names: [String], codes: [String]) async throws {
        struct Region: Content { var code: String; var name: String }
        let tmdb = FakeTMDBClient()
        tmdb.setRegions([TMDBRegion(code: "DE", name: "Allemagne"), TMDBRegion(code: "XX", name: "Zzyland"), TMDBRegion(code: "AT", name: "Autriche")])
        try await withTestApp(config: config, tmdb: tmdb) { app in
            try await AppLanguage.$override.withValue(nil) {
                let user = try await createUser(app, "anna", tmdbToken: try app.tokenCipher.seal("tok"))
                try await app.testing().test(.GET, "/api/v1/streaming-regions", headers: .bearer(try await apiToken(app, user))) { res async throws in
                    let regions = try res.content.decode([Region].self)
                    #expect(regions.map(\.code) == codes)
                    #expect(regions.map(\.name) == names)
                }
                let account = try await page(app, "/account", login(app, "anna"))
                for name in names { #expect(account.contains(">\(name)</option>"), "\(name)") }
            }
        }
    }

    // MARK: Startup

    @Test func englishStartupErrors() async throws {
        var config = AppConfig.testingEnglish
        config.tokenKey = "short"
        do {
            try await withTestApp(config: config) { _ in }
            Issue.record("an invalid TOKEN_KEY must stop the start")
        } catch let error as ConfigError {
            #expect(error.description == "TOKEN_KEY: expected 32 bytes as Base64 (e.g. `openssl rand -base64 32`).")
        }
        let hints = try AppLanguage.$override.withValue(.english) {
            try AppConfig.fromEnvironment(["TMDB_LANGUAGE": "en-US", "PASSWORD_LOGIN": "false", "OIDC_ISSUER": "https://x"]).environmentHints
        }
        #expect(hints.count == 2)
        for hint in hints + [AppLanguage.$override.withValue(.english) { ConfigError.missing("X").description }] {
            #expect(germanWords(in: hint).isEmpty, "\(hint)")
        }
    }

    // MARK: Source scan

    @Test func scannerFindsGermanLiterals() {
        #expect(germanLiterals(in: #"p { "Konto" }"#) == ["Konto"])
        #expect(germanLiterals(in: #"p { loc("Konto", "Account") }"#) == [])
        #expect(germanLiterals(in: "/// „Konto“\n/* Konto \"Suche\" */ let a = 1") == [])
        #expect(germanLiterals(in: #""abc" // "Konto""#) == [])
        #expect(germanLiterals(in: #"logger.info(.loc("Konto", "Account"))"#) == [])
        #expect(germanLiterals(in: #"logger.info(.info("Konto"), bloc("Suche"))"#) == ["Konto", "Suche"])
        #expect(germanLiterals(in: #"loc("\(n) \(n == 1 ? "Folge" : "Folgen")", "x")"#) == [])
        #expect(germanLiterals(in: #""\(n) \(n == 1 ? "Folge" : "Folgen")""#) == ["Folge", "Folgen"])
        #expect(germanLiterals(in: "let a = \"\"\"\n    Hallo \"du\",\n    dein Konto\n    \"\"\"").count == 1)
        #expect(germanLiterals(in: ##"block("Konto")"##) == ["Konto"])
        #expect(germanLiterals(in: ##"let r = #"{"a":"Konto"}"#; loc(")", "("); "Suche""##) == [#"{"a":"Konto"}"#, "Suche"])
    }

    @Test func sourcesHaveNoGermanOutsideLoc() throws {
        for (path, source) in try appSources() {
            let found = germanLiterals(in: source).filter { !(Self.allowedLiterals[path] ?? []).contains($0) }
            #expect(found.isEmpty, "\(path): \(found)")
        }
    }
}
