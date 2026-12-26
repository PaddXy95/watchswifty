import Vapor

/// Web download of the user's own data (spec `2026-12-25-data-export-design.md` §2).
struct DataExportController {
    /// Registers the download route.
    /// - Parameter protected: The route group that requires a logged-in user.
    func register(on protected: any RoutesBuilder) {
        protected.get("export", use: download)
    }

    /// Serves `GET /export`: the logged-in user's data as a JSON file to save; never cached.
    /// - Parameter req: The request.
    /// - Returns: The file as an attachment named after the day of the export.
    /// - Throws: An authentication error without a logged-in user, or database errors.
    func download(req: Request) async throws -> Response {
        let file = try await req.dataExport.export(userID: try req.userID)
        let headers: HTTPHeaders = [
            "Content-Type": "application/json; charset=utf-8",
            "Content-Disposition": #"attachment; filename="watchswifty-export-\#(file.exportedOn).json""#,
            "Cache-Control": "no-store",
        ]
        return Response(status: .ok, headers: headers, body: .init(data: try file.encoded()))
    }
}
