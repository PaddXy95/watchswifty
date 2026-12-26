import Elementary
import ElementaryHTMX2
import Foundation

/// The foldable blocks of the Konto page.
enum AccountBlock: String, Sendable {
    case tmdb, followed, streaming, notifications, devices, sso, email, password

    /// Element ID of the block's `FoldableBlock`, e.g. `block-tmdb`.
    var id: String { "block-\(rawValue)" }
}

/// „Konto“ (account) settings page at `/account`: foldable blocks for the TMDB token, followed series, streaming
/// services, notifications, devices, SSO, e-mail address and password.
///
/// The block of the last action (or `?open=`) is shown open. Blocks for streaming, notifications and SSO only appear
/// when their state is given; the e-mail block is read-only when the provider supplies the address. „Nicht mehr
/// beobachten“ (unfollow) posts via htmx and removes the list item with the empty response.
struct AccountPage: HTML {
    let nav: NavContext
    /// End of the stored TMDB token for display; nil when no usable token is stored.
    let tokenSuffix: String?
    /// Error message of the last action.
    let error: String?
    /// Success message of the last action.
    let notice: String?
    /// Series the user follows, with their next episode.
    var followed: [FollowedSeries] = []
    /// A token is stored but cannot be decrypted (server key changed).
    var tokenUnreadable = false
    /// App devices and manual tokens (App API).
    var devices: [APIToken] = []
    /// A token created just now (shown only once).
    var newToken: String? = nil
    /// The stored e-mail address (none, unreadable, or the address).
    var email: EmailState = .none
    /// Mail is set up; without it the e-mail block notes that „Passwort vergessen“ does not work yet.
    var mailConfigured = false
    /// OIDC section; nil without OIDC.
    var sso: AccountSSO? = nil
    /// „Passwort ändern“ only for accounts with a password while the password login is on.
    var passwordChange = true
    /// SSO account without a fresh provider confirmation: a manual token first needs „Über … bestätigen“.
    var tokenNeedsReauth = false
    /// Notification settings; nil leaves the block out.
    var notifications: AccountNotifications? = nil
    /// Streaming service selection; nil leaves the block out.
    var streaming: AccountStreaming? = nil
    /// Block of the last action (or `?open=`); the token block is also open while no usable token is stored.
    var openBlock: AccountBlock? = nil
    /// Reload of all titles from TMDB (shown while a token is stored).
    var libraryRefresh: LibraryRefreshState? = nil

    /// Whether a block is rendered open.
    /// - Parameter block: The block.
    /// - Returns: True for the block of the last action, and for the token block while no usable token is stored.
    private func isOpen(_ block: AccountBlock) -> Bool {
        openBlock == block || (block == .tmdb && tokenSuffix == nil)
    }

