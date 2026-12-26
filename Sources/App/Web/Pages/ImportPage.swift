import Elementary

/// Everything the Netflix import page shows besides the result of an upload (built by `ImportStateService`).
struct ImportState {
    /// Matching progress, rendered in the upload section.
    let progress: ImportProgress
    /// Netflix names without a clear match that wait for a decision („Zu prüfen“, to review), with their pending rows.
    let review: [ReviewItem]
    /// The newest rows without a match („Nicht zugeordnet“, unmatched), limited in number.
    let unmatched: [UnmatchedItem]
    /// Total number of unmatched rows; the page notes how many are not listed.
    let unmatchedTotal: Int
    /// Mappings for the active filter with the matched title's name (nil when there is none).
    let mappings: [(NetflixMapping, String?)]
    /// Active mapping filter: `all`, `auto`, `confirmed` or `ignored`.
    let mappingFilter: String
}

/// Netflix import page at `/import`, the „Import“ tab of „Konto“ (account): CSV upload with matching progress, the rows
/// to review, unmatched rows and the filterable list of mappings (filter links `/import?status=…`).
struct ImportPage: HTML {
    let navContext: NavContext
    /// Counts of an upload just processed, shown as a notice.
    let summary: ImportSummary?
    /// Error of a failed upload.
    let error: String?
    let state: ImportState

    /// Mapping filters as (query value, label).
    private var filters: [(String, String)] {
        [("all", loc("Alle", "All")), ("auto", loc("automatisch", "automatic")), ("confirmed", loc("bestätigt", "confirmed")),
         ("ignored", loc("ignoriert", "ignored"))]
    }

    var body: some HTML {
        PageLayout(title: "Import", nav: navContext) {
            SectionTabs.account(.importing)
            h1 { "Import" }
            section(.class("import-upload")) {
                h2 { "Upload" }
                p(.class("muted")) {
                    loc("Netflix im Browser: Konto → Einstellungen → Titelverlauf → ganz unten „Alle herunterladen“. Die Datei heißt NetflixViewingHistory.csv.",
                        "Netflix in the browser: Account → Settings → Viewing activity → “Download all” at the very bottom. The file is called NetflixViewingHistory.csv.")
                }
                Messages(error: error, notice: summary.map {
                    loc("\($0.new) neu, \($0.known) bereits bekannt, \($0.skipped) übersprungen (leerer Titel)",
                        "\($0.new) new, \($0.known) already known, \($0.skipped) skipped (empty title)")
                })
                form(.method(.post), .action("/import"), .custom(name: "enctype", value: "multipart/form-data")) {
                    input(.type(.file), .name("file"), .custom(name: "accept", value: ".csv,text/csv"), .required)
                    button(.type(.submit), .class("primary")) { loc("Hochladen", "Upload") }
                }
                state.progress
                p(.class("muted")) {
                    loc("Verlauf aus einem anderen Tracker? ", "History from another tracker? ")
                    a(.href("/import/standard")) { loc("Aus Datei importieren", "Import from file") }
                }
            }
            section {
                h2 { loc("Deine Daten", "Your data") }
                p(.class("muted")) {
                    loc("Lade Verlauf, Bewertungen, Kommentare und Listen als Datei herunter. ", "Download your history, ratings, comments and lists as a file. ")
                    loc("In einem anderen WatchSwifty kannst du sie wieder einlesen.", "You can import it again in another WatchSwifty.")
                }
                p {
                    a(.href("/export"), .class("button"), .custom(name: "download", value: "")) { loc("Daten exportieren", "Export data") }
                    " "
                    a(.href("/import/standard")) { loc("Export einlesen", "Import an export") }
                }
            }
            section {
                h2 { loc("Zu prüfen", "To review") }
                if state.review.isEmpty { p(.class("muted")) { loc("Nichts zu prüfen.", "Nothing to review.") } }
                div(.class("card-list")) {
                    for item in state.review { MappingReviewItem(item: item) }
                }
            }
            section {
                h2 { loc("Nicht zugeordnet", "Not matched") }
                if state.unmatched.isEmpty { p(.class("muted")) { loc("Alle Zeilen sind zugeordnet.", "All rows are matched.") } }
                div(.class("card-list")) {
                    for item in state.unmatched { UnmatchedRowItem(item: item) }
                }
                if state.unmatchedTotal > state.unmatched.count {
                    p(.class("muted")) { loc("… und \(state.unmatchedTotal - state.unmatched.count) weitere",
                                             "… and \(state.unmatchedTotal - state.unmatched.count) more") }
                }
            }
            section {
                h2 { loc("Zuordnungen", "Matches") }
                nav(.class("filter-bar"), .custom(name: "aria-label", value: loc("Zuordnungen filtern", "Filter matches"))) {
                    for (key, label) in filters {
                        a(.href("/import?status=\(key)")) { label }
                            .attributes(.class("active"), .custom(name: "aria-current", value: "page"), when: key == state.mappingFilter)
                    }
                }
                ul(.class("mapping-list")) {
                    for (mapping, titleName) in state.mappings { MappingListItem(mapping: mapping, titleName: titleName) }
                }
            }
        }
    }
}
