import Elementary

/// Ask for a reset link by username. The answer after sending is the same for every username.
struct ForgotPasswordPage: HTML {
    /// Answer after a request, the same for every username so it does not reveal which accounts exist.
    static var answer: String {
        loc("Falls es das Konto gibt und eine Mail-Adresse hinterlegt ist, ist eine Mail unterwegs. Der Link gilt eine Stunde.",
            "If the account exists and has an e-mail address, a mail is on its way. The link is valid for one hour.")
    }
    /// Shown instead of the form while mail is not set up.
    static var mailOff: String {
        loc("Der Mail-Versand ist nicht eingerichtet. Bitte wende dich an deinen Admin.",
            "Mail is not set up. Please contact your admin.")
    }

    /// Mail is set up; without it only `mailOff` is shown.
    let mailEnabled: Bool
    /// A request was just submitted: shows `answer` instead of the form.
    var sent = false

    var body: some HTML {
        PageLayout(title: loc("Passwort vergessen", "Forgot password"), nav: nil) {
            section(.class("login")) {
                h1 { loc("Passwort vergessen", "Forgot password") }
                if !mailEnabled {
                    p { Self.mailOff }
                } else if sent {
                    p(.class("notice"), .custom(name: "role", value: "status")) { Self.answer }
                } else {
                    p(.class("muted")) { loc("Gib deinen Benutzernamen ein. Ist für das Konto eine Mail-Adresse hinterlegt, bekommst du einen Link zum Zurücksetzen.",
                                             "Enter your username. If the account has an e-mail address, you get a link to reset the password.") }
                    form(.method(.post), .action("/forgot-password")) {
                        label {
                            loc("Benutzername", "Username")
                            input(.type(.text), .name("username"), .required, .autofocus, .custom(name: "autocomplete", value: "username"))
                        }
                        button(.type(.submit), .class("primary")) { loc("Link anfordern", "Request link") }
                    }
                }
                p { a(.href("/login")) { loc("Zur Anmeldung", "To sign-in") } }
            }
        }
    }
}
