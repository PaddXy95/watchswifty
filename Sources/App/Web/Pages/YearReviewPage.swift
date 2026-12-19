import Elementary
import Foundation

/// „Jahresrückblick“ (year in review): full-height cards that snap while scrolling, one statement each (spec
/// `2026-12-08-year-review-design.md`). Cards without data are left out.
struct YearReviewPage: HTML {
    let navContext: NavContext
    let review: YearReview

    /// German weekday names, Monday first.
    static let weekdayNames = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    static let weekdayShort = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    private var year: Int { review.year }
    /// The last month of the year so far: the current month in the running year, else December.
    private var lastMonth: Int { review.asOf.flatMap { Int($0.dropFirst(5).prefix(2)) } ?? 12 }

    var body: some HTML {
        PageLayout(title: "Jahresrückblick \(year)", nav: navContext) {
            div(.class("review")) {
                if review.period.isEmpty {
                    emptyCard
                } else {
                    introCard
                    seriesCards
                    moviesCard
                    monthsCard
                    recordDayCard
                    streakCard
                    weekdayCard
                    progressCard
                    tasteCard
                    ratedCard
                    summaryCard
                }
            }
        }
    }

    // MARK: Cards

    @HTMLBuilder private var emptyCard: some HTML {
        ReviewCard {
            p(.class("review-kicker")) { "Jahresrückblick" }
            h1 { "Jahresrückblick \(year)" }
            p(.class("review-lead")) { "Für \(year) gibt es nichts zurückzublicken." }
            filterNote
            links
        }
    }

    @HTMLBuilder private var introCard: some HTML {
        let period = review.period
        let compare = " ggü. \(year - 1)"
        ReviewCard(glow: true) {
            p(.class("review-kicker")) { "Dein Jahresrückblick" }
            h1 { "Dein Jahr \(year)" }
            div(.class("review-big")) {
                if period.minutes >= 60 {
                    groupedThousands(period.minutes / 60)
                    small { " Std." }
                } else {
                    "\(period.minutes)"
                    small { " Min." }
                }
            }
            if let delta = review.previous.flatMap({ formatDelta(period.minutes, $0.minutes) }) {
                p(.class(delta.hasPrefix("+") ? "review-delta up" : delta.hasPrefix("−") ? "review-delta down" : "review-delta")) {
                    "\(delta) Zeit\(compare)"
                }
            }
            p(.class("review-lead")) { introText }
            div(.class("review-tiles")) {
                StatTile(value: groupedThousands(period.episodes), caption: period.episodes == 1 ? "Folge" : "Folgen",
                         delta: review.previous.flatMap { formatDelta(period.episodes, $0.episodes) }.map { $0 + compare })
                StatTile(value: groupedThousands(period.series), caption: period.series == 1 ? "Serie" : "Serien",
                         delta: review.previous.flatMap { formatDelta(period.series, $0.series) }.map { $0 + compare })
                StatTile(value: groupedThousands(period.movies), caption: period.movies == 1 ? "Film" : "Filme",
                         delta: review.previous.flatMap { formatDelta(period.movies, $0.movies) }.map { $0 + compare })
            }
            if let asOf = review.asOf {
                p(.class("muted review-small")) { "Stand \(Self.longDate(asOf)) – das Jahr läuft noch." }
            }
            if period.unknownRuntime > 0 {
                p(.class("muted review-small")) {
                    period.unknownRuntime == 1 ? "1 Sichtung ohne bekannte Laufzeit ist in der Zeit nicht enthalten."
                        : "\(groupedThousands(period.unknownRuntime)) Sichtungen ohne bekannte Laufzeit sind in der Zeit nicht enthalten."
                }
            }
            filterNote
        }
    }

    /// „Das sind ungefähr 21 ganze Tage …, verteilt auf 194 Tage, an denen du etwas geschaut hast.“
    private var introText: String {
        let active = review.activeDays == 1 ? "einen Tag" : "\(groupedThousands(review.activeDays)) Tage"
        let spread = "verteilt auf \(active), an denen du etwas geschaut hast."
        guard review.period.minutes >= 1440 else { return "Das ist deine Zeit vor dem Bildschirm, " + spread }
        let days = Int((Double(review.period.minutes) / 1440).rounded())
        return "Das sind ungefähr \(days == 1 ? "ein ganzer Tag" : "\(groupedThousands(days)) ganze Tage") vor dem Bildschirm, " + spread
    }

