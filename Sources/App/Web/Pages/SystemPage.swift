import Elementary
import Foundation

/// Snapshot of the stored update check for rendering.
struct UpdateState {
    var enabled = false
    var checkedAt: Date?
    var latestVersion: String?
    var latestURL: String?
    var error: String?

    /// Reads the update check from the stored settings.
    /// - Parameter settings: The app settings row.
    init(_ settings: AppSettings) {
        enabled = settings.updateCheck
        checkedAt = settings.checkedAt
        latestVersion = settings.latestVersion
        latestURL = settings.latestURL
        error = settings.checkError
    }
}

/// The foldable blocks of the System page; the block of the last action (or `?open=`) is shown open.
enum SystemBlock: String, Sendable {
    case updates, mail, notifications, oidc

    /// Element ID of the block's `FoldableBlock`, e.g. `block-mail`.
    var id: String { "block-\(rawValue)" }
}

/// „System“ admin page at `/admin/system`: foldable blocks for „Version & Updates“, „E-Mail“, „Benachrichtigungen“
/// (notifications) and OIDC sign-in.
///
/// The notifications and OIDC blocks only appear when their section is given; `openBlock` is shown open.
struct SystemPage: HTML {
    let nav: NavContext
    /// The running version.
    let current: AppVersion
    /// Setting and result of the update check.
    let state: UpdateState
    /// Success message of the last action.
    let notice: String?
    /// Error message of the last action.
    var error: String? = nil
    /// State of the stored SMTP settings.
    var mail: MailSettingsState = .notConfigured
    /// Values shown in the mail form.
    var mailForm = MailFormValues(baseURL: "")
    /// Prefilled test mail recipient: the address just used, else the admin's own address.
    var testRecipient: String? = nil
    /// OIDC block content; nil leaves the block out.
    var oidc: OIDCSection? = nil
    /// Notifications block content; nil leaves the block out.
    var notifications: NotificationsSection? = nil
    /// Block of the last action (or `?open=`), shown open.
    var openBlock: SystemBlock? = nil

    var body: some HTML {
        PageLayout(title: "System", nav: nav) {
            SectionTabs.admin(.system)
            h1 { "System" }
            Messages(error: error, notice: notice)
            FoldableBlock(id: SystemBlock.updates.id, title: loc("Version & Updates", "Version & updates"), open: openBlock == .updates) {
            section(.class("updates")) {
                p { loc("Installiert: \(current.label)", "Installed: \(current.label)") }
                p(.class("muted update-note")) {
                    loc("Für die Prüfung fragt WatchSwifty die GitHub-API (api.github.com) nach dem neuesten Release von ",
                        "To check, WatchSwifty asks the GitHub API (api.github.com) for the latest release of ")
                    loc("PaddXy95/watchswifty. GitHub sieht dabei die IP-Adresse dieses Servers; Daten aus WatchSwifty werden ",
                        "PaddXy95/watchswifty. GitHub sees the IP address of this server; no data from WatchSwifty is ")
                    loc("nicht übertragen.", "sent.")
                }
                div(.class("update-actions")) {
                    form(.method(.post), .action("/admin/system/update-check"), .class("inline-form")) {
                        label(.class("checkbox")) {
                            input(.type(.checkbox), .name("enabled"))
                                .attributes(.checked, when: state.enabled)
                            loc("Automatisch alle 12 Stunden prüfen", "Check automatically every 12 hours")
                        }
                        button(.type(.submit)) { loc("Speichern", "Save") }
                    }
                    form(.method(.post), .action("/admin/system/check-now"), .class("inline-form")) {
                        button(.type(.submit), .class("primary")) { loc("Jetzt prüfen", "Check now") }
                    }
                }
                UpdateResult(current: current, state: state)
            }
            }
            FoldableBlock(id: SystemBlock.mail.id, title: loc("E-Mail", "E-mail"), open: openBlock == .mail) {
                MailSection(state: mail, values: mailForm, testRecipient: testRecipient)
            }
            if let notifications {
                FoldableBlock(id: SystemBlock.notifications.id, title: loc("Benachrichtigungen", "Notifications"), open: openBlock == .notifications) { notifications }
            }
            if let oidc {
                FoldableBlock(id: SystemBlock.oidc.id, title: loc("Anmeldung über OIDC (SSO)", "Sign-in with OIDC (SSO)"), open: openBlock == .oidc) { oidc }
            }
        }
    }
}

