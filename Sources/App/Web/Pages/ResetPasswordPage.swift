import Elementary

/// Set a password from a one-time link (reset or invitation), or explain why the link no longer works.
struct ResetPasswordPage: HTML {
    /// nil when the link cannot be used (`problem` says why).
    let token: String?
    let purpose: PasswordTokenPurpose
    let problem: String?
    let error: String?
    /// SSO display name: invitations can also be accepted through the provider.
    var ssoName: String? = nil
    var passwordLogin = true

    private var ssoInvite: String? { purpose == .invite ? ssoName : nil }

    private var heading: String { purpose == .invite ? loc("Willkommen bei WatchSwifty", "Welcome to WatchSwifty") : loc("Neues Passwort", "New password") }

    var body: some HTML {
        PageLayout(title: heading, nav: nil) {
            section(.class("login")) {
                h1 { heading }
                if let token {
                    p(.class("muted")) {
                        switch (purpose, ssoInvite, passwordLogin) {
                        case (.invite, let name?, true): loc("Lege dein Passwort fest oder verknüpfe dein Konto mit \(name), danach bist du angemeldet.",
                                                             "Choose your password or link your account with \(name); after that you are signed in.")
                        case (.invite, let name?, false): loc("Melde dich über \(name) an, um die Einladung anzunehmen.",
                                                              "Sign in with \(name) to accept the invitation.")
                        case (.invite, _, _): loc("Lege dein Passwort fest, danach bist du angemeldet.", "Choose your password; after that you are signed in.")
                        default: loc("Wähle ein neues Passwort.", "Choose a new password.")
                        }
                    }
                    Messages(error: error, notice: nil)
                    if let name = ssoInvite {
                        a(.href("/auth/oidc/start?invite=" + formEncode(token)), .class("button primary sso")) { loc("Mit \(name) verknüpfen", "Link with \(name)") }
                    }
                    if passwordLogin {
                    form(.method(.post), .action("/reset-password")) {
                        input(.type(.hidden), .name("token"), .value(token))
                        label {
                            loc("Neues Passwort (mindestens 8 Zeichen)", "New password (at least 8 characters)")
                            input(.type(.password), .name("password"), .required, .autofocus, .custom(name: "minlength", value: "8"),
                                  .custom(name: "autocomplete", value: "new-password"))
                        }
                        label {
                            loc("Passwort wiederholen", "Repeat password")
                            input(.type(.password), .name("passwordRepeat"), .required, .custom(name: "minlength", value: "8"),
                                  .custom(name: "autocomplete", value: "new-password"))
                        }
                        button(.type(.submit), .class(ssoInvite == nil ? "primary" : "")) { loc("Passwort speichern", "Save password") }
                    }
                    }
                } else {
                    p(.class("error"), .custom(name: "role", value: "alert")) { problem ?? "" }
                    p {
                        a(.href("/forgot-password")) { loc("Passwort vergessen", "Forgot password") }
                        " · "
                        a(.href("/login")) { loc("Zur Anmeldung", "To sign-in") }
                    }
                }
            }
        }
    }
}
