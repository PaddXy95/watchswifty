import Foundation

/// Why an uploaded JSON file could not be read as a WatchSwifty export.
enum ExportFileError: Error, Equatable {
    /// No readable JSON, or not an export.
    case notAnExport
    /// Written by a newer WatchSwifty in a format this server does not know.
    case newerVersion
}

/// Whether an uploaded file is JSON (a WatchSwifty export) rather than CSV: the first character after a BOM and white
/// space is `{`.
/// - Parameter data: The uploaded bytes.
/// - Returns: `true` for JSON.
func isExportFile(_ data: Data) -> Bool {
    withoutBOM(data).first { !Set(" \t\r\n".utf8).contains($0) } == UInt8(ascii: "{")
}

/// Drops a UTF-8 byte order mark, which some editors add.
/// - Parameter data: The bytes.
/// - Returns: The bytes without a leading BOM.
private func withoutBOM(_ data: Data) -> Data {
    data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
}

/// Reads a WatchSwifty export (`ExportFile`, spec `2026-12-25-data-export-design.md` §3).
///
/// Lenient per entry: titles without a known kind or a name and series viewings without season or episode are skipped
/// and counted; an unreadable optional value counts as missing, an unknown service as `.other`. Unknown fields are
/// ignored.
/// - Parameter data: The file content.
/// - Returns: One draft per title, always with `extras`, and the number of skipped entries.
/// - Throws: `ExportFileError`; the version is checked before the titles are read.
func parseExportFile(_ data: Data) throws -> (drafts: [ImportDraft], skipped: Int) {
    let content = withoutBOM(data)
    let decoder = JSONDecoder()
    guard let header = try? decoder.decode(Header.self, from: content), header.format == ExportFile.formatName, header.version >= 1 else {
        throw ExportFileError.notAnExport
    }
    guard header.version <= ExportFile.currentVersion else { throw ExportFileError.newerVersion }
    guard let body = try? decoder.decode(Body.self, from: content) else { throw ExportFileError.notAnExport }
    let titles = body.titles.compactMap(\.value)
    return (titles.map(\.draft), body.titles.count - titles.count + titles.reduce(0) { $0 + $1.skippedWatches })
}

/// The fields that identify the file and its format.
private struct Header: Decodable {
    let format: String
    let version: Int
}

/// The titles of the file.
private struct Body: Decodable {
    let titles: [Lenient<ParsedTitle>]

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: ExportFile.CodingKeys.self)
        titles = container.lenient([Lenient<ParsedTitle>].self, .titles) ?? []
    }
}

/// An array element that becomes nil instead of failing the whole array.
private struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

private extension KeyedDecodingContainer {
    /// An optional value; nil when missing or of the wrong type.
    /// - Parameters:
    ///   - type: The expected type.
    ///   - key: The field.
    /// - Returns: The value, or nil.
    func lenient<Value: Decodable>(_ type: Value.Type, _ key: Key) -> Value? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

/// One title, turned into a draft while decoding. Fails without a known kind or a name.
private struct ParsedTitle: Decodable {
    let draft: ImportDraft
    /// Series viewings without season or episode.
    let skippedWatches: Int

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: ExportTitle.CodingKeys.self)
        let kind: TitleKind
        switch try fields.decode(String.self, forKey: .kind) {
        case "series": kind = .tv
        case "movie": kind = .movie
        default: throw DecodingError.dataCorruptedError(forKey: .kind, in: fields, debugDescription: "Unknown kind")
        }
        let title = try fields.decode(String.self, forKey: .title).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .title, in: fields, debugDescription: "Empty title")
        }

        let rawWatches = fields.lenient([Lenient<ParsedWatch>].self, .watches) ?? []
        let watches = rawWatches.compactMap { $0.value?.watch(isSeries: kind == .tv) }
        skippedWatches = rawWatches.count - watches.count
        let seasonComments = (fields.lenient([Lenient<ExportSeasonComment>].self, .seasonComments) ?? []).compactMap(\.value)
            .compactMap { note in
                cleanComment(note.comment).flatMap { note.season >= 0 ? ImportExtras.SeasonComment(season: note.season, comment: $0) : nil }
            }
        draft = ImportDraft(
            kind: kind,
            title: String(title.prefix(maxImportTitleLength)),
            year: fields.lenient(Int.self, .year).flatMap { (1800...9999).contains($0) ? $0 : nil },
            tmdbHint: fields.lenient(Int.self, .tmdbID).flatMap { $0 > 0 ? $0 : nil },
            imdbID: fields.lenient(String.self, .imdbID).flatMap { $0.wholeMatch(of: /tt\d+/) != nil ? $0 : nil },
            watches: watches,
            rating: fields.lenient(Int.self, .rating).flatMap { (1...10).contains($0) ? $0 : nil },
            comment: cleanComment(fields.lenient(String.self, .comment)),
            extras: ImportExtras(
                following: fields.lenient(Bool.self, .following) ?? false,
                hidden: fields.lenient(Bool.self, .hidden) ?? false,
                watchLaterSince: fields.lenient(String.self, .watchLaterSince).flatMap { CalendarDay.isValid($0) ? $0 : nil },
                seasonComments: seasonComments
            )
        )
    }
}

/// One viewing as far as it is readable.
private struct ParsedWatch: Decodable {
    let season: Int?
    let episode: Int?
    let day: String?
    let service: StreamingService?
    let recordedAt: Date?

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: ExportWatch.CodingKeys.self)
        season = fields.lenient(Int.self, .season).flatMap { $0 >= 0 ? $0 : nil }
        episode = fields.lenient(Int.self, .episode).flatMap { $0 >= 0 ? $0 : nil }
        day = fields.lenient(String.self, .watchedOn).flatMap { CalendarDay.isValid($0) ? $0 : nil }
        service = fields.lenient(String.self, .service).map { StreamingService(rawValue: $0) ?? .other }
        recordedAt = fields.lenient(String.self, .recordedAt).flatMap(ExportTime.date)
    }

    /// The viewing for a draft.
    /// - Parameter isSeries: Whether the title is a series, whose viewings need season and episode.
    /// - Returns: The viewing, or nil for a series viewing without season or episode.
    func watch(isSeries: Bool) -> ImportWatch? {
        guard isSeries else { return ImportWatch(season: nil, episode: nil, day: day, service: service, recordedAt: recordedAt) }
        guard season != nil, episode != nil else { return nil }
        return ImportWatch(season: season, episode: episode, day: day, service: service, recordedAt: recordedAt)
    }
}

/// A trimmed comment of at most `WatchService.maxCommentLength` characters; nil when empty.
/// - Parameter text: The comment from the file.
/// - Returns: The comment, or nil.
private func cleanComment(_ text: String?) -> String? {
    let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : String(trimmed.prefix(WatchService.maxCommentLength))
}
