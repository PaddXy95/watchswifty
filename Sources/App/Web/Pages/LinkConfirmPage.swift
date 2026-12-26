import Elementary

/// Confirmation before a link token binds a provider account to a WatchSwifty account: names both sides, so nobody
/// links their provider account to someone else's account by accident (security audit F17).
struct LinkConfirmPage: HTML {
    /// Display name of the provider.
    let ssoName: String
    /// The WatchSwifty account the link token belongs to.
    let username: String
    /// The provider identity from the completed OIDC flow.
    let identity: OIDCIdentity

    /// How the provider account is shown: name and e-mail (or the provider's user name), else its ID.
    var providerAccount: String {
        let contact = identity.email ?? identity.preferredUsername
        switch (identity.name, contact) {
        case let (name?, contact?): return "\(name) (\(contact))"
        case let (name?, nil): return name
        case let (nil, contact?): return contact
        case (nil, nil): return identity.subject
        }
    }

    var body: some HTML {
        PageLayout(title: loc("SSO verknüpfen", "Link SSO"), nav: nil) {
            section(.class("login")) {
                h1 { "WatchSwifty" }
                p { loc("Dein \(ssoName)-Konto „\(providerAccount)“ wird mit dem WatchSwifty-Konto „\(username)“ verknüpft.",
                        "Your \(ssoName) account “\(providerAccount)” will be linked with the WatchSwifty account “\(username)”.") }
                p(.class("notice")) {
                    loc("Danach meldest du dich über \(ssoName) als „\(username)“ an. Ist das nicht dein Konto, brich hier ab.",
                        "After that you sign in with \(ssoName) as “\(username)”. If this is not your account, cancel here.")
                }
                form(.method(.post), .action("/auth/oidc/link")) {
                    button(.type(.submit), .class("primary")) { loc("Verknüpfen", "Link") }
                }
                p { a(.href("/auth/oidc/cancel")) { loc("Abbrechen", "Cancel") } }
            }
        }
    }
}
