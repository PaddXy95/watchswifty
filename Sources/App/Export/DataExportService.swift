import Fluent
import Foundation
import Vapor

/// Collects one user's tracking data for download (spec `2026-12-25-data-export-design.md` §2).
///
/// A new per-user table with tracking data belongs in here, in `ExportTitle` and in the import (`StandardImporter`).
struct DataExportService {
    let db: any Database
    /// Today as `YYYY-MM-DD`.
    let today: String

    /// Everything the user recorded: library entries, viewings, „Später ansehen“ (watch later) and season comments.
    ///
    /// Reads the database only; account data, settings and secrets are never part of it. Logs the number of titles.
    /// - Parameter userID: The logged-in user.
    /// - Returns: The file, titles sorted by kind, name and TMDB id.
    /// - Throws: Database errors.
    func export(userID: UUID) async throws -> ExportFile {
        let entries = try await UserTitle.query(on: db).filter(\.$user.$id == userID).all()
        let later = try await WatchLaterEntry.query(on: db).filter(\.$user.$id == userID).all()
        let notes = try await SeasonNote.query(on: db).filter(\.$user.$id == userID).sort(\.$season).all()
        let watches = try await WatchRow.all(userID: userID, on: db)

        let entryByTitle = Dictionary(entries.map { ($0.$title.id, $0) }, uniquingKeysWith: { a, _ in a })
        let laterByTitle = Dictionary(later.map { ($0.$title.id, $0.addedOn) }, uniquingKeysWith: { a, _ in a })
        let notesByTitle = Dictionary(grouping: notes, by: \.$title.id)
        let watchesByTitle = Dictionary(grouping: watches, by: \.titleID)
        let numbers = try await episodeNumbers(Set(watches.compactMap(\.episodeID)))

        let titleIDs = Set(entryByTitle.keys).union(laterByTitle.keys).union(notesByTitle.keys).union(watchesByTitle.keys)
        var titles: [Title] = []
        for chunk in Array(titleIDs).chunked() {
            titles += try await Title.query(on: db).filter(\.$id ~~ Array(chunk)).all()
        }
        titles.sort { ($0.kind, $0.name, $0.tmdbID) < ($1.kind, $1.name, $1.tmdbID) }

        let exported = try titles.map { title in
            let id = try title.requireID()
            let isSeries = title.titleKind == .tv
            let entry = entryByTitle[id]
            let comments = (notesByTitle[id] ?? []).map { ExportSeasonComment(season: $0.season, comment: $0.comment) }
            let viewings = Self.viewings(watchesByTitle[id] ?? [], numbers: numbers)
            return ExportTitle(
                kind: isSeries ? "series" : "movie", title: title.name, year: title.year, tmdbID: title.tmdbID,
                imdbID: title.imdbID.flatMap { $0.isEmpty ? nil : $0 }, rating: entry?.rating, comment: entry?.comment,
                following: isSeries && entry?.isFollowed == true ? true : nil,
                hidden: isSeries && entry?.hidden == true ? true : nil,
                watchLaterSince: laterByTitle[id],
                seasonComments: comments.isEmpty ? nil : comments,
                watches: viewings.isEmpty ? nil : viewings
            )
        }
        let username = await User.logName(id: userID, on: db)
        db.logger.info(.loc("Datenexport von \(username): \(exported.count) Titel", "Data export by \(username): \(countLabel(exported.count, "title", "titles"))"))
        return ExportFile(exportedOn: today, titles: exported)
    }

    /// Season and number of an episode.
    private typealias EpisodeNumber = (season: Int, number: Int)

    /// Loads season and number of the given episodes.
    /// - Parameter ids: The episode IDs.
    /// - Returns: The numbers by episode ID.
    /// - Throws: Database errors.
    private func episodeNumbers(_ ids: Set<UUID>) async throws -> [UUID: EpisodeNumber] {
        var numbers: [UUID: EpisodeNumber] = [:]
        for chunk in Array(ids).chunked() {
            let episodes = try await Episode.query(on: db).filter(\.$id ~~ Array(chunk))
                .field(\.$id).field(\.$season).field(\.$number).all()
            for episode in episodes { numbers[try episode.requireID()] = (episode.season, episode.number) }
        }
        return numbers
    }

    /// The viewings of one title, sorted by day (undated first), season, episode and time of entry. The importer
    /// relies on that order for viewings without `recorded_at`.
    /// - Parameters:
    ///   - rows: The title's watches.
    ///   - numbers: Season and number by episode ID.
    /// - Returns: The viewings as written to the file.
    private static func viewings(_ rows: [WatchRow], numbers: [UUID: EpisodeNumber]) -> [ExportWatch] {
        /// The sort key of a watch.
        func key(_ row: WatchRow) -> (String, Int, Int, Date) {
            let number = row.episodeID.flatMap { numbers[$0] }
            return (row.watchedOn ?? "", number?.season ?? 0, number?.number ?? 0, row.createdAt ?? .distantPast)
        }
        return rows.sorted { key($0) < key($1) }.map { row in
            let number = row.episodeID.flatMap { numbers[$0] }
            let timeMatters = row.origin == .manual || row.watchedOn == nil
            return ExportWatch(season: number?.season, episode: number?.number, watchedOn: row.watchedOn,
                               service: row.service?.rawValue,
                               recordedAt: timeMatters ? row.createdAt.map(ExportTime.string) : nil)
        }
    }
}

extension Request {
    /// The data export for this request; "today" comes from `AppConfig.today()`.
    var dataExport: DataExportService { DataExportService(db: db, today: application.appConfig.today()) }
}
