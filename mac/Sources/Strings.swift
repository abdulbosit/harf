import Foundation

/// A language Harf's menus and windows can be shown in.
struct AppLanguage: Identifiable, Hashable, Decodable {
    let id: String
    /// Its own name for itself: Oʻzbekcha, Ўзбекча, Русский, English.
    let name: String
}

/// Harf's own words in each language, from strings.json.
/// The Windows app reads the same file (windows/Core/Strings.cs).
enum Strings {
    /// A value for "ru@mac" replaces "ru" on the Mac.
    static let platform = "mac"

    /// The language in use. AppModel sets it; windows redraw when it changes.
    static var current = "en"

    private struct File: Decodable {
        let languages: [AppLanguage]
        let strings: [String: [String: String]]
    }

    private static let file: File? = {
        // HARF_STRINGS points tests and previews at the file; the app has it in its bundle.
        let override = ProcessInfo.processInfo.environment["HARF_STRINGS"].map { URL(fileURLWithPath: $0) }
        guard let url = override ?? Bundle.main.url(forResource: "strings", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(File.self, from: data)
    }()

    static var languages: [AppLanguage] { file?.languages ?? [AppLanguage(id: "en", name: "English")] }
    static var keys: [String] { file.map { Array($0.strings.keys) } ?? [] }

    static func supports(_ id: String?) -> Bool {
        languages.contains { $0.id == id }
    }

    /// The text for a key as written in the file, before {0} is filled in.
    static func text(_ key: String, in language: String = current) -> String {
        guard let entry = file?.strings[key] else { return key }
        return entry["\(language)@\(platform)"] ?? entry[language]
            ?? entry["en@\(platform)"] ?? entry["en"] ?? key
    }

    /// Replaces {0}, {1}… in one pass, so a value that itself contains "{1}" is left alone.
    static func format(_ template: String, _ args: [String]) -> String {
        guard !args.isEmpty else { return template }
        var out = ""
        var rest = Substring(template)
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            let after = rest[rest.index(after: open)...]
            if let close = after.firstIndex(of: "}"), let index = Int(after[..<close]), args.indices.contains(index) {
                out += args[index]
                rest = after[after.index(after: close)...]
            } else {
                out.append("{")
                rest = after
            }
        }
        return out + rest
    }

    /// Which "|"-separated form a count takes: English one|other, Russian one|few|many, Uzbek a single form.
    static func pluralForm(_ count: Int, _ language: String) -> Int {
        let n = abs(count)
        switch language {
        case "en":
            return n == 1 ? 0 : 1
        case "ru":
            if n % 10 == 1 && n % 100 != 11 { return 0 }
            if (2...4).contains(n % 10) && !(12...14).contains(n % 100) { return 1 }
            return 2
        default:
            return 0
        }
    }

    /// The language to start in, from the system's list (like "en-US", "uz-Cyrl-UZ").
    /// Uzbek anywhere in the list wins: macOS itself has no Uzbek, so Uzbek speakers
    /// usually have English or Russian first. Otherwise the first of Russian and English.
    static func match(_ systemLanguages: [String]) -> String {
        let all = systemLanguages.map { $0.lowercased() }
        if let uzbek = all.first(where: { $0.hasPrefix("uz") }) {
            return uzbek.contains("cyrl") ? "uz-Cyrl" : "uz-Latn"
        }
        for language in all {
            if language.hasPrefix("ru") { return "ru" }
            if language.hasPrefix("en") { return "en" }
        }
        return "en"
    }
}

/// The text for a key in the current language, with {0}, {1}… filled in.
func tr(_ key: String, _ args: CustomStringConvertible...) -> String {
    Strings.format(Strings.text(key), args.map { $0.description })
}

/// A counted phrase: "1 rule", "5 rules", «3 правила».
func trPlural(_ key: String, _ count: Int) -> String {
    let forms = Strings.text(key).components(separatedBy: "|")
    let form = forms[min(Strings.pluralForm(count, Strings.current), forms.count - 1)]
    return Strings.format(form, [String(count)])
}

/// The words before and after {0}, for a sentence with a key drawn in the middle of it.
func trAround(_ key: String) -> (before: String, after: String) {
    let parts = Strings.text(key).components(separatedBy: "{0}")
    let before = parts.first ?? ""
    let after = parts.dropFirst().joined(separator: "{0}")
    return (before.trimmingCharacters(in: .whitespaces), after.trimmingCharacters(in: .whitespaces))
}