    @HTMLBuilder private var seriesCards: some HTML {
        if let top = review.topSeries.first {
            ReviewCard {
                p(.class("review-kicker")) { "Deine Serie des Jahres" }
                div(.class("review-hero")) {
                    a(.href("/tv/\(top.tmdbID)")) { Poster(path: top.posterPath, alt: top.name, displayWidth: 144) }
                    div {
                        h2 { top.name }
                        ReviewFigure(value: formatDuration(minutes: top.minutes), caption: "")
                        ReviewFigure(value: groupedThousands(top.episodes), caption: top.episodes == 1 ? "Folge" : "Folgen")
                        if let second = review.topSeries.dropFirst().first {
                            p(.class("muted")) {
                                "Vor "
                                em { second.name }
                                " mit \(formatDuration(minutes: second.minutes))"
                            }
                        }
                    }
                }
            }
        }
        if review.topSeries.count >= 2 {
            ReviewCard {
                p(.class("review-kicker")) { "Top \(review.topSeries.count)" }
                h2 { "Deine meistgesehenen Serien" }
                RankedList(items: review.topSeries.map {
                    RankedItem(href: "/tv/\($0.tmdbID)", posterPath: $0.posterPath, name: $0.name,
                               detail: "\(countLabel($0.episodes, "Folge", "Folgen")) · \(formatDuration(minutes: $0.minutes))", rating: $0.rating)
                })
            }
        }
    }

    @HTMLBuilder private var moviesCard: some HTML {
        if !review.movies.isEmpty {
            ReviewCard {
                p(.class("review-kicker")) { countLabel(review.period.movies, "Film", "Filme") }
                h2 { review.movies.count == 1 ? "Dein Film \(year)" : "Deine besten Filme \(year)" }
                RankedList(items: review.movies.map { movie in
                    RankedItem(href: "/movie/\(movie.tmdbID)", posterPath: movie.posterPath, name: movie.name,
                               detail: movie.watches > 1 ? "\(movie.watches)× gesehen"
                                   : (movie.minutes > 0 ? formatDuration(minutes: movie.minutes) : "1× gesehen"),
                               rating: movie.rating)
                })
                p(.class("muted review-small")) { "Sortiert nach deiner Bewertung, bei Gleichstand nach Laufzeit." }
            }
        }
    }

    @HTMLBuilder private var monthsCard: some HTML {
        let months = Array(review.months.prefix(lastMonth))
        if let best = months.indices.max(by: { months[$0] < months[$1] }), months[best] > 0 {
            // The running month is not over yet and cannot be the quietest.
            let finished = review.asOf == nil ? months.indices : months.indices.dropLast()
            let quietest = finished.min { months[$0] < months[$1] }.flatMap { $0 == best ? nil : $0 }
            ReviewCard(wide: true) {
                p(.class("review-kicker")) { "Dein Jahr in Monaten" }
                h2 { "Im \(StatsPage.monthNames[best]) hast du am meisten geschaut" }
                p(.class("review-lead")) {
                    formatDuration(minutes: months[best])
                    if let quietest {
                        " – am ruhigsten war der \(StatsPage.monthNames[quietest])"
                        months[quietest] > 0 ? " mit \(formatDuration(minutes: months[quietest]))" : ", da lief nichts."
                    }
                }
                ReviewColumns(columns: review.months.enumerated().map { index, minutes in
                    ReviewColumn(label: StatsService.monthLabels[index], minutes: minutes, highlighted: index == best,
                                 open: index >= lastMonth)
                }, label: "Zeit pro Monat")
            }
        }
    }

