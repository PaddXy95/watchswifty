import Foundation

/// Notifications a user gets by mail or webhook (plain text, in the server's language).
enum NotificationTexts {
    /// The test message sent from the account page or `POST /v1/me/notifications/test`.
    /// - Parameter username: The recipient's username.
    /// - Returns: The message.
    static func test(username: String) -> NotificationMessage {
        NotificationMessage(subject: loc("WatchSwifty: Testnachricht", "WatchSwifty: Test message"), body: loc("""
            Hallo \(username),

            diese Testnachricht zeigt, dass deine Benachrichtigungen ankommen.

            Viele Grüße
            WatchSwifty
            """, """
            Hello \(username),

            this test message shows that your notifications arrive.

            Best regards
            WatchSwifty
            """))
    }

    /// The „Neues Gerät verbunden“ (new device connected) warning after an app was connected to the account.
    /// - Parameters:
    ///   - username: The account's username.
    ///   - device: The device name the app sent (flattened to one line).
    ///   - date: When the app was connected.
    ///   - link: A link to the account's device list, if a base address is known.
    /// - Returns: The message.
    static func newDevice(username: String, device: String, at date: Date, link: String?) -> NotificationMessage {
        // The app chooses the device name: kept on one line, so it cannot add text of its own to the message.
        let name = oneLine(device)
        let action = link.map { loc("Warst du das nicht? Dann melde das Gerät unter „Konto → Geräte“ ab und ändere dein Passwort:\n\n\($0)",
                "Was this not you? Then sign the device out under “Account → Devices” and change your password:\n\n\($0)") }
            ?? loc("Warst du das nicht? Dann melde das Gerät unter „Konto → Geräte“ ab und ändere dein Passwort.",
                   "Was this not you? Then sign the device out under “Account → Devices” and change your password.")
        return NotificationMessage(subject: loc("WatchSwifty: Neues Gerät verbunden", "WatchSwifty: New device connected"), body: loc("""
            Hallo \(username),

            mit deinem WatchSwifty-Konto „\(username)“ wurde gerade eine App verbunden:

            Gerät: „\(name)“ (Name, den die App angegeben hat)
            Zeitpunkt: \(formatDateTime(date)) Uhr

            Warst du das? Dann ist alles in Ordnung.

            \(action)

            Viele Grüße
            WatchSwifty
            """, """
            Hello \(username),

            an app was just connected to your WatchSwifty account “\(username)”:

            Device: “\(name)” (name given by the app)
            Time: \(formatDateTime(date))

            Was this you? Then everything is fine.

            \(action)

            Best regards
            WatchSwifty
            """))
    }

