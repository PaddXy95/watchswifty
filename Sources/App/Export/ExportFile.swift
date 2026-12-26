import Foundation

/// A user's tracking data as a downloadable JSON file (spec `2026-12-25-data-export-design.md` §1).
///
/// The format is a stable interface: new optional fields keep `version`; it only rises when an older server would read
/// the file wrongly. Files of all earlier versions must stay readable (`parseExportFile(_:)`).
struct ExportFile: Codable, Sendable, Equatable {
    /// The value of `format` that identifies the file.
    static let formatName = "watchswifty-export"
    /// The version written, and the newest one that can be read.
    static let currentVersion = 1

    var format = ExportFile.formatName
    var version = ExportFile.currentVersion
    /// Day of the export (`YYYY-MM-DD`).
    var exportedOn: String
    var titles: [ExportTitle]

    enum CodingKeys: String, CodingKey {
        case format, version, titles
        case exportedOn = "exported_on"
    }

    /// The file content: compact JSON with sorted keys, so equal data gives equal bytes.
    /// - Returns: UTF-8 JSON.
    /// - Throws: An encoding error.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

/// One series or movie of an export with everything the user recorded about it. Empty values are nil, so they are left
/// out of the file.
struct ExportTitle: Codable, Sendable, Equatable {
    /// `series` or `movie`.
    var kind: String
    var title: String
    var year: Int?
    var tmdbID: Int?
    var imdbID: String?
    var rating: Int?
    var comment: String?
    /// „Beobachten“ (follow), series only.
    var following: Bool?
    /// „Ausgeblendet“ (hidden), series only.
    var hidden: Bool?
    /// Day the title was put on „Später ansehen“ (watch later).
    var watchLaterSince: String?
    var seasonComments: [ExportSeasonComment]?
    var watches: [ExportWatch]?

    enum CodingKeys: String, CodingKey {
        case kind, title, year, rating, comment, following, hidden, watches
        case tmdbID = "tmdb_id"
        case imdbID = "imdb_id"
        case watchLaterSince = "watch_later_since"
        case seasonComments = "season_comments"
    }
}

/// The comment on one season.
struct ExportSeasonComment: Codable, Sendable, Equatable {
    var season: Int
    var comment: String
}

/// One viewing; `season` and `episode` are set for series.
struct ExportWatch: Codable, Sendable, Equatable {
    var season: Int?
    var episode: Int?
    /// `YYYY-MM-DD`; nil for a viewing without a date.
    var watchedOn: String?
    /// Raw value of `StreamingService`.
    var service: String?
    /// When the viewing was entered (see `ExportTime`): „Weiterschauen“ (continue watching) places undated viewings by
    /// it. Nil for dated viewings of the Netflix import, whose time says nothing.
    var recordedAt: String?

    enum CodingKeys: String, CodingKey {
        case season, episode, service
        case watchedOn = "watched_on"
        case recordedAt = "recorded_at"
    }
}

/// Points in time as written in an export: ISO 8601 in UTC.
enum ExportTime {
    /// Formats a time without fractions, e.g. `2024-05-11T18:30:00Z`.
    /// - Parameter date: The time.
    /// - Returns: The text.
    static func string(_ date: Date) -> String {
        date.formatted(.iso8601)
    }

    /// Parses an ISO 8601 time, with or without fractions of a second.
    /// - Parameter text: The text.
    /// - Returns: The time, or nil when unreadable.
    static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: .iso8601)) ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}
