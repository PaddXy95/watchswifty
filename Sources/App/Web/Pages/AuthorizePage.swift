import Elementary

/// Confirmation before an app gets a device token for the signed-in account.
struct AuthorizePage: HTML {
    /// The app's PKCE authorization request; passed on unchanged as hidden fields to `POST /api/auth/authorize`, whose
    /// `decision` is „Verbinden“ (`connect`) or „Abbrechen“ (`cancel`).
    let params: APIAuthorizeController.Params

    var body: some HTML {
        PageLayout(title: loc("App verbinden", "Connect app"), nav: nil) {
            section(.class("login")) {
                h1 { loc("App verbinden", "Connect app") }
                p { loc("Die WatchSwifty-App auf „\(params.device_name)“ mit deinem Konto verbinden?",
                        "Connect the WatchSwifty app on “\(params.device_name)” with your account?") }
                p(.class("muted")) { loc("Das Gerät bleibt 90 Tage angemeldet. Unter Konto → Geräte kannst du es jederzeit abmelden.",
                                         "The device stays signed in for 90 days. You can sign it out at any time under Account → Devices.") }
                form(.method(.post), .action("/api/auth/authorize")) {
                    input(.type(.hidden), .name("redirect_uri"), .value(params.redirect_uri))
                    input(.type(.hidden), .name("state"), .value(params.state))
                    input(.type(.hidden), .name("code_challenge"), .value(params.code_challenge))
                    input(.type(.hidden), .name("code_challenge_method"), .value(params.code_challenge_method))
                    input(.type(.hidden), .name("device_name"), .value(params.device_name))
                    button(.type(.submit), .name("decision"), .custom(name: "value", value: "connect"), .class("primary")) { loc("Verbinden", "Connect") }
                    " "
                    button(.type(.submit), .name("decision"), .custom(name: "value", value: "cancel")) { loc("Abbrechen", "Cancel") }
                }
            }
        }
    }
}
