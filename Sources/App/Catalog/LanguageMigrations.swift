import Fluent
import SQLKit

/// Language a title was loaded in (spec `2026-12-25-english-ui-design.md` §5). Existing titles count as German, the only
/// language the app had until then: German installations reload nothing after the update.
struct AddTitleLanguage: AsyncMigration {
    /// Adds the `language` column to `titles` and, on SQL databases, sets existing rows to `de`.
    func prepare(on database: any Database) async throws {
        try await database.schema(Title.schema).field("language", .string).update()
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("UPDATE titles SET language = 'de'").run()
    }

    /// Removes the `language` column from `titles`.
    func revert(on database: any Database) async throws {
        try await database.schema(Title.schema).deleteField("language").update()
    }
}

/// Users without a choice keep Germany, the default until then; only accounts created later start with the country from
/// `TMDB_LANGUAGE` (spec `2026-12-25-english-ui-design.md` §6).
struct FreezeWatchRegion: AsyncMigration {
    /// On SQL databases, sets `watch_region` of users without one to `DE`.
    func prepare(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("UPDATE users SET watch_region = 'DE' WHERE watch_region IS NULL").run()
    }

    /// Nothing to undo: `DE` means the same as no choice.
    func revert(on database: any Database) async throws {}
}
