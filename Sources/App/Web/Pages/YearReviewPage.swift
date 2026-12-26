import Elementary
import Foundation

/// „Jahresrückblick“ (year in review): full-height cards that snap while scrolling, one statement each (spec
/// `2026-12-08-year-review-design.md`). Cards without data are left out.
struct YearReviewPage: HTML {
    let navContext: NavContext
    let review: YearReview

    private var year: Int { review.year }
    /// The last month of the year so far: the current month in the running year, else December.
    private var lastMonth: Int { review.asOf.flatMap { Int($0.dropFirst(5).prefix(2)) } ?? 12 }

    var body: some HTML {
        PageLayout(title: loc("Jahresrückblick \(year)", "Year in review \(year)"), nav: navContext) {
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
            p(.class("review-kicker")) { loc("Jahresrückblick", "Year in review") }
            h1 { loc("Jahresrückblick \(year)", "Year in review \(year)") }
            p(.class("review-lead")) { loc("Für \(year) gibt es nichts zurückzublicken.", "There is nothing to look back on for \(year).") }
            filterNote
            links
        }
    }

    @HTMLBuilder private var introCard: some HTML {
        let period = review.period
        let compare = loc(" ggü. \(year - 1)", " vs. \(year - 1)")
        ReviewCard(glow: true) {
            p(.class("review-kicker")) { loc("Dein Jahresrückblick", "Your year in review") }
            h1 { loc("Dein Jahr \(year)", "Your year \(year)") }
            div(.class("review-big")) {
                if period.minutes >= 60 {
                    groupedThousands(period.minutes / 60)
                    small { loc(" Std.", " h") }
                } else {
                    "\(period.minutes)"
                    small { loc(" Min.", " min") }
                }
            }
            if let delta = review.previous.flatMap({ formatDelta(period.minutes, $0.minutes) }) {
                p(.class(delta.hasPrefix("+") ? "review-delta up" : delta.hasPrefix("−") ? "review-delta down" : "review-delta")) {
                    loc("\(delta) Zeit\(compare)", "\(delta) time\(compare)")
                }
            }
            p(.class("review-lead")) { introText }
            div(.class("review-tiles")) {
                StatTile(value: groupedThousands(period.episodes), caption: period.episodes == 1 ? loc("Folge", "episode") : loc("Folgen", "episodes"),
                         delta: review.previous.flatMap { formatDelta(period.episodes, $0.episodes) }.map { $0 + compare })
                StatTile(value: groupedThousands(period.series), caption: period.series == 1 ? loc("Serie", "series") : loc("Serien", "series"),
                         delta: review.previous.flatMap { formatDelta(period.series, $0.series) }.map { $0 + compare })
                StatTile(value: groupedThousands(period.movies), caption: period.movies == 1 ? loc("Film", "movie") : loc("Filme", "movies"),
                         delta: review.previous.flatMap { formatDelta(period.movies, $0.movies) }.map { $0 + compare })
            }
            if let asOf = review.asOf {
                p(.class("muted review-small")) { loc("Stand \(longDate(asOf)) – das Jahr läuft noch.", "As of \(longDate(asOf)) – the year is not over yet.") }
            }
            if period.unknownRuntime > 0 {
                p(.class("muted review-small")) {
                    period.unknownRuntime == 1 ? loc("1 Sichtung ohne bekannte Laufzeit ist in der Zeit nicht enthalten.",
                                                     "1 viewing without a known runtime is not included in the time.")
                        : loc("\(groupedThousands(period.unknownRuntime)) Sichtungen ohne bekannte Laufzeit sind in der Zeit nicht enthalten.",
                              "\(groupedThousands(period.unknownRuntime)) viewings without a known runtime are not included in the time.")
                }
            }
            filterNote
        }
    }

