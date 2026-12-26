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
    ]

    /// Files whose texts are not translated yet.
    static let pendingFiles: Set<String> = [
        "API/APIAuthorizeController.swift",
        "API/APIContext.swift",
        "API/APIError.swift",
        "API/APIHandler+Account.swift",
        "API/APIHandler+Admin.swift",
        "API/APIHandler+Availability.swift",
        "API/APIHandler+NetflixImport.swift",
        "API/APIHandler+Notifications.swift",
        "API/APIHandler+Series.swift",
        "API/APIHandler+StandardImport.swift",
        "API/APIUpload.swift",
        "API/DeviceNoticeService.swift",
        "Account/AccountController.swift",
        "Account/AccountService.swift",
        "Admin/AdminConfirmation.swift",
        "Admin/AdminUsersController.swift",
        "Admin/SystemController.swift",
        "Admin/UpdateCheck.swift",
        "Admin/UserAdminService.swift",
        "Auth/AccountValidation.swift",
        "Auth/AdminBootstrap.swift",
        "Auth/AuthController.swift",
        "Auth/ForgotPasswordService.swift",
        "Auth/OIDC/LiveOIDCProvider.swift",
        "Auth/OIDC/LoginSettings.swift",
        "Auth/OIDC/OIDCCommands.swift",
        "Auth/OIDC/OIDCController.swift",
        "Auth/OIDC/OIDCIdentity.swift",
        "Auth/OIDC/OIDCLoginService.swift",
        "Auth/OIDC/OIDCSettings.swift",
        "Auth/OIDC/OIDCTokenValidator.swift",
        "Auth/PasswordResetController.swift",
        "Auth/PasswordTokenService.swift",
        "Auth/ResetPasswordCommand.swift",
        "Auth/TokenCipher.swift",
        "Availability/AvailabilityPass.swift",
        "Availability/StreamingSettingsService.swift",
        "Availability/WatchLaterService.swift",
        "Catalog/CatalogMaintenance.swift",
        "Catalog/CatalogService.swift",
        "Catalog/DailyRefresh.swift",
        "Catalog/Genre.swift",
        "Catalog/LibraryRefresh.swift",
        "Config/AppConfig.swift",
        "Config/AppVersion.swift",
        "Config/DataDirectory.swift",
        "Export/DataExportService.swift",
        "Import/EpisodeMatcher.swift",
        "Import/FilmListMigrations.swift",
        "Import/ImportController.swift",
        "Import/ImportEntry.swift",
        "Import/ImportService.swift",
        "Import/ImportStateService.swift",
        "Import/MatchingWorker.swift",
        "Import/NetflixTitleParser.swift",
        "Import/StandardImportController.swift",
        "Import/StandardImporter.swift",
        "Import/TitleNormalizer.swift",
        "Mail/EmailAddress.swift",
        "Mail/MailSender.swift",
        "Mail/MailSettings.swift",
        "Mail/MailSettingsService.swift",
        "Mail/MailTexts.swift",
        "Notify/NotificationPass.swift",
        "Notify/NotificationPrefsService.swift",
        "Notify/NotificationService.swift",
        "Notify/NotificationSettingsService.swift",
        "Notify/NotificationTexts.swift",
        "Notify/WebhookSender.swift",
        "TMDB/TMDBClient.swift",
        "Tracking/HistoryController.swift",
        "Tracking/SearchService.swift",
        "Tracking/StatsService.swift",
        "Tracking/StreamingService.swift",
        "Tracking/TitleController.swift",
        "Web/AssetVersion.swift",
        "Web/Components/AvailabilityBlock.swift",
        "Web/Components/CommentBox.swift",
        "Web/Components/ContinueCardView.swift",
        "Web/Components/FollowToggle.swift",
        "Web/Components/HistoryRow.swift",
        "Web/Components/ImportComponents.swift",
        "Web/Components/LibraryRefreshStatus.swift",
        "Web/Components/NewEpisodesBox.swift",
        "Web/Components/RatingControl.swift",
        "Web/Components/SeasonSection.swift",
        "Web/Components/StatsCharts.swift",
        "Web/Components/StreamingProviders.swift",
        "Web/Components/WatchForm.swift",
        "Web/Components/WatchLaterToggle.swift",
        "Web/Components/WatchList.swift",
        "Web/Pages/AccountPage.swift",
        "Web/Pages/AdminUsersPage.swift",
        "Web/Pages/AuthorizePage.swift",
        "Web/Pages/ForgotPasswordPage.swift",
        "Web/Pages/HistoryPage.swift",
        "Web/Pages/ImportPage.swift",
        "Web/Pages/LibraryPage.swift",
        "Web/Pages/LinkConfirmPage.swift",
        "Web/Pages/LoginPage.swift",
        "Web/Pages/MoviePage.swift",
        "Web/Pages/NewAccountPage.swift",
        "Web/Pages/ResetPasswordPage.swift",
        "Web/Pages/SearchPage.swift",
        "Web/Pages/SeriesPage.swift",
        "Web/Pages/StandardImportPage.swift",
        "Web/Pages/StatsPage.swift",
        "Web/Pages/SystemPage.swift",
        "Web/Pages/WatchLaterPage.swift",
        "Web/Pages/YearReviewPage.swift",
        "configure.swift",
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

    // MARK: Source scan

    @Test func scannerFindsGermanLiterals() {
        #expect(germanLiterals(in: #"p { "Konto" }"#) == ["Konto"])
        #expect(germanLiterals(in: #"p { loc("Konto", "Account") }"#) == [])
        #expect(germanLiterals(in: "/// „Konto“\n/* Konto \"Suche\" */ let a = 1") == [])
        #expect(germanLiterals(in: #""abc" // "Konto""#) == [])
        #expect(germanLiterals(in: #"loc("\(n) \(n == 1 ? "Folge" : "Folgen")", "x")"#) == [])
        #expect(germanLiterals(in: #""\(n) \(n == 1 ? "Folge" : "Folgen")""#) == ["Folge", "Folgen"])
        #expect(germanLiterals(in: "let a = \"\"\"\n    Hallo \"du\",\n    dein Konto\n    \"\"\"").count == 1)
        #expect(germanLiterals(in: ##"block("Konto")"##) == ["Konto"])
        #expect(germanLiterals(in: ##"let r = #"{"a":"Konto"}"#; loc(")", "("); "Suche""##) == [#"{"a":"Konto"}"#, "Suche"])
    }

    @Test func sourcesHaveNoGermanOutsideLoc() throws {
        var finished: Set<String> = []
        for (path, source) in try appSources() {
            let found = germanLiterals(in: source).filter { !(Self.allowedLiterals[path] ?? []).contains($0) }
            if Self.pendingFiles.contains(path) {
                if found.isEmpty { finished.insert(path) }
            } else {
                #expect(found.isEmpty, "\(path): \(found)")
            }
        }
        #expect(finished.isEmpty, "no longer pending: \(finished.sorted())")
    }
}