/// Result of the last update check: a newer release with update instructions, „neueste Version“ (up to date), an
/// installation newer than the found release, or no comparison for a development build; „Noch nicht geprüft“ (not
/// checked yet) before the first check.
struct UpdateResult: HTML {
    /// The running version.
    let current: AppVersion
    /// Stored result of the update check.
    let state: UpdateState

    var body: some HTML {
        div(.class("update-result")) {
            if let checkedAt = state.checkedAt {
                p(.class("muted")) { loc("Zuletzt geprüft: \(formatDateTime(checkedAt))", "Last checked: \(formatDateTime(checkedAt))") }
                if let error = state.error {
                    p(.class("error"), .custom(name: "role", value: "alert")) { error }
                }
                if let latest = state.latestVersion {
                    switch isNewerVersion(latest, than: current.version) {
                    case true?:
                        div(.class("update-available")) {
                            p {
                                strong { loc("Neue Version v\(latest) verfügbar", "New version v\(latest) available") }
                                if let url = state.latestURL {
                                    " · "
                                    a(.href(url), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) { loc("Release-Notes", "Release notes") }
                                }
                            }
                            p { loc("So aktualisierst du (im Verzeichnis mit der docker-compose.yml):", "How to update (in the directory with docker-compose.yml):") }
                            pre { code { "docker compose pull && docker compose up -d" } }
                            p(.class("muted")) {
                                loc("Mit docker run: siehe ", "With docker run: see ")
                                DocsLink(page: "operations.md#updating", label: loc("Anleitung zum Aktualisieren", "Update guide"))
                                loc(". Vorher ein Backup machen schadet nicht.", ". Making a backup first does not hurt.")
                            }
                        }
                    case false? where isNewerVersion(current.version, than: latest) == true:
                        // Updated since the last check, or GitHub has no release for this version yet: say only what
                        // is always true.
                        p(.class("muted")) {
                            loc("Diese Installation ist neuer als das bei der letzten Prüfung gefundene Release (v\(latest)).",
                                "This installation is newer than the release found by the last check (v\(latest)).")
                        }
                    case false?:
                        p(.class("notice")) { loc("Du nutzt die neueste Version (v\(latest)).", "You are using the latest version (v\(latest)).") }
                    case nil:
                        p { loc("Neueste Version: v\(latest). Diese Installation ist eine Entwicklerversion (\(current.label)), daher kein Vergleich.",
                                "Latest version: v\(latest). This installation is a development build (\(current.label)), so there is no comparison.") }
                    }
                }
            } else {
                p(.class("muted")) { loc("Noch nicht geprüft.", "Not checked yet.") }
            }
        }
    }
}

/// Values shown in the mail form: the stored settings, the admin's last (rejected) input, or a blank form.
/// Never contains the password.
struct MailFormValues {
    var host = ""
    var port = ""
    var encryption = MailEncryption.starttls.rawValue
    var username = ""
    var fromAddress = ""
    var fromName = ""
    var caFile = ""
    var baseURL = ""

    /// A blank form.
    /// - Parameter baseURL: Suggested address of WatchSwifty for links in mails.
    init(baseURL: String) {
        self.baseURL = baseURL
    }

    /// The stored settings (the password is left out).
    /// - Parameter settings: The decrypted mail settings.
    init(_ settings: MailSettings) {
        host = settings.host
        port = settings.port.map(String.init) ?? ""
        encryption = settings.encryption.rawValue
        username = settings.username ?? ""
        fromAddress = settings.fromAddress
        fromName = settings.fromName
        caFile = settings.caFile ?? ""
        baseURL = settings.baseURL
    }

    /// The admin's input that was rejected, shown again.
    /// - Parameter input: The submitted form (the password is left out).
    init(_ input: MailSettingsInput) {
        host = input.host
        port = input.port ?? ""
        encryption = input.encryption
        username = input.username ?? ""
        fromAddress = input.fromAddress
        fromName = input.fromName ?? ""
        caFile = input.caFile ?? ""
        baseURL = input.baseURL
    }
}

/// System → E-Mail: SMTP settings, test mail, delete.
struct MailSection: HTML {
    /// State of the stored settings.
    let state: MailSettingsState
    /// Values shown in the form.
    let values: MailFormValues
    /// Prefilled test mail recipient: the address just used, else the admin's own address.
    let testRecipient: String?

    /// A password is stored: the field's placeholder says leaving it empty keeps it.
    private var hasPassword: Bool { state.settings?.password != nil }