    /// The daily digest: per series (by name) the sections „Heute“, „In den nächsten Tagen“, „Neu angekündigt“; each
    /// episode once, in the section of its `headline`.
    ///
    /// After the episodes follows „Jetzt bei deinen Diensten“ (now at your services) for „Später ansehen“ titles; the
    /// subject counts each section.
    /// - Parameters:
    ///   - username: The recipient's username.
    ///   - items: The due episode notices.
    ///   - available: Titles that became available at the user's services.
    ///   - today: Today as `YYYY-MM-DD` (for „morgen“/„in N Tagen“).
    ///   - baseURL: WatchSwifty's address for links, if known.
    /// - Returns: The message.
    static func digest(username: String, items: [DueNotice], available: [AvailabilityDue] = [], today: String,
                       baseURL: String?) -> NotificationMessage {
        let count = { (kind: NoticeKind) in items.filter { $0.headline == kind }.count }
        let parts = [
            count(.today) > 0 ? loc("\(count(.today)) \(count(.today) == 1 ? "Folge" : "Folgen") heute",
                                       "\(countLabel(count(.today), "episode", "episodes")) today") : nil,
            count(.soon) > 0 ? loc("\(count(.soon)) \(count(.soon) == 1 ? "Folge" : "Folgen") in den nächsten Tagen",
                                      "\(countLabel(count(.soon), "episode", "episodes")) in the next few days") : nil,
            count(.announced) > 0 ? loc("\(count(.announced)) neu angekündigt", "\(count(.announced)) newly announced") : nil,
            available.isEmpty ? nil : loc("\(available.count) Titel jetzt verfügbar", "\(countLabel(available.count, "title", "titles")) now available"),
        ].compactMap { $0 }
        let series = Dictionary(grouping: items, by: \.seriesTMDBID).values.sorted { a, b in
            let order = inNameOrder(a[0].seriesName, b[0].seriesName)
            return order == .orderedSame ? a[0].seriesTMDBID < b[0].seriesTMDBID : order == .orderedAscending
        }
        let blocks = series.map { episodes -> String in
            var lines = [oneLine(episodes[0].seriesName)]
            for (kind, title) in [(NoticeKind.today, loc("Heute", "Today")), (.soon, loc("In den nächsten Tagen", "In the next few days")),
                                  (.announced, loc("Neu angekündigt", "Newly announced"))] {
                let section = episodes.filter { $0.headline == kind }.sorted { ($0.season, $0.number) < ($1.season, $1.number) }
                guard !section.isEmpty else { continue }
                lines.append("  \(title):")
                lines += section.map { "  " + line($0, kind: kind, today: today) }
            }
            if let baseURL { lines.append("  \(baseURL)/tv/\(episodes[0].seriesTMDBID)") }
            return lines.joined(separator: "\n")
        }
        var sections: [String] = []
        if !blocks.isEmpty { sections.append(blocks.joined(separator: "\n\n")) }
        if !available.isEmpty {
            var lines = [loc("Jetzt bei deinen Diensten:", "Now on your services:")]
            for title in available {
                let what = [title.year.map(String.init), title.kind == .movie ? loc("Film", "Movie") : loc("Serie", "Series")].compactMap { $0 }.joined(separator: ", ")
                lines.append("  \(quoted(oneLine(title.name))) (\(what)) – " + title.providers.map(oneLine).joined(separator: ", "))
                if let baseURL { lines.append("  \(baseURL)/\(title.kind.rawValue)/\(title.tmdbID)") }
            }
            sections.append(lines.joined(separator: "\n"))
        }
        let intro = items.isEmpty ? loc("es gibt Neues zu deiner Liste „Später ansehen“:", "there is news about your “Watch later” list:")
            : loc("es gibt Neues zu deinen beobachteten Serien:", "there is news about the series you follow:")
        let notes = [
            items.isEmpty ? nil : loc("Die Termine sind die von TMDB – bei US-Serien oft einen Tag vor der Verfügbarkeit hier.",
                                       "The dates come from TMDB – a series can become available a day later where you are."),
            available.isEmpty ? nil : loc("Verfügbarkeit: JustWatch", "Availability: JustWatch"),
            loc("Abschalten unter „Konto → Benachrichtigungen“.", "Turn this off under “Account → Notifications”."),
        ].compactMap { $0 }
        let body = loc("""
            Hallo \(username),

            \(intro)

            \(sections.joined(separator: "\n\n"))

            \(notes.joined(separator: "\n"))

            Viele Grüße
            WatchSwifty
            """, """
            Hello \(username),

            \(intro)

            \(sections.joined(separator: "\n\n"))

            \(notes.joined(separator: "\n"))

            Best regards
            WatchSwifty
            """)
        return NotificationMessage(subject: "WatchSwifty: " + parts.joined(separator: ", "), body: body)
    }

    /// One episode line of a digest section: code and name, plus the date for `soon` and `announced`.
    /// - Parameters:
    ///   - item: The episode.
    ///   - kind: The section it is listed in.
    ///   - today: Today as `YYYY-MM-DD`.
    /// - Returns: The line.
    private static func line(_ item: DueNotice, kind: NoticeKind, today: String) -> String {
        let code = String(format: "S%02dE%02d", item.season, item.number)
        let head = "\(code) \(quoted(oneLine(item.name)))"
        switch kind {
        case .today:
            return head
        case .soon:
            let days = item.airDate.map { CalendarDay.daysBetween(today, $0) } ?? 0
            return "\(head) – \(item.airDate.map(weekdayDate) ?? "")"
                + (days == 1 ? loc(" (morgen)", " (tomorrow)") : loc(" (in \(days) Tagen)", " (in \(days) days)"))
        case .announced:
            return "\(head) – " + (item.airDate.map(weekdayDate) ?? loc("Termin noch offen", "date not known yet"))
        }
    }

    /// A title in the server's quotation marks.
    /// - Parameter text: The title.
    /// - Returns: `„…“` or `“…”`.
    private static func quoted(_ text: String) -> String { loc("„\(text)“", "“\(text)”") }

    /// Control characters and line breaks become spaces.
    /// - Parameter text: Untrusted text (series names, device names).
    /// - Returns: The text on a single line.
    static func oneLine(_ text: String) -> String {
        let breaking = CharacterSet.controlCharacters.union(.newlines)
        return String(String.UnicodeScalarView(text.unicodeScalars.map { breaking.contains($0) ? " " : $0 }))
    }
}
