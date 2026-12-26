import Foundation

/// Fails with a localized hint instead of an SQLite crash when the database folder is not writable
/// (typically a bind mount owned by another user).
/// - Parameter databasePath: The SQLite file path (`:memory:` is skipped).
/// - Throws: `ConfigError.invalid` when the folder of the database file is not writable.
func checkDataDirectory(databasePath: String) throws {
    guard databasePath != ":memory:" else { return }
    let directory = URL(fileURLWithPath: databasePath).deletingLastPathComponent().path
    guard !FileManager.default.isWritableFile(atPath: directory) else { return }
    throw ConfigError.invalid(
        loc("Kein Schreibzugriff auf \(directory) (App läuft als UID \(getuid())). Den Datenordner auf dem Server dem "
                + "App-Benutzer geben, z. B. `sudo chown -R \(getuid()):\(getgid()) <ordner>`, oder ein Docker-Volume verwenden.",
            "No write access to \(directory) (the app runs as UID \(getuid())). Give the data folder on the server to the app user, "
                + "e.g. `sudo chown -R \(getuid()):\(getgid()) <folder>`, or use a Docker volume.")
    )
}
