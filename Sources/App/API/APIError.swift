import Foundation
import HTTPTypes
import OpenAPIRuntime
import Vapor

/// Error of the App API, rendered as `{"code": …, "message": …}` (schema `Error`). Messages are the web UI's texts.
struct APIError: Error, Sendable, Equatable {
    let status: HTTPStatus
    let code: String
    let message: String

    static var unauthorized: APIError {
        APIError(status: .unauthorized, code: "unauthorized",
                 message: loc("Nicht angemeldet – bitte die App neu verbinden.", "Not signed in – please connect the app again."))
    }
    static var tokenExpired: APIError {
        APIError(status: .unauthorized, code: "tokenExpired",
                 message: loc("Die Anmeldung ist abgelaufen – bitte die App neu verbinden.", "The sign-in has expired – please connect the app again."))
    }
    static var forbidden: APIError { APIError(status: .forbidden, code: "forbidden", message: loc("Kein Zugriff.", "No access.")) }
    static var notFound: APIError { APIError(status: .notFound, code: "notFound", message: loc("Nicht gefunden.", "Not found.")) }
    static var invalidGrant: APIError {
        APIError(status: .badRequest, code: "invalidGrant",
                 message: loc("Der Anmeldecode ist ungültig oder abgelaufen.", "The sign-in code is invalid or has expired."))
    }
    static var selfAction: APIError {
        APIError(status: .unprocessableEntity, code: "selfAction",
                 message: loc("Das geht nicht für das eigene Konto.", "This does not work for your own account."))
    }
    static var noPassword: APIError {
        APIError(status: .conflict, code: "noPassword",
                 message: loc("Dieses Konto hat kein Passwort.", "This account has no password."))
    }
    static var payloadTooLarge: APIError {
        APIError(status: .payloadTooLarge, code: "payloadTooLarge",
                 message: loc("Die Datei ist zu groß.", "The file is too large."))
    }

    /// 422 `mailNotConfigured`: no mail server is set up.
    /// - Parameter message: The localized message.
    /// - Returns: The error.
    static func mailNotConfigured(_ message: String = MailError.notConfigured.message) -> APIError {
        APIError(status: .unprocessableEntity, code: "mailNotConfigured", message: message)
    }

    /// 503, never 502/504: proxies like Cloudflare replace those with their own page and hide the message.
    /// - Parameter message: The localized reason.
    /// - Returns: The error (`mailFailed`).
    static func mailFailed(_ message: String) -> APIError {
        APIError(status: .serviceUnavailable, code: "mailFailed", message: message)
    }

    /// 422 `notificationsNotConfigured`: no notification channel is set up.
    /// - Parameter message: The localized message.
    /// - Returns: The error.
    static func notificationsNotConfigured(_ message: String = NotifyError.notConfigured.message) -> APIError {
        APIError(status: .unprocessableEntity, code: "notificationsNotConfigured", message: message)
    }

    /// 503 like `mailFailed`.
    /// - Parameter message: The localized reason.
    /// - Returns: The error (`notifyFailed`).
    static func notifyFailed(_ message: String) -> APIError {
        APIError(status: .serviceUnavailable, code: "notifyFailed", message: message)
    }

    /// `PASSWORD_LOGIN=false`: passwords can be neither used nor set.
    /// - Parameter message: The localized message.
    /// - Returns: The error (409 `passwordLoginDisabled`).
    static func passwordLoginDisabled(_ message: String = loc("Der Passwort-Login ist abgeschaltet.", "Password sign-in is off.")) -> APIError {
        APIError(status: .conflict, code: "passwordLoginDisabled", message: message)
    }

    /// The account's address comes from the OIDC provider (linked account without password).
    /// - Parameter name: The provider's display name.
    /// - Returns: The error (409 `emailFromProvider`).
    static func emailFromProvider(name: String) -> APIError {
        APIError(status: .conflict, code: "emailFromProvider",
                 message: loc("Die Adresse kommt von \(name) – bitte dort ändern.", "The address comes from \(name) – please change it there."))
    }

    /// 422 `validation` with a localized message for the user.
    /// - Parameter message: The message.
    /// - Returns: The error.
    static func validation(_ message: String) -> APIError {
        APIError(status: .unprocessableEntity, code: "validation", message: message)
    }

    /// Maps any error thrown while answering an API request; reuses the web UI's messages.
    /// - Parameters:
    ///   - error: The thrown error.
    ///   - path: The request path (passed to `HTMLErrorMiddleware.describe`).
    /// - Returns: The matching API error.
    static func from(_ error: any Error, path: String = "") -> APIError {
        switch error {
        case let error as APIError:
            return error
        case let error as MailError:
            return error.code == .notConfigured ? .mailNotConfigured() : .mailFailed(error.message)
        case let error as NotifyError:
            return error.code == .notConfigured ? .notificationsNotConfigured() : .notifyFailed(error.message)
        case let error as WebhookError:
            return .notifyFailed(error.message)
        case let error as ServerError:
            let inner = from(error.underlyingError, path: path)
            // Request problems found by the generated code (content type, missing body, Accept) keep their 4xx status.
            guard inner.status.code >= 500, (400..<500).contains(error.httpStatus.code) else { return inner }
            let status = HTTPStatus(statusCode: error.httpStatus.code)
            let code: String = switch status.code {
            case 406: "notAcceptable"
            case 413: "payloadTooLarge"
            case 415: "unsupportedMediaType"
            default: "validation"
            }
            return APIError(status: status, code: code, message: loc("Ungültige Anfrage: \(error.underlyingError.localizedDescription)",
                                                                     "Invalid request: \(error.underlyingError.localizedDescription)"))
        case TMDBError.missingToken:
            return APIError(status: .unprocessableEntity, code: "missingTMDBToken", message: TMDBError.missingToken.description)
        case TMDBError.notFound:
            return APIError(status: .notFound, code: "notFound", message: loc("Bei TMDB nicht gefunden.", "Not found on TMDB."))
        case let error as TMDBError:
            let (_, message) = HTMLErrorMiddleware.describe(error, path: path)
            return APIError(status: .serviceUnavailable, code: "tmdbUnavailable", message: message)
        default:
            let (status, message) = HTMLErrorMiddleware.describe(error, path: path)
            let code: String
            switch status.code {
            case 401: code = "unauthorized"
            case 403: code = "forbidden"
            case 404: code = "notFound"
            case 405: code = "methodNotAllowed"
            case 413: code = "payloadTooLarge"
            case 400..<500: code = "validation"
            default: code = "internal"
            }
            return APIError(status: status, code: code, message: message)
        }
    }

    /// JSON response for this error (401 also announces the bearer scheme).
    /// - Returns: The response with status, JSON body and, for 401, `WWW-Authenticate: Bearer`.
    func response() -> Response {
        let response = Response(status: status)
        try? response.content.encode(["code": code, "message": message], as: .json)
        if status == .unauthorized { response.headers.replaceOrAdd(name: .wwwAuthenticate, value: "Bearer") }
        return response
    }
}

extension Request {
    /// The App API answers under `/api/v1`; errors there are JSON, not HTML.
    var isAPIRequest: Bool { url.path.hasPrefix("/api/v1/") || url.path == "/api/v1" }
}