    var body: some HTML {
        PageLayout(title: loc("Konto", "Account"), nav: nav) {
            SectionTabs.account(.settings)
            h1 { loc("Konto", "Account") }
            p(.class("muted")) { loc("Angemeldet als \(nav.username)", "Signed in as \(nav.username)") }
            Messages(error: error, notice: notice)

            FoldableBlock(id: AccountBlock.tmdb.id, title: loc("TMDB-Token", "TMDB token"), open: isOpen(.tmdb)) {
                p(.class("muted")) {
                    loc("Für Suche, Poster und den Netflix-Import brauchst du einen eigenen kostenlosen Read Access Token von ",
                        "For search, posters and the Netflix import you need your own free Read Access Token from ")
                    a(.href("https://www.themoviedb.org/settings/api"), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) { "themoviedb.org" }
                    "."
                }
                if let tokenSuffix {
                    p { loc("Hinterlegt: \(tokenSuffix)", "Stored: \(tokenSuffix)") }
                } else if tokenUnreadable {
                    p(.class("error")) { loc("Token nicht lesbar – bitte neu eintragen (der Server-Schlüssel hat sich geändert).",
                                             "Token not readable – please enter it again (the server key has changed).") }
                } else {
                    p { loc("Kein TMDB-Token hinterlegt.", "No TMDB token stored.") }
                }
                TokenHelp(open: tokenSuffix == nil)
                form(.method(.post), .action("/account/tmdb-token"), .class("inline-form")) {
                    input(.type(.password), .name("token"), .required, .custom(name: "autocomplete", value: "off"),
                          .custom(name: "placeholder", value: "Read Access Token"), .custom(name: "aria-label", value: loc("TMDB-Token", "TMDB token")))
                    button(.type(.submit), .class("primary")) { tokenSuffix == nil ? loc("Speichern", "Save") : loc("Ersetzen", "Replace") }
                }
                if tokenSuffix != nil {
                    form(.method(.post), .action("/account/tmdb-token/remove"), .class("inline-form")) {
                        button(.type(.submit)) { loc("Entfernen", "Remove") }
                    }
                    if let libraryRefresh {
                        LibraryRefreshStatus(state: libraryRefresh)
                    }
                }
            }

            FoldableBlock(id: AccountBlock.followed.id, title: loc("Beobachtete Serien", "Followed series"), open: isOpen(.followed)) {
                if followed.isEmpty {
                    p(.class("muted")) { loc("Du beobachtest noch keine Serien. Auf der Serienseite gibt es dafür „🔔 Beobachten“.",
                                             "You do not follow any series yet. Use “🔔 Follow” on a series page.") }
                } else {
                    ul(.class("followed-list")) {
                        for series in followed {
                            li {
                                a(.href("/tv/\(series.tmdbID)")) { series.name }
                                if let next = series.nextEpisode, let air = next.airDate {
                                    span(.class("muted")) { loc("Nächste Folge: \(next.code) am \(CalendarDay.display(air))",
                                                                "Next episode: \(next.code) on \(CalendarDay.display(air))") }
                                }
                                button(.class("link-button"), .hx.post("/tv/\(series.tmdbID)/follow"),
                                       .hx.vals(#"{"followed":"false","context":"account"}"#),
                                       .hx.target("closest li"), .hx.swap(.outerHTML)) { loc("Nicht mehr beobachten", "Unfollow") }
                            }
                        }
                    }
                }
            }

            if let streaming {
                FoldableBlock(id: AccountBlock.streaming.id, title: loc("Streamingdienste", "Streaming services"), open: isOpen(.streaming)) {
                    AccountStreamingSection(state: streaming)
                }
            }

            if let notifications {
                FoldableBlock(id: AccountBlock.notifications.id, title: loc("Benachrichtigungen", "Notifications"), open: isOpen(.notifications)) {
                    AccountNotificationsSection(state: notifications)
                }
            }

            FoldableBlock(id: AccountBlock.devices.id, title: loc("Geräte", "Devices"), open: isOpen(.devices)) {
                p(.class("muted")) {
                    loc("Apps und Skripte mit Zugriff auf dein Konto über die API (Doku unter ", "Apps and scripts with access to your account through the API (docs at ")
                    a(.href("/api")) { "/api" }
                    loc("). Jede Anmeldung gilt 90 Tage.", "). Each sign-in is valid for 90 days.")
                }
                if let newToken {
                    p(.class("notice"), .custom(name: "role", value: "status")) {
                        loc("Neues Token (wird nur jetzt angezeigt): ", "New token (shown only now): ")
                        code(.class("new-token")) { newToken }
                    }
                }
                if devices.isEmpty {
                    p(.class("muted")) { loc("Keine Geräte verbunden.", "No devices connected.") }
                } else {
                    ul(.class("device-list")) {
                        for device in devices {
                            li {
                                strong { device.name }
                                span(.class("muted")) {
                                    loc(" \(device.tokenKind == .manual ? "manuell erstellt" : "Gerät") · angelegt \(formatDateTime(device.createdAt))",
                                        " \(device.tokenKind == .manual ? "created manually" : "Device") · created \(formatDateTime(device.createdAt))")
                                    loc(" · läuft ab \(formatDateTime(device.expiresAt))", " · expires \(formatDateTime(device.expiresAt))")
                                    loc(" · zuletzt benutzt \(device.lastUsedAt.map(formatDateTime) ?? "nie")",
                                        " · last used \(device.lastUsedAt.map(formatDateTime) ?? "never")")
                                }
                                form(.method(.post), .action("/account/devices/\(device.id?.uuidString ?? "")/revoke"), .class("inline-form")) {
                                    button(.type(.submit), .class("link-button")) { loc("Abmelden", "Sign out") }
                                }
                            }
                        }
                    }
                }
                if tokenNeedsReauth, let sso {
                    p(.class("muted")) { loc("Für ein neues Token einmal über \(sso.name) bestätigen (gilt 5 Minuten).",
                                             "For a new token, confirm once with \(sso.name) (valid for 5 minutes).") }
                    form(.method(.post), .action("/account/oidc/reauth"), .class("inline-form")) {
                        button(.type(.submit)) { loc("Über \(sso.name) bestätigen", "Confirm with \(sso.name)") }
                    }
                }
                form(.method(.post), .action("/account/devices"), .class("inline-form")) {
                    input(.type(.text), .name("name"), .required, .custom(name: "maxlength", value: "60"),
                          .custom(name: "placeholder", value: loc("Name, z. B. Skript", "Name, e.g. script")), .custom(name: "aria-label", value: loc("Name des Tokens", "Name of the token")))
                    button(.type(.submit)) { loc("Token erstellen", "Create token") }
                }
            }

            if let sso {
                FoldableBlock(id: AccountBlock.sso.id, title: sso.name, open: isOpen(.sso)) {
                    if sso.linked {
                        p { loc("Mit \(sso.name) verknüpft.", "Linked with \(sso.name).") }
                    } else {
                        p(.class("muted")) { loc("Verknüpfe dein Konto, um dich künftig über \(sso.name) anzumelden.",
                                                 "Link your account to sign in with \(sso.name) from now on.") }
                        form(.method(.post), .action("/account/oidc/link")) {
                            if sso.needsPassword {
                                label {
                                    loc("Aktuelles Passwort", "Current password")
                                    input(.type(.password), .name("currentPassword"), .required,
                                          .custom(name: "autocomplete", value: "current-password"))
                                }
                            }
                            button(.type(.submit), .class("primary")) { loc("Mit \(sso.name) verknüpfen", "Link with \(sso.name)") }
                        }
                    }
                }
            }

            FoldableBlock(id: AccountBlock.email.id, title: loc("E-Mail-Adresse", "E-mail address"), open: isOpen(.email)) {
                if let sso, sso.emailFromProvider {
                    switch email {
                    case .address(let address): p { loc("Hinterlegt: \(address)", "Stored: \(address)") }
                    default: p { loc("Keine Adresse hinterlegt.", "No address stored.") }
                    }
                    p(.class("muted")) { loc("Die Adresse kommt von \(sso.name) – dort ändern.", "The address comes from \(sso.name) – change it there.") }
                } else {
                p(.class("muted")) { loc("Für „Passwort vergessen“. Nur du siehst sie vollständig.", "For “Forgot password”. Only you see it in full.") }
                if !mailConfigured {
                    p(.class("muted")) { loc("Der Admin hat den Mail-Versand noch nicht eingerichtet – „Passwort vergessen“ funktioniert erst danach.",
                                             "The admin has not set up mail yet – “Forgot password” only works after that.") }
                }
                switch email {
                case .none: p { loc("Keine Adresse hinterlegt.", "No address stored.") }
                case .unreadable: p(.class("error")) { loc("Adresse nicht lesbar – bitte neu eintragen (der Server-Schlüssel hat sich geändert).",
                                                           "Address not readable – please enter it again (the server key has changed).") }
                case .address(let address): p { loc("Hinterlegt: \(address)", "Stored: \(address)") }
                }
                form(.method(.post), .action("/account/email")) {
                    label {
                        loc("E-Mail-Adresse (leer lassen zum Entfernen)", "E-mail address (leave empty to remove it)")
                        input(.type(.email), .name("email"), .value(email.address ?? ""), .custom(name: "autocomplete", value: "email"))
                    }
                    label {
                        loc("Aktuelles Passwort", "Current password")
                        input(.type(.password), .name("currentPassword"), .required, .custom(name: "autocomplete", value: "current-password"))
                    }
                    button(.type(.submit)) { loc("Adresse speichern", "Save address") }
                }
                }
            }

            if passwordChange {
                FoldableBlock(id: AccountBlock.password.id, title: loc("Passwort ändern", "Change password"), open: isOpen(.password)) {
                    form(.method(.post), .action("/account/password")) {
                        label {
                            loc("Aktuelles Passwort", "Current password")
                            input(.type(.password), .name("currentPassword"), .required, .custom(name: "autocomplete", value: "current-password"))
                        }
                        label {
                            loc("Neues Passwort (mindestens 8 Zeichen)", "New password (at least 8 characters)")
                            input(.type(.password), .name("newPassword"), .required, .custom(name: "minlength", value: "8"),
                                  .custom(name: "autocomplete", value: "new-password"))
                        }
                        button(.type(.submit), .class("primary")) { loc("Passwort ändern", "Change password") }
                    }
                }
            }
        }
    }
}

/// What the Konto page shows about the OIDC link.
struct AccountSSO: Sendable {
    /// Display name of the provider.
    let name: String
    /// The account is linked to the provider.
    let linked: Bool
    /// The account's e-mail address comes from the provider and cannot be changed here.
    let emailFromProvider: Bool
    /// Linking asks for the current password (accounts that have one).
    var needsPassword = false
}

/// Step-by-step help for getting a TMDB token (open while none is stored).
struct TokenHelp: HTML {
    /// Renders the details open.
    var open = false

