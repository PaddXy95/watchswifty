import Foundation

// Dates, numbers and sorting in the server's language. Names come from the lists here instead of a `DateFormatter`, so
// the locale data installed on the server does not matter.

/// The months, January first.
var monthNames: [String] {
    AppLanguage.current == .german
        ? ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
        : ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
}

/// The weekdays, Monday first.
var weekdayNames: [String] {
    AppLanguage.current == .german
        ? ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
        : ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
}

/// The abbreviated weekdays, Monday first: „Mo“ / “Mon”.
var weekdayShort: [String] {
    let letters = AppLanguage.current == .german ? 2 : 3
    return weekdayNames.map { String($0.prefix(letters)) }
}

/// A calendar day as text: `07.11.2026` / `7 Nov 2026`.
/// - Parameters:
///   - year: The year.
///   - month: The month (1–12).
///   - day: The day of the month.
/// - Returns: The date.
private func dateText(year: Int, month: Int, day: Int) -> String {
    loc(String(format: "%02d.%02d.%04d", day, month, year), "\(day) \(monthNames[month - 1].prefix(3)) \(year)")
}

/// Year, month, day, hour and minute of a moment in the server's time zone.
/// - Parameter date: The moment.
/// - Returns: The components.
private func localParts(_ date: Date) -> (year: Int, month: Int, day: Int, hour: Int, minute: Int) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    return (parts.year!, parts.month!, parts.day!, parts.hour!, parts.minute!)
}

extension CalendarDay {
    /// The display form of an ISO day: `07.11.2026` / `7 Nov 2026`.
    /// - Parameter iso: The ISO day.
    /// - Returns: The display text; other input unchanged.
    static func display(_ iso: String) -> String {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return iso }
        return dateText(year: parts[0], month: parts[1], day: parts[2])
    }
}

/// The day of a moment in the server's time zone: `07.11.2026` / `7 Nov 2026`.
/// - Parameter date: The moment.
/// - Returns: The date.
func formatDate(_ date: Date) -> String {
    let parts = localParts(date)
    return dateText(year: parts.year, month: parts.month, day: parts.day)
}

/// Date and time in the server's time zone: `07.11.2026, 14:32` / `7 Nov 2026, 14:32`.
/// - Parameter date: The moment.
/// - Returns: Date and time.
func formatDateTime(_ date: Date) -> String {
    let parts = localParts(date)
    return formatDate(date) + String(format: ", %02d:%02d", parts.hour, parts.minute)
}

/// Day and month of a moment in the server's time zone: `07.11.` / `7 Nov`.
/// - Parameter date: The moment.
/// - Returns: Day and month.
func dayMonth(_ date: Date) -> String {
    let parts = localParts(date)
    return loc(String(format: "%02d.%02d.", parts.day, parts.month), "\(parts.day) \(monthNames[parts.month - 1].prefix(3))")
}

/// An ISO day with its abbreviated weekday: `Di., 10.11.2026` / `Tue, 10 Nov 2026`.
/// - Parameter iso: The ISO day.
/// - Returns: The date with weekday, or `iso` when it is malformed.
func weekdayDate(_ iso: String) -> String {
    guard let index = CalendarDay.weekday(iso) else { return iso }
    return "\(weekdayShort[index])\(loc(".", "")), \(CalendarDay.display(iso))"
}

/// An ISO day in words, without the year: `Samstag, 7. November` / `Saturday, 7 November`.
/// - Parameters:
///   - iso: The ISO day.
///   - weekday: Whether to put the weekday in front.
/// - Returns: The date, or `iso` when it is malformed.
func longDate(_ iso: String, weekday: Bool = false) -> String {
    guard let day = Int(iso.suffix(2)), let month = Int(iso.dropFirst(5).prefix(2)), (1...12).contains(month) else { return iso }
    let date = "\(day)\(loc(".", "")) \(monthNames[month - 1])"
    guard weekday, let index = CalendarDay.weekday(iso) else { return date }
    return "\(weekdayNames[index]), \(date)"
}

/// Digit grouping: 1240 → `1.240` / `1,240`.
/// - Parameter value: The number.
/// - Returns: The digits with a separator between thousands.
func groupedThousands(_ value: Int) -> String {
    let digits = Array(String(value)), separator = loc(".", ",")
    var result = ""
    for (index, digit) in digits.enumerated() {
        if index > 0, (digits.count - index) % 3 == 0 { result += separator }
        result.append(digit)
    }
    return result
}

/// One decimal: 4.5 → `4,5` / `4.5`.
/// - Parameter value: The number.
/// - Returns: The text.
func formatDecimal(_ value: Double) -> String {
    String(format: "%.1f", value).replacingOccurrences(of: ".", with: loc(",", "."))
}

/// A percentage: `18 %` / `18%`.
/// - Parameter value: The rounded percentage.
/// - Returns: The text.
func percentText(_ value: Int) -> String { loc("\(value) %", "\(value)%") }

/// A duration: `45 Min.`, `3 Std. 20 Min.` (under 10 h), `1.240 Std.` / `45 min`, `3 h 20 min`, `1,240 h`.
/// - Parameter minutes: The duration in minutes.
/// - Returns: The duration text.
func formatDuration(minutes: Int) -> String {
    let min = loc("Min.", "min"), h = loc("Std.", "h")
    if minutes < 60 { return "\(minutes) \(min)" }
    let hours = minutes / 60, rest = minutes % 60
    if hours < 10 { return rest == 0 ? "\(hours) \(h)" : "\(hours) \(h) \(rest) \(min)" }
    return "\(groupedThousands(hours)) \(h)"
}

/// „A“, „A und B“, „A, B und C“; more than three become „A, B, C und 2 weitere“ / “A, B, C and 2 more”.
/// - Parameter names: The names.
/// - Returns: The enumeration.
func nameList(_ names: [String]) -> String {
    let shown = names.count > 3 ? Array(names.prefix(3)) + [loc("\(names.count - 3) weitere", "\(names.count - 3) more")] : names
    guard shown.count > 1, let last = shown.last else { return shown.first ?? "" }
    return shown.dropLast().joined(separator: ", ") + loc(" und ", " and ") + last
}

/// Compares two names for sorting: case-insensitive, by the rules of the server's language.
/// - Parameters:
///   - a: The first name.
///   - b: The second name.
/// - Returns: Their order.
func inNameOrder(_ a: String, _ b: String) -> ComparisonResult {
    a.compare(b, options: .caseInsensitive, locale: AppLanguage.current.locale)
}
