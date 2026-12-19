import Foundation
import Testing
import WatchSwiftyClient

@Suite struct OpenValueTests {
    @Test func unknownServiceDecodes() throws {
        let json = #"{"id":"0F2B4D63-8E57-4E0A-9C5B-3B1E2D4F5A6B","kind":"tv","tmdbId":1,"title":"X","service":"crunchyroll","origin":"manual"}"#
        let item = try JSONDecoder().decode(Components.Schemas.HistoryItem.self, from: Data(json.utf8))
        #expect(item.service?.rawValue == "crunchyroll")
        #expect(item.service?.isKnown == false)
    }

    @Test func notificationPrefsFromOlderServerDecode() throws {
        let json = #"{"announced":true,"soon":false,"today":false,"channel":"mail","availableChannels":["mail"],"webhookConfigured":false,"hasWebhookKey":false,"dailyRunTime":"07:00"}"#
        let prefs = try JSONDecoder().decode(Components.Schemas.NotificationPrefs.self, from: Data(json.utf8))
        #expect(prefs.titleAvailable == nil)
    }

    @Test func unknownOfferKindDecodes() throws {
        let json = #"{"providerId":8,"name":"Netflix","kind":"cinema","mine":true}"#
        let offer = try JSONDecoder().decode(Components.Schemas.ProviderOffer.self, from: Data(json.utf8))
        #expect(offer.kind.rawValue == "cinema")
        #expect(offer.kind.isKnown == false)
    }

    @Test func unknownOriginDecodes() throws {
        let json = #"{"id":"0F2B4D63-8E57-4E0A-9C5B-3B1E2D4F5A6B","kind":"tv","tmdbId":1,"title":"X","origin":"trakt"}"#
        let item = try JSONDecoder().decode(Components.Schemas.HistoryItem.self, from: Data(json.utf8))
        #expect(item.origin.rawValue == "trakt")
    }

    @Test func watchEditRoundTripsUnknownService() throws {
        let edit = Components.Schemas.WatchEdit(day: "2026-11-07", service: ServiceValue(rawValue: "crunchyroll"))
        let json = String(decoding: try JSONEncoder().encode(edit), as: UTF8.self)
        #expect(json.contains(#""service":"crunchyroll""#))
    }

    /// A newer app talking to a 0.4.0 server: fields added later must not be required.
    @Test func olderServerResponsesDecode() throws {
        let entry = #"{"kind":"tv","tmdbId":1,"name":"X","hidden":false}"#
        _ = try JSONDecoder().decode(Components.Schemas.LibraryEntry.self, from: Data(entry.utf8))
        let movie = #"{"tmdbId":603,"name":"Matrix","links":{"tmdb":"t","imdb":"i","rottenTomatoes":"r"},"watches":[]}"#
        _ = try JSONDecoder().decode(Components.Schemas.MovieDetail.self, from: Data(movie.utf8))
        let review = #"{"id":"0F2B4D63-8E57-4E0A-9C5B-3B1E2D4F5A6B","netflixName":"X","kind":"tv","rowCount":1,"candidates":[]}"#
        _ = try JSONDecoder().decode(Components.Schemas.MappingReview.self, from: Data(review.utf8))
    }

    /// Statistics from a server without the newer lists still decode.
    @Test func olderStatsDecode() throws {
        let period = #"{"movies":0,"series":0,"episodes":0,"minutes":0,"unknownRuntime":0}"#
        let json = #"{"period":\#(period),"chart":[],"services":[{"minutes":5}],"topSeries":[],"total":\#(period),"undated":\#(period),"years":[],"ratings":[],"missingRuntimeTitles":0}"#
        let stats = try JSONDecoder().decode(Components.Schemas.Stats.self, from: Data(json.utf8))
        #expect(stats.services.first?.minutes == 5)
    }

    @Test func knownValuesMatchSpec() {
        #expect(ServiceValue.known.map(\.rawValue) == ["netflix", "prime_video", "disney_plus", "apple_tv", "hbo_max",
                                                        "paramount_plus", "wow", "crunchyroll", "cinema", "purchased", "other"])
        #expect(WatchOriginValue.known.map(\.rawValue) == ["manual", "import"])
        #expect(MappingStatusValue.known.map(\.rawValue) == ["pending", "auto", "confirmed", "review", "ignored"])
        #expect(ImportStatusValue.known.map(\.rawValue) == ["pending", "imported", "review", "not_found", "skipped"])
        #expect(DeviceKindValue.known.map(\.rawValue) == ["device", "manual"])
        #expect(ServiceValue.primeVideo.isKnown)
        #expect(OfferKindValue.known.map(\.rawValue) == ["flatrate", "free", "ads", "rent", "buy"])
        #expect(GenreValue.known.map(\.rawValue) == ["action", "adventure", "animation", "comedy", "crime", "documentary", "drama",
                                                      "family", "fantasy", "history", "horror", "music", "mystery", "romance",
                                                      "science_fiction", "tv_movie", "thriller", "war", "western", "kids", "news",
                                                      "reality", "soap", "talk", "politics"])
    }
}
