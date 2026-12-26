import Foundation

/// Words that only appear in German text: function words plus the nouns and verbs of the UI.
let germanWords: Set<String> = [
    "der", "die", "das", "den", "dem", "und", "oder", "nicht", "ist", "sind", "ein", "eine", "einen", "mit", "für", "wird", "werden",
    "noch", "kein", "keine", "keinen", "bitte", "von", "vom", "zu", "zum", "zur", "im", "auf", "aus", "bei", "beim", "ohne", "nie",
    "alle", "neu", "nur", "schon", "hier", "dein", "deine", "deinen", "wurde", "wurden", "kann", "bis", "ab", "seit", "nach",
    "konto", "suche", "suchen", "folge", "folgen", "staffel", "staffeln", "serie", "serien", "film", "filme", "filmen", "dienst",
    "dienste", "speichern", "gespeichert", "entfernen", "entfernt", "anmelden", "abmelden", "anmeldung", "fehler", "verlauf",
    "bibliothek", "statistik", "benutzer", "benutzername", "passwort", "datum", "jahr", "jahre", "stand", "land", "uhr", "tag",
    "tage", "tagen", "heute", "morgen", "gestern", "gerät", "geräte", "weiter", "weiterschauen", "zurück", "titel", "einstellungen",
    "abbrechen", "laden", "herkunft", "bewertung", "kommentar", "anzeigen", "löschen", "gesehen", "erscheint", "std", "min.",
    "januar", "februar", "märz", "mai", "juni", "juli", "oktober", "dezember", "montag", "dienstag", "mittwoch", "donnerstag",
    "freitag", "samstag", "sonntag", "gestartet", "fehlgeschlagen", "ungültig", "unbekannt", "datei", "zeile", "zeilen", "hinweis",
    "adresse", "verbindung", "einladung", "nachricht", "benachrichtigungen", "verschickt", "gesendet", "weitere", "mehr",
    "du", "dich", "dir", "ihr", "ihre", "wie", "wenn", "dann", "als", "um", "es", "er", "sie", "wir", "ich", "auch", "aber", "sich",
    "durch", "unter", "vor", "wieder", "dort", "jetzt", "ja", "nein", "jede", "jeder", "jedes", "diese", "dieser", "dieses", "vollständig",
]

/// German words in a text, case-insensitive, whole words only (digits belong to a word, so IDs do not match), plus words with umlauts, „ß“ or „ quotes.
/// - Parameter text: Any text.
/// - Returns: The findings in order; empty for English text.
func germanWords(in text: String) -> [String] {
    text.split { !($0.isLetter || $0.isNumber || $0 == "„" || $0 == ".") }.map(String.init).filter { word in
        let bare = word.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return bare.contains { "äöüßÄÖÜ„".contains($0) } || germanWords.contains(bare.lowercased())
    }
}

/// What a reader of the page meets: the text without tags, plus the attributes that are shown or read out.
/// - Parameter html: A page or fragment.
/// - Returns: The texts, separated by spaces.
func readableText(of html: String) -> String {
    let attributes = html.matches(of: /\s(?:title|placeholder|aria-label|alt|value|hx-confirm|label|content)="([^"]*)"/).map { String($0.1) }
    let text = html.replacing(/<script[\s\S]*?<\/script>|<style[\s\S]*?<\/style>/, with: " ").replacing(/<[^>]*>/, with: " ")
    return ([text] + attributes).joined(separator: " ")
}

/// Finds string literals with German text outside `loc(…)` and `.loc(…)` in Swift source; comments are skipped.
///
/// A small scanner instead of a regular expression: it knows line and nested block comments, raw and multi-line literals
/// and interpolations (scanned as code of their own, so a nested literal is found too).
/// - Parameter source: Swift source code.
/// - Returns: The text of each finding, interpolations replaced by `\()`.
func germanLiterals(in source: String) -> [String] {
    var scanner = LiteralScanner(source: source)
    scanner.scanCode(inLoc: false, untilParenthesis: false)
    return scanner.literals.filter { !germanWords(in: $0).isEmpty }
}

/// All string literals outside `loc(…)`; see `germanLiterals(in:)`.
struct LiteralScanner {
    private let chars: [Character]
    private var i = 0
    private(set) var literals: [String] = []

    init(source: String) { chars = Array(source) }

    private func at(_ offset: Int) -> Character? { i + offset < chars.count ? chars[i + offset] : nil }

    private func starts(with text: String) -> Bool {
        text.enumerated().allSatisfy { at($0.offset) == $0.element }
    }

    /// Scans code up to the end or, inside an interpolation or call, up to the matching `)`.
    mutating func scanCode(inLoc: Bool, untilParenthesis: Bool) {
        var depth = 0
        while let c = at(0) {
            if starts(with: "//") {
                while let next = at(0), !next.isNewline { i += 1 }
            } else if starts(with: "/*") {
                skipBlockComment()
            } else if starts(with: "#/") {
                i += 2
                while at(0) != nil, !starts(with: "/#") { i += 1 }
                i += 2
            } else if c == "\"" || (c == "#" && isRawLiteral) {
                scanLiteral(inLoc: inLoc)
            } else if starts(with: "loc("), i == 0 || !(chars[i - 1].isLetter || chars[i - 1].isNumber || chars[i - 1] == "_") {
                i += 4
                scanCode(inLoc: true, untilParenthesis: true)
            } else {
                if c == "(" { depth += 1 }
                if c == ")" {
                    if depth == 0, untilParenthesis { i += 1; return }
                    depth -= 1
                }
                i += 1
            }
        }
    }

    private var isRawLiteral: Bool {
        var offset = 0
        while at(offset) == "#" { offset += 1 }
        return at(offset) == "\""
    }

    private mutating func skipBlockComment() {
        var depth = 0
        repeat {
            if starts(with: "/*") { depth += 1; i += 2 } else if starts(with: "*/") { depth -= 1; i += 2 } else { i += 1 }
        } while depth > 0 && i < chars.count
    }

    private mutating func scanLiteral(inLoc: Bool) {
        var hashes = ""
        while at(0) == "#" { hashes += "#"; i += 1 }
        let quote = starts(with: "\"\"\"") ? "\"\"\"" : "\""
        i += quote.count
        let end = quote + hashes, escape = "\\" + hashes
        var text = ""
        while let c = at(0), !starts(with: end) {
            if starts(with: escape + "(") {
                i += escape.count + 1
                scanCode(inLoc: inLoc, untilParenthesis: true)
                text += "\\()"
            } else if starts(with: escape), let next = at(escape.count) {
                text += "n\n\r\nt".contains(next) ? " " : String(next)
                i += escape.count + 1
            } else {
                text.append(c)
                i += 1
            }
        }
        i += end.count
        if !inLoc { literals.append(text) }
    }
}

/// `Sources/App`, found from this file.
let appSourcesFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/App")

/// The Swift files under `Sources/App` as (path relative to it, source).
func appSources() throws -> [(path: String, source: String)] {
    let prefix = appSourcesFolder.path + "/"
    let files = FileManager.default.enumerator(at: appSourcesFolder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    return try files.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }.map {
        (String($0.path.dropFirst(prefix.count)), try String(contentsOf: $0, encoding: .utf8))
    }
}
