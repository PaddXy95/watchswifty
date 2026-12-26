import Foundation

/// What a viewing is compared by: the episode (nil for a movie) and the day (nil when undated).
struct ViewingKey: Hashable, Sendable {
    let episodeID: UUID?
    let day: String?
}

/// The viewings of a file that are not in the library yet (spec `2026-12-25-data-export-design.md` §4).
///
/// Every existing viewing stands for at most one of the file, so an episode watched three times stays watched three
/// times, and reading the same file again adds nothing. Per episode, best matches are taken first: same day, one day
/// apart, undated with undated, undated with any viewing left over.
/// - Parameters:
///   - planned: The viewings of the file for one title.
///   - existing: The user's viewings of that title.
/// - Returns: The indices into `planned` to add, ascending.
func newViewings(planned: [ViewingKey], existing: [ViewingKey]) -> [Int] {
    let existingByEpisode = Dictionary(grouping: existing, by: \.episodeID)
    var new: [Int] = []
    for (episodeID, indices) in Dictionary(grouping: planned.indices, by: { planned[$0].episodeID }) {
        var free = (existingByEpisode[episodeID] ?? []).map(\.day)
        var open = indices
        /// Drops open viewings that a free existing one stands for.
        func match(_ isMatch: (_ planned: String?, _ existing: String?) -> Bool) {
            open.removeAll { index in
                guard let hit = free.firstIndex(where: { isMatch(planned[index].day, $0) }) else { return false }
                free.remove(at: hit)
                return true
            }
        }
        match { $0 != nil && $0 == $1 }
        match { day, other in
            guard let day, let other else { return false }
            return abs(CalendarDay.daysBetween(day, other)) == 1
        }
        match { $0 == nil && $1 == nil }
        match { day, _ in day == nil }
        new += open
    }
    return new.sorted()
}
