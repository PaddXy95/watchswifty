import Elementary

/// „Neues Konto anlegen“ after the first sign-in through the provider (spec „Neues Konto anlegen“).
struct NewAccountPage: HTML {
    /// Display name of the provider.
    let ssoName: String
    /// Password login is on: the hint suggests signing in with the password and linking under „Konto“.
    let passwordLogin: Bool
    /// Prefilled username (the provider's suggestion or the last input).
    let username: String
    /// Set when the provider's suggestion is already taken.
    var takenSuggestion: String? = nil
    /// Validation error of the last submit.
    var error: String? = nil

    var body: some HTML {
        PageLayout(title: loc("Neues Konto", "New account"), nav: nil) {
            section(.class("login")) {
                h1 { "WatchSwifty" }
                Messages(error: error, notice: nil)
                p { loc("Mit \(ssoName) ist noch kein WatchSwifty-Konto verknüpft.", "No WatchSwifty account is linked with \(ssoName) yet.") }
                p(.class("notice")) {
                    if passwordLogin {
                        loc("Hast du schon ein Konto? Dann hier kein neues anlegen: mit Passwort anmelden und unter „Konto“ mit \(ssoName) verknüpfen. ",
                            "Already have an account? Then do not create a new one here: sign in with your password and link it with \(ssoName) under “Account”. ")
                    } else {
                        loc("Hast du schon ein Konto? Dann hier kein neues anlegen, sondern den Admin um einen Verknüpfungslink bitten. ",
                            "Already have an account? Then do not create a new one here, but ask the admin for an SSO link. ")
                    }
                    loc("Eingeladen? Den Link aus der Einladungs-Mail benutzen.", "Invited? Use the link from the invitation mail.")
                }
                if let takenSuggestion {
                    p(.class("muted")) { loc("Der Name „\(takenSuggestion)“ ist schon vergeben – bitte einen anderen wählen.",
                                             "The name “\(takenSuggestion)” is already taken – please choose another one.") }
                }
                form(.method(.post), .action("/auth/oidc/new-account")) {
                    label {
                        loc("Benutzername", "Username")
                        input(.type(.text), .name("username"), .value(username), .required, .autofocus,
                              .custom(name: "autocomplete", value: "username"))
                    }
                    p(.class("muted")) { AccountValidation.usernameMessage }
                    button(.type(.submit), .class("primary")) { loc("Konto anlegen", "Create account") }
                }
                p { a(.href("/auth/oidc/cancel")) { loc("Abbrechen", "Cancel") } }
            }
        }
    }
}
