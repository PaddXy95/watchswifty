import Fluent
import Vapor

/// A command error with a localized message for the operator; the entrypoint prints it and exits with code 1.
struct CommandFailure: Error, Equatable, CustomStringConvertible {
    let description: String
    /// Creates a failure with the message shown to the operator.
    /// - Parameter description: The localized message the entrypoint prints.
    init(_ description: String) { self.description = description }
}

/// `App reset-password <benutzer>`: sets a new password from the server's shell when nobody can log in anymore
/// (e.g. the only admin forgot theirs). The password is asked twice and hidden, so it never lands in the shell
/// history or the `.env`.
struct ResetPasswordCommand: AsyncCommand {
    /// Command-line arguments: the username (`benutzer`).
    struct Signature: CommandSignature {
        @Argument(name: "benutzer", help: loc("Benutzername", "Username"))
        var username: String
    }

    /// Localized help text shown in the command list.
    var help: String { loc("Setzt das Passwort eines Benutzers neu (fragt es verdeckt ab).", "Resets a user's password (asks for it without showing it).") }

    /// Asks for the new password twice (hidden), stores its hash and invalidates every open password link of the user.
    /// - Parameters:
    ///   - context: The command context (application and console).
    ///   - signature: The parsed arguments.
    /// - Throws: `CommandFailure` when the user does not exist, the password is too short or the repetition differs;
    ///   database and hashing errors otherwise.
    func run(using context: CommandContext, signature: Signature) async throws {
        let app = context.application
        let username = User.normalize(signature.username)
        guard let user = try await User.query(on: app.db).filter(\.$username == username).first() else {
            throw CommandFailure(loc("Benutzer „\(username)“ gibt es nicht.", "There is no user “\(username)”."))
        }
        let password = context.console.ask(loc("Neues Passwort für \(username):", "New password for \(username):").consoleText(), isSecure: true)
        if let error = AccountValidation.passwordError(password) { throw CommandFailure(error) }
        guard context.console.ask(loc("Neues Passwort wiederholen:", "Repeat new password:").consoleText(), isSecure: true) == password else {
            throw CommandFailure(loc("Die Passwörter stimmen nicht überein – nichts geändert.", "The passwords do not match – nothing changed."))
        }
        user.passwordHash = try await app.password.async.hash(password)
        try await user.save(on: app.db)
        try await PasswordTokenService(db: app.db).deleteAll(userID: user.requireID())
        context.console.print(loc("Passwort für \(username) geändert.", "Password for \(username) changed."))
    }
}
