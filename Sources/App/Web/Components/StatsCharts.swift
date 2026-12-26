import Elementary

/// One column of a `ColumnChart`; segments are stacked bottom to top, each coloured by its CSS class.
struct ChartColumn: Sendable {
    /// One stacked part of a column.
    struct Segment: Sendable {
        /// Value in the chart's unit (minutes or a count).
        let value: Int
        /// CSS class that colours the segment, e.g. `seg-series`.
        let cssClass: String
    }

    /// Short label below the column.
    let label: String
    /// Segments, stacked bottom to top.
    let segments: [Segment]
    /// Tooltip (SVG `<title>`) for the whole column.
    let title: String

    /// Sum of all segment values.
    var total: Int { segments.reduce(0) { $0 + $1.value } }
}

/// Column chart as server-rendered SVG (no JavaScript): the plot stretches to the container width, labels and the
/// value axis are HTML so text keeps its size. Hovering a column shows its `title`.
struct ColumnChart: HTML {
    /// Columns from left to right.
    let columns: [ChartColumn]
    /// Top of the value axis (at least the largest column).
    let axisMax: Int
    /// Tick labels at 50 % and 100 % of `axisMax`.
    let tickLabels: (half: String, full: String)
    /// Accessible name of the chart (`aria-label` of the SVG).
    let label: String

    /// Width of one column slot in SVG user units.
    private static let slot = 10.0
    /// Width of a bar, centred in its slot.
    private static let barWidth = 7.0

    /// A positioned segment rectangle in SVG user units (the plot is 100 units high).
    private struct Box {
        let x: Double
        let y: Double
        let height: Double
        let cssClass: String
    }

    /// Stacks the column's non-zero segments from the bottom, scaled to ``axisMax``.
    /// - Parameters:
    ///   - column: The column to lay out.
    ///   - index: Position of the column, which sets the x offset.
    /// - Returns: The segment rectangles; none when `axisMax` is 0.
    private func boxes(_ column: ChartColumn, at index: Int) -> [Box] {
        guard axisMax > 0 else { return [] }
        var top = 100.0
        return column.segments.filter { $0.value > 0 }.map { segment in
            let height = Double(segment.value) / Double(axisMax) * 100
            top -= height
            return Box(x: Double(index) * Self.slot + (Self.slot - Self.barWidth) / 2, y: top, height: height, cssClass: segment.cssClass)
        }
    }

    var body: some HTML {
        let width = Double(max(columns.count, 1)) * Self.slot
        div(.class("chart")) {
            div(.class("chart-ticks"), .custom(name: "aria-hidden", value: "true")) {
                span(.style("bottom: 100%")) { tickLabels.full }
                span(.style("bottom: 50%")) { tickLabels.half }
                span(.style("bottom: 0")) { "0" }
            }
            div(.class("chart-plot")) {
                SVG.svg(.viewBox(0, 0, SVGAttributeValue.Number(width), 100), .class("chart-svg"), .role("img"),
                        .custom(name: "preserveAspectRatio", value: "none"), .custom(name: "aria-label", value: label)) {
                    for fraction in [0.0, 0.5, 1.0] {
                        SVG.line(.x1(0), .y1(SVGAttributeValue.Length(100 - fraction * 100)), .x2(SVGAttributeValue.Length(width)),
                                 .y2(SVGAttributeValue.Length(100 - fraction * 100)), .class("chart-grid"),
                                 .custom(name: "vector-effect", value: "non-scaling-stroke"))
                    }
                    for (index, column) in columns.enumerated() {
                        SVG.g(.class("chart-col")) {
                            SVG.title { column.title }
                            SVG.rect(.x(SVGAttributeValue.Length(Double(index) * Self.slot)), .y(0),
                                     .width(SVGAttributeValue.Length(Self.slot)), .height(100), .class("chart-hit"))
                            for box in boxes(column, at: index) {
                                SVG.rect(.x(SVGAttributeValue.Length(box.x)), .y(SVGAttributeValue.Length(box.y)),
                                         .width(SVGAttributeValue.Length(Self.barWidth)), .height(SVGAttributeValue.Length(box.height)),
                                         .class(box.cssClass))
                            }
                        }
                    }
                }
            }
            div(.class("chart-labels"), .style("grid-template-columns: repeat(\(max(columns.count, 1)), 1fr)"),
                .custom(name: "aria-hidden", value: "true")) {
                for column in columns { span { column.label } }
            }
        }
    }
}

/// Value axis for minutes: a round number of hours (or minutes under two hours) that halves evenly.
///
/// Up to two hours the top is 30, 60 or 120 minutes; above, a number of hours from a fixed list of round values.
/// - Parameter maxMinutes: Largest value to show.
/// - Returns: The axis maximum in minutes and the labels for 50 % and 100 %.
func minutesAxis(maxMinutes: Int) -> (max: Int, half: String, full: String) {
    guard maxMinutes > 120 else {
        let top = [30, 60, 120].first { $0 >= maxMinutes } ?? 120
        return (top, loc("\(top / 2) Min.", "\(top / 2) min"), top >= 60 ? loc("\(top / 60) Std.", "\(top / 60) h") : loc("\(top) Min.", "\(top) min"))
    }
    let hours = (maxMinutes + 59) / 60
    let top = [4, 6, 10, 20, 40, 60, 100, 200, 400, 600, 1000, 2000, 4000, 6000, 10000].first { $0 >= hours }
        ?? (hours + 1) / 2 * 2
    return (top * 60, loc("\(groupedThousands(top / 2)) Std.", "\(groupedThousands(top / 2)) h"), loc("\(groupedThousands(top)) Std.", "\(groupedThousands(top)) h"))
}

