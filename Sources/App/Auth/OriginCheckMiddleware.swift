import Foundation
import Vapor

/// A state-changing request that does not come from WatchSwifty's own pages; `HTMLErrorMiddleware` words the message.
enum OriginError: AbortError {
    /// The `Origin` header names another site.
    case foreign
    /// Neither an `Origin` header nor an htmx request.
    case missing

    /// Always 403.
    var status: HTTPResponseStatus { .forbidden }
}

/// CSRF protection for state-changing requests: the Origin must match the host the browser
/// talked to (Host / X-Forwarded-Host [+ X-Forwarded-Port]) or one of the configured
/// `PUBLIC_ORIGIN`s; without an Origin header only htmx requests are accepted.
struct OriginCheckMiddleware: AsyncMiddleware {
    let allowedOrigins: Set<String>

    /// Creates the middleware.
    /// - Parameter allowedOrigins: Additional accepted origins (`PUBLIC_ORIGIN`), normalized with `normalizeOrigin(_:)`.
    init(allowedOrigins: [String] = []) {
        self.allowedOrigins = Set(allowedOrigins.map(Self.normalizeOrigin))
    }

    /// Rejects state-changing web requests whose origin does not belong to WatchSwifty.
    ///
    /// GET, HEAD and App API (`/api/v1`) requests pass unchecked. An `Origin` header must match a configured origin,
    /// the canonical origin of the OIDC setup or the host the request reached; without one, only htmx requests are
    /// accepted.
    /// - Parameters:
    ///   - request: The incoming request.
    ///   - next: The rest of the responder chain.
    /// - Returns: The downstream response.
    /// - Throws: `OriginError` when the origin is foreign or missing; otherwise whatever the
    ///   downstream responder throws.
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        // The App API authenticates with bearer tokens only (no cookies), so cross-site requests cannot act as a user.
        guard request.method != .GET, request.method != .HEAD, !request.isAPIRequest else {
            return try await next.respond(to: request)
        }
        if let origin = request.headers.first(name: .origin) {
            let normalized = Self.normalizeOrigin(origin)
            let ssoOrigin = request.application.loginSettings.current.oidc?.canonicalOrigin
            guard allowedOrigins.contains(normalized) || normalized == ssoOrigin || Self.requestMatches(origin: origin, request) else {
                throw OriginError.foreign
            }
        } else if !request.isHTMX {
            throw OriginError.missing
        }
        return try await next.respond(to: request)
    }

    /// True when `origin` names the host the browser talked to (Host / X-Forwarded-Host [+ X-Forwarded-Port]);
    /// the scheme only decides the default port, so TLS-terminating proxies match too.
    /// - Parameters:
    ///   - origin: The origin to compare, e.g. the `Origin` header.
    ///   - request: The request whose host headers are compared.
    /// - Returns: `true` when host and effective port match; `false` for unparsable values.
    static func requestMatches(origin: String, _ request: Request) -> Bool {
        guard let url = URL(string: origin), let scheme = url.scheme?.lowercased(), let originHost = url.host?.lowercased() else {
            return false
        }
        let defaultPort = scheme == "https" ? 443 : 80
        let originAuthority = Self.authority(host: originHost, port: url.port, defaultPort: defaultPort)

        let forwardedHost = request.headers.first(name: "X-Forwarded-Host")?.split(separator: ",").first
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let rawHost = forwardedHost ?? request.headers.first(name: .host)?.lowercased()
        guard var host = rawHost, !host.isEmpty else { return false }
        if forwardedHost != nil, !host.contains(":"), let port = request.headers.first(name: "X-Forwarded-Port").flatMap({ Int($0) }) {
            host += ":\(port)"
        }
        // Compare without default ports on either side. A host made only of separators (":", ":8080") never matches.
        let parts = host.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard let name = parts.first, !name.isEmpty else { return false }
        let requestAuthority = Self.authority(host: String(name), port: parts.count > 1 ? Int(parts[1]) : nil, defaultPort: defaultPort)
        return originAuthority == requestAuthority
    }

    /// Joins host and port, leaving out the scheme's default port.
    /// - Parameters:
    ///   - host: The lowercased host name.
    ///   - port: The explicit port, if any.
    ///   - defaultPort: The scheme's default port (80 or 443).
    /// - Returns: `host` or `host:port`.
    private static func authority(host: String, port: Int?, defaultPort: Int) -> String {
        guard let port, port != defaultPort else { return host }
        return "\(host):\(port)"
    }

    /// `scheme://host[:port]`, lowercased, without trailing slash.
    /// - Parameter origin: An origin as sent by a browser or configured.
    /// - Returns: The value trimmed, lowercased and without trailing slashes.
    static func normalizeOrigin(_ origin: String) -> String {
        var value = origin.trimmingCharacters(in: .whitespaces).lowercased()
        while value.hasSuffix("/") { value.removeLast() }
        return value
    }
}
