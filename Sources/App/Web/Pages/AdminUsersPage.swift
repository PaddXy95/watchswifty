import Elementary
import ElementaryHTMX2
import Foundation

/// „Benutzer“ (users) admin page at `/admin/users`: SSO link status, the identity confirmation box, a freshly created
/// link, the table of all accounts and the form to create an account.
///
/// The hints and the create form depend on the setup: invitations need mail, the start password field is only shown
/// while the password login is on.
struct AdminUsersPage: HTML {
    let nav: NavContext
    /// All accounts with their link and invitation state.
    let users: [AdminUserRow]
    /// Mail is set up: an account created without start password gets an invitation.
    var mailConfigured = false
    /// The signed-in admin; their row is marked „(du)“ (you) and cannot be deleted.
    let currentUserID: UUID
    /// Error message of the last action.
    let error: String?
    /// Success message of the last action.
    let notice: String?
    /// SSO display name when OIDC is configured.
    var ssoName: String? = nil
    /// A link just created for passing on (shown only in this response).
    var ssoLink: AdminSSOLink? = nil
    /// How many accounts (and whether an admin) are linked to the provider; shown with `ssoName`.
    var readiness: OIDCReadiness? = nil
    /// Password login is on: shows the password fields.
    var passwordLogin = true
    /// How to confirm before granting admin rights or acting on another admin; nil while a confirmation is fresh.
    var confirm: AdminConfirmBox? = nil

    var body: some HTML {
        PageLayout(title: loc("Benutzer", "Users"), nav: nav) {
            SectionTabs.admin(.users)
            h1 { loc("Benutzer", "Users") }
            Messages(error: error, notice: notice)
            if let ssoName, let readiness {
                p(.class("muted")) {
                    loc("\(readiness.linked) von \(readiness.total) Konten mit \(ssoName) verknüpft · Admin verknüpft: \(readiness.adminLinked ? "ja" : "nein")",
                        "\(readiness.linked) of \(readiness.total) accounts linked with \(ssoName) · Admin linked: \(readiness.adminLinked ? "yes" : "no")")
                    if passwordLogin {
                        loc(" – Erst wenn alle verknüpft sind (mindestens ein Admin), den Passwort-Login unter Admin → System abschalten.",
                            " – Turn off password sign-in under Admin → System only when all are linked (at least one admin).")
                    }
                }
            }
            if let confirm {
                div(.class("admin-confirm")) {
                    p(.class("muted")) {
                        loc("Admin-Rechte vergeben sowie Passwort oder Verknüpfungslink für andere Admins: erst bestätigen, dass du es bist (gilt 5 Minuten).",
                            "To grant admin rights, or to set a password or create an SSO link for other admins, first confirm that it is you (valid for 5 minutes).")
                    }
                    switch confirm {
                    case .password:
                        form(.method(.post), .action("/admin/users/confirm"), .class("inline-form")) {
                            input(.type(.password), .name("password"), .required, .custom(name: "placeholder", value: loc("Dein Passwort", "Your password")),
                                  .custom(name: "aria-label", value: loc("Dein Passwort", "Your password")), .custom(name: "autocomplete", value: "current-password"))
                            button(.type(.submit)) { loc("Bestätigen", "Confirm") }
                        }
                    case let .sso(name):
                        form(.method(.post), .action("/admin/users/confirm-sso"), .class("inline-form")) {
                            button(.type(.submit)) { loc("Über \(name) bestätigen", "Confirm with \(name)") }
                        }
                    }
                }
            }
            if let ssoLink {
                p(.class("notice")) {
                    loc("Verknüpfungslink für \(ssoLink.username) (7 Tage gültig, nur jetzt sichtbar – bitte weitergeben): ",
                        "SSO link for \(ssoLink.username) (valid for 7 days, visible only now – please pass it on): ")
                    code { ssoLink.url }
                }
            }
            table {
                thead { tr { th { loc("Benutzername", "Username") }; th { loc("Rolle",
                    "Role") }; th { loc("E-Mail", "E-mail") }; th { loc("Angelegt", "Created") }; th { loc("Aktionen", "Actions") } } }
                tbody {
                    for row in users {
                        UserRow(row: row, isSelf: row.user.id == currentUserID, ssoName: ssoName, passwordLogin: passwordLogin)
                    }
                }
            }
            h2 { loc("Konto anlegen", "Create account") }
            if !passwordLogin {
                p(.class("muted")) { loc("Der Passwort-Login ist abgeschaltet: neue Konten nur per Einladung (Mail) – oder die Person meldet sich einfach über \(ssoName ?? "SSO") an.",
                                         "Password sign-in is off: new accounts only by invitation (mail) – or the person simply signs in with \(ssoName ?? "SSO").") }
            } else if mailConfigured {
                p(.class("muted")) { loc("Mit E-Mail-Adresse und ohne Startpasswort bekommt die Person eine Einladung und legt ihr Passwort selbst fest.",
                                         "With an e-mail address and without an initial password, the person gets an invitation and chooses their own password.") }
            } else {
                p(.class("muted")) { loc("Einladungen per Mail gehen erst, wenn der Mail-Versand unter Admin → System eingerichtet ist.",
                                         "Invitations by mail only work once mail is set up under Admin → System.") }
            }
            form(.method(.post), .action("/admin/users")) {
                label {
                    loc("Benutzername", "Username")
                    input(.type(.text), .name("username"), .required, .custom(name: "autocomplete", value: "off"))
                }
                label {
                    loc("E-Mail-Adresse (optional)", "E-mail address (optional)")
                    input(.type(.email), .name("email"), .custom(name: "autocomplete", value: "off"))
                }
                if passwordLogin {
                label {
                    mailConfigured ? loc("Startpasswort (mindestens 8 Zeichen; leer lassen für eine Einladung)",
                                         "Initial password (at least 8 characters; leave empty for an invitation)") : loc("Startpasswort (mindestens 8 Zeichen)",
                                             "Initial password (at least 8 characters)")
                    input(.type(.password), .name("password"), .custom(name: "autocomplete", value: "new-password"))
                        .attributes(.required, when: !mailConfigured)
                }
                }
                label(.class("checkbox")) {
                    input(.type(.checkbox), .name("isAdmin"), .value("true"))
                    "Admin"
                }
                button(.type(.submit), .class("primary")) { loc("Konto anlegen", "Create account") }
            }
        }
    }
}