    var body: some HTML {
        details(.class("token-help")) {
            summary { loc("So bekommst du einen TMDB-Token", "How to get a TMDB token") }
            ol {
                li {
                    loc("Kostenloses Konto bei TMDB anlegen: ", "Create a free TMDB account: ")
                    a(.href("https://www.themoviedb.org/signup"), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) { "themoviedb.org/signup" }
                    loc(" (E-Mail bestätigen).", " (confirm the e-mail).")
                }
                li {
                    loc("Angemeldet zu Einstellungen → API gehen: ", "When signed in, go to Settings → API: ")
                    a(.href("https://www.themoviedb.org/settings/api"), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) { "themoviedb.org/settings/api" }
                    "."
                }
                li { loc("Einen API-Schlüssel anfordern (private, nicht-kommerzielle Nutzung), Nutzungsbedingungen akzeptieren und das kurze Formular ausfüllen – als Anwendung z. B. „WatchSwifty, privater Serien-Tracker“.",
                         "Request an API key (private, non-commercial use), accept the terms of use and fill in the short form – as the application, for example “WatchSwifty, private series tracker”.") }
                li {
                    loc("Danach auf derselben Seite den langen ", "Then, on the same page, copy the long ")
                    strong { loc("„API Read Access Token“", "“API Read Access Token”") }
                    loc(" kopieren (beginnt mit „eyJ“) – nicht den kurzen „API Key“.", " (starts with “eyJ”) – not the short “API Key”.")
                }
                li { loc("Hier einfügen und speichern. WatchSwifty prüft den Token sofort bei TMDB.",
                         "Paste it here and save. WatchSwifty checks the token with TMDB right away.") }
            }
        }
        .attributes(.custom(name: "open", value: ""), when: open)
    }
}

/// What Konto → Benachrichtigungen shows.
struct AccountNotifications: Sendable {
    /// Notice as soon as a new episode becomes known.
    var announced: Bool
    /// Notice when an episode airs within the next 1–3 days („3 Tage vor der Ausstrahlung“).
    var soon: Bool
    /// Notice on the day an episode airs.
    var today: Bool
    /// Channels that can currently deliver to the user (`availableChannels(for:)`).
    var available: [NotifyChannel]
    /// Channel used for sending: the preferred one when available, else the first available; nil when none is.
    var active: NotifyChannel?
    /// The user's stored channel choice.
    var preferred: NotifyChannel
    /// The admin set up a webhook address (only then the key field appears).
    var webhookConfigured: Bool
    /// Whether a webhook key is stored and readable.
    var keyState: WebhookKeyState
    /// Time of the daily pass (`HH:mm`).
    var dailyRunTime: String
    /// „Später ansehen“ title available at one of the user's services.
    var titleAvailable = false
}

/// Content of Konto → „Benachrichtigungen“ (notifications): the notice preferences with the channel choice, the KNot
/// webhook key form (only when the admin set up a webhook address) and „Testnachricht senden“ (send test message) for
/// the active channel.
struct AccountNotificationsSection: HTML, Sendable {
    /// Settings and channels to show.
    let state: AccountNotifications

