import Foundation
import NIOConcurrencyHelpers
import Vapor

/// The language of everything a user or admin reads: UI, mails, API messages, log and commands. One per server, chosen by
/// `TMDB_LANGUAGE`, so texts and TMDB data always match.
enum AppLanguage: String, Sendable {
    case german = "de"
    case english = "en"

    /// Reads the language from a TMDB language tag: German for `de…`, English for everything else.
    /// - Parameter tmdbLanguage: A tag such as `de-DE`, `de_AT` or `en-US` (any case).
    init(tmdbLanguage: String) {
        let first = languageSubtag(tmdbLanguage)
        self = first == "de" ? .german : .english
    }

    /// Language of the current task; nil means the process default. `LanguageMiddleware` sets it per request, so apps in
    /// different languages can run in one (test) process.
    @TaskLocal static var override: AppLanguage?

    /// The process default behind `setProcessDefault(_:)`.
    private static let processDefault = NIOLockedValueBox(AppLanguage.german)

    /// Sets the language used wherever no task-local one is set (background jobs, commands, startup).
    /// - Parameter language: The server's language.
    static func setProcessDefault(_ language: AppLanguage) {
        processDefault.withLockedValue { $0 = language }
    }

    /// The language to use now.
    static var current: AppLanguage { override ?? processDefault.withLockedValue { $0 } }

    /// Locale for sorting names.
    var locale: Locale { Locale(identifier: self == .german ? "de_DE" : "en_US") }
}

/// The text in the current language; only that one is evaluated.
///
/// Never store the result in a `static let`: it would freeze the language of the first use.
/// - Parameters:
///   - german: The German text.
///   - english: The English text.
/// - Returns: One of the two.
func loc(_ german: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    AppLanguage.current == .german ? german() : english()
}

extension Logger.Message {
    /// `loc` for log lines: `logger.info(.loc("…", "…"))`.
    /// - Parameters:
    ///   - german: The German text.
    ///   - english: The English text.
    /// - Returns: The message in the server's language.
    static func loc(_ german: @autoclosure () -> String, _ english: @autoclosure () -> String) -> Logger.Message {
        Logger.Message(stringLiteral: App.loc(german(), english()))
    }
}

/// The language part of a tag: `de` for `de-DE`, `de_AT` or `DE`.
/// - Parameter tag: A language tag such as the value of `TMDB_LANGUAGE`.
/// - Returns: The first part in lowercase; nil for an empty tag.
func languageSubtag(_ tag: String) -> String? {
    tag.split { $0 == "-" || $0 == "_" }.first?.lowercased()
}
