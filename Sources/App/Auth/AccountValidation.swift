import Foundation

/// Rules and localized messages for usernames and passwords, shared by web UI, API and commands.
enum AccountValidation {
    static var usernameMessage: String { loc("Benutzername: 3–32 Zeichen, nur a–z, 0–9, . _ -", "Username: 3–32 characters, only a–z, 0–9, . _ -") }
    static var passwordMessage: String { loc("Passwort muss mindestens 8 Zeichen haben.", "The password must have at least 8 characters.") }
    static var duplicateMessage: String { loc("Benutzername ist vergeben.", "The username is taken.") }
    static var lastAdminMessage: String { loc("Der letzte Admin kann nicht entfernt werden.", "The last admin cannot be removed.") }
    static var selfDeleteMessage: String { loc("Du kannst dich nicht selbst löschen.", "You cannot delete yourself.") }
    static var wrongCurrentPasswordMessage: String { loc("Aktuelles Passwort ist falsch.", "The current password is wrong.") }

    private static let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789._-")

    /// Validates an already normalized username.
    ///
    /// Allowed: 3 to 32 characters from `a–z`, `0–9`, `.`, `_` and `-`.
    /// - Parameter username: The normalized username.
    /// - Returns: The localized error message, or `nil` when the username is valid.
    static func usernameError(_ username: String) -> String? {
        guard (3...32).contains(username.count), username.allSatisfy(allowed.contains) else { return usernameMessage }
        return nil
    }

    /// Checks the minimum password length of 8 characters.
    /// - Parameter password: The password as entered.
    /// - Returns: The localized error message, or `nil` when the password is long enough.
    static func passwordError(_ password: String) -> String? {
        password.count >= 8 ? nil : passwordMessage
    }
}
