import Fluent
import Vapor

/// Creates the first admin from ADMIN_USERNAME / ADMIN_PASSWORD while no user exists (not without password login);
/// logs where the switch-over to OIDC stands.
///
/// With OIDC configured and password login off, the environment admin is never created; the first sign-in through
/// the provider becomes admin instead. The password must have at least 8 characters, otherwise only a warning is logged.
/// - Parameters:
///   - config: The app configuration with `ADMIN_USERNAME` / `ADMIN_PASSWORD`.
///   - login: The login setup in effect.
///   - db: The database.
///   - logger: Receives the notices and warnings.
///   - hasher: Hashes the admin password.
/// - Throws: Database or hashing errors.
func bootstrapAdmin(config: AppConfig, login: LoginSettings, db: any Database, logger: Logger, hasher: any PasswordHasher) async throws {
    if let oidc = login.oidc {
        let readiness = try await OIDCLoginService.readiness(db: db, oidc: oidc)
        if !login.passwordLogin, config.adminPassword != nil, readiness.total == 0 {
            logger.notice(.loc("ADMIN_USERNAME/ADMIN_PASSWORD werden ignoriert, weil der Passwort-Login unter Admin → System abgeschaltet ist.",
                              "ADMIN_USERNAME/ADMIN_PASSWORD are ignored because password sign-in is turned off under Admin → System."))
        }
        let creates = login.passwordLogin && readiness.total == 0 && config.adminUsername != nil && config.adminPassword != nil
        if !creates {
            for warning in startupWarnings(login: login, readiness: readiness) { logger.warning("\(warning)") }
        }
        guard login.passwordLogin else { return }
    }
    guard try await User.query(on: db).count() == 0 else { return }
    guard let username = config.adminUsername, let password = config.adminPassword else {
        if login.oidc == nil { logger.warning(.loc("Kein Benutzer vorhanden – ADMIN_USERNAME und ADMIN_PASSWORD setzen.",
                                                  "No user exists – set ADMIN_USERNAME and ADMIN_PASSWORD.")) }
        return
    }
    guard password.count >= 8 else {
        logger.warning(.loc("ADMIN_PASSWORD muss mindestens 8 Zeichen haben – kein Admin angelegt.", "ADMIN_PASSWORD must have at least 8 characters – no admin created."))
        return
    }
    let admin = User(username: User.normalize(username), passwordHash: try hasher.hash(password), isAdmin: true)
    admin.watchRegion = config.defaultRegion
    try await admin.save(on: db)
    logger.info(.loc("Admin \(admin.username) angelegt.", "Admin \(admin.username) created."))
}

/// Startup hints while OIDC is configured (spec „Passwort-Login abgeschaltet“).
/// - Parameters:
///   - login: The login setup in effect.
///   - readiness: How many accounts (and whether an admin) are linked with the provider.
/// - Returns: Localized warnings for the log; empty without OIDC, or when nothing needs attention.
func startupWarnings(login: LoginSettings, readiness: OIDCReadiness) -> [String] {
    guard let oidc = login.oidc else { return [] }
    if readiness.total == 0 { return [loc("Kein Benutzer vorhanden – der erste Login über \(oidc.displayName) wird Admin.",
                                          "No user exists – the first sign-in with \(oidc.displayName) becomes admin.")] }
    guard !login.passwordLogin else { return [] }
    var warnings: [String] = []
    if !readiness.adminLinked {
        warnings.append(loc("Kein Admin ist mit \(oidc.displayName) verknüpft – mit `link-oidc <admin>` einen Verknüpfungslink erzeugen.",
                            "No admin is linked with \(oidc.displayName) – create an SSO link with `link-oidc <admin>`."))
    }
    let unlinked = readiness.total - readiness.linked
    if unlinked > 0 {
        warnings.append(loc("\(unlinked) Konten sind noch nicht mit \(oidc.displayName) verknüpft (Verknüpfungslink auf der Benutzer-Seite).",
                            "\(countLabel(unlinked, "account is", "accounts are")) not linked with \(oidc.displayName) yet (SSO link on the Users page)."))
    }
    return warnings
}
