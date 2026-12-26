import Foundation

/// The part of a verified ID token WatchSwifty uses.
struct OIDCIdentity: Codable, Sendable, Equatable {
    var issuer: String
    var subject: String
    var preferredUsername: String?
    var email: String?
    var name: String?
}

/// Why an OIDC sign-in failed. `logReason` is for the log only and never contains a code or token.
enum OIDCError: Error, Equatable {
    /// The provider could not be reached (network error, timeout or HTTP 5xx).
    case unreachable
    /// The provider answered the authorization request with `access_denied`.
    case denied
    /// The sign-in failed a check (provider error, token exchange, ID token validation).
    case failed(logReason: String)
    /// The provider signs ID tokens with HS* (Authentik without signing key) – rejected.
    case symmetricSigning
    /// The provider setup does not fit (discovery, issuer, endpoints, keys or signing algorithms).
    case misconfigured(logReason: String)
    /// The token names a key the current JWKS does not contain (the provider may have rotated keys).
    case unknownKey(kid: String?)

    /// Message for the login page (spec „Fehlerfälle“); `name` is the SSO display name.
    /// - Parameter name: The SSO display name.
    /// - Returns: The localized message.
    func message(name: String) -> String {
        switch self {
        case .unreachable: loc("\(name) ist gerade nicht erreichbar.", "\(name) cannot be reached right now.")
        case .denied: loc("\(name) hat die Anmeldung abgelehnt.", "\(name) rejected the sign-in.")
        case .failed, .symmetricSigning, .misconfigured, .unknownKey: loc("Anmeldung über \(name) fehlgeschlagen.", "Sign-in with \(name) failed.")
        }
    }

    /// Text for admins (System page, API): the cause, never a code or token.
    /// - Parameter name: The SSO display name.
    /// - Returns: The localized description.
    func adminDescription(name: String) -> String {
        switch self {
        case .unreachable: loc("\(name) ist nicht erreichbar.", "Cannot reach \(name).")
        case .denied: loc("\(name) hat abgelehnt.", "\(name) rejected the request.")
        default: logDescription
        }
    }

    /// Text for the log.
    var logDescription: String {
        switch self {
        case .unreachable: loc("Provider nicht erreichbar", "Provider not reachable")
        case .denied: loc("Provider hat abgelehnt", "Provider rejected the request")
        case .failed(let reason): reason
        case .symmetricSigning:
            loc("Der Provider signiert ID-Tokens symmetrisch (HS*) – beim Provider einen asymmetrischen Signaturschlüssel einstellen (Authentik: beim Provider einen Signing Key wählen).",
                "The provider signs ID tokens symmetrically (HS*) – set an asymmetric signing key at the provider (Authentik: choose a signing key in the provider).")
        case .misconfigured(let reason): reason
        case .unknownKey(let kid): loc("Unbekannter Schlüssel im ID-Token (kid \(kid ?? "–"))", "Unknown key in the ID token (kid \(kid ?? "–"))")
        }
    }
}
