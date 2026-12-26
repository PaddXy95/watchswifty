import Elementary
import ElementaryHTMX2

/// „Neue Folgen“ box on the start page (followed series only).
///
/// Each note links to the series and has „Erledigt“ (done), which posts to `/tv/<id>/new-episodes/dismiss` and
/// replaces its `<li>`. Announced episodes follow under „Demnächst“ (coming soon).
struct NewEpisodesBox: HTML {
    /// Followed series with new episodes.
    let notes: [NewEpisodesNote]
    /// Followed series with announced episodes, listed under „Demnächst“ (coming soon).
    var upcoming: [UpcomingNote] = []

    var body: some HTML {
        aside(.class("new-episodes"), .custom(name: "aria-label", value: loc("Neue Folgen", "New episodes"))) {
            h2 { loc("🔔 Neue Folgen", "🔔 New episodes") }
            if notes.isEmpty { p(.class("muted")) { loc("Gerade keine.", "None right now.") } }
            ul {
                for note in notes {
                    li(.class("new-episode-note")) {
                        a(.href("/tv/\(note.tmdbID)"), .hx.boost(true)) { strong { note.name } }
                        span(.class("muted")) { note.count == 1 ? loc("1 neue Folge", "1 new episode") : loc("\(note.count) neue Folgen", "\(note.count) new episodes") }
                        span(.class("muted")) {
                            loc("ab \(note.first.code)", "from \(note.first.code)")
                            if let air = note.first.airDate { " · \(CalendarDay.display(air))" }
                        }
                        button(.class("link-button"), .hx.post("/tv/\(note.tmdbID)/new-episodes/dismiss"),
                               .hx.target("closest li"), .hx.swap(.outerHTML)) { loc("Erledigt", "Done") }
                    }
                }
            }
            if !upcoming.isEmpty {
                h3 { loc("Demnächst", "Coming up") }
                ul {
                    for note in upcoming {
                        li(.class("new-episode-note upcoming")) {
                            a(.href("/tv/\(note.tmdbID)"), .hx.boost(true)) { strong { note.name } }
                            span(.class("muted")) {
                                note.next.code
                                if let air = note.next.airDate { loc(" am \(CalendarDay.display(air))", " on \(CalendarDay.display(air))") }
                            }
                            if note.count > 1 { span(.class("muted")) { loc("+ \(note.count - 1) weitere", "+ \(note.count - 1) more") } }
                        }
                    }
                }
            }
        }
    }
}
