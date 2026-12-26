import Fluent
import Foundation

/// State of a standard import entry (`import_entries.status`).
///
/// - `pending`: waiting for the `ImportWorker` (an `error` means the last attempt failed).
/// - `imported`: recorded for `tmdbID`.
/// - `review`: unclear; the user picks from the candidates.
enum ImportEntryStatus: String, Codable, Sendable {
    case pending, imported, review
    /// TMDB found nothing; the user can search with their own words.
    case notFound = "not_found"
    /// The user skipped the entry.
    case skipped
}

/// One title of an uploaded standard import file, waiting for (or done with) its TMDB match
/// (spec `2026-11-19-standard-import-design.md` §5).
final class ImportEntry: Model, @unchecked Sendable {
    static let schema = "import_entries"

    @ID(key: .id) var id: UUID?
    @Parent(key: "user_id") var user: User
    @Field(key: "position") var position: Int
    /// `TitleKind` raw value.
    @Field(key: "kind") var kind: String
    @Field(key: "title") var title: String
    @OptionalField(key: "year") var year: Int?
    /// `tmdb_id` from the file.
    @OptionalField(key: "tmdb_hint") var tmdbHint: Int?
    @OptionalField(key: "imdb_id") var imdbID: String?
    /// JSON `[ImportWatch]`.
    @Field(key: "watches") var watches: String
    @OptionalField(key: "rating") var rating: Int?
    @OptionalField(key: "comment") var comment: String?
    @Field(key: "status") var status: String
    /// The matched TMDB id.
    @OptionalField(key: "tmdb_id") var tmdbID: Int?
    /// JSON `[TMDBSearchResult]` for review.
    @OptionalField(key: "candidates") var candidates: String?
    @Field(key: "missing_episodes") var missingEpisodes: Int
    @Field(key: "added_watches") var addedWatches: Int
    @OptionalField(key: "error") var error: String?
    /// JSON `ImportExtras`; set exactly for titles of a WatchSwifty export.
    @OptionalField(key: "extras") var extras: String?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    /// Creates an empty model for Fluent.
    init() {}

    /// Creates a pending entry from a parsed title.
    /// - Parameters:
    ///   - userID: The owner.
    ///   - position: The title's order in the file.
    ///   - draft: The grouped title with its viewings.
    init(userID: UUID, position: Int, draft: ImportDraft) {
        self.$user.id = userID
        self.position = position
        self.kind = draft.kind.rawValue
        self.title = draft.title
        self.year = draft.year
        self.tmdbHint = draft.tmdbHint
        self.imdbID = draft.imdbID
        self.watches = Self.encode(draft.watches) ?? "[]"
        self.rating = draft.rating
        self.comment = draft.comment
        self.extras = draft.extras.flatMap(Self.encode)
        self.status = ImportEntryStatus.pending.rawValue
        self.missingEpisodes = 0
        self.addedWatches = 0
    }

    /// The typed `status`; unknown values read as `pending`.
    var entryStatus: ImportEntryStatus { ImportEntryStatus(rawValue: status) ?? .pending }
    /// The typed `kind`; unknown values read as `.movie`.
    var titleKind: TitleKind { TitleKind(rawValue: kind) ?? .movie }

    /// The decoded viewings (empty when undecodable).
    var watchList: [ImportWatch] {
        (try? JSONDecoder().decode([ImportWatch].self, from: Data(watches.utf8))) ?? []
    }

    /// The decoded extras of a WatchSwifty export; nil for a CSV entry.
    var extrasValue: ImportExtras? {
        extras.flatMap { try? JSONDecoder().decode(ImportExtras.self, from: Data($0.utf8)) }
    }

    /// The decoded review candidates (empty when none or undecodable).
    var candidateList: [TMDBSearchResult] {
        guard let candidates else { return [] }
        return (try? JSONDecoder().decode([TMDBSearchResult].self, from: Data(candidates.utf8))) ?? []
    }

    /// Stores the review candidates (an empty list clears them).
    /// - Parameter results: The candidates to store.
    func setCandidates(_ results: [TMDBSearchResult]) {
        candidates = results.isEmpty ? nil : Self.encode(results)
    }

    /// JSON-encodes a value as a UTF-8 string.
    /// - Parameter value: The value to encode.
    /// - Returns: The JSON text, or nil when encoding fails.
    private static func encode<T: Encodable>(_ value: T) -> String? {
        (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) }
    }
}

