import Foundation

/// A streaming service (or other way of watching) that a watch can be recorded with; the raw value is stored.
enum StreamingService: String, Codable, Sendable, CaseIterable {
    case netflix
    case primeVideo = "prime_video"
    case disneyPlus = "disney_plus"
    case appleTV = "apple_tv"
    case hboMax = "hbo_max"
    case paramountPlus = "paramount_plus"
    case wow
    case crunchyroll
    case cinema
    case purchased
    case other

    /// The German display name, e.g. „Kino“ (cinema), „Gekauft“ (purchased), „Sonstiges“ (other).
    var label: String {
        switch self {
        case .netflix: "Netflix"
        case .primeVideo: "Prime Video"
        case .disneyPlus: "Disney+"
        case .appleTV: "Apple TV+"
        case .hboMax: "HBO Max"
        case .paramountPlus: "Paramount+"
        case .wow: "WOW"
        case .crunchyroll: "Crunchyroll"
        case .cinema: "Kino"
        case .purchased: "Gekauft"
        case .other: "Sonstiges"
        }
    }
}

/// How a watch was recorded; the raw value is stored in `watches.origin`.
enum WatchOrigin: String, Codable, Sendable {
    /// Entered by hand (web UI or App API); the standard import also stores its watches as manual.
    case manual
    /// Created by the Netflix import (`WatchService.recordImportedWatch`); resetting a Netflix mapping deletes only these.
    case `import`
}

/// Button on the „Weiterschauen“ card that opens the series at the service.
struct WatchLink: Sendable, Equatable {
    let label: String
    let url: String
}

extension StreamingService {
    /// Search on the service when its web search can be opened with the title (checked 2026-11: Netflix, Prime Video
    /// on amazon.de, Apple TV+, Paramount+, Crunchyroll); otherwise the service's start page. Nil for Kino, Gekauft,
    /// Sonstiges.
    /// - Parameter title: The title name to search for.
    /// - Returns: The button label and URL, or nil for services without a link.
    func watchLink(for title: String) -> WatchLink? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let query = title.addingPercentEncoding(withAllowedCharacters: allowed) ?? title
        switch self {
        case .netflix: return WatchLink(label: "Auf Netflix suchen", url: "https://www.netflix.com/search?q=\(query)")
        case .primeVideo: return WatchLink(label: "Auf Prime Video suchen", url: "https://www.amazon.de/s?k=\(query)&i=instant-video")
        case .appleTV: return WatchLink(label: "Auf Apple TV+ suchen", url: "https://tv.apple.com/de/search?term=\(query)")
        case .paramountPlus: return WatchLink(label: "Auf Paramount+ suchen", url: "https://www.paramountplus.com/de/search/?q=\(query)")
        case .crunchyroll: return WatchLink(label: "Auf Crunchyroll suchen", url: "https://www.crunchyroll.com/de/search?q=\(query)")
        // No public web search without login: open the service.
        case .disneyPlus: return WatchLink(label: "Disney+ öffnen", url: "https://www.disneyplus.com/")
        case .hboMax: return WatchLink(label: "HBO Max öffnen", url: "https://play.hbomax.com/")
        case .wow: return WatchLink(label: "WOW öffnen", url: "https://www.wowtv.de/")
        case .cinema, .purchased, .other: return nil
        }
    }
}

extension StreamingService {
    /// Maps a service name as people write it („Amazon Prime“, „WowTV“, „Gekauft“); unknown names → `.other`.
    /// - Parameter label: The service name as written, matched by its leading letters, ignoring case and non-letters.
    init?(label: String) {
        let key = label.lowercased().filter { $0.isLetter }
        guard !key.isEmpty else { return nil }
        let table: [(String, StreamingService)] = [
            ("netflix", .netflix), ("amazon", .primeVideo), ("prime", .primeVideo), ("disney", .disneyPlus),
            ("apple", .appleTV), ("hbo", .hboMax), ("max", .hboMax), ("paramount", .paramountPlus), ("wow", .wow),
            ("sky", .wow), ("crunchyroll", .crunchyroll), ("kino", .cinema), ("cinema", .cinema), ("gekauft", .purchased),
            ("kauf", .purchased),
        ]
        self = table.first { key.hasPrefix($0.0) }?.1 ?? .other
    }
}
