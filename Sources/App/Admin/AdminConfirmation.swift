import Foundation
import Vapor

/// Proof that the acting admin is present, not just their device or session (security audit F10): needed to grant
/// admin rights and to set the password of, or create an SSO link for, another admin. Otherwise a stolen admin
/// device could mint or take over a peer admin, who then acts on the owner's own account.
enum AdminConfirmation: Sendable {
    /// Web: confirmed with the password or through the provider within the last five minutes.
    case recent(Bool)
    /// App API: the acting admin's current password from the request.
    case password(String?)

    /// Error text when the web confirmation is missing or older than five minutes.
    static var neededMessage: String {
        loc("Bitte zuerst bestätigen, dass du es bist (gilt 5 Minuten).",
            "Please confirm first that it is you (valid for 5 minutes).")
    }
    /// Error text when an App API request lacks the current password.
    static var passwordNeededMessage: String {
        loc("Zur Bestätigung bitte dein aktuelles Passwort mitschicken.",
            "To confirm, please send your current password as well.")
    }
    /// Error text for accounts without a usable password, which can only confirm in the browser.
    static var browserOnlyMessage: String {
        loc("Dein Konto hat kein Passwort – Admin-Rechte bitte im Browser vergeben.",
            "Your account has no password – please grant admin rights in the browser.")
    }
    /// Web session key: when the admin last confirmed with their password (seconds since 1970).
    static let sessionKey = "admin.confirmedAt"

    /// Builds the 403 `confirmationRequired` API error.
    /// - Parameter message: The localized message to return.
    /// - Returns: The API error.
    static func required(_ message: String) -> APIError {
        APIError(status: .forbidden, code: "confirmationRequired", message: message)
    }

    /// 403 `confirmInBrowser` error for accounts that cannot confirm with a password.
    static let browserOnly = APIError(status: .forbidden, code: "confirmInBrowser", message: browserOnlyMessage)
}

extension UserAdminService {
    /// Throws unless `actor` confirmed: on the web within the last five minutes, in the App API with the current
    /// password (accounts without a usable password confirm through the provider, so only in the browser).
    /// - Parameters:
    ///   - actor: The admin performing the action.
    ///   - confirmation: The web confirmation flag or the password sent with the API request.
    /// - Throws: `AdminConfirmation.required(_:)` when the confirmation is missing, stale or the password is wrong;
    ///   `AdminConfirmation.browserOnly` for SSO accounts or accounts without a password in the App API.
    func requireConfirmation(by actor: User, _ confirmation: AdminConfirmation) async throws {
        switch confirmation {
        case let .recent(confirmed):
            guard confirmed else { throw AdminConfirmation.required(AdminConfirmation.neededMessage) }
        case let .password(password):
            guard !actor.isSSOAccount(oidc, passwordLogin: passwordLogin), actor.hasPassword else { throw AdminConfirmation.browserOnly }
            guard let password, !password.isEmpty else { throw AdminConfirmation.required(AdminConfirmation.passwordNeededMessage) }
            guard try await hasher.verify(password, created: actor.passwordHash) else {
                throw AdminConfirmation.required(AccountValidation.wrongCurrentPasswordMessage)
            }
        }
    }
}
