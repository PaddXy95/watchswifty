import Elementary
import ElementaryHTMX2
import Foundation

/// „Später ansehen“ (spec §3.2).
struct WatchLaterListPage: HTML {
    let navContext: NavContext
    /// The list split into titles at the user's services and all others, with region and fetch date.
    let page: WatchLaterPage
    /// Active kind filter: `all`, `tv` or `movie`.
    let filter: String

    /// Kind filters as (query value, label).
    private let filters = [("all", loc("Alle", "All")), ("tv", loc("Serien", "Series")), ("movie", loc("Filme", "Movies"))]

    var body: some HTML {
        PageLayout(title: loc("Später ansehen", "Watch later"), nav: navContext) {
            h1 { loc("Später ansehen", "Watch later") }
            nav(.class("filter-bar"), .custom(name: "aria-label", value: "Filter")) {
                for (key, label) in filters {
                    a(.href("/watch-later?filter=\(key)")) { label }
                        .attributes(.class("active"), .custom(name: "aria-current", value: "page"), when: key == filter)
                }
            }
            if page.atMyServices.isEmpty && page.others.isEmpty {
                p(.class("empty-note")) {
                    loc("Noch nichts vorgemerkt. In der ", "Nothing on your list yet. Use ")
                    a(.href("/search")) { loc("Suche", "Search") }
                    loc(" fügst du Titel mit „+ Später“ hinzu.", " to add titles with “+ Later”.")
                }
            } else {
                if !page.hasServices {
                    p(.class("notice")) {
                        loc("Du hast noch keine Streamingdienste gewählt. ", "You have not chosen any streaming services yet. ")
                        a(.href("/account?open=streaming")) { loc("Deine Dienste unter Konto festlegen", "Choose your services under Account") }
                    }
                }
                if !page.atMyServices.isEmpty {
                    h2 { loc("Bei deinen Diensten ", "On your services "); span(.class("muted count")) { "\(page.atMyServices.count)" } }
                    div(.class("card-list")) {
                        for item in page.atMyServices { WatchLaterCard(item: item, mine: true) }
                    }
                }
                if !page.others.isEmpty {
                    h2 { loc("Noch nicht bei deinen Diensten ", "Not on your services yet "); span(.class("muted count")) { "\(page.others.count)" } }
                    div(.class("card-list")) {
                        for item in page.others { WatchLaterCard(item: item, mine: false) }
                    }
                }
                p(.class("muted attribution")) {
                    loc("Verfügbarkeit in \(countryName(page.region)): ", "Availability in \(countryName(page.region)): ")
                    JustWatchLink(region: page.region)
                    if let oldest = page.oldestFetch { loc(" · Stand \(formatDate(oldest))", " · As of \(formatDate(oldest))") }
                    loc(" · Titel verschwinden von der Liste, sobald du sie zu schauen beginnst.", " · Titles leave the list as soon as you start watching them.")
                }
            }
        }
    }
}

/// Card of one „Später ansehen“ (watch later) title: poster, name, kind badge, „neu seit“ (new since) date, and either
/// the provider chips of the user's services or a status line.
///
/// „Entfernen“ (remove) posts to `/watch-later/:kind/:tmdbID/remove` and swaps the card (`closest .card`) with the empty
/// response, so it disappears.
struct WatchLaterCard: HTML {
    /// The title with its offers grouped by the user's services.
    let item: WatchLaterItem
    /// The title is available at one of the user's services: shows provider chips instead of the status line.
    let mine: Bool

    /// Path of the title's detail page.
    private var href: String { "/\(item.title.kind)/\(item.title.tmdbID)" }

    /// Status for titles not at the user's services.
    private var status: String {
        guard let groups = item.groups else { return loc("Verfügbarkeit noch nicht abgefragt", "Availability not checked yet") }
        if !groups.otherSubscriptions.isEmpty {
            return loc("Im Abo bei ", "Included with ") + Self.names(groups.otherSubscriptions)
        }
        if !groups.free.isEmpty { return loc("Gratis bei ", "Free on ") + Self.names(groups.free) }
        if !groups.rentOrBuy.isEmpty { return loc("Nur leihen oder kaufen", "Rent or buy only") }
        return loc("Derzeit nirgends verfügbar", "Not available anywhere right now")
    }

    /// Provider names of the offers without duplicates, in order.
    /// - Parameter offers: The offers to name.
    /// - Returns: The names, comma-separated.
    private static func names(_ offers: [Offer]) -> String {
        var names: [String] = []
        for offer in offers where !names.contains(offer.name) { names.append(offer.name) }
        return names.joined(separator: ", ")
    }

    var body: some HTML {
        div(.class("card watch-later-item")) {
            a(.href(href), .class("poster-link")) { Poster(path: item.title.posterPath, alt: item.title.name, displayWidth: 56) }
            div(.class("card-body")) {
                strong { a(.href(href)) { item.title.name } }
                if let year = item.title.year { span(.class("muted")) { " (\(year))" } }
                " "
                span(.class("badge")) { item.title.titleKind == .tv ? loc("Serie", "Series") : loc("Film", "Movie") }
                if let newSince = item.newSince {
                    " "
                    span(.class("new-since")) { loc("neu seit \(dayMonth(newSince))", "new since \(dayMonth(newSince))") }
                }
                if mine {
                    div(.class("providers")) {
                        for offer in item.available { ProviderChip(offer: offer, titleName: item.title.name, mine: true) }
                    }
                } else {
                    div(.class("muted")) { status }
                }
            }
            button(.class("link-button"), .hx.post("/watch-later/\(item.title.kind)/\(item.title.tmdbID)/remove"),
                   .hx.target("closest .card"), .hx.swap(.outerHTML)) { loc("Entfernen", "Remove") }
        }
    }
}
