import Foundation
import NIOCore
import NIOSSL
import SwiftySMTPClient

/// A failed send, with a localized message for admins (addresses masked, never credentials).
struct MailError: Error, Equatable, Sendable {
    /// Localized error text for admins.
    let message: String
    /// What went wrong, for decisions; the text is only for people.
    let code: Code

    /// The cases callers tell apart.
    enum Code: Sendable { case notConfigured, timeout, failed }

    /// - Parameters:
    ///   - message: The localized text.
    ///   - code: The case; `.failed` unless a caller has to tell it apart.
    init(message: String, code: Code = .failed) {
        self.message = message
        self.code = code
    }

    /// Mail is not set up (no stored settings).
    static var notConfigured: MailError { MailError(message: loc("Der Mail-Versand ist nicht eingerichtet.", "Mail is not set up."), code: .notConfigured) }
    /// The mail server did not answer within the deadline.
    static var timeout: MailError { MailError(message: loc("Der Mailserver hat nicht rechtzeitig geantwortet.",
                                                           "The mail server did not answer in time."), code: .timeout) }

    /// The configured CA file cannot be read or contains no certificates.
    /// - Parameter path: The CA file path.
    /// - Returns: The error.
    static func caFileUnreadable(_ path: String) -> MailError {
        MailError(message: loc("CA-Datei \(path) nicht lesbar.", "CA file \(path) is not readable."))
    }

    /// Translates an SMTP client error into a localized message with all addresses masked.
    /// - Parameter error: The SwiftySMTPClient error.
    /// - Returns: The error.
    static func smtp(_ error: SMTPClientError) -> MailError {
        let message: String
        switch error {
        case .connectFailed(let detail):
            message = loc("Mailserver nicht erreichbar (\(detail)).", "Cannot reach the mail server (\(detail)).")
        case .tlsFailed(let detail):
            message = loc("TLS-Verbindung fehlgeschlagen – Zertifikat prüfen (CA-Datei, Servername): \(detail)",
                          "TLS connection failed – check the certificate (CA file, server name): \(detail)")
        case .timeout:
            return .timeout
        case .connectionClosed(let stage):
            message = loc("Der Mailserver hat die Verbindung beendet (\(stage.rawValue)).", "The mail server closed the connection (\(stage.rawValue)).")
        case .malformedReply:
            message = loc("Unerwartete Antwort vom Mailserver.", "Unexpected answer from the mail server.")
        case .rejected(.auth, let reply):
            message = loc("Anmeldung am Mailserver abgelehnt (\(reply.code)) – Benutzer und Passwort prüfen.",
                          "The mail server rejected the sign-in (\(reply.code)) – check user and password.")
        case .rejected(.rcptTo, let reply):
            message = loc("Empfänger abgelehnt (\(reply.code)): \(reply.text)", "Recipient rejected (\(reply.code)): \(reply.text)")
        case .rejected(.mailFrom, let reply):
            message = loc("Absender abgelehnt (\(reply.code)): \(reply.text)", "Sender rejected (\(reply.code)): \(reply.text)")
        case .rejected(_, let reply):
            message = loc("Der Mailserver hat abgelehnt (\(reply.code)): \(reply.text)", "The mail server rejected the mail (\(reply.code)): \(reply.text)")
        case .startTLSNotOffered:
            message = loc("Der Mailserver bietet kein STARTTLS an – Verschlüsselung prüfen.", "The mail server does not offer STARTTLS – check the encryption.")
        case .authNotOffered:
            message = loc("Der Mailserver bietet keine Anmeldung an – Benutzer leer lassen oder Verschlüsselung prüfen.",
                          "The mail server does not offer sign-in – leave the user empty or check the encryption.")
        case .eightBitNotSupported:
            message = loc("Der Mailserver nimmt die Nachricht nicht an (8BITMIME fehlt).", "The mail server does not accept the message (8BITMIME missing).")
        case .messageTooLarge:
            message = loc("Die Nachricht ist für den Mailserver zu groß.", "The message is too large for the mail server.")
        // Neither text repeats the rejected value: it could be an address or an AUTH line with credentials.
        case .invalidAddress:
            message = loc("Ungültige Mail-Adresse (Zeilenumbruch, Leerzeichen, < oder > oder Nicht-ASCII-Zeichen) – nichts gesendet.",
                          "Invalid mail address (line break, space, < or > or non-ASCII characters) – nothing sent.")
        case .invalidCommand(let stage):
            message = loc("Ein SMTP-Befehl enthielte einen Zeilenumbruch (\(stage.rawValue)) – Benutzer und Adressen prüfen; nichts gesendet.",
                          "An SMTP command would contain a line break (\(stage.rawValue)) – check user and addresses; nothing sent.")
        }
        return MailError(message: EmailAddress.maskAll(in: message))
    }
}

