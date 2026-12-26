import Elementary
import ElementaryHTMX2
import Foundation

/// „Aus Datei importieren“ (import from a file): upload of a WatchSwifty export or the standard CSV and review of unclear
/// titles.
struct StandardImportPage: HTML {
    let nav: NavContext
    /// All entries of the last upload.
    let entries: [ImportEntry]
    /// Error of a failed upload.
    let error: String?
    /// Result notice of an upload just processed.
    let notice: String?

    /// Entries waiting for a decision (to review or not found at TMDB).
    private var open: [ImportEntry] { entries.filter { [.review, .notFound].contains($0.entryStatus) } }
    /// Entries already imported, listed folded at the end.
    private var imported: [ImportEntry] { entries.filter { $0.entryStatus == .imported } }

    var body: some HTML {
        PageLayout(title: loc("Aus Datei importieren", "Import from file"), nav: nav) {
            SectionTabs.account(.importing)
            h1 { loc("Aus Datei importieren", "Import from file") }
            p(.class("muted")) { a(.href("/import")) { loc("← Zurück zum Netflix-Import", "← Back to the Netflix import") } }
            section {
                p {
                    loc("Ein Export aus WatchSwifty (JSON) oder eine CSV im WatchSwifty-Format, zum Beispiel aus Letterboxd, IMDb oder ",
                        "An export from WatchSwifty (JSON) or a CSV in the WatchSwifty format, for example converted from Letterboxd, IMDb or ")
                    loc("Trakt umgebaut. In der CSV sind die Spalten type und title Pflicht, alles andere ist optional.",
                        "Trakt. In the CSV the columns type and title are required, everything else is optional.")
                }
                p {
                    a(.href("/import/watchswifty-import-example.csv"), .custom(name: "download", value: "")) { loc("Beispieldatei herunterladen", "Download sample file") }
                    " · "
                    DocsLink(page: "import.md#other-trackers-standard-csv", label: loc("Format und Umbau-Hinweise", "Format and conversion notes"))
                    " · "
                    DocsLink(page: "import.md#watchswifty-export", label: loc("Export und Umzug", "Export and moving servers"))
                }
                ul(.class("muted")) {
                    li { loc("Ein Export bringt auch Listen, Staffel-Kommentare und mehrfaches Sehen mit.",
                             "An export also brings lists, season comments and repeated viewings.") }
                    li { loc("Jede movie- und episode-Zeile wird eine Sichtung.", "Every movie and episode row becomes a viewing.") }
                    li { loc("Eine series-Zeile nimmt die Serie mit Bewertung und Kommentar in die Bibliothek auf.",
                             "A series row adds the series with its rating and comment to the library.") }
                    li { loc("Ein neuer Upload ersetzt diese Liste; schon vorhandene Sichtungen werden nicht doppelt angelegt.",
                             "A new upload replaces this list; existing viewings are not added twice.") }
                }
                Messages(error: error, notice: notice)
                form(.method(.post), .action("/import/standard"), .custom(name: "enctype", value: "multipart/form-data")) {
                    input(.type(.file), .name("file"), .custom(name: "accept", value: ".csv,.json,text/csv,application/json"), .required)
                    button(.type(.submit), .class("primary")) { loc("Hochladen", "Upload") }
                }
            }
            if !entries.isEmpty {
                ImportStatusBox(entries: entries)
                section {
                    h2 { loc("Zu prüfen", "To review") }
                    if open.isEmpty { p(.class("muted")) { loc("Nichts zu prüfen.", "Nothing to review.") } }
                    div(.class("card-list")) {
                        for entry in open { ImportEntryCard(entry: entry) }
                    }
                }
                if !imported.isEmpty {
                    details(.class("film-imported")) {
                        summary { loc("Übernommene Titel anzeigen (\(imported.count))", "Show added titles (\(imported.count))") }
                        div(.class("card-list")) {
                            for entry in imported { ImportEntryCard(entry: entry) }
                        }
                    }
                }
            }
        }
    }
}

/// Counts; polls while entries are still waiting for TMDB.
struct ImportStatusBox: HTML {
    /// All entries of the last upload.
    let entries: [ImportEntry]

    /// Number of entries with a status.
    /// - Parameter status: The status to count.
    /// - Returns: The count.
    private func count(_ status: ImportEntryStatus) -> Int { entries.filter { $0.entryStatus == status }.count }
    /// Error of the first pending entry that failed (e.g. TMDB unreachable); while set, polling stops and
    /// „Erneut versuchen“ (retry) is offered.
    private var pendingError: String? { entries.first { $0.entryStatus == .pending && $0.error != nil }?.error }

