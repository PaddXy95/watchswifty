@testable import App
import Foundation
import Testing

@Suite("LocalFormats")
struct LocalFormatsTests {
    /// Evaluates an expression in both languages: `[German, English]`.
    func both<T>(_ value: () -> T) -> [T] {
        [AppLanguage.german, .english].map { AppLanguage.$override.withValue($0) { value() } }
    }

    /// 7 November 2026, 14:32 in the server's time zone.
    let moment = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 14, minute: 32))!

    @Test func calendarDays() {
        #expect(both { CalendarDay.display("2026-11-07") } == ["07.11.2026", "7 Nov 2026"])
        #expect(both { weekdayDate("2026-11-10") } == ["Di., 10.11.2026", "Tue, 10 Nov 2026"])
        #expect(both { longDate("2026-11-07") } == ["7. November", "7 November"])
        #expect(both { longDate("2026-11-07", weekday: true) } == ["Samstag, 7. November", "Saturday, 7 November"])
    }

    @Test(arguments: ["", "soon", "2026-13-40"]) func malformedDaysStayUnchanged(day: String) {
        #expect(both { weekdayDate(day) } == [day, day])
        #expect(both { longDate(day) } == [day, day])
        #expect(AppLanguage.$override.withValue(.english) { CalendarDay.display(day) } == day)
    }

    @Test func moments() {
        #expect(both { formatDate(moment) } == ["07.11.2026", "7 Nov 2026"])
        #expect(both { formatDateTime(moment) } == ["07.11.2026, 14:32", "7 Nov 2026, 14:32"])
        #expect(both { dayMonth(moment) } == ["07.11.", "7 Nov"])
    }

    @Test func numbers() {
        #expect(both { groupedThousands(1240) } == ["1.240", "1,240"])
        #expect(both { groupedThousands(1_234_567) } == ["1.234.567", "1,234,567"])
        #expect(both { formatDecimal(4.5) } == ["4,5", "4.5"])
        #expect(both { percentText(18) } == ["18 %", "18%"])
    }

    @Test func durations() {
        #expect(both { formatDuration(minutes: 45) } == ["45 Min.", "45 min"])
        #expect(both { formatDuration(minutes: 200) } == ["3 Std. 20 Min.", "3 h 20 min"])
        #expect(both { formatDuration(minutes: 180) } == ["3 Std.", "3 h"])
        #expect(both { formatDuration(minutes: 74_400) } == ["1.240 Std.", "1,240 h"])
    }

    @Test func lists() {
        #expect(both { nameList(["A"]) } == ["A", "A"])
        #expect(both { nameList(["A", "B"]) } == ["A und B", "A and B"])
        #expect(both { nameList(["A", "B", "C", "D", "E"]) } == ["A, B, C und 2 weitere", "A, B, C and 2 more"])
    }

    @Test func calendarNames() {
        #expect(both { monthNames.first } == ["Januar", "January"])
        #expect(both { monthNames.count } == [12, 12])
        #expect(both { weekdayNames.first } == ["Montag", "Monday"])
        #expect(both { weekdayShort } == [["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]])
    }

    @Test func nameOrder() {
        let names = ["Zulu", "ähnlich", "Beta", "alpha"]
        let sorted = both { names.sorted { inNameOrder($0, $1) == .orderedAscending } }
        #expect(sorted == [["ähnlich", "alpha", "Beta", "Zulu"], ["ähnlich", "alpha", "Beta", "Zulu"]])
        #expect(inNameOrder("dark", "DARK") == .orderedSame)
        let genres = AppLanguage.$override.withValue(.german) { Genre.sortedByLabel([.crime, .comedy]) }
        #expect(genres == [.comedy, .crime])
    }
}
