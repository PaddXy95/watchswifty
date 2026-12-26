import Elementary
import ElementaryHTMX2
import Foundation

/// What the „Verfügbarkeit“ block shows (spec §5).
struct AvailabilityView: Sendable {
    /// Series or movie; selects the route prefix (`tv` / `movie`).
    let kind: TitleKind
    /// TMDB ID of the title.
    let tmdbID: Int
    /// Title name, used for the services' search links.
    let titleName: String
    /// The user's country code (e.g. `DE`).
    let region: String
    /// Stored watch provider data, or `nil` if none was fetched yet.
    let snapshot: AvailabilitySnapshot?
    /// TMDB provider IDs of the user's streaming services.
    let services: Set<Int>
    /// Whether the title is on „Später ansehen“ (watch later).
    let onList: Bool
    /// Whether the user has a TMDB token to fetch availability with.
    let hasToken: Bool
    /// The stored state is missing or old: the block loads itself again (htmx) once the page is shown.
    var loading = false
    /// The last fetch failed (shown next to the stored state).
    var fetchError: String? = nil
}

/// Country name for a region code in the server's language („DE“ → „Deutschland“).
/// - Parameter region: Country code.
/// - Returns: The country name, or `region` itself if it is unknown.
func countryName(_ region: String) -> String {
    AppLanguage.current.locale.localizedString(forRegionCode: region) ?? region
}

/// Link to JustWatch for the user's country (attribution required by TMDB for watch provider data).
struct JustWatchLink: HTML, Sendable {
    /// Country code; `GB` maps to JustWatch's `uk` path, others are lowercased.
    let region: String

    var body: some HTML {
        a(.href("https://www.justwatch.com/\(region == "GB" ? "uk" : region.lowercased())"), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) {
            "JustWatch"
        }
    }
}

/// One service chip; a link to the service's search when WatchSwifty knows one.
struct ProviderChip: HTML, Sendable {
    /// The offer to show (service, logo, kind).
    let offer: Offer
    /// Title name, used for the service's search link.
    let titleName: String
    /// Highlights the chip as one of the user's services (`provider mine`).
    let mine: Bool
    /// Text appended in parentheses, e.g. „Leihen“ (rent) or „Kaufen“ (buy).
    var suffix: String? = nil

    var body: some HTML {
        let classes = mine ? "provider mine" : "provider"
        let text = suffix.map { "\(offer.name) (\($0))" } ?? offer.name
        if let link = StreamingService(tmdbProviderID: offer.providerID)?.watchLink(for: titleName) {
            a(.class(classes), .href(link.url), .target(.blank), .custom(name: "rel", value: "noopener noreferrer"),
              .title(link.label)) {
                ProviderLogo(path: offer.logoPath, name: offer.name)
                span { text }
            }
        } else {
            span(.class(classes)) {
                ProviderLogo(path: offer.logoPath, name: offer.name)
                span { text }
            }
        }
    }
}

/// The block „Verfügbarkeit · <Land>“ on the series and movie page.
///
/// The block is `#availability`. With `view.loading` set it fetches `/<kind>/<id>/availability` on load and replaces
/// itself with the result.
struct AvailabilityBlock: HTML, Sendable {
    /// What the block shows.
    let view: AvailabilityView

    /// URL the block reloads itself from.
    private var path: String { "/\(view.kind.rawValue)/\(view.tmdbID)/availability" }

    var body: some HTML {
        if view.loading {
            section(.id("availability"), .class("availability"), .hx.get(path), .custom(name: "hx-trigger", value: "load"), .hx.swap(.outerHTML)) {
                content
            }
        } else {
            section(.id("availability"), .class("availability")) { content }
        }
    }

