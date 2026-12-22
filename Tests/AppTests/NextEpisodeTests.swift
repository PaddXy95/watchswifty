@testable import App
import Foundation
import Testing

@Suite("NextEpisode")
struct NextEpisodeTests {
    static let today = "2026-11-07"

    /// The next episode after the `watched` ones, all watched at the same time.
    func nextEpisode(in eps: [EpisodeInfo], watched: Set<UUID>, today: String) -> EpisodeInfo? {
        App.nextEpisode(in: eps, round: currentRound(in: eps, viewings: viewings(eps, watched), today: today), today: today)
    }

    /// `times` viewings on one day for every episode in `watched`.
    func viewings(_ eps: [EpisodeInfo], _ watched: Set<UUID>, times: Int = 1) -> [UUID: [ViewingMoment]] {
        Dictionary(uniqueKeysWithValues: watched.map { ($0, (0..<times).map { _ in moment("2026-01-01") }) })
    }

    /// A dated viewing entered by hand.
    func moment(_ day: String) -> ViewingMoment { ViewingMoment(watchedOn: day, createdAt: .distantPast, origin: .manual) }

    /// Builds episodes for `seasons` (season → count), aired 2020-01-01 unless listed.
    func make(_ seasons: [Int: Int], unaired: Set<String> = [], noAirDate: Set<String> = []) -> [EpisodeInfo] {
        seasons.sorted { $0.key < $1.key }.flatMap { season, count in
            (1...count).map { n in
                let key = "\(season)x\(n)"
                return EpisodeInfo(id: UUID(), season: season, number: n, name: key,
                                   airDate: noAirDate.contains(key) ? nil : (unaired.contains(key) ? "2999-01-01" : "2020-01-01"))
            }
        }
    }

    func ids(_ eps: [EpisodeInfo], _ keys: [String]) -> Set<UUID> {
        Set(eps.filter { keys.contains("\($0.season)x\($0.number)") }.map(\.id))
    }

    @Test func basicNext() {
        let eps = make([1: 4])
        #expect(nextEpisode(in: eps, watched: ids(eps, ["1x1", "1x2"]), today: Self.today)?.name == "1x3")
    }

    @Test func gapsBeforeHighestIgnored() {
        let eps = make([1: 4])
        #expect(nextEpisode(in: eps, watched: ids(eps, ["1x1", "1x3"]), today: Self.today)?.name == "1x4")
    }

    @Test func specialsIgnored() {
        let eps = make([0: 5, 1: 2])
        #expect(nextEpisode(in: eps, watched: ids(eps, ["0x5"]), today: Self.today) == nil)
    }

    @Test func crossesSeason() {
        let eps = make([1: 2, 2: 2])
        #expect(nextEpisode(in: eps, watched: ids(eps, ["1x1", "1x2"]), today: Self.today)?.name == "2x1")
    }

    @Test func unairedAfterHighestGivesNil() {
        let eps = make([1: 3], unaired: ["1x3"])
        #expect(nextEpisode(in: eps, watched: ids(eps, ["1x2"]), today: Self.today) == nil)
    }

    @Test func nilAirDateCountsAsUnaired() {
        let eps = make([1: 3], noAirDate: ["1x3"])
        #expect(nextEpisode(in: eps, watched: ids(eps, ["1x2"]), today: Self.today) == nil)
    }

    @Test func nothingWatchedGivesNil() {
        #expect(nextEpisode(in: make([1: 3]), watched: [], today: Self.today) == nil)
    }

    @Test func remainingCountsAiredUnwatchedFromNext() {
        let eps = make([4: 24], unaired: ["4x24"])
        let watched = ids(eps, (1...14).map { "4x\($0)" })
        let next = try! #require(nextEpisode(in: eps, watched: watched, today: Self.today))
        #expect(next.name == "4x15")
        #expect(remainingAiredCount(in: eps, from: next, watched: watched, today: Self.today) == 9)
    }

    @Test func currentRoundIsEverythingWatchedInFirstRound() {
        let eps = make([1: 3])
        let watched = ids(eps, ["1x1", "1x2"])
        #expect(currentRound(in: eps, viewings: viewings(eps, watched), today: Self.today).watched == watched)
    }

    @Test func currentRoundAfterRestart() {
        let eps = make([0: 1, 1: 3], unaired: ["1x3"])
        var all = viewings(eps, Set(eps.map(\.id)))
        all[ids(eps, ["1x1"]).first!]!.append(moment("2026-02-01"))
        let round = currentRound(in: eps, viewings: all, today: Self.today)
        #expect(round == WatchRound(watched: ids(eps, ["1x1"]), last: ids(eps, ["1x1"]).first))
        #expect(App.nextEpisode(in: eps, round: round, today: Self.today)?.name == "1x2")
    }

    @Test func currentRoundEmptyWhenRoundsComplete() {
        let eps = make([1: 2])
        let all = viewings(eps, Set(eps.map(\.id)), times: 2)
        #expect(currentRound(in: eps, viewings: all, today: Self.today) == WatchRound(watched: [], last: nil))
    }

    @Test func continuesAfterLastWatchedNotHighest() {
        let eps = make([10: 2, 11: 2, 12: 1])
        var all = viewings(eps, ids(eps, ["11x1", "11x2"]))
        all[ids(eps, ["10x1"]).first!] = [moment("2026-02-01")]
        #expect(App.nextEpisode(in: eps, round: currentRound(in: eps, viewings: all, today: Self.today), today: Self.today)?.name == "10x2")
        all[ids(eps, ["10x2"]).first!] = [moment("2026-02-02")]
        #expect(App.nextEpisode(in: eps, round: currentRound(in: eps, viewings: all, today: Self.today), today: Self.today)?.name == "12x1")
    }

    @Test func viewingMomentOrder() {
        let early = Date(timeIntervalSince1970: 1_780_000_000), late = early.addingTimeInterval(60)
        let day = CalendarDay.today(now: early)
        func at(_ watchedOn: String?, _ createdAt: Date, _ origin: WatchOrigin) -> ViewingMoment {
            ViewingMoment(watchedOn: watchedOn, createdAt: createdAt, origin: origin)
        }
        #expect(at(nil, early, .manual).day == day)                                    // undated counts when entered
        #expect(at(day, early, .manual) < at(day, late, .manual))                      // same day: entered later
        #expect(at(day, early, .import) == at(day, late, .import))                     // imports have no order
        #expect(at(nil, late, .import) < at("2000-01-01", early, .manual))             // undated import: before all
    }
}