/// Value axis for counts: the next even number (at least 2).
/// - Parameter maxCount: Largest value to show.
/// - Returns: The axis maximum and the labels for 50 % and 100 %.
func countAxis(maxCount: Int) -> (max: Int, half: String, full: String) {
    let top = max(2, (maxCount + 1) / 2 * 2)
    return (top, groupedThousands(top / 2), groupedThousands(top))
}

/// „Zeit pro Monat“ (or per year): series and movies stacked.
struct TimeChart: HTML {
    /// One bar per month (or per year).
    let bars: [ChartBar]
    /// The bars are years; the accessible label becomes „Zeit pro Jahr“ (time per year).
    let perYear: Bool

    /// Tooltip of a bar: total time, then episodes and movies with their times, or „nichts gesehen“ (nothing watched).
    /// - Parameter bar: The bar to describe.
    /// - Returns: The tooltip text.
    private func title(_ bar: ChartBar) -> String {
        let total = bar.seriesMinutes + bar.movieMinutes
        guard bar.episodes + bar.movies > 0 else { return loc("\(bar.label): nichts gesehen", "\(bar.label): nothing watched") }
        var parts: [String] = []
        if bar.episodes > 0 {
            parts.append("\(countLabel(bar.episodes, loc("Folge", "episode"), loc("Folgen", "episodes"))) (\(formatDuration(minutes: bar.seriesMinutes)))")
        }
        if bar.movies > 0 {
            parts.append("\(countLabel(bar.movies, loc("Film", "movie"), loc("Filme", "movies"))) (\(formatDuration(minutes: bar.movieMinutes)))")
        }
        return "\(bar.label): \(formatDuration(minutes: total)) · " + parts.joined(separator: ", ")
    }

    var body: some HTML {
        let axis = minutesAxis(maxMinutes: bars.map { $0.seriesMinutes + $0.movieMinutes }.max() ?? 0)
        ColumnChart(columns: bars.map { bar in
            ChartColumn(label: bar.label, segments: [.init(value: bar.seriesMinutes, cssClass: "seg-series"),
                                                     .init(value: bar.movieMinutes, cssClass: "seg-movies")],
                        title: title(bar))
        }, axisMax: axis.max, tickLabels: (axis.half, axis.full), label: perYear ? loc("Zeit pro Jahr", "Time per year") : loc("Zeit pro Monat", "Time per month"))
    }
}

/// Rated titles per rating 1 … 10, then unrated.
///
/// Series and movies are stacked in the colours of the time chart.
struct RatingChart: HTML {
    /// One bucket per rating plus one for unrated titles, in any order.
    let ratings: [RatingStats]

    var body: some HTML {
        let ordered = ratings.filter { $0.rating != nil }.sorted { ($0.rating ?? 0) < ($1.rating ?? 0) }
            + ratings.filter { $0.rating == nil }
        let axis = countAxis(maxCount: ordered.map { $0.movies + $0.series }.max() ?? 0)
        ColumnChart(columns: ordered.map { bucket in
            let label = bucket.rating.map { "★ \($0)" } ?? loc("ohne", "none")
            var parts: [String] = []
            if bucket.movies > 0 { parts.append(countLabel(bucket.movies, loc("Film", "movie"), loc("Filme", "movies"))) }
            if bucket.series > 0 { parts.append(countLabel(bucket.series, loc("Serie", "series"), loc("Serien", "series"))) }
            let detail = parts.isEmpty ? loc("keine Titel", "no titles") : parts.joined(separator: ", ")
                + (bucket.minutes > 0 ? " · \(formatDuration(minutes: bucket.minutes))" : "")
            return ChartColumn(label: label, segments: [.init(value: bucket.series, cssClass: "seg-series"),
                                                        .init(value: bucket.movies, cssClass: "seg-movies")],
                               title: "\(bucket.rating.map { "★ \($0)" } ?? loc("ohne Bewertung", "not rated")): \(detail)")
        }, axisMax: axis.max, tickLabels: (axis.half, axis.full), label: loc("Titel nach Bewertung", "Titles by rating"))
    }
}

/// Share of watch time per service as horizontal bars.
struct ServiceBars: HTML {
    /// Like the other lists of the dashboard, so the panel is no taller than its neighbours; the rest folds out.
    static let visible = 5

    /// Services sorted by watch time, largest first (the first one sets the bar scale).
    let services: [ServiceShare]

