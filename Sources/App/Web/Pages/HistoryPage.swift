import Elementary

/// „Verlauf“ (history) page at `/history`, a tab of „Bibliothek“ (library): a table of the user's viewings.
///
/// Shows „Noch keine Einträge.“ (no entries yet) instead of the table when there are none.
struct HistoryPage: HTML {
    let nav: NavContext
    /// First page of rows; when there are more, `HistoryRows` adds the „Mehr laden“ (load more) row.
    let rows: HistoryRows

    var body: some HTML {
        PageLayout(title: loc("Verlauf", "History"), nav: nav) {
            SectionTabs.library(.history)
            h1 { loc("Verlauf", "History") }
            if rows.rows.isEmpty {
                p(.class("muted")) { loc("Noch keine Einträge.", "No entries yet.") }
            } else {
                table(.class("history-table")) {
                    thead { tr { th { loc("Datum", "Date") }; th { loc("Titel",
                        "Title") }; th { loc("Dienst", "Service") }; th { loc("Herkunft", "Source") }; th { "" } } }
                    tbody { rows }
                }
            }
        }
    }
}