    var body: some HTML {
        section(.class("mail-settings")) {
            p(.class("muted")) {
                loc("Optional: Damit verschickt WatchSwifty Einladungen, Links für „Passwort vergessen“ und Hinweise auf neu ",
                    "Optional: WatchSwifty uses this to send invitations, “Forgot password” links and notices about newly ")
                loc("verbundene Geräte. Die Einstellungen ", "connected devices. The settings ")
                loc("werden verschlüsselt gespeichert (Schlüssel TOKEN_KEY). Beispiel für SwiftyRelay und andere Anbieter: ",
                    "are stored encrypted (key TOKEN_KEY). Example for SwiftyRelay and other providers: ")
                DocsLink(page: "email.md", label: loc("Anleitung zur E-Mail", "E-mail guide"))
                "."
            }
            switch state {
            case .notConfigured: p { loc("Nicht eingerichtet.", "Not set up.") }
            case .unreadable: p(.class("error")) { loc("E-Mail-Einstellungen nicht lesbar – bitte neu eintragen.",
                                                       "E-mail settings not readable – please enter them again.") }
            case .configured: p(.class("notice")) { loc("Eingerichtet.", "Set up.") }
            }
            form(.method(.post), .action("/admin/system/mail")) {
                label {
                    "Server"
                    input(.type(.text), .name("host"), .value(values.host), .required, .custom(name: "autocomplete", value: "off"),
                          .custom(name: "placeholder", value: loc("z. B. swifty-relay oder smtp.example.com", "e.g. swifty-relay or smtp.example.com")))
                }
                label {
                    loc("Port (leer = Standard: 587 STARTTLS, 465 SSL/TLS, 25 ohne)", "Port (empty = default: 587 STARTTLS, 465 SSL/TLS, 25 none)")
                    input(.type(.text), .name("port"), .value(values.port), .custom(name: "inputmode", value: "numeric"))
                }
                label {
                    loc("Verschlüsselung", "Encryption")
                    select(.name("encryption")) {
                        for encryption in MailEncryption.allCases {
                            option(.value(encryption.rawValue)) { encryption.label }
                                .attributes(.selected, when: encryption.rawValue == values.encryption)
                        }
                    }
                }
                label {
                    loc("Benutzer (leer = ohne Anmeldung)", "User (empty = no sign-in)")
                    input(.type(.text), .name("username"), .value(values.username), .custom(name: "autocomplete", value: "off"))
                }
                label {
                    loc("Passwort", "Password")
                    input(.type(.password), .name("password"), .custom(name: "autocomplete", value: "new-password"),
                          .custom(name: "placeholder", value: hasPassword ? loc("gespeichert – leer lassen zum Behalten", "saved – leave empty to keep it") : ""))
                }
                p(.class("muted")) { loc("Ändern sich Server, Port, Verschlüsselung oder Benutzer, muss das Passwort neu eingegeben werden.",
                                         "If server, port, encryption or user change, the password must be entered again.") }
                label {
                    loc("Absender-Adresse", "Sender address")
                    input(.type(.email), .name("fromAddress"), .value(values.fromAddress), .required)
                }
                label {
                    loc("Absender-Name (leer = WatchSwifty)", "Sender name (empty = WatchSwifty)")
                    input(.type(.text), .name("fromName"), .value(values.fromName))
                }
                label {
                    loc("CA-Datei (optional, Pfad im Container; leer = System-Zertifikate)", "CA file (optional, path in the container; empty = system certificates)")
                    input(.type(.text), .name("caFile"), .value(values.caFile),
                          .custom(name: "placeholder", value: "/certs/swifty-relay/ca/ca-bundle.pem"))
                }
                label {
                    loc("Adresse von WatchSwifty (für Links in Mails)", "Address of WatchSwifty (for links in mails)")
                    input(.type(.url), .name("baseURL"), .value(values.baseURL), .required,
                          .custom(name: "placeholder", value: "https://watch.example.lan"))
                }
                button(.type(.submit), .class("primary")) { loc("Speichern", "Save") }
            }
            if state.settings != nil {
                div(.class("mail-tool")) {
                    h3 { loc("Testmail", "Test mail") }
                    p(.class("muted")) { loc("Schickt eine kurze Mail mit den gespeicherten Einstellungen. Klappt es nicht, steht hier die Ursache.",
                                             "Sends a short mail with the saved settings. If it does not work, the cause is shown here.") }
                    form(.method(.post), .action("/admin/system/mail/test"), .class("inline-form")) {
                        input(.type(.email), .name("to"), .value(testRecipient ?? ""), .required,
                              .custom(name: "placeholder", value: loc("Empfänger",
                                                                      "Recipient")), .custom(name: "aria-label", value: loc("Empfänger der Testmail", "Recipient of the test mail")))
                        button(.type(.submit)) { loc("Testmail senden", "Send test mail") }
                    }
                }
            }
            if state != .notConfigured {
                div(.class("mail-tool")) {
                    h3 { loc("Einstellungen löschen", "Delete settings") }
                    p(.class("muted")) { loc("Danach verschickt WatchSwifty keine Mails mehr – keine Einladungen, kein „Passwort vergessen“.",
                                             "After that WatchSwifty sends no more mails – no invitations, no “Forgot password”.") }
                    form(.method(.post), .action("/admin/system/mail/delete"), .class("inline-form")) {
                        button(.type(.submit), .class("danger")) { loc("E-Mail-Einstellungen löschen", "Delete e-mail settings") }
                    }
                }
            }
        }
    }
}

