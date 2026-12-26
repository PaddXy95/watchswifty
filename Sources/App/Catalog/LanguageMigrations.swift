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