/// Creates the `import_entries` table of the standard import.
struct CreateImportEntry: AsyncMigration {
    /// Creates the table.
    func prepare(on database: any Database) async throws {
        try await database.schema(ImportEntry.schema)
            .id()
            .field("user_id", .uuid, .required, .references(User.schema, .id, onDelete: .cascade))
            .field("position", .int, .required)
            .field("kind", .string, .required)
            .field("title", .string, .required)
            .field("year", .int)
            .field("tmdb_hint", .int)
            .field("imdb_id", .string)
            .field("watches", .string, .required)
            .field("rating", .int)
            .field("comment", .string)
            .field("status", .string, .required)
            .field("tmdb_id", .int)
            .field("candidates", .string)
            .field("missing_episodes", .int, .required)
            .field("added_watches", .int, .required)
            .field("error", .string)
            .field("created_at", .datetime)
            .create()
    }

    /// Drops the table.
    func revert(on database: any Database) async throws {
        try await database.schema(ImportEntry.schema).delete()
    }
}

/// Adds what a WatchSwifty export brings beyond the CSV fields.
struct AddImportEntryExtras: AsyncMigration {
    /// Adds the `extras` column to `import_entries`.
    func prepare(on database: any Database) async throws {
        try await database.schema(ImportEntry.schema).field("extras", .string).update()
    }

    /// Removes the `extras` column from `import_entries`.
    func revert(on database: any Database) async throws {
        try await database.schema(ImportEntry.schema).deleteField("extras").update()
    }
}

/// Result of a standard import upload.
struct ImportUploadSummary: Sendable, Equatable {
    /// Titles (entries) created.
    let titles: Int
    /// Lines (CSV) or entries (export) skipped for an unknown type, a missing title or missing season/episode.
    let skippedRows: Int
    /// Whether the file was a WatchSwifty export (JSON).
    var isExport = false
}

/// The user's standard import list: upload, retry, skip, lookup.
struct ImportEntryService {
    /// Titles one upload may hold; far above a real history, but it bounds what the page and the worker handle per
    /// user (like `ImportService.maxStoredRows` for Netflix).
    static let maxTitles = 20_000
    /// Largest accepted CSV (5 MB).
    static let maxCSVBytes = 5 * 1024 * 1024
    /// Largest accepted WatchSwifty export (20 MB): an account may hold 200,000 Netflix rows, about 15 MB as JSON.
    static let maxExportBytes = 20 * 1024 * 1024

    let db: any Database
    var maxTitles = ImportEntryService.maxTitles

    /// Error for a file without a recognizable header.
    static var noHeaderMessage: String {
        loc("Kein Standard-Import erkannt – erwartet wird eine CSV mit einer Kopfzeile, die „type“ und „title“ enthält.",
            "No standard import found – expected a CSV with a header line that contains “type” and “title”.")
    }
    /// Error for a file without any usable title.
    static var emptyMessage: String {
        loc("Die Datei enthält keine Titel.", "The file contains no titles.")
    }
    /// Error for a JSON file that is no WatchSwifty export.
    static var notAnExportMessage: String {
        loc("Die Datei ist kein WatchSwifty-Export.", "The file is not a WatchSwifty export.")
    }
    /// Error for an export this server is too old for.
    static var newerExportMessage: String {
        loc("Der Export stammt aus einer neueren WatchSwifty-Version. Bitte aktualisiere zuerst diesen Server.",
            "The export comes from a newer WatchSwifty version. Please update this server first.")
    }

    /// Error for a file with more titles than allowed.
    /// - Parameter limit: The maximum number of titles.
    /// - Returns: The localized message.
    static func tooManyTitlesMessage(limit: Int) -> String {
        loc("Die Datei enthält mehr als \(groupedThousands(limit)) Titel – bitte in mehrere Dateien aufteilen.",
            "The file contains more than \(groupedThousands(limit)) titles – please split it into several files.")
    }

    /// A new upload replaces the user's earlier entries (watches already recorded stay).
    ///
    /// - Parameters:
    ///   - userID: The owner.
    ///   - drafts: The new titles, in file order.
    /// - Throws: A database error (the replacement is one transaction).
    func replace(userID: UUID, drafts: [ImportDraft]) async throws {
        try await db.transaction { db in
            try await ImportEntry.query(on: db).filter(\.$user.$id == userID).delete()
            for (index, draft) in drafts.enumerated() {
                try await ImportEntry(userID: userID, position: index, draft: draft).save(on: db)
            }
        }
    }

