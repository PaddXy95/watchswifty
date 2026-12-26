@testable import App
import Testing
import VaporTesting

@Suite("AppLanguage")
struct AppLanguageTests {
    @Test(arguments: ["de", "de-DE", "de_AT", "DE"]) func readsGerman(tag: String) {
        #expect(AppLanguage(tmdbLanguage: tag) == .german)
    }

    @Test(arguments: ["en-US", "fr", "den", "zh-Hant-TW"]) func everythingElseIsEnglish(tag: String) {
        #expect(AppLanguage(tmdbLanguage: tag) == .english)
    }

    @Test func environmentNormalizesTheTag() throws {
        #expect(try AppConfig.fromEnvironment(["TMDB_LANGUAGE": " de_AT "]).tmdbLanguage == "de-AT")
        #expect(try AppConfig.fromEnvironment(["TMDB_LANGUAGE": ""]).tmdbLanguage == "de-DE")
        #expect(try AppConfig.fromEnvironment([:]).tmdbLanguage == "de-DE")
        #expect(try AppConfig.fromEnvironment(["TMDB_LANGUAGE": " en "]).language == .english)
    }

    @Test(arguments: [("en-US", "US"), ("de-AT", "AT"), ("en-gb", "GB"), ("zh-Hant-TW", "TW"), ("de", "DE"), ("en", "US"), ("fr", "US"),
                      ("es-419", "US"), ("de-DE", "DE")])
    func defaultRegionFromTheTag(tag: String, region: String) throws {
        #expect(try AppConfig.fromEnvironment(["TMDB_LANGUAGE": tag]).defaultRegion == region)
    }

    @Test func locEvaluatesOnlyOneSide() {
        var unused = 0
        func count(_ text: String) -> String { unused += 1; return text }
        AppLanguage.$override.withValue(.english) {
            #expect(loc(count("Konto"), "Account") == "Account")
        }
        AppLanguage.$override.withValue(.german) {
            #expect(loc("Konto", count("Account")) == "Konto")
        }
        #expect(unused == 0)
    }

    @Test func englishAndGermanAppsRunSideBySide() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (config, tag) in [(AppConfig.testing, "de"), (.testingEnglish, "en")] {
                group.addTask {
                    try await withTestApp(config: config) { app in
                        // Without the test's own language, only the middleware can choose the right one.
                        try await AppLanguage.$override.withValue(nil) {
                            for _ in 0..<20 {
                                try await app.testing().test(.GET, "/login") { res async in
                                    #expect(res.body.string.contains("<html lang=\"\(tag)\">"))
                                }
                            }
                        }
                    }
                }
            }
            try await group.waitForAll()
        }
    }
}