/// Values of the SSO form (stored settings, or what was entered when saving failed). Never the secret.
struct OIDCFormValues: Sendable {
    var displayName = ""
    var issuer = ""
    var clientID = ""
    var baseURL = ""
    /// A client secret is stored: the field's placeholder says leaving it empty keeps it.
    var hasSecret = false

    /// A blank form.
    /// - Parameter baseURL: Suggested address of WatchSwifty (base of the callback URL).
    init(baseURL: String) {
        self.baseURL = baseURL
    }

    /// The stored settings (the secret is left out).
    /// - Parameter settings: The decrypted OIDC settings.
    init(_ settings: OIDCSettings) {
        displayName = settings.displayName
        issuer = settings.issuer
        clientID = settings.clientID
        baseURL = settings.baseURL
        hasSecret = true
    }

    /// The admin's input that was rejected, shown again.
    /// - Parameter input: The submitted form (the secret is left out).
    init(_ input: OIDCSettingsInput) {
        displayName = input.displayName ?? ""
        issuer = input.issuer
        clientID = input.clientID
        baseURL = input.baseURL
    }
}

/// System → Anmeldung über OIDC (SSO): provider settings, connection test, password-login switch, delete.
struct OIDCSection: HTML, Sendable {
    /// State of the stored OIDC settings.
    let state: OIDCSettingsState
    /// Values shown in the form.
    let values: OIDCFormValues
    /// The password login is currently on.
    let passwordLogin: Bool
    /// `PASSWORD_LOGIN=true` forces the password login on, whatever is stored.
    let passwordLoginForced: Bool

    /// Display name of the provider, „SSO“ while none is stored.
    private var name: String { state.settings?.displayName ?? "SSO" }
    /// Callback URL to register at the provider, built from the entered address; nil when that is not a valid base URL.
    private var redirectURL: String? {
        MailSettingsService.baseURL(values.baseURL).map { $0 + "/auth/oidc/callback" }
    }

