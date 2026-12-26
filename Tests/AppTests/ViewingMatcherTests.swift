@testable import App
import Foundation
import Testing

@Suite("ViewingMatcher")
struct ViewingMatcherTests {
    static let episodeA = UUID()
    static let episodeB = UUID()

    /// Viewings of one episode; days are written as `05-10`, nil is undated.
    static func keys(_ days: [String?], of episode: UUID = episodeA) -> [ViewingKey] {
        days.map { ViewingKey(episodeID: episode, day: $0.map { "2024-\($0)" }) }
    }

    struct Case: Sendable {
        let name: String
        let planned: [String?]
        let existing: [String?]
        let new: [Int]
    }

    @Test(arguments: [
        Case(name: "repeatedUndated", planned: [nil, nil, nil], existing: [nil], new: [1, 2]),
        Case(name: "secondImportAddsNothing", planned: ["05-10", "05-11", nil, nil], existing: ["05-10", "05-11", nil, nil], new: []),
        Case(name: "exactDayBeforeNeighbour", planned: ["05-10", "05-11"], existing: ["05-11"], new: [0]),
        Case(name: "oneDayApartMatches", planned: ["05-10"], existing: ["05-11"], new: []),
        Case(name: "twoDaysApartIsNew", planned: ["05-10"], existing: ["05-12"], new: [0]),
        Case(name: "undatedTakesLeftoverDated", planned: [nil], existing: ["05-10"], new: []),
        Case(name: "undatedPrefersUndated", planned: [nil, "05-10"], existing: ["05-10", nil], new: []),
        Case(name: "datedDoesNotTakeUndated", planned: ["05-10"], existing: [nil], new: [0]),
        Case(name: "nothingExisting", planned: ["05-10", nil], existing: [], new: [0, 1]),
    ])
    func matches(_ test: Case) {
        #expect(newViewings(planned: Self.keys(test.planned), existing: Self.keys(test.existing)) == test.new, "\(test.name)")
    }

    @Test func episodesAreSeparate() {
        let planned = Self.keys([nil]) + Self.keys([nil], of: Self.episodeB)
        #expect(newViewings(planned: planned, existing: Self.keys([nil])) == [1])
    }
}
