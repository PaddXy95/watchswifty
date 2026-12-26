import AsyncHTTPClient
import Foundation
import NIOCore
import NIOHTTP1

/// A notification without recipient: KNot (or the mail path) decides where it goes.
struct NotificationMessage: Sendable, Equatable {
    /// Subject line (mail subject, KNot `subject`).
    var subject: String
    /// Plain-text body.
    var body: String
}

/// A failed webhook call, with a localized message (never contains the key).
struct WebhookError: Error, Equatable, Sendable {
    /// The localized reason shown to the user.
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

    /// No webhook address or key is set up.
    static var notConfigured: WebhookError { WebhookError(message: loc("Der Webhook ist nicht eingerichtet.", "The webhook is not set up."), code: .notConfigured) }
    /// The webhook did not answer within the deadline.
    static var timeout: WebhookError { WebhookError(message: loc("Der Webhook hat nicht rechtzeitig geantwortet.",
                                                                 "The webhook did not answer in time."), code: .timeout) }

    /// The webhook could not be reached.
    /// - Parameter detail: The underlying error's description.
    /// - Returns: The error.
    static func connect(_ detail: String) -> WebhookError {
        WebhookError(message: loc("Webhook nicht erreichbar (\(detail)).", "Cannot reach the webhook (\(detail))."))
    }

    /// KNot's answers (see its docs/usage.md) in words; redirects are errors because the client never follows them.
    /// - Parameter code: The HTTP status code of a non-2xx answer.
    /// - Returns: The error with a message explaining that status.
    static func status(_ code: Int) -> WebhookError {
        let message = switch code {
        case 400: loc("KNot hat die Nachricht abgelehnt (400).", "KNot rejected the message (400).")
        case 401: loc("KNot kennt den Webhook-Schlüssel nicht (401) – Schlüssel unter Konto prüfen.",
                      "KNot does not know the webhook key (401) – check the key under Account.")
        case 413: loc("Die Nachricht ist für KNot zu groß (413).", "The message is too large for KNot (413).")
        case 429: loc("Zu viele Nachrichten an dieses KNot-Ziel (429) – später erneut versuchen.", "Too many messages to this KNot target (429) – try again later.")
        case 502: loc("KNot konnte die Mail nicht zustellen (502) – Log von KNot prüfen.", "KNot could not deliver the mail (502) – check the KNot log.")
        case 300..<400: loc("Der Webhook leitet weiter (\(code)) – bitte die Adresse unter Admin → System prüfen.",
                            "The webhook redirects (\(code)) – please check the address under Admin → System.")
        default: loc("Der Webhook hat mit Status \(code) geantwortet.", "The webhook answered with status \(code).")
        }
        return WebhookError(message: message)
    }
}

/// Posts a notification to a webhook in KNot's format.
protocol WebhookSender: Sendable {
    /// Throws `WebhookError`.
    /// - Parameters:
    ///   - message: The notification.
    ///   - url: The webhook address.
    ///   - key: The user's KNot key, sent as `X-API-Key`.
    func send(_ message: NotificationMessage, url: String, key: String) async throws
}

/// `POST url` with `X-API-Key` and `{"subject","body"}`. KNot delivers synchronously and needs up to ~50 s when its
/// mail server is down, so the deadline is 60 s (a shorter one would report a delivered mail as failed and send it
/// twice). Redirects are not followed, so the key only ever goes to the address the admin entered.
struct LiveWebhookSender: WebhookSender {
    /// `User-Agent` header sent with each call.
    let userAgent: String
    /// Read timeout and overall deadline of a call.
    var deadline: TimeAmount = .seconds(60)
    /// Connection timeout.
    var connectTimeout: TimeAmount = .seconds(10)

    /// Posts the message with a fresh HTTP client that is shut down afterwards.
    /// - Parameters:
    ///   - message: The notification.
    ///   - url: The webhook address.
    ///   - key: The user's KNot key.
    /// - Throws: ``WebhookError`` (timeout, connection failure or non-2xx status).
    func send(_ message: NotificationMessage, url: String, key: String) async throws {
        var configuration = HTTPClient.Configuration()
        configuration.redirectConfiguration = .disallow
        configuration.timeout = .init(connect: connectTimeout, read: deadline)
        let client = HTTPClient(eventLoopGroup: HTTPClient.defaultEventLoopGroup, configuration: configuration)
        do {
            try await post(message, url: url, key: key, client: client)
        } catch {
            try? await client.shutdown()
            throw error
        }
        try? await client.shutdown()
    }

    /// Sends the request and maps transport failures and non-2xx answers to ``WebhookError``.
    /// - Parameters:
    ///   - message: The notification.
    ///   - url: The webhook address.
    ///   - key: The user's KNot key.
    ///   - client: The HTTP client to use.
    /// - Throws: ``WebhookError/timeout``, ``WebhookError/connect(_:)`` or ``WebhookError/status(_:)``.
    private func post(_ message: NotificationMessage, url: String, key: String, client: HTTPClient) async throws {
        var request = HTTPClientRequest(url: url)
        request.method = .POST
        request.headers.add(name: "X-API-Key", value: key)
        request.headers.add(name: "Content-Type", value: "application/json")
        request.headers.add(name: "User-Agent", value: userAgent)
        let body = try JSONEncoder().encode(["subject": message.subject, "body": message.body])
        request.body = .bytes(ByteBuffer(bytes: body))
        let response: HTTPClientResponse
        do {
            response = try await client.execute(request, timeout: deadline)
        } catch let error as HTTPClientError where [.deadlineExceeded, .readTimeout, .connectTimeout].contains(error) {
            throw WebhookError.timeout
        } catch {
            throw WebhookError.connect(String(describing: error))
        }
        _ = try? await response.body.collect(upTo: 64 * 1024)
        guard (200..<300).contains(Int(response.status.code)) else { throw WebhookError.status(Int(response.status.code)) }
    }
}
