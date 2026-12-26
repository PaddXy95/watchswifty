import Fluent
import Foundation
import OpenAPIRuntime
import Vapor
import WatchSwiftyAPI

extension APIHandler {
    /// Handles `GET /api/v1/export`: the user's tracking data in the versioned export format, the same bytes as the web
    /// download (`DataExportService.export`).
    /// - Parameter input: The generated operation input (no parameters).
    /// - Returns: `.ok` with the file.
    /// - Throws: `APIError.unauthorized` / `APIError.tokenExpired` without a valid bearer token, database errors.
    func exportData(_ input: Operations.exportData.Input) async throws -> Operations.exportData.Output {
        let user = try APIContext.requireUser()
        let file = try await APIContext.request().dataExport.export(userID: user.requireID())
        return .ok(.init(body: .binary(HTTPBody(try file.encoded()))))
    }
}
