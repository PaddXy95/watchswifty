import Elementary

/// Footer of every page (`Layout`): app version (linked to its release), an update hint for admins, credits and the
/// TMDB attribution required by TMDB's API terms.
struct SiteFooter: HTML {
    /// Shown to admins when the update check found a newer release.
    var updateVersion: String? = nil
    /// Pages without login (sign-in, password reset, …) do not reveal the version.
    var showVersion = true

    var body: some HTML {
        footer(.class("site-footer")) {
            let version = AppVersion.current
            if showVersion {
                span(.class("version")) {
                    if let url = version.releaseURL {
                        a(.href(url), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) { version.label }
                    } else {
                        version.label
                    }
                    if let updateVersion {
                        " · "
                        a(.href("/admin/system?open=updates"), .class("update-hint")) { loc("Update auf v\(updateVersion) verfügbar", "Update to v\(updateVersion) available") }
                    }
                }
            }
            p(.class("made-with")) {
                "Built with "
                a(.href("https://www.swift.org"), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) { "Swift" }
                " and "
                a(.href("https://vapor.codes"), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) { "Vapor" }
                " with ❤️"
            }
            // Required by TMDB's API terms: logo (less prominent than our name) and the notice.
            div(.class("tmdb-attribution")) {
                a(.href("https://www.themoviedb.org"), .target(.blank), .custom(name: "rel", value: "noopener noreferrer")) {
                    img(.src("/img/tmdb-logo.svg"), .alt("TMDB"), .class("tmdb-logo"))
                }
                span {
                    loc("Diese Anwendung verwendet TMDB und die TMDB-APIs, ist aber nicht von TMDB unterstützt, zertifiziert oder anderweitig genehmigt.",
                        "This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.")
                }
            }
        }
    }
}