    @HTMLBuilder private var recordDayCard: some HTML {
        if let day = review.recordDay {
            ReviewCard {
                p(.class("review-kicker")) { "Dein Rekordtag" }
                div(.class("review-hero")) {
                    a(.href(Self.href(day.main))) { Poster(path: day.main.posterPath, alt: day.main.name, displayWidth: 144) }
                    div {
                        h2 { Self.longDate(day.date, weekday: true) }
                        ReviewFigure(value: formatDuration(minutes: day.minutes), caption: "")
                        ReviewFigure(value: "", caption: [day.episodes > 0 ? countLabel(day.episodes, "Folge", "Folgen") : nil,
                                                          day.movies > 0 ? countLabel(day.movies, "Film", "Filme") : nil]
                            .compactMap { $0 }.joined(separator: " und "))
                        p(.class("muted")) {
                            "\(day.mainCount)× "
                            em { day.main.name }
                            if !day.others.isEmpty { ", dazu \(Self.list(day.others))" }
                            "."
                        }
                    }
                }
            }
        }
    }

    @HTMLBuilder private var streakCard: some HTML {
        if review.streak != nil || !review.binges.isEmpty {
            ReviewCard(wide: true) {
                p(.class("review-kicker")) { "Dranbleiben" }
                div(.class("review-split")) {
                    if let streak = review.streak {
                        div {
                            h2 { "\(streak.days) Tage am Stück" }
                            p(.class("muted")) {
                                "\(Self.longDate(streak.from)) bis \(Self.longDate(streak.to)) – jeden Tag mindestens eine Sichtung."
                            }
                        }
                    }
                    if let binge = review.binges.first {
                        div {
                            h2 { "Binge des Jahres" }
                            div(.class("review-hero review-hero-small")) {
                                a(.href("/tv/\(binge.title.tmdbID)")) { Poster(path: binge.title.posterPath, alt: binge.title.name, displayWidth: 88) }
                                div {
                                    strong { "\(binge.title.name) – Staffel \(binge.season)" }
                                    p(.class("muted")) { "Alle \(binge.episodes) Folgen in \(Self.dayCount(binge.days))" }
                                }
                            }
                            if let second = review.binges.dropFirst().first {
                                p(.class("muted review-small")) {
                                    "Knapp dahinter: "
                                    em { second.title.name }
                                    ", Staffel \(second.season), \(second.episodes) Folgen in \(Self.dayCount(second.days))."
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @HTMLBuilder private var weekdayCard: some HTML {
        let weekdays = review.weekdays
        if let best = weekdays.indices.max(by: { weekdays[$0] < weekdays[$1] }), weekdays[best] > 0 {
            let least = weekdays.indices.min { weekdays[$0] < weekdays[$1] } ?? best
            ReviewCard {
                p(.class("review-kicker")) { "Dein Lieblingstag" }
                h2 { "\(Self.weekdayNames[best]) ist dein Fernsehtag" }
                p(.class("review-lead")) {
                    "\(formatDuration(minutes: weekdays[best])) an \(Self.weekdayNames[best])en, am wenigsten an \(Self.weekdayNames[least])en."
                }
                ReviewColumns(columns: weekdays.enumerated().map { index, minutes in
                    ReviewColumn(label: Self.weekdayShort[index], minutes: minutes, highlighted: index == best, open: false)
                }, label: "Zeit pro Wochentag", seven: true)
            }
        }
    }

    @HTMLBuilder private var progressCard: some HTML {
        if review.newSeries.count > 0 || review.finishedSeries.count > 0 || review.rewatch.count > 0 {
            ReviewCard {
                p(.class("review-kicker")) { "Neu und fertig" }
                if review.newSeries.count > 0 {
                    ReviewFigure(value: groupedThousands(review.newSeries.count),
                                 caption: review.newSeries.count == 1 ? "neue Serie angefangen" : "neue Serien angefangen")
                    PosterStrip(titles: review.newSeries.titles)
                }
                if review.finishedSeries.count > 0 {
                    ReviewFigure(value: groupedThousands(review.finishedSeries.count),
                                 caption: review.finishedSeries.count == 1 ? "Serie komplett gesehen" : "Serien komplett gesehen")
                    PosterStrip(titles: review.finishedSeries.titles)
                }
                if let top = review.rewatch.top {
                    p(.class("muted")) {
                        review.rewatch.count == 1 ? "Dazu eine Wiederholung: " : "Dazu \(review.rewatch.count) Wiederholungen, vor allem "
                        em { top.name }
                        "."
                    }
                }
            }
        }
    }

    @HTMLBuilder private var tasteCard: some HTML {
        if !review.genres.isEmpty || !review.services.isEmpty {
            let serviceTotal = review.services.reduce(0) { $0 + $1.minutes }
            ReviewCard(wide: true) {
                p(.class("review-kicker")) { "Dein Geschmack" }
                div(.class("review-split")) {
                    if let top = review.genres.first {
                        let largest = top.seriesMinutes + top.movieMinutes
                        div {
                            h2 { "\(top.genre.label) vorn" }
                            div(.class("review-bars")) {
                                for genre in review.genres {
                                    ReviewBar(label: genre.genre.label, value: genre.seriesMinutes + genre.movieMinutes, largest: largest,
                                              text: formatDuration(minutes: genre.seriesMinutes + genre.movieMinutes))
                                }
                            }
                        }
                    }
                    if let top = review.services.first, serviceTotal > 0 {
                        div {
                            if let main = mainService {
                                h2 { "\(Self.percent(main.minutes, of: serviceTotal)) % \(main.service?.label ?? "")" }
                            } else {
                                h2 { "Dienste" }
                            }
                            div(.class("review-bars")) {
                                for share in review.services.prefix(ServiceBars.visible) {
                                    ReviewBar(label: share.service?.label ?? "ohne Dienst", value: share.minutes, largest: top.minutes,
                                              text: "\(Self.percent(share.minutes, of: serviceTotal)) %", movies: true)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @HTMLBuilder private var ratedCard: some HTML {
        if review.ratings != nil || review.fresh != nil || review.oldest != nil {
            ReviewCard(wide: true) {
                p(.class("review-kicker")) { "Bewertet und aktuell" }
                div(.class("review-split")) {
                    if let ratings = review.ratings {
                        div {
                            h2 { "Ø ★ \(Self.decimal(ratings.average))" }
                            p(.class("muted")) {
                                "aus \(countLabel(ratings.count, "Bewertung", "Bewertungen")). "
                                ratings.best.count == 1 ? "Die beste Bewertung (★ \(ratings.bestRating)) bekam:"
                                    : "Die beste Bewertung (★ \(ratings.bestRating)) bekamen:"
                            }
                            PosterStrip(titles: ratings.best, large: true)
                            p(.class("muted review-small")) { ratings.best.map(\.name).joined(separator: " · ") }
                        }
                    }
                    div {
                        if let fresh = review.fresh {
                            h2 { "Immer am Ball" }
                            ReviewFigure(value: groupedThousands(fresh.count), caption: "von \(countLabel(fresh.of, "neuen Folge", "neuen Folgen"))")
                            p(.class("muted")) {
                                "hast du spätestens am Tag nach der Ausstrahlung gesehen"
                                if let top = fresh.top, fresh.count > 0 {
                                    " – \(fresh.topCount) davon "
                                    em { top.name }
                                }
                                "."
                            }
                        }
                        if let oldest = review.oldest {
                            h2 { "Zeitreise" }
                            p(.class("muted")) {
                                "Der älteste Titel: "
                                em { oldest.title.name }
                                " (\(oldest.year))."
                                if let decade = review.topDecade { " Am meisten geschaut hast du Titel aus den \(decade)ern." }
                            }
                        }
                    }
                }
            }
        }
    }

    @HTMLBuilder private var summaryCard: some HTML {
        let months = Array(review.months.prefix(lastMonth))
        let bestMonth = months.indices.max { months[$0] < months[$1] }.flatMap { months[$0] > 0 ? StatsPage.monthNames[$0] : nil }
        let bestDay = review.weekdays.indices.max { review.weekdays[$0] < review.weekdays[$1] }
            .flatMap { review.weekdays[$0] > 0 ? Self.weekdayNames[$0] : nil }
        let serviceTotal = review.services.reduce(0) { $0 + $1.minutes }
        ReviewCard(glow: true) {
            div(.class("review-summary")) {
                p(.class("review-kicker")) { "WatchSwifty · \(year)" }
                h2 { "Dein Jahr auf einen Blick" }
                div(.class("review-summary-grid")) {
                    SummaryItem(caption: "Zeit", value: formatDuration(minutes: review.period.minutes))
                    SummaryItem(caption: "Folgen · Filme", value: "\(groupedThousands(review.period.episodes)) · \(groupedThousands(review.period.movies))")
                    if let series = review.topSeries.first { SummaryItem(caption: "Serie des Jahres", value: series.name) }
                    if let movie = review.movies.first { SummaryItem(caption: "Film des Jahres", value: movie.name) }
                    if let bestMonth { SummaryItem(caption: "Rekordmonat", value: bestMonth) }
                    if let bestDay { SummaryItem(caption: "Lieblingstag", value: bestDay) }
                    if let genre = review.genres.first { SummaryItem(caption: "Top-Genre", value: genre.genre.label) }
                    if let main = mainService, serviceTotal > 0 {
                        SummaryItem(caption: "Hauptdienst", value: "\(main.service?.label ?? "") (\(Self.percent(main.minutes, of: serviceTotal)) %)")
                    }
                }
            }
            links
        }
    }

    // MARK: Shared parts

    /// Viewings the catch-up filter left out; nothing when none were.
    @HTMLBuilder private var filterNote: some HTML {
        let duplicates = review.excludedDuplicates
        let catchUp = review.excludedViewings - duplicates
        let parts = (catchUp > 0 && review.excludedDays > 0
                     ? ["\(countLabel(catchUp, "Sichtung", "Sichtungen")) an \(countLabel(review.excludedDays, "Tag", "Tagen")) mit mehr als 16 Std. (Nachträge)"]
                     : [])
            + (duplicates > 0 ? [duplicates == 1 ? "1 doppelt abgehakte Sichtung" : "\(groupedThousands(duplicates)) doppelt abgehakte Sichtungen"] : [])
        if !parts.isEmpty {
            p(.class("muted review-small review-note")) { "Nicht enthalten: " + parts.joined(separator: " und ") + "." }
        }
    }

    /// Back to the statistics of the year and, when it has viewings, the previous year's review.
    @HTMLBuilder private var links: some HTML {
        p(.class("review-links")) {
            a(.href("/stats?year=\(year)")) { "Zurück zur Statistik" }
            if review.previous != nil {
                " · "
                a(.href("/stats/rueckblick?year=\(year - 1)")) { "Rückblick \(year - 1)" }
            }
        }
    }

    /// The named service with the most minutes („ohne Dienst“ never counts as the main service).
    private var mainService: ServiceShare? { review.services.first { $0.service != nil && $0.minutes > 0 } }

    // MARK: Formatting

    /// Link target of a title: its series or movie page.
    /// - Parameter title: The title.
    /// - Returns: `/tv/…` or `/movie/…`.
    static func href(_ title: ReviewTitle) -> String {
        title.kind == .movie ? "/movie/\(title.tmdbID)" : "/tv/\(title.tmdbID)"
    }

    /// „7. November“, or „Mittwoch, 18. März“ with the weekday.
    /// - Parameters:
    ///   - iso: The day (`YYYY-MM-DD`).
    ///   - weekday: Whether to put the weekday in front.
    /// - Returns: The German date, or `iso` when it is malformed.
    static func longDate(_ iso: String, weekday: Bool = false) -> String {
        guard let day = Int(iso.suffix(2)), let month = Int(iso.dropFirst(5).prefix(2)), (1...12).contains(month) else { return iso }
        let date = "\(day). \(StatsPage.monthNames[month - 1])"
        guard weekday, let index = CalendarDay.weekday(iso) else { return date }
        return "\(weekdayNames[index]), \(date)"
    }

    /// „einem Tag“, „3 Tagen“.
    /// - Parameter days: The number of days.
    /// - Returns: The dative phrase.
    static func dayCount(_ days: Int) -> String { days == 1 ? "einem Tag" : "\(days) Tagen" }

    /// „A“, „A und B“, „A, B und C“; more than three become „A, B, C und 2 weitere“.
    /// - Parameter names: The names.
    /// - Returns: The German enumeration.
    static func list(_ names: [String]) -> String {
        let shown = names.count > 3 ? Array(names.prefix(3)) + ["\(names.count - 3) weitere"] : names
        guard shown.count > 1 else { return shown.first ?? "" }
        return shown.dropLast().joined(separator: ", ") + " und " + shown.last!
    }

    /// Rounded share in percent.
    /// - Parameters:
    ///   - value: The part.
    ///   - total: The whole (0 gives 0).
    /// - Returns: The percentage.
    static func percent(_ value: Int, of total: Int) -> Int {
        total > 0 ? Int((Double(value) / Double(total) * 100).rounded()) : 0
    }

    /// One decimal with a German comma: 5.8 → „5,8“.
    /// - Parameter value: The number.
    /// - Returns: The text.
    static func decimal(_ value: Double) -> String {
        String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }
}

/// One card of the review: a full-height section that snaps into place.
struct ReviewCard<Content: HTML>: HTML {
    /// Wider content column (two halves side by side).
    var wide = false
    /// Accent glow at the bottom (first and last card).
    var glow = false
    let content: Content

    /// Creates a card.
    /// - Parameters:
    ///   - wide: Wider content column.
    ///   - glow: Accent glow at the bottom.
    ///   - content: The card's content.
    init(wide: Bool = false, glow: Bool = false, @HTMLBuilder content: () -> Content) {
        self.wide = wide
        self.glow = glow
        self.content = content()
    }

    var body: some HTML {
        section(.class(wide ? "review-card review-wide" : "review-card")) {
            if glow { div(.class("review-glow"), .custom(name: "aria-hidden", value: "true")) {} }
            div(.class("review-inner")) { content }
        }
    }
}

/// A big number with a caption beside it („65 Stunden“).
struct ReviewFigure: HTML {
    let value: String
    let caption: String

    var body: some HTML {
        div(.class("review-figure")) {
            if !value.isEmpty { strong { value } }
            if !caption.isEmpty { span(.class("muted")) { caption } }
        }
    }
}

/// One column of a ``ReviewColumns`` chart.
struct ReviewColumn: Sendable {
    let label: String
    let minutes: Int
    /// The record column, in the accent colour.
    let highlighted: Bool
    /// A month still to come in the running year: hatched, without value.
    let open: Bool
}

/// Columns of minutes as plain HTML bars (months or weekdays), scaled to the largest column; hidden from screen
/// readers except for the label.
struct ReviewColumns: HTML {
    let columns: [ReviewColumn]
    /// Accessible name of the chart.
    let label: String
    /// Seven wider columns (weekdays) instead of twelve.
    var seven = false

    var body: some HTML {
        let largest = columns.filter { !$0.open }.map(\.minutes).max() ?? 0
        div(.class(seven ? "review-cols review-seven" : "review-cols"), .role("img"), .custom(name: "aria-label", value: label)) {
            for column in columns {
                let height = YearReviewPage.percent(column.minutes, of: largest)
                div(.class(column.open ? "review-col open" : column.highlighted ? "review-col hi" : "review-col")) {
                    em { column.open ? "…" : "\(Int((Double(column.minutes) / 60).rounded()))" }
                    i(.style(column.open ? "" : "height: \(height)%")) {}
                    span { column.label }
                }
            }
        }
    }
}

/// A labelled horizontal bar with a value text.
struct ReviewBar: HTML {
    let label: String
    let value: Int
    /// Value of a full bar.
    let largest: Int
    let text: String
    /// Movie colour instead of the series accent.
    var movies = false

    var body: some HTML {
        div(.class("review-bar-row")) {
            span { label }
            span(.class(movies ? "bar review-bar movies" : "bar review-bar"), .custom(name: "aria-hidden", value: "true")) {
                span(.class("bar-fill"), .style("width: \(YearReviewPage.percent(value, of: largest))%")) {}
            }
            span(.class("review-bar-value")) { text }
        }
    }
}

/// A row of small posters, slightly tilted; each links to its title.
struct PosterStrip: HTML {
    let titles: [ReviewTitle]
    /// Fewer, larger posters (best rated).
    var large = false

    var body: some HTML {
        div(.class(large ? "review-strip large" : "review-strip")) {
            for title in titles {
                a(.href(YearReviewPage.href(title)), .custom(name: "title", value: title.name)) {
                    Poster(path: title.posterPath, alt: title.name, displayWidth: large ? 92 : 60)
                }
            }
        }
    }
}

/// One entry of „Dein Jahr auf einen Blick“.
struct SummaryItem: HTML {
    let caption: String
    let value: String

    var body: some HTML {
        div {
            span { caption }
            strong { value }
        }
    }
}