    /// Heading, the grouped offers with JustWatch attribution and date, a fetch error, and a hint when no TMDB token is
    /// set.
    @HTMLBuilder private var content: some HTML {
        h2 {
            loc("Verfügbarkeit", "Availability")
            span(.class("muted")) { " · \(countryName(view.region))" }
        }
        if let snapshot = view.snapshot {
            offers(AvailabilityGroups(snapshot: snapshot, services: view.services))
            p(.class("attribution")) {
                loc("Verfügbarkeit: ", "Availability: ")
                JustWatchLink(region: view.region)
                loc(" · Stand \(formatDate(snapshot.fetchedAt))", " · As of \(formatDate(snapshot.fetchedAt))")
            }
        } else if view.loading {
            p(.class("muted")) { loc("Verfügbarkeit wird geladen …", "Loading availability …") }
        }
        if let fetchError = view.fetchError {
            p(.class("muted")) { fetchError }
        }
        if !view.hasToken {
            p(.class("muted")) {
                loc("Kein TMDB-Token hinterlegt: Die Verfügbarkeit kann nicht abgefragt werden. ", "No TMDB token saved: availability cannot be checked. ")
                a(.href("/account?open=tmdb")) { loc("Unter Konto eintragen", "Add it under Account") }
            }
        }
    }

    /// The offer groups: subscriptions split into the user's services and others (or one „Im Abo“ (subscription) group
    /// when no services are set), free offers, a note when no subscription service has the title, rent/buy in a foldout,
    /// and, when no services are set, a link to choose them.
    /// - Parameter groups: The offers sorted into groups.
    /// - Returns: The rendered groups.
    @HTMLBuilder private func offers(_ groups: AvailabilityGroups) -> some HTML {
        if groups.hasServices {
            if !groups.mine.isEmpty { group(loc("In deinen Abos", "In your subscriptions"), groups.mine, mine: true) }
            if !groups.otherSubscriptions.isEmpty { group(loc("Weitere Abos", "Other subscriptions"), groups.otherSubscriptions, mine: false) }
        } else if !groups.otherSubscriptions.isEmpty {
            group(loc("Im Abo", "With a subscription"), groups.otherSubscriptions, mine: false)
        }
        if !groups.free.isEmpty {
            group(loc("Gratis / mit Werbung", "Free / with ads"), groups.free, mine: false, services: view.services)
        }
        if groups.mine.isEmpty && groups.otherSubscriptions.isEmpty {
            p(.class("muted")) {
                loc("Derzeit bei keinem Abo-Dienst verfügbar.", "Not available on any subscription service right now.")
                if view.onList && groups.atServices(view.services).isEmpty {
                    loc(" Steht der Titel auf „Später ansehen“, bekommst du eine Nachricht, sobald er bei einem deiner Dienste im Abo läuft.",
                        " While the title is on “Watch later”, you get a message as soon as one of your subscriptions has it.")
                }
            }
        }
        if !groups.rentOrBuy.isEmpty {
            details(.class("rent-buy")) {
                summary { loc("Leihen oder kaufen (\(Set(groups.rentOrBuy.map(\.providerID)).count) Anbieter)",
                              "Rent or buy (\(countLabel(Set(groups.rentOrBuy.map(\.providerID)).count, "provider", "providers")))") }
                div(.class("providers")) {
                    for offer in groups.rentOrBuy {
                        ProviderChip(offer: offer, titleName: view.titleName, mine: false,
                                     suffix: offer.kind == .rent ? loc("Leihen", "Rent") : loc("Kaufen", "Buy"))
                    }
                }
            }
        }
        if !groups.hasServices {
            p(.class("muted")) { a(.href("/account?open=streaming")) { loc("Deine Dienste unter Konto festlegen", "Choose your services under Account") } }
        }
    }

    /// One labelled row of provider chips.
    /// - Parameters:
    ///   - label: Group label, e.g. „In deinen Abos“ (in your subscriptions).
    ///   - offers: Offers shown as chips.
    ///   - mine: Highlights every chip as one of the user's services.
    ///   - services: Provider IDs highlighted individually (used for the free offers).
    /// - Returns: The group markup.
    @HTMLBuilder private func group(_ label: String, _ offers: [Offer], mine: Bool, services: Set<Int> = []) -> some HTML {
        div(.class("provider-group")) {
            div(.class("label")) { label }
            div(.class("providers")) {
                for offer in offers {
                    ProviderChip(offer: offer, titleName: view.titleName, mine: mine || services.contains(offer.providerID))
                }
            }
        }
    }
}