    var body: some HTML {
        let total = services.reduce(0) { $0 + $1.minutes }
        let largest = services.first?.minutes ?? 0
        div(.class("service-bars service-shares")) {
            for share in services.prefix(Self.visible) { ServiceRow(share: share, total: total, largest: largest) }
        }
        if services.count > Self.visible {
            let more = services.count - Self.visible
            details(.class("service-more")) {
                summary { more == 1 ? loc("1 weiterer Dienst", "1 more service") : loc("\(more) weitere Dienste", "\(more) more services") }
                div(.class("service-bars service-shares")) {
                    for share in services.dropFirst(Self.visible) { ServiceRow(share: share, total: total, largest: largest) }
                }
            }
        }
    }
}

/// One service: name with episode and movie counts, bar relative to the largest service, time and share of all.
struct ServiceRow: HTML {
    /// The service's watch time and counts.
    let share: ServiceShare
    /// Watch time of all services in minutes, the base of the percentage.
    let total: Int
    /// Watch time of the largest service in minutes, the base of the bar width.
    let largest: Int

    var body: some HTML {
        let percent = total > 0 ? Int((Double(share.minutes) / Double(total) * 100).rounded()) : 0
        div(.class("service-row")) {
            span(.class("service-name")) {
                share.service?.label ?? loc("ohne Dienst", "no service")
                let counts = (share.episodes > 0 ? [countLabel(share.episodes, loc("Folge", "episode"), loc("Folgen", "episodes"))] : [])
                    + (share.movies > 0 ? [countLabel(share.movies, loc("Film", "movie"), loc("Filme", "movies"))] : [])
                if !counts.isEmpty { span(.class("service-counts")) { counts.joined(separator: " · ") } }
            }
            span(.class("bar"), .custom(name: "aria-hidden", value: "true")) {
                span(.class("bar-fill"),
                     .style("width: \(largest > 0 && share.minutes > 0 ? max(1, Int((Double(share.minutes) / Double(largest) * 100).rounded())) : 0)%")) {}
            }
            span(.class("service-value")) { "\(formatDuration(minutes: share.minutes)) · \(percentText(percent))" }
        }
    }
}

/// „1 Folge“, „80 Folgen“.
/// - Parameters:
///   - value: The count.
///   - one: Singular noun, e.g. „Folge“.
///   - many: Plural noun, e.g. „Folgen“.
/// - Returns: The count with thousands separators and the matching noun.
func countLabel(_ value: Int, _ one: String, _ many: String) -> String {
    "\(groupedThousands(value)) \(value == 1 ? one : many)"
}

/// One row of a ranked list: poster, name, detail line and rating, linking to the title.
struct RankedItem: Sendable {
    /// Link target of the row.
    let href: String
    let posterPath: String?
    let name: String
    /// Muted second line under the name.
    let detail: String
    /// The user's rating, shown as „★ n“, or `nil`.
    let rating: Int?
}

/// Numbered list of titles (top series, movies, episodes, completed series).
struct RankedList: HTML {
    /// The rows in rank order.
    let items: [RankedItem]

    var body: some HTML {
        ol(.class("top-series")) {
            for item in items {
                li {
                    a(.href(item.href), .class("top-series-link")) {
                        Poster(path: item.posterPath, alt: item.name, displayWidth: 40)
                        span(.class("top-series-text")) {
                            strong { item.name }
                            span(.class("muted")) { item.detail }
                        }
                        if let rating = item.rating { span(.class("rating")) { "★ \(rating)" } }
                    }
                }
            }
        }
    }
}

/// Time per genre, split into series and movie time (colors of the time chart), with the number of titles.
struct GenreBars: HTML {
    /// Genres in display order.
    let genres: [GenreStat]

    var body: some HTML {
        let largest = genres.map { $0.seriesMinutes + $0.movieMinutes }.max() ?? 0
        div(.class("service-bars genre-bars")) {
            for stat in genres {
                let total = stat.seriesMinutes + stat.movieMinutes
                div(.class("service-row")) {
                    span(.class("service-name")) {
                        stat.genre.label
                        let counts = (stat.series > 0 ? [countLabel(stat.series, loc("Serie", "series"), loc("Serien", "series"))] : [])
                            + (stat.movies > 0 ? [countLabel(stat.movies, loc("Film", "movie"), loc("Filme", "movies"))] : [])
                        if !counts.isEmpty { span(.class("service-counts")) { counts.joined(separator: " · ") } }
                    }
                    span(.class("bar bar-split"), .custom(name: "aria-hidden", value: "true")) {
                        span(.class("bar-fill seg-series"), .style("width: \(Self.percent(stat.seriesMinutes, of: largest))%")) {}
                        span(.class("bar-fill seg-movies"), .style("width: \(Self.percent(stat.movieMinutes, of: largest))%")) {}
                    }
                    span(.class("service-value")) { formatDuration(minutes: total) }
                }
            }
        }
    }

    /// Width of a bar segment in percent of the largest genre's total time.
    /// - Parameters:
    ///   - value: Minutes of the segment.
    ///   - largest: Total minutes of the largest genre.
    /// - Returns: The rounded percentage; 0 when `largest` is 0.
    static func percent(_ value: Int, of largest: Int) -> Int {
        largest > 0 ? Int((Double(value) / Double(largest) * 100).rounded()) : 0
    }
}