    var body: some HTML {
        let pending = count(.pending)
        div(.id("import-status"), .class("film-status")) {
            p {
                loc("\(count(.imported)) übernommen · \(count(.review)) zu prüfen · \(count(.notFound)) nicht gefunden · ",
                    "\(count(.imported)) added · \(count(.review)) to review · \(count(.notFound)) not found · ")
                loc("\(count(.skipped)) übersprungen", "\(count(.skipped)) skipped")
                if pending > 0 { loc(" · \(pending) in Arbeit", " · \(pending) in progress") }
            }
            if let pendingError {
                p(.class("error"), .custom(name: "role", value: "alert")) { pendingError }
                button(.hx.post("/import/standard/retry"), .hx.target("#import-status"), .hx.swap(.outerHTML)) { loc("Erneut versuchen", "Try again") }
            }
        }
        .attributes(.hx.get("/import/standard/status?polling=1"), .custom(name: "hx-trigger", value: "every 2s"), .hx.swap(.outerHTML),
                    when: pending > 0 && pendingError == nil)
    }
}

/// Card of one standard-import entry (`#import-<id>`): title, kind, number of viewings and rating, then by status a link
/// to the imported title, a waiting note, or, for entries to review, TMDB candidates with a search field and
/// „Überspringen“ (skip).
///
/// Accept, search and skip target the card (`closest .film-entry`) and replace it (outerHTML) with the updated card the
/// server returns.
struct ImportEntryCard: HTML {
    /// The entry to show.
    let entry: ImportEntry

    /// Base path of the entry's actions.
    private var path: String { "/import/standard/\(entry.id?.uuidString ?? "")" }

    var body: some HTML {
        let watches = entry.watchList.count
        let isSeries = entry.titleKind == .tv
        div(.class("card film-entry"), .id("import-\(entry.id?.uuidString ?? "")")) {
            div(.class("film-entry-body")) {
                p {
                    strong { entry.title }
                    if let year = entry.year { " (\(year))" }
                    span(.class("muted")) {
                        " · \(isSeries ? loc("Serie", "Series") : loc("Film", "Movie"))"
                        " · \(watches == 1 ? loc("1 Sichtung", "1 viewing") : loc("\(watches) Sichtungen", "\(watches) viewings"))"
                        if let rating = entry.rating { " · ★ \(rating)" }
                    }
                }
                switch entry.entryStatus {
                case .imported:
                    p(.class("notice")) {
                        loc("✓ übernommen · ", "✓ added · ")
                        if let tmdbID = entry.tmdbID {
                            if isSeries {
                                a(.href("/tv/\(tmdbID)")) { loc("Serie öffnen", "Open series") }
                            } else {
                                a(.href("/movie/\(tmdbID)")) { loc("Film öffnen", "Open movie") }
                            }
                        }
                    }
                    if entry.missingEpisodes > 0 {
                        p(.class("muted")) {
                            entry.missingEpisodes == 1 ? loc("1 Episode nicht gefunden", "1 episode not found")
                                : loc("\(entry.missingEpisodes) Episoden nicht gefunden", "\(entry.missingEpisodes) episodes not found")
                        }
                    }
                case .skipped:
                    p(.class("muted")) { loc("übersprungen", "skipped") }
                case .pending:
                    p(.class("muted")) { entry.error ?? loc("wartet auf TMDB …", "waiting for TMDB …") }
                case .review, .notFound:
                    if entry.entryStatus == .notFound { p(.class("muted")) { loc("Bei TMDB nicht gefunden.", "Not found on TMDB.") } }
                    div(.class("candidates")) {
                        for result in entry.candidateList {
                            CandidateRow(result: result, popoverID: CandidateRow.newPopoverID(), acceptURL: "\(path)/accept",
                                         vals: #"{"tmdbID":"\#(result.id)"}"#, target: "closest .film-entry")
                        }
                    }
                    form(.class("inline-form"), .hx.post("\(path)/search"), .hx.target("closest .film-entry"), .hx.swap(.outerHTML)) {
                        input(.type(.search), .name("q"), .value(entry.title), .custom(name: "aria-label", value: loc("Anderer Suchbegriff", "Different search term")))
                        button(.type(.submit)) { loc("Suchen", "Search") }
                    }
                    button(.hx.post("\(path)/skip"), .hx.target("closest .film-entry"), .hx.swap(.outerHTML)) { loc("Überspringen", "Skip") }
                }
            }
        }
    }
}