    /// Takes over an uploaded file, a WatchSwifty export (JSON) or a CSV, recognised by its content.
    ///
    /// - Parameters:
    ///   - userID: The uploading user.
    ///   - data: The file content.
    /// - Returns: How many titles were taken over and how many lines or entries were skipped.
    /// - Throws: `APIError.payloadTooLarge` above the limit of the format, `APIError.validation` for a file that cannot
    ///   be used, or a database error.
    func upload(userID: UUID, data: Data) async throws -> ImportUploadSummary {
        guard isExportFile(data) else {
            guard data.count <= Self.maxCSVBytes else { throw APIError.payloadTooLarge }
            return try await upload(userID: userID, text: try uploadedText(data, allowLatin: true))
        }
        guard data.count <= Self.maxExportBytes else { throw APIError.payloadTooLarge }
        let file: (drafts: [ImportDraft], skipped: Int)
        do {
            file = try parseExportFile(data)
        } catch ExportFileError.newerVersion {
            throw APIError.validation(Self.newerExportMessage)
        } catch {
            throw APIError.validation(Self.notAnExportMessage)
        }
        try await store(userID: userID, drafts: file.drafts)
        let username = await User.logName(id: userID, on: db)
        db.logger.info(.loc("Export-Import von \(username): \(file.drafts.count) Titel, \(countLabel(file.skipped, "Eintrag", "Einträge")) übersprungen",
                           "Export import by \(username): \(countLabel(file.drafts.count, "title", "titles")), \(countLabel(file.skipped, "entry", "entries")) skipped"))
        return ImportUploadSummary(titles: file.drafts.count, skippedRows: file.skipped, isExport: true)
    }

    /// Replaces the user's entries after checking the number of titles.
    ///
    /// - Parameters:
    ///   - userID: The owner.
    ///   - drafts: The titles of the file.
    /// - Throws: `APIError.validation` with `emptyMessage` or `tooManyTitlesMessage(limit:)`, or a database error.
    private func store(userID: UUID, drafts: [ImportDraft]) async throws {
        guard !drafts.isEmpty else { throw APIError.validation(Self.emptyMessage) }
        guard drafts.count <= maxTitles else { throw APIError.validation(Self.tooManyTitlesMessage(limit: maxTitles)) }
        try await replace(userID: userID, drafts: drafts)
    }

    /// Parses an uploaded CSV and replaces the user's earlier entries; the counts are logged with the username.
    ///
    /// - Parameters:
    ///   - userID: The uploading user.
    ///   - text: The decoded file content.
    /// - Returns: How many titles were taken over and how many lines were skipped.
    /// - Throws: `APIError.validation` with `noHeaderMessage`, `emptyMessage` or `tooManyTitlesMessage(limit:)`, or a
    ///   database error.
    func upload(userID: UUID, text: String) async throws -> ImportUploadSummary {
        let file: StandardImportFile
        do {
            file = try parseStandardImport(text)
        } catch {
            throw APIError.validation(Self.noHeaderMessage)
        }
        let drafts = groupStandardImport(file.rows)
        try await store(userID: userID, drafts: drafts)
        let username = await User.logName(id: userID, on: db)
        db.logger.info(.loc("Standard-Import von \(username): \(drafts.count) Titel, \(countLabel(file.skippedRows, "Zeile", "Zeilen")) übersprungen",
                           "Standard import by \(username): \(countLabel(drafts.count, "title", "titles")), \(countLabel(file.skippedRows, "row", "rows")) skipped"))
        return ImportUploadSummary(titles: drafts.count, skippedRows: file.skippedRows)
    }

    /// Clears the errors of entries still waiting for TMDB so the worker tries them again.
    ///
    /// - Parameter userID: The owner of the entries.
    /// - Throws: A database error.
    func retry(userID: UUID) async throws {
        for entry in try await entries(userID: userID) where entry.entryStatus == .pending && entry.error != nil {
            entry.error = nil
            try await entry.save(on: db)
        }
    }

    /// Marks one of the user's entries as skipped.
    /// - Parameters:
    ///   - userID: The logged-in user.
    ///   - id: The entry.
    /// - Returns: The updated entry.
    /// - Throws: `TrackingError.notFound` for a foreign or unknown entry.
    func skip(userID: UUID, id: UUID) async throws -> ImportEntry {
        let entry = try await ownEntry(userID: userID, id: id)
        entry.status = ImportEntryStatus.skipped.rawValue
        try await entry.save(on: db)
        return entry
    }

    /// The user's entries in file order.
    /// - Parameter userID: The owner.
    /// - Returns: All entries of the user's current upload.
    /// - Throws: A database error.
    func entries(userID: UUID) async throws -> [ImportEntry] {
        try await ImportEntry.query(on: db).filter(\.$user.$id == userID).sort(\.$position).all()
    }

    /// Loads an entry through its owner.
    /// - Parameters:
    ///   - userID: The logged-in user.
    ///   - id: The entry.
    /// - Returns: The user's entry.
    /// - Throws: `TrackingError.notFound` when it does not exist or belongs to someone else.
    func ownEntry(userID: UUID, id: UUID) async throws -> ImportEntry {
        guard let entry = try await ImportEntry.find(id, on: db), entry.$user.id == userID else { throw TrackingError.notFound }
        return entry
    }
}
