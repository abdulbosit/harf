import Foundation

/// Loads the rules from ~/Library/Application Support/Harf/profiles.json.
final class ProfileStore {
    let url: URL
    private(set) var profiles: [Profile] = []
    private var loadedModificationDate: Date?

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = support.appendingPathComponent("Harf", isDirectory: true).appendingPathComponent("profiles.json")
    }

    /// The default rules shipped inside the app (a copy of shared/profiles.json).
    private static var bundledURL: URL? {
        Bundle.main.url(forResource: "profiles", withExtension: "json")
    }

    static func builtIn() -> [Profile] {
        guard let bundled = bundledURL, let data = try? Data(contentsOf: bundled) else { return [] }
        return (try? parse(data)) ?? []
    }

    /// Reads the file (copying the defaults there first if it doesn't exist yet).
    func load() throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            guard let bundled = Self.bundledURL else {
                throw NSError(domain: "Harf", code: 2, userInfo: [NSLocalizedDescriptionKey: "The default rules are missing from the app."])
            }
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contentsOf: bundled).write(to: url, options: .atomic)
        }
        // Remember the date even if parsing fails, so a broken file is reported once, not every poll.
        loadedModificationDate = modificationDate()
        profiles = try Self.parse(Data(contentsOf: url))
    }

    func useBuiltIn() {
        profiles = Self.builtIn()
    }

    /// Writes the rules back to the file (keeping its notes) and reloads it.
    func save(_ profiles: [Profile]) throws {
        let readme = Self.readme(at: url) ?? Self.bundledURL.flatMap { Self.readme(at: $0) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(Self.serialize(profiles, readme: readme).utf8).write(to: url, options: .atomic)
        try load()
    }

    private static func readme(at url: URL) -> [String]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONDecoder().decode(ProfilesFile.self, from: data))?.readme
    }

    /// The same layout as the hand-written file: one rule per line, single letters first.
    static func serialize(_ profiles: [Profile], readme: [String]?) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        func q(_ s: String) -> String { String(decoding: try! encoder.encode(s), as: UTF8.self) }
        func table(_ d: [String: String], _ indent: String) -> String {
            if d.isEmpty { return "{}" }
            let lines = d.sorted { ($0.key.count, $0.key) < ($1.key.count, $1.key) }
                .map { "\(indent)  \(q($0.key)): \(q($0.value))" }
            return "{\n" + lines.joined(separator: ",\n") + "\n\(indent)}"
        }
        var top: [String] = []
        if let readme, !readme.isEmpty {
            top.append("  \"_readme\": [\n" + readme.map { "    \(q($0))" }.joined(separator: ",\n") + "\n  ]")
        }
        let items = profiles.map { p -> String in
            var fields = ["\"id\": \(q(p.id))", "\"name\": \(q(p.name))", "\"badge\": \(q(p.badge))",
                          "\"rules\": \(table(p.rules, "      "))"]
            if let w = p.wordStart, !w.isEmpty { fields.append("\"wordStart\": \(table(w, "      "))") }
            if let a = p.afterVowel, !a.isEmpty { fields.append("\"afterVowel\": \(table(a, "      "))") }
            if let v = p.vowels, !v.isEmpty { fields.append("\"vowels\": \(q(v))") }
            return "    {\n" + fields.map { "      " + $0 }.joined(separator: ",\n") + "\n    }"
        }
        top.append("  \"profiles\": [\n" + items.joined(separator: ",\n") + "\n  ]")
        return "{\n" + top.joined(separator: ",\n") + "\n}\n"
    }

    var fileChanged: Bool {
        modificationDate() != loadedModificationDate
    }

    private func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private static func parse(_ data: Data) throws -> [Profile] {
        let file = try JSONDecoder().decode(ProfilesFile.self, from: data)
        guard !file.profiles.isEmpty else {
            throw NSError(domain: "Harf", code: 1, userInfo: [NSLocalizedDescriptionKey: "The file has no profiles."])
        }
        return file.profiles
    }
}

/// A readable message for JSON mistakes (with the line number when there is one).
func describe(_ error: Error) -> String {
    func underlying(_ e: Error?) -> String {
        guard let ns = e as NSError? else { return "" }
        return (ns.userInfo[NSDebugDescriptionErrorKey] as? String) ?? ns.localizedDescription
    }
    switch error {
    case let DecodingError.dataCorrupted(context):
        return [context.debugDescription, underlying(context.underlyingError)].filter { !$0.isEmpty }.joined(separator: "\n")
    case let DecodingError.keyNotFound(key, context):
        return "Missing \"\(key.stringValue)\" at \(context.codingPath.map(\.stringValue).joined(separator: "."))"
    case let DecodingError.typeMismatch(_, context), let DecodingError.valueNotFound(_, context):
        return "\(context.debugDescription) at \(context.codingPath.map(\.stringValue).joined(separator: "."))"
    default:
        return error.localizedDescription
    }
}