    var body: some HTML {
        section(.class("mail-settings")) {
            p(.class("muted")) {
                loc("Optional: Anmelden über einen eigenen Identity-Provider (Pocket ID, Authentik, Keycloak, Authelia …). ",
                    "Optional: sign in with your own identity provider (Pocket ID, Authentik, Keycloak, Authelia …). ")
                loc("Die Einstellungen werden verschlüsselt gespeichert (Schlüssel TOKEN_KEY). ", "The settings are stored encrypted (key TOKEN_KEY). ")
                DocsLink(page: "sso.md", label: loc("Anleitung zu SSO", "SSO guide"))
                "."
            }
            switch state {
            case .notConfigured: p { loc("Nicht eingerichtet.", "Not set up.") }
            case .unreadable: p(.class("error")) { loc("Anmelde-Einstellungen nicht lesbar – bitte neu eintragen (der Server-Schlüssel hat sich geändert).",
                                                       "Sign-in settings not readable – please enter them again (the server key has changed).") }
            case .configured: p(.class("notice")) { loc("Eingerichtet – auf der Anmeldeseite erscheint „Mit \(name) anmelden“.",
                                                        "Set up – the sign-in page shows “Sign in with \(name)”.") }
            }
            if let redirectURL {
                p { loc("Rücksprung-URL für den Provider: ", "Redirect URL for the provider: "); code { redirectURL } }
            }
            form(.method(.post), .action("/admin/system/oidc")) {
                label {
                    loc("Anzeigename (leer = SSO)", "Display name (empty = SSO)")
                    input(.type(.text), .name("displayName"), .value(values.displayName), .custom(name: "maxlength", value: "40"),
                          .custom(name: "placeholder", value: loc("z. B. Pocket ID", "e.g. Pocket ID")))
                }
                label {
                    "Issuer"
                    input(.type(.url), .name("issuer"), .value(values.issuer), .required, .custom(name: "autocomplete", value: "off"),
                          .custom(name: "placeholder", value: "https://auth.example.de/application/o/watchswifty/"))
                }
                label {
                    loc("Client-ID", "Client ID")
                    input(.type(.text), .name("clientID"), .value(values.clientID), .required, .custom(name: "autocomplete", value: "off"))
                }
                label {
                    loc("Client-Secret", "Client secret")
                    input(.type(.password), .name("clientSecret"), .custom(name: "autocomplete", value: "new-password"),
                          .custom(name: "placeholder", value: values.hasSecret ? loc("gespeichert – leer lassen zum Behalten", "saved – leave empty to keep it") : ""))
                }
                p(.class("muted")) { loc("Ändern sich Issuer oder Client-ID, muss das Secret neu eingegeben werden.",
                                         "If issuer or client ID change, the secret must be entered again.") }
                label {
                    loc("Adresse von WatchSwifty (Rücksprung-URL = Adresse + /auth/oidc/callback)",
                        "Address of WatchSwifty (redirect URL = address + /auth/oidc/callback)")
                    input(.type(.url), .name("baseURL"), .value(values.baseURL), .required,
                          .custom(name: "placeholder", value: "https://watch.example.lan"))
                }
                button(.type(.submit), .class("primary")) { loc("Speichern", "Save") }
            }
            if state.settings != nil {
                div(.class("mail-tool")) {
                    h3 { loc("Verbindung testen", "Test connection") }
                    p(.class("muted")) { loc("Lädt die Discovery und die Schlüssel des Providers neu.", "Reloads the discovery document and the keys of the provider.") }
                    form(.method(.post), .action("/admin/system/oidc/test"), .class("inline-form")) {
                        button(.type(.submit)) { loc("Verbindung testen", "Test connection") }
                    }
                }
                div(.class("mail-tool")) {
                    h3 { loc("Passwort-Login", "Password sign-in") }
                    if passwordLoginForced {
                        p(.class("notice")) { loc("Per PASSWORD_LOGIN=true erzwungen – der Passwort-Login bleibt an, bis die Variable entfernt ist.",
                                                  "Forced by PASSWORD_LOGIN=true – password sign-in stays on until the variable is removed.") }
                        if state.settings?.passwordLogin == false {
                            p { loc("Gespeichert: aus – gilt wieder, sobald die Variable entfernt ist.", "Saved: off – applies again once the variable is removed.") }
                            form(.method(.post), .action("/admin/system/password-login"), .class("inline-form")) {
                                input(.type(.hidden), .name("enabled"), .value("true"))
                                button(.type(.submit)) { loc("Passwort-Login dauerhaft einschalten", "Turn on password sign-in permanently") }
                            }
                        }
                    } else if passwordLogin {
                        p(.class("muted")) {
                            loc("Erst abschalten, wenn alle Konten verknüpft sind (Benutzer-Seite) – dein eigenes muss verknüpft sein. ",
                                "Turn it off only when all accounts are linked (Users page) – your own must be linked. ")
                            loc("Notfall: PASSWORD_LOGIN=true setzen und neu starten.", "In an emergency, set PASSWORD_LOGIN=true and restart.")
                        }
                        form(.method(.post), .action("/admin/system/password-login"), .class("inline-form")) {
                            input(.type(.hidden), .name("enabled"), .value("false"))
                            button(.type(.submit), .class("danger")) { loc("Passwort-Login abschalten", "Turn off password sign-in") }
                        }
                    } else {
                        p { loc("Passwort-Login ist aus – Anmeldung nur über \(name).", "Password sign-in is off – sign-in only with \(name).") }
                        form(.method(.post), .action("/admin/system/password-login"), .class("inline-form")) {
                            input(.type(.hidden), .name("enabled"), .value("true"))
                            button(.type(.submit)) { loc("Passwort-Login einschalten", "Turn on password sign-in") }
                        }
                    }
                }
            }
            if state != .notConfigured {
                div(.class("mail-tool")) {
                    h3 { loc("Einstellungen löschen", "Delete settings") }
                    p(.class("muted")) { loc("Danach gibt es nur noch den Passwort-Login; Verknüpfungen bleiben gespeichert.",
                                             "After that only password sign-in is left; links stay saved.") }
                    form(.method(.post), .action("/admin/system/oidc/delete"), .class("inline-form")) {
                        button(.type(.submit), .class("danger")) { loc("Anmelde-Einstellungen löschen", "Delete sign-in settings") }
                    }
                }
            }
        }
    }
}