/// How the signed-in admin confirms (security audit F10): with their password, or through the provider.
enum AdminConfirmBox: Equatable, Sendable {
    case password
    case sso(String)
}

/// A „Verknüpfungslink“ to show once on the users page.
struct AdminSSOLink: Sendable {
    /// Account the link is for.
    let username: String
    /// The link to pass on.
    let url: String
}

/// Table row of one account on the users page: name, role with SSO and invitation badges, e-mail hint, creation date and
/// the actions.
///
/// Actions: „Verknüpfungslink“ (link token, for other unlinked accounts while SSO is configured), resending the
/// invitation (no password and not linked), setting a password (while the password login is on), toggling admin rights
/// and deleting (not for oneself). Deleting asks for confirmation and swaps `main` with the reloaded page.
struct UserRow: HTML {
    /// The account with its link and invitation state.
    let row: AdminUserRow
    /// The row is the signed-in admin's own account.
    let isSelf: Bool
    /// SSO display name when OIDC is configured.
    var ssoName: String? = nil
    /// Password login is on: shows the „Passwort setzen“ (set password) form.
    var passwordLogin = true

    /// The account of the row.
    private var user: User { row.user }

    /// Creation day for display, empty when unknown.
    private var created: String {
        user.createdAt.map { CalendarDay.display(CalendarDay.today(now: $0)) } ?? ""
    }

    var body: some HTML {
        tr {
            td { user.username; if isSelf { loc(" (du)", " (you)") } }
            td {
                if user.isAdmin { span(.class("badge")) { "Admin" } } else { loc("Benutzer", "User") }
                if let ssoName, row.ssoLinked { " "; span(.class("badge")) { ssoName } }
                switch row.invite {
                case .none: ""
                case .pending(let expires): span(.class("muted")) { loc(" · Einladung offen (bis \(CalendarDay.display(CalendarDay.today(now: expires))))",
                    " · Invitation pending (until \(CalendarDay.display(CalendarDay.today(now: expires))))") }
                case .expired: span(.class("muted")) { loc(" · Einladung abgelaufen", " · Invitation expired") }
                }
            }
            td { row.emailHint ?? "–" }
            td { created }
            td {
                let id = user.id?.uuidString ?? ""
                if let ssoName, !row.ssoLinked, !isSelf {
                    form(.method(.post), .action("/admin/users/\(id)/sso-link"), .class("inline-form")) {
                        button(.type(.submit)) { loc("Verknüpfungslink (\(ssoName))", "SSO link (\(ssoName))") }
                    }
                }
                if !user.hasPassword, !row.ssoLinked {
                    form(.method(.post), .action("/admin/users/\(id)/invite"), .class("inline-form")) {
                        button(.type(.submit)) { loc("Einladung erneut senden", "Resend invitation") }
                    }
                }
                if passwordLogin {
                form(.method(.post), .action("/admin/users/\(id)/password"), .class("inline-form")) {
                    input(.type(.password), .name("password"), .required, .custom(name: "placeholder", value: loc("Neues Passwort", "New password")),
                          .custom(name: "autocomplete", value: "new-password"))
                    button(.type(.submit)) { loc("Passwort setzen", "Set password") }
                }
                }
                form(.method(.post), .action("/admin/users/\(id)/admin"), .class("inline-form")) {
                    input(.type(.hidden), .name("isAdmin"), .value(user.isAdmin ? "false" : "true"))
                    button(.type(.submit)) { user.isAdmin ? loc("Admin entziehen", "Remove admin") : loc("Zum Admin machen", "Make admin") }
                }
                if !isSelf {
                    button(.hx.delete("/admin/users/\(id)"),
                           .hx.confirm(loc("Konto „\(user.username)“ und alle zugehörigen Daten löschen?", "Delete the account “\(user.username)” and all its data?")),
                           .hx.target("main"), .hx.select("main"), .hx.swap(.outerHTML)) { loc("Löschen", "Delete") }
                }
            }
        }
    }
}
