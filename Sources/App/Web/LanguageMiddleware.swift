import Fluent
import Vapor

/// Answers a request in the server's language (`AppConfig.language`).
///
/// Vapor's session middleware and session authenticators continue the chain from a future, where task-local values are
/// lost. So this runs first of all, again right after the sessions, and behind every session authenticator (`sessioned`).
struct LanguageMiddleware: AsyncMiddleware {
    /// Passes the request on with the app's language as the current one.
    /// - Parameters:
    ///   - request: The incoming request.
    ///   - next: The rest of the responder chain.
    /// - Returns: The downstream response.
    /// - Throws: Whatever the downstream responder throws.
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        try await AppLanguage.$override.withValue(request.application.appConfig.language) {
            try await next.respond(to: request)
        }
    }
}

extension RoutesBuilder {
    /// Routes that know the logged-in user. Always use this instead of `User.sessionAuthenticator()`, which loses the
    /// request's language.
    var sessioned: any RoutesBuilder {
        grouped(User.sessionAuthenticator(), LanguageMiddleware())
    }
}
