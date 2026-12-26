import Fluent
import Foundation

/// Shared TMDB cache entry for a series or movie (not user data).
final class Title: Model, @unchecked Sendable {
    static let schema = "titles"

    @ID(key: .id) var id: UUID?
    @Field(key: "tmdb_id") var tmdbID: Int
    @Field(key: "kind") var kind: String
    @Field(key: "name") var name: String
    @OptionalField(key: "original_name") var originalName: String?
    @OptionalField(key: "year") var year: Int?
    @OptionalField(key: "poster_path") var posterPath: String?
    @OptionalField(key: "tmdb_status") var tmdbStatus: String?
    @OptionalField(key: "refreshed_at") var refreshedAt: Date?
    /// TMDB overview („Klappentext“); "" = TMDB has none, nil = not fetched yet.
    @OptionalField(key: "overview") var overview: String?
    /// IMDb id (e.g. tt0944947); "" = none, nil = not fetched yet.
    @OptionalField(key: "imdb_id") var imdbID: String?
    /// Minutes: movie runtime, or typical episode length of a series; 0 = unknown, nil = not fetched yet.
    @OptionalField(key: "runtime") var runtime: Int?
    /// Genre keys, comma-separated (see `Genre`, `genreList`); "" = TMDB has none, nil = not fetched yet.
    @OptionalField(key: "genres") var genres: String?
    /// Language of the TMDB texts: first part of `TMDB_LANGUAGE`, lowercased (`de`); nil = unknown.
    @OptionalField(key: "language") var language: String?

    /// Creates an empty model (required by Fluent).
    init() {}

    /// Creates a title row (data is filled by a refresh).
    /// - Parameters:
    ///   - tmdbID: The title's TMDB id.
    ///   - kind: Series or movie.
    ///   - name: The display name.
    init(tmdbID: Int, kind: TitleKind, name: String) {
        self.tmdbID = tmdbID
        self.kind = kind.rawValue
        self.name = name
    }

    /// `kind` as ``TitleKind``; unknown values count as series.
    var titleKind: TitleKind { TitleKind(rawValue: kind) ?? .tv }

    /// Whether the title was loaded in another language than the server uses now, so it should be loaded again.
    /// - Parameter current: The server's catalog language (``TMDBProvider/catalogLanguage``).
    /// - Returns: `false` when either language is unknown.
    func isInOtherLanguage(than current: String?) -> Bool {
        guard let language, let current else { return false }
        return language != current
    }
}
