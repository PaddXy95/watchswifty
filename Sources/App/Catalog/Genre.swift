import Foundation

/// One genre list for series and movies (spec `2026-11-13-feedback-round-design.md` §7). TMDB keeps separate lists
/// with mixed series genres („Action & Adventure“); those are split, so a filter or statistic counts both kinds alike.
/// Raw values are stable keys (stored in `titles.genres`, sent by the App API); labels are localized.
enum Genre: String, CaseIterable, Sendable {
    case action, adventure, animation, comedy, crime, documentary, drama, family, fantasy, history, horror, music,
         mystery, romance, scienceFiction = "science_fiction", tvMovie = "tv_movie", thriller, war, western,
         kids, news, reality, soap, talk, politics

    /// Localized display label of the genre.
    var label: String {
        switch self {
        case .action: "Action"
        case .adventure: loc("Abenteuer", "Adventure")
        case .animation: "Animation"
        case .comedy: loc("Komödie", "Comedy")
        case .crime: loc("Krimi", "Crime")
        case .documentary: loc("Dokumentation", "Documentary")
        case .drama: "Drama"
        case .family: loc("Familie", "Family")
        case .fantasy: "Fantasy"
        case .history: loc("Historie", "History")
        case .horror: "Horror"
        case .music: loc("Musik", "Music")
        case .mystery: "Mystery"
        case .romance: loc("Liebesfilm", "Romance")
        case .scienceFiction: loc("Science-Fiction", "Science fiction")
        case .tvMovie: loc("TV-Film", "TV movie")
        case .thriller: "Thriller"
        case .war: loc("Krieg", "War")
        case .western: "Western"
        case .kids: loc("Kinder", "Kids")
        case .news: loc("Nachrichten", "News")
        case .reality: "Reality"
        case .soap: "Soap"
        case .talk: "Talk"
        case .politics: loc("Politik", "Politics")
        }
    }

    /// TMDB genre ids of both lists (movie and TV); the mixed TV genres map to two of ours.
    private static let byTMDBID: [Int: [Genre]] = [
        28: [.action], 12: [.adventure], 16: [.animation], 35: [.comedy], 80: [.crime], 99: [.documentary],
        18: [.drama], 10751: [.family], 14: [.fantasy], 36: [.history], 27: [.horror], 10402: [.music],
        9648: [.mystery], 10749: [.romance], 878: [.scienceFiction], 10770: [.tvMovie], 53: [.thriller],
        10752: [.war], 37: [.western], 10762: [.kids], 10763: [.news], 10764: [.reality], 10766: [.soap],
        10767: [.talk],
        10759: [.action, .adventure], 10765: [.scienceFiction, .fantasy], 10768: [.war, .politics],
    ]

    /// Our genres for TMDB ids, in order of first appearance, without duplicates; unknown ids are ignored.
    /// - Parameter tmdbIDs: TMDB genre ids from either list (movie or TV).
    /// - Returns: The matching genres.
    static func from(tmdbIDs: [Int]) -> [Genre] {
        var result: [Genre] = []
        for genre in tmdbIDs.flatMap({ byTMDBID[$0] ?? [] }) where !result.contains(genre) {
            result.append(genre)
        }
        return result
    }

    /// Sorts genres by their label.
    /// - Parameter genres: The genres to sort.
    /// - Returns: The genres in label order.
    static func sortedByLabel(_ genres: some Sequence<Genre>) -> [Genre] {
        genres.sorted { inNameOrder($0.label, $1.label) == .orderedAscending }
    }
}

extension Genre {
    /// A stored `genres` column as a list: nil = not fetched yet, [] = TMDB has none. Unknown keys are skipped.
    /// - Parameter stored: The comma-separated stored value.
    /// - Returns: The parsed genres, or nil when `stored` is nil.
    static func list(_ stored: String?) -> [Genre]? {
        stored.map { $0.split(separator: ",").compactMap { Genre(rawValue: String($0)) } }
    }
}

extension Title {
    /// `genres` as a list: nil = not fetched yet, [] = TMDB has none. Unknown keys are skipped.
    var genreList: [Genre]? {
        get { Genre.list(genres) }
        set { genres = newValue?.map(\.rawValue).joined(separator: ",") }
    }
}