    /// „Das sind ungefähr 21 ganze Tage …, verteilt auf 194 Tage, an denen du etwas geschaut hast.“
    private var introText: String {
        let active = review.activeDays == 1 ? loc("einen Tag",
                                                  "1 day") : loc("\(groupedThousands(review.activeDays)) Tage", "\(groupedThousands(review.activeDays)) days")
        let spread = loc("verteilt auf \(active), an denen du etwas geschaut hast.", "spread over \(active) on which you watched something.")
        guard review.period.minutes >= 1440 else { return loc("Das ist deine Zeit vor dem Bildschirm, ", "That is your time in front of the screen, ") + spread }
        let days = Int((Double(review.period.minutes) / 1440).rounded())
        return loc("Das sind ungefähr \(days == 1 ? "ein ganzer Tag" : "\(groupedThousands(days)) ganze Tage") vor dem Bildschirm, ",
                   "That is about \(days == 1 ? "one full day" : "\(groupedThousands(days)) full days") in front of the screen, ") + spread
    }

    @HTMLBuilder private var seriesCards: some HTML {
        if let top = review.topSeries.first {
            ReviewCard {
                p(.class("review-kicker")) { loc("Deine Serie des Jahres", "Your series of the year") }
                div(.class("review-hero")) {
                    a(.href("/tv/\(top.tmdbID)")) { Poster(path: top.posterPath, alt: top.name, displayWidth: 144) }
                    div {
                        h2 { top.name }
                        ReviewFigure(value: formatDuration(minutes: top.minutes), caption: "")
                        ReviewFigure(value: groupedThousands(top.episodes), caption: top.episodes == 1 ? loc("Folge", "episode") : loc("Folgen", "episodes"))
                        if let second = review.topSeries.dropFirst().first {
                            p(.class("muted")) {
                                loc("Vor ", "Ahead of ")
                                em { second.name }
                                loc(" mit \(formatDuration(minutes: second.minutes))", " with \(formatDuration(minutes: second.minutes))")
                            }
                        }
                    }
                }
            }
        }
        if review.topSeries.count >= 2 {
            ReviewCard {
                p(.class("review-kicker")) { "Top \(review.topSeries.count)" }
                h2 { loc("Deine meistgesehenen Serien", "Your most watched series") }
                RankedList(items: review.topSeries.map {
                    RankedItem(href: "/tv/\($0.tmdbID)", posterPath: $0.posterPath, name: $0.name,
                               detail: "\(countLabel($0.episodes, loc("Folge", "episode"), loc("Folgen", "episodes"))) · \(formatDuration(minutes: $0.minutes))", rating: $0.rating)
                })
            }
        }
    }

    @HTMLBuilder private var moviesCard: some HTML {
        if !review.movies.isEmpty {
            ReviewCard {
                p(.class("review-kicker")) { countLabel(review.period.movies, loc("Film", "movie"), loc("Filme", "movies")) }
                h2 { review.movies.count == 1 ? loc("Dein Film \(year)", "Your movie of \(year)") : loc("Deine besten Filme \(year)", "Your best movies of \(year)") }
                RankedList(items: review.movies.map { movie in
                    RankedItem(href: "/movie/\(movie.tmdbID)", posterPath: movie.posterPath, name: movie.name,
                               detail: movie.watches > 1 ? loc("\(movie.watches)× gesehen", "watched \(movie.watches)×")
                                   : (movie.minutes > 0 ? formatDuration(minutes: movie.minutes) : loc("1× gesehen", "watched 1×")),
                               rating: movie.rating)
                })
                p(.class("muted review-small")) { loc("Sortiert nach deiner Bewertung, bei Gleichstand nach Laufzeit.", "Sorted by your rating, ties by runtime.") }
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
                p(.class("review-kicker")) { loc("Dein Jahr in Monaten", "Your year in months") }
                h2 { loc("Im \(monthNames[best]) hast du am meisten geschaut", "You watched the most in \(monthNames[best])") }
                p(.class("review-lead")) {
                    formatDuration(minutes: months[best])
                    if let quietest {
                        loc(" – am ruhigsten war der \(monthNames[quietest])", " – the quietest month was \(monthNames[quietest])")
                        months[quietest] > 0 ? loc(" mit \(formatDuration(minutes: months[quietest]))",
                                                   " with \(formatDuration(minutes: months[quietest]))") : loc(", da lief nichts.", ", with nothing at all.")
                    }
                }
                ReviewColumns(columns: review.months.enumerated().map { index, minutes in
                    ReviewColumn(label: String(monthNames[index].prefix(3)), minutes: minutes, highlighted: index == best,
                                 open: index >= lastMonth)
                }, label: loc("Zeit pro Monat", "Time per month"))
            }
        }
    }