/// Hands a finished message to an SMTP server.
protocol MailSender: Sendable {
    /// Sends one finished message to one recipient.
    ///
    /// Throws `MailError`.
    /// - Parameters:
    ///   - message: The rendered RFC 5322 message.
    ///   - from: Envelope sender address.
    ///   - to: Envelope recipient address.
    ///   - settings: SMTP server, encryption, credentials and CA file.
    func send(_ message: Data, from: String, to: String, settings: MailSettings) async throws
}

/// Sends through SwiftySMTPClient, one connection per mail. The CA file is read on every send, so a renewed relay CA
/// is picked up at once.
struct LiveMailSender: MailSender {
    /// Sends one message over a new SMTP connection (10 s connect, 30 s reply timeout).
    /// - Parameters:
    ///   - message: The rendered RFC 5322 message.
    ///   - from: Envelope sender address.
    ///   - to: Envelope recipient address.
    ///   - settings: SMTP server, encryption, credentials and CA file.
    /// - Throws: `MailError.caFileUnreadable`, a `MailError` for invalid TLS settings, or `MailError.smtp(_:)`.
    func send(_ message: Data, from: String, to: String, settings: MailSettings) async throws {
        let configuration = SMTPClientConfiguration(
            host: settings.host, port: settings.port, encryption: SMTPEncryption(rawValue: settings.encryption.rawValue) ?? .starttls,
            credentials: credentials(settings), connectTimeout: .seconds(10), replyTimeout: .seconds(30),
            trustRoots: try trustRoots(settings.caFile))
        let client: SMTPClient
        do {
            client = try SMTPClient(configuration: configuration)
        } catch {
            throw MailError(message: loc("TLS-Einstellungen ungültig – CA-Datei prüfen.", "TLS settings invalid – check the CA file."))
        }
        do throws(SMTPClientError) {
            try await client.send(from: from, recipients: [to], message: message)
        } catch {
            throw MailError.smtp(error)
        }
    }

    /// SMTP login from the settings.
    /// - Parameter settings: The mail settings.
    /// - Returns: The credentials, or nil unless both user and password are set.
    private func credentials(_ settings: MailSettings) -> SMTPCredentials? {
        guard let username = settings.username, let password = settings.password else { return nil }
        return SMTPCredentials(username: username, password: password)
    }

    /// Trust roots for TLS: the system store, or the certificates from the CA file (read on every call).
    /// - Parameter caFile: Optional path of a PEM file.
    /// - Returns: The trust roots.
    /// - Throws: `MailError.caFileUnreadable` when the file cannot be read or holds no certificates.
    private func trustRoots(_ caFile: String?) throws -> NIOSSLTrustRoots {
        guard let path = caFile else { return .default }
        guard FileManager.default.isReadableFile(atPath: path),
              let certificates = try? NIOSSLCertificate.fromPEMFile(path), !certificates.isEmpty else {
            throw MailError.caFileUnreadable(path)
        }
        return .certificates(certificates)
    }
}