    /// Localized name of a channel.
    /// - Parameter channel: The channel.
    /// - Returns: „E-Mail“ or „Webhook (KNot)“.
    private func channelName(_ channel: NotifyChannel) -> String {
        switch channel {
        case .mail: loc("E-Mail", "E-mail")
        case .webhook: "Webhook (KNot)"
        }
    }

    var body: some HTML {
        form(.method(.post), .action("/account/notifications"), .class("notification-prefs")) {
            p { loc("Neue Folgen beobachteter Serien:", "New episodes of followed series:") }
            label(.class("checkbox")) {
                input(.type(.checkbox), .name("announced")).attributes(.checked, when: state.announced)
                loc(" sobald eine neue Folge bekannt wird", " as soon as a new episode becomes known")
            }
            label(.class("checkbox")) {
                input(.type(.checkbox), .name("soon")).attributes(.checked, when: state.soon)
                loc(" 3 Tage vor der Ausstrahlung", " 3 days before it airs")
            }
            label(.class("checkbox")) {
                input(.type(.checkbox), .name("today")).attributes(.checked, when: state.today)
                loc(" am Tag der Ausstrahlung", " on the day it airs")
            }
            label(.class("checkbox")) {
                input(.type(.checkbox), .name("available")).attributes(.checked, when: state.titleAvailable)
                loc(" Wenn ein Titel aus „Später ansehen“ bei einem meiner Dienste verfügbar wird",
                    " When a title from “Watch later” becomes available on one of my services")
            }
            p(.class("muted")) {
                loc("Geprüft wird täglich um \(state.dailyRunTime) Uhr; alles Neue kommt in einer Nachricht. ",
                    "Checked daily at \(state.dailyRunTime); everything new comes in one message. ")
                loc("Der Hinweis auf neu verbundene Geräte geht immer über denselben Weg. ", "The notice about newly connected devices always uses the same channel. ")
                DocsLink(page: "notifications.md", label: loc("Mehr dazu", "Learn more"))
                "."
            }
            if state.available.count > 1 {
                p { loc("Senden per", "Send by") }
                for channel in state.available {
                    label(.class("checkbox")) {
                        input(.type(.radio), .name("channel"), .value(channel.rawValue))
                            .attributes(.checked, when: channel == (state.active ?? state.preferred))
                        " \(channelName(channel))"
                    }
                }
            } else if let only = state.available.first {
                // Keeps the stored choice: a channel that is gone for a while must not be replaced for good.
                input(.type(.hidden), .name("channel"), .value(state.preferred.rawValue))
                p { loc("Senden per \(channelName(only))", "Send by \(channelName(only))") }
            } else {
                input(.type(.hidden), .name("channel"), .value(state.preferred.rawValue))
                p(.class("muted")) {
                    loc("Noch kein Versandweg: hinterlege eine Mail-Adresse oder einen Webhook-Schlüssel – oder der Admin hat den ",
                        "No channel yet: store an e-mail address or a webhook key – or the admin has not set up ")
                    loc("Versand noch nicht eingerichtet.", "sending yet.")
                }
            }
            button(.type(.submit), .class("primary")) { loc("Speichern", "Save") }
        }
        if state.webhookConfigured {
            h3 { loc("Webhook-Schlüssel (KNot)", "Webhook key (KNot)") }
            switch state.keyState {
            case .key: p { loc("Schlüssel gespeichert.", "Key saved.") }
            case .unreadable: p(.class("error")) { loc("Schlüssel nicht lesbar – bitte neu eintragen.", "Key not readable – please enter it again.") }
            case .none: p(.class("muted")) { loc("Kein Schlüssel hinterlegt. Den Schlüssel bekommst du vom Admin.", "No key stored. You get the key from the admin.") }
            }
            form(.method(.post), .action("/account/notifications/webhook-key")) {
                label {
                    loc("Webhook-Schlüssel", "Webhook key")
                    // "new-password": browsers must not fill in the login password (it would go to KNot as the key).
                    input(.type(.password), .name("key"), .required, .custom(name: "autocomplete", value: "new-password"))
                }
                button(.type(.submit)) { loc("Schlüssel speichern", "Save key") }
            }
            if state.keyState != .none {
                form(.method(.post), .action("/account/notifications/webhook-key/remove"), .class("inline-form")) {
                    button(.type(.submit)) { loc("Schlüssel entfernen", "Remove key") }
                }
            }
        }
        if let active = state.active {
            form(.method(.post), .action("/account/notifications/test"), .class("inline-form notification-test")) {
                button(.type(.submit)) { loc("Testnachricht senden", "Send test message") }
                span(.class("muted")) { loc(" (per \(channelName(active)))", " (by \(channelName(active)))") }
            }
        }
    }
}
