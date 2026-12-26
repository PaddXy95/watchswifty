import Elementary
import Vapor

/// Turns every error into localized HTML: a flash message (retargeted to `#flash`) for htmx
/// requests, a small error page otherwise. Replaces Vapor's JSON ErrorMiddleware.
struct HTMLErrorMiddleware: AsyncMiddleware {
    /// Passes the request on and turns a thrown error into a response.
    ///
    /// App API requests (`/api/v1/…`) get the JSON `APIError` body instead of HTML. For web requests the error is mapped by
    /// `describe(_:path:)`; 5xx errors are logged as errors, everything else at debug level. htmx requests get a flash
    /// message retargeted to `#flash`, all others an `ErrorPage` with the error's status.
    /// - Parameters:
    ///   - request: The incoming request.
    ///   - next: The rest of the responder chain.
    /// - Returns: The response of `next`, or the error response.
    /// - Throws: Only when encoding the error response fails.
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        do {
            return try await next.respond(to: request)
        } catch {
            if request.isAPIRequest {
                let apiError = APIError.from(error, path: request.url.path)
                if apiError.status.code >= 500 {
                    request.logger.error("\(request.method) \(request.url.path) → \(apiError.status.code): \(APIErrorMiddleware.logDescription(of: error))")
                }
                return apiError.response()
            }
            let (status, message) = Self.describe(error, path: request.url.path)
            if status.code >= 500 {
                request.logger.error("\(request.method) \(request.url.path) → \(status.code): \(String(reflecting: error))")
            } else {
                request.logger.debug("\(request.method) \(request.url.path) → \(status.code): \(message)")
            }
            if request.isHTMX {
                return try await flashError(message, status: status).encodeResponse(for: request)
            }
            return try await HTMLResponse(status: status, ErrorPage(status: status, message: message)).encodeResponse(for: request)
        }
    }

    /// Maps an error to an HTTP status and a localized message for the user.
    ///
    /// Known app errors (`APIError`, `TrackingError`, `TMDBError`) get their own messages; other `AbortError`s keep a custom
    /// reason, an `OriginError` adds a hint about `PUBLIC_ORIGIN`, and anything unknown becomes
    /// a 500 „Interner Fehler.“ (internal error).
    /// - Parameters:
    ///   - error: The thrown error.
    ///   - path: The request path; a 413 under `/import` gets a hint about the expected Netflix file.
    /// - Returns: The status and the message to show.
    static func describe(_ error: any Error, path: String) -> (HTTPStatus, String) {
        switch error {
        case let error as APIError:
            return (error.status, error.message)
        case let error as TrackingError:
            switch error {
            case .notFound: return (.notFound, loc("Nicht gefunden.", "Not found."))
            case .futureDate: return (.unprocessableEntity, loc("Datum liegt in der Zukunft.", "The date is in the future."))
            case .invalidDate: return (.unprocessableEntity, loc("Ungültiges Datum.", "Invalid date."))
            case .notAired: return (.unprocessableEntity, loc("Folge ist noch nicht erschienen.", "The episode has not aired yet."))
            case .invalidRating: return (.unprocessableEntity, loc("Bewertung muss zwischen 1 und 10 liegen.", "The rating must be between 1 and 10."))
            case .commentTooLong: return (.unprocessableEntity, loc("Kommentar darf höchstens 2.000 Zeichen haben.", "A comment can have 2,000 characters at most."))
            }
        case let error as TMDBError:
            switch error {
            case .notFound: return (.notFound, loc("Bei TMDB nicht gefunden.", "Not found on TMDB."))
            case .missingToken: return (.unprocessableEntity, error.description)
            case .unauthorized: return (.unprocessableEntity, loc("TMDB hat deinen Token abgelehnt – bitte unter Konto erneuern.",
                                                                   "TMDB rejected your token – please renew it under Account."))
            // 503, not 502: proxies like Cloudflare replace a 502 with their own page and hide this message.
            default: return (.serviceUnavailable, loc("TMDB nicht erreichbar: \(error)", "Cannot reach TMDB: \(error)"))
            }
        case let error as OriginError:
            let base = switch error {
            case .foreign: loc("Anfrage abgelehnt: Herkunft passt nicht zur Adresse.", "Request rejected: its origin does not match the address.")
            case .missing: loc("Anfrage abgelehnt: Herkunft fehlt.", "Request rejected: its origin is missing.")
            }
            return (.forbidden, base + loc(
                " Läuft WatchSwifty hinter einem Reverse-Proxy? Dann PUBLIC_ORIGIN setzen (siehe docs/installation.md, „Reverse proxy“).",
                " Is WatchSwifty behind a reverse proxy? Then set PUBLIC_ORIGIN (see docs/installation.md, “Reverse proxy”)."))
        case let abort as any AbortError:
            let status = abort.status
            let custom = abort.reason != status.reasonPhrase ? abort.reason : nil
            switch status.code {
            case 404: return (status, custom ?? loc("Nicht gefunden.", "Not found."))
            case 403: return (status, custom ?? loc("Kein Zugriff.", "No access."))
            case 413 where path.hasPrefix("/import/standard"):
                return (status, loc("Die Datei ist zu groß (Export höchstens 20 MB, CSV höchstens 5 MB).",
                                    "The file is too large (export 20 MB at most, CSV 5 MB at most)."))
            case 413 where path.hasPrefix("/import"):
                return (status, loc(
                    "Die Datei ist zu groß (höchstens 10 MB). Bitte die Datei NetflixViewingHistory.csv aus „Wiedergabeaktivität“ hochladen.",
                    "The file is too large (10 MB at most). Please upload the file NetflixViewingHistory.csv from “Viewing activity”."))
            case 413: return (status, loc("Die Anfrage ist zu groß.", "The request is too large."))
            case 400..<500: return (status, custom ?? loc("Ungültige Anfrage.", "Invalid request."))
            default: return (status, custom ?? loc("Interner Fehler.", "Internal error."))
            }
        default:
            return (.internalServerError, loc("Interner Fehler.", "Internal error."))
        }
    }
}

/// Small stand-alone error page (no navigation) with the status code, the message and a link to the start page.
///
/// Rendered by `HTMLErrorMiddleware` for web requests that are not htmx requests.
struct ErrorPage: HTML {
    let status: HTTPStatus
    /// Localized message shown as an alert.
    let message: String

    var body: some HTML {
        let heading = loc("Fehler \(status.code)", "Error \(status.code)")
        PageLayout(title: heading, nav: nil) {
            h1 { heading }
            p(.class("error"), .custom(name: "role", value: "alert")) { message }
            p { a(.href("/")) { loc("Zur Startseite", "Go to the start page") } }
        }
    }
}