    @HTMLBuilder private var recordDayCard: some HTML {
        if let day = review.recordDay {
            ReviewCard {
                p(.class("review-kicker")) { loc("Dein Rekordtag", "Your record day") }
                div(.class("review-hero")) {
                    a(.href(Self.href(day.main))) { Poster(path: day.main.posterPath, alt: day.main.name, displayWidth: 144) }
                    div {
                        h2 { longDate(day.date, weekday: true) }
                        ReviewFigure(value: formatDuration(minutes: day.minutes), caption: "")
                        ReviewFigure(value: "", caption: [day.episodes > 0 ? countLabel(day.episodes, loc("Folge", "episode"), loc("Folgen", "episodes")) : nil,
                                                          day.movies > 0 ? countLabel(day.movies, loc("Film", "movie"), loc("Filme", "movies")) : nil]
                            .compactMap { $0 }.joined(separator: loc(" und ", " and ")))
                        p(.class("muted")) {
                            "\(day.mainCount)× "
                            em { day.main.name }
                            if !day.others.isEmpty { loc(", dazu \(nameList(day.others))", ", plus \(nameList(day.others))") }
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
                p(.class("review-kicker")) { loc("Dranbleiben", "Keeping at it") }
                div(.class("review-split")) {
                    if let streak = review.streak {
                        div {
                            h2 { loc("\(streak.days) Tage am Stück", "\(streak.days) days in a row") }
                            p(.class("muted")) {
                                loc("\(longDate(streak.from)) bis \(longDate(streak.to)) – jeden Tag mindestens eine Sichtung.",
                                    "\(longDate(streak.from)) to \(longDate(streak.to)) – at least one viewing every day.")
                            }
                        }
                    }
                    if let binge = review.binges.first {
                        div {
                            h2 { loc("Binge des Jahres", "Binge of the year") }
                            div(.class("review-hero review-hero-small")) {
                                a(.href("/tv/\(binge.title.tmdbID)")) { Poster(path: binge.title.posterPath, alt: binge.title.name, displayWidth: 88) }
                                div {
                                    strong { loc("\(binge.title.name) – Staffel \(binge.season)", "\(binge.title.name) – season \(binge.season)") }
                                    p(.class("muted")) { loc("Alle \(binge.episodes) Folgen in \(Self.dayCount(binge.days))",
                                                             "All \(binge.episodes) episodes in \(Self.dayCount(binge.days))") }
                                }
                            }
                            if let second = review.binges.dropFirst().first {
                                p(.class("muted review-small")) {
                                    loc("Knapp dahinter: ", "Close behind: ")
                                    em { second.title.name }
                                    loc(", Staffel \(second.season), \(second.episodes) Folgen in \(Self.dayCount(second.days)).",
                                        ", season \(second.season), \(second.episodes) episodes in \(Self.dayCount(second.days)).")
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
                p(.class("review-kicker")) { loc("Dein Lieblingstag", "Your favorite day") }
                h2 { loc("\(weekdayNames[best]) ist dein Fernsehtag", "\(weekdayNames[best]) is your TV day") }
                p(.class("review-lead")) {
                    loc("\(formatDuration(minutes: weekdays[best])) an \(weekdayNames[best])en, am wenigsten an \(weekdayNames[least])en.",
                        "\(formatDuration(minutes: weekdays[best])) on \(weekdayNames[best])s, the least on \(weekdayNames[least])s.")
                }
                ReviewColumns(columns: weekdays.enumerated().map { index, minutes in
                    ReviewColumn(label: weekdayShort[index], minutes: minutes, highlighted: index == best, open: false)
                }, label: loc("Zeit pro Wochentag", "Time per weekday"), seven: true)
            }
        }
    }

    @HTMLBuilder private var progressCard: some HTML {
        if review.newSeries.count > 0 || review.finishedSeries.count > 0 || review.rewatch.count > 0 {
            ReviewCard {
                p(.class("review-kicker")) { loc("Neu und fertig", "New and finished") }
                if review.newSeries.count > 0 {
                    ReviewFigure(value: groupedThousands(review.newSeries.count),
                                 caption: review.newSeries.count == 1 ? loc("neue Serie angefangen", "new series started") : loc("neue Serien angefangen", "new series started"))
                    PosterStrip(titles: review.newSeries.titles)
                }
                if review.finishedSeries.count > 0 {
                    ReviewFigure(value: groupedThousands(review.finishedSeries.count),
                                 caption: review.finishedSeries.count == 1 ? loc("Serie komplett gesehen", "series watched completely")
                                     : loc("Serien komplett gesehen", "series watched completely"))
                    PosterStrip(titles: review.finishedSeries.titles)
                }
                if let top = review.rewatch.top {
                    p(.class("muted")) {
                        review.rewatch.count == 1 ? loc("Dazu eine Wiederholung: ", "Plus one rewatch: ")
                            : loc("Dazu \(review.rewatch.count) Wiederholungen, vor allem ", "Plus \(review.rewatch.count) rewatches, mostly ")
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
                p(.class("review-kicker")) { loc("Dein Geschmack", "Your taste") }
                div(.class("review-split")) {
                    if let top = review.genres.first {
                        let largest = top.seriesMinutes + top.movieMinutes
                        div {
                            h2 { loc("\(top.genre.label) vorn", "\(top.genre.label) leads") }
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
                                h2 { "\(percentText(Self.percent(main.minutes, of: serviceTotal))) \(main.service?.label ?? "")" }
                            } else {
                                h2 { loc("Dienste", "Services") }
                            }
                            div(.class("review-bars")) {
                                for share in review.services.prefix(ServiceBars.visible) {
                                    ReviewBar(label: share.service?.label ?? loc("ohne Dienst", "no service"), value: share.minutes, largest: top.minutes,
                                              text: "\(percentText(Self.percent(share.minutes, of: serviceTotal)))", movies: true)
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
                p(.class("review-kicker")) { loc("Bewertet und aktuell", "Rated and up to date") }
                div(.class("review-split")) {
                    if let ratings = review.ratings {
                        div {
                            h2 { loc("Ø ★ \(formatDecimal(ratings.average))", "avg ★ \(formatDecimal(ratings.average))") }
                            p(.class("muted")) {
                                loc("aus \(countLabel(ratings.count, "Bewertung", "Bewertungen")). ", "from \(countLabel(ratings.count, "rating", "ratings")). ")
                                ratings.best.count == 1 ? loc("Die beste Bewertung (★ \(ratings.bestRating)) bekam:",
                                                              "The best rating (★ \(ratings.bestRating)) went to:")
                                    : loc("Die beste Bewertung (★ \(ratings.bestRating)) bekamen:", "The best rating (★ \(ratings.bestRating)) went to:")
                            }
                            PosterStrip(titles: ratings.best, large: true)
                            p(.class("muted review-small")) { ratings.best.map(\.name).joined(separator: " · ") }
                        }
                    }
                    div {
                        if let fresh = review.fresh {
                            h2 { loc("Immer am Ball", "Always up to date") }
                            ReviewFigure(value: groupedThousands(fresh.count), caption: loc("von \(countLabel(fresh.of, "neuen Folge", "neuen Folgen"))",
                                "of \(countLabel(fresh.of, "new episode", "new episodes"))"))
                            p(.class("muted")) {
                                loc("hast du spätestens am Tag nach der Ausstrahlung gesehen", "watched no later than the day after they aired")
                                if let top = fresh.top, fresh.count > 0 {
                                    loc(" – \(fresh.topCount) davon ", " – \(fresh.topCount) of them ")
                                    em { top.name }
                                }
                                "."
                            }
                        }
                        if let oldest = review.oldest {
                            h2 { loc("Zeitreise", "Time travel") }
                            p(.class("muted")) {
                                loc("Der älteste Titel: ", "The oldest title: ")
                                em { oldest.title.name }
                                " (\(oldest.year))."
                                if let decade = review.topDecade { loc(" Am meisten geschaut hast du Titel aus den \(decade)ern.",
                                    " You watched titles from the \(decade)s the most.") }
                            }
                        }
                    }
                }
            }
        }
    }

    @HTMLBuilder private var summaryCard: some HTML {
        let months = Array(review.months.prefix(lastMonth))
        let bestMonth = months.indices.max { months[$0] < months[$1] }.flatMap { months[$0] > 0 ? monthNames[$0] : nil }
        let bestDay = review.weekdays.indices.max { review.weekdays[$0] < review.weekdays[$1] }
            .flatMap { review.weekdays[$0] > 0 ? weekdayNames[$0] : nil }
        let serviceTotal = review.services.reduce(0) { $0 + $1.minutes }
        ReviewCard(glow: true) {
            div(.class("review-summary")) {
                p(.class("review-kicker")) { "WatchSwifty · \(year)" }
                h2 { loc("Dein Jahr auf einen Blick", "Your year at a glance") }
                div(.class("review-summary-grid")) {
                    SummaryItem(caption: loc("Zeit", "Time"), value: formatDuration(minutes: review.period.minutes))
                    SummaryItem(caption: loc("Folgen · Filme", "Episodes · Movies"),
                                value: "\(groupedThousands(review.period.episodes)) · \(groupedThousands(review.period.movies))")
                    if let series = review.topSeries.first { SummaryItem(caption: loc("Serie des Jahres", "Series of the year"), value: series.name) }
                    if let movie = review.movies.first { SummaryItem(caption: loc("Film des Jahres", "Movie of the year"), value: movie.name) }
                    if let bestMonth { SummaryItem(caption: loc("Rekordmonat", "Record month"), value: bestMonth) }
                    if let bestDay { SummaryItem(caption: loc("Lieblingstag", "Favorite day"), value: bestDay) }
                    if let genre = review.genres.first { SummaryItem(caption: loc("Top-Genre", "Top genre"), value: genre.genre.label) }
                    if let main = mainService, serviceTotal > 0 {
                        SummaryItem(caption: loc("Hauptdienst", "Main service"),
                                    value: "\(main.service?.label ?? "") (\(percentText(Self.percent(main.minutes, of: serviceTotal))))")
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
                     ? [loc("\(countLabel(catchUp, "Sichtung", "Sichtungen")) an \(countLabel(review.excludedDays, "Tag", "Tagen")) mit mehr als 16 Std. (Nachträge)",
                            "\(countLabel(catchUp, "viewing", "viewings")) on \(countLabel(review.excludedDays, "day", "days")) with more than 16 h (added later in bulk)")]
                     : [])
            + (duplicates > 0 ? [duplicates == 1 ? loc("1 doppelt abgehakte Sichtung",
                                                       "1 viewing checked off twice") : loc("\(groupedThousands(duplicates)) doppelt abgehakte Sichtungen",
                "\(groupedThousands(duplicates)) viewings checked off twice")] : [])
        if !parts.isEmpty {
            p(.class("muted review-small review-note")) { loc("Nicht enthalten: ", "Not included: ") + parts.joined(separator: loc(" und ", " and ")) + "." }
        }
    }

    /// Back to the statistics of the year and, when it has viewings, the previous year's review.
    @HTMLBuilder private var links: some HTML {
        p(.class("review-links")) {
            a(.href("/stats?year=\(year)")) { loc("Zurück zur Statistik", "Back to statistics") }
            if review.previous != nil {
                " · "
                a(.href("/stats/rueckblick?year=\(year - 1)")) { loc("Rückblick \(year - 1)", "Year in review \(year - 1)") }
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

    /// „einem Tag“, „3 Tagen“.
    /// - Parameter days: The number of days.
    /// - Returns: The dative phrase.
    static func dayCount(_ days: Int) -> String { days == 1 ? loc("einem Tag", "1 day") : loc("\(days) Tagen", "\(days) days") }

    /// Rounded share in percent.
    /// - Parameters:
    ///   - value: The part.
    ///   - total: The whole (0 gives 0).
    /// - Returns: The percentage.
    static func percent(_ value: Int, of total: Int) -> Int {
        total > 0 ? Int((Double(value) / Double(total) * 100).rounded()) : 0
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