/// System → Benachrichtigungen: time of the daily pass and the KNot webhook address.
struct NotificationsSection: HTML, Sendable {
    /// Stored daily-run time, last run and webhook address.
    let settings: NotificationSettings
    /// Identifier of the server's time zone.
    let timeZone: String
    /// When the next daily pass runs.
    let nextRun: Date
    /// Rejected input shown again (time, address).
    var entered: (time: String, url: String)? = nil

    /// The server runs in UTC: shows the hint to set `TZ` in the container.
    private var isUTC: Bool { ["UTC", "GMT", "Etc/UTC", "Etc/GMT"].contains(timeZone) }

    var body: some HTML {
        section(.class("mail-settings notification-settings")) {
            p(.class("muted")) {
                loc("Wer Serien beobachtet, kann sich unter „Konto → Benachrichtigungen“ über neue Folgen informieren lassen – ",
                    "Anyone who follows series can be told about new episodes under “Account → Notifications” – ")
                loc("per E-Mail oder über einen Webhook. Geprüft wird einmal am Tag; dabei gleicht WatchSwifty auch die Serien mit TMDB ab. ",
                    "by e-mail or through a webhook. The check runs once a day; WatchSwifty also syncs the series with TMDB then. ")
                DocsLink(page: "notifications.md", label: loc("Anleitung zu Benachrichtigungen", "Notifications guide"))
                "."
            }
            form(.method(.post), .action("/admin/system/notifications")) {
                label {
                    loc("Täglicher Abgleich um", "Daily sync at")
                    input(.type(.time), .name("dailyRunTime"), .value(entered?.time ?? settings.dailyRunTime), .required)
                }
                p(.class("muted")) { loc("Zeitzone des Servers: \(timeZone)", "Time zone of the server: \(timeZone)") }
                if isUTC {
                    p(.class("muted")) { loc("Der Server läuft in UTC – im Container TZ setzen, z. B. TZ=Europe/Berlin.",
                                             "The server runs in UTC – set TZ in the container, e.g. TZ=America/New_York.") }
                }
                p(.class("muted")) {
                    loc("Letzter Durchgang: \(settings.lastRunAt.map { formatDateTime($0) + " Uhr" } ?? "noch keiner") · ",
                        "Last run: \(settings.lastRunAt.map(formatDateTime) ?? "none yet") · ")
                    loc("Nächster: \(formatDateTime(nextRun)) Uhr", "Next: \(formatDateTime(nextRun))")
                }
                label {
                    loc("Webhook-Adresse (KNot, optional)", "Webhook address (KNot, optional)")
                    input(.type(.url), .name("webhookURL"), .value(entered?.url ?? settings.webhookURL ?? ""),
                          .custom(name: "placeholder", value: "https://knot.example.lan/hook"))
                }
                p(.class("muted")) {
                    a(.href("https://github.com/nexus421/KNot"), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) { "KNot" }
                    loc(" leitet Webhooks als Mail weiter. Lege dort für jede Person ein eigenes Ziel mit ihrer Mail-Adresse an, ",
                        " forwards webhooks as mail. Create a target of its own there for each person with their e-mail address, ")
                    loc("erzeuge den Schlüssel mit „java -jar knot.jar key“ und gib ihn weiter – sie trägt ihn unter ",
                        "generate the key with “java -jar knot.jar key” and pass it on – they enter it under ")
                    loc("„Konto → Benachrichtigungen“ ein. Leer lassen schaltet den Webhook ab.", "“Account → Notifications”. Leaving it empty turns the webhook off.")
                }
                button(.type(.submit), .class("primary")) { loc("Speichern", "Save") }
            }
            if settings.webhookURL != nil {
                form(.method(.post), .action("/admin/system/notifications/webhook/delete"), .class("inline-form")) {
                    button(.type(.submit)) { loc("Webhook entfernen", "Remove webhook") }
                }
            }
        }
    }
}
