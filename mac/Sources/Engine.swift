import Foundation

// MARK: - Rules file model

/// One alphabet you can type in (e.g. Uzbek Cyrillic). Loaded from profiles.json.
struct Profile: Codable, Equatable {
    var id: String
    var name: String
    /// Short text shown in the menu bar while this profile is on.
    var badge: String
    /// What you type -> what appears. Matched case-insensitively, longest match wins.
    var rules: [String: String]
    /// Like `rules`, but only at the start of a word. Checked first.
    var wordStart: [String: String]?
    /// Like `rules`, but only right after a vowel (see `vowels`). Checked before `rules`.
    var afterVowel: [String: String]?
    /// Output characters that count as vowels for `afterVowel`.
    var vowels: String?
}

struct ProfilesFile: Codable {
    /// Notes for people editing the file by hand (kept when Harf saves it).
    var readme: [String]?
    var profiles: [Profile]

    enum CodingKeys: String, CodingKey {
        case readme = "_readme"
        case profiles
    }
}

/// Where a rule applies.
enum RulePlace: String, CaseIterable, Identifiable {
    case anywhere, wordStart, afterVowel
    var id: String { rawValue }
}

/// One "you type -> you get" rule, as shown in the rules editor.
struct RuleItem: Identifiable, Hashable {
    var place: RulePlace
    var key: String
    var value: String
    var id: String { "\(place.rawValue):\(key)" }
}

extension Profile {
    func table(_ place: RulePlace) -> [String: String] {
        switch place {
        case .anywhere: return rules
        case .wordStart: return wordStart ?? [:]
        case .afterVowel: return afterVowel ?? [:]
        }
    }

    mutating func setTable(_ place: RulePlace, _ table: [String: String]) {
        switch place {
        case .anywhere: rules = table
        case .wordStart: wordStart = table.isEmpty ? nil : table
        case .afterVowel: afterVowel = table.isEmpty ? nil : table
        }
    }

    func items(_ place: RulePlace) -> [RuleItem] {
        table(place).map { RuleItem(place: place, key: $0.key, value: $0.value) }
            .sorted { ($0.key.count, $0.key) < ($1.key.count, $1.key) }
    }

    var ruleCount: Int { RulePlace.allCases.reduce(0) { $0 + table($1).count } }
    var hasVowels: Bool { !(vowels ?? "").isEmpty }
}

// MARK: - Transliterator

struct Token: Equatable {
    let raw: String
    let out: String
}

/// Apostrophe-like characters. In rules they are all written as `'`.
let apostrophes: Set<Character> = ["'", "`", "‘", "’", "ʻ", "ʼ"]

/// Turns a whole word of typed Latin into output text using one profile's rules.
final class Transliterator {
    let profile: Profile
    private let rules: [String: String]
    private let wordStart: [String: String]
    private let afterVowel: [String: String]
    private let vowels: Set<Character>
    private let maxKeyLength: Int
    private let keyChars: Set<Character>

    init(profile: Profile) {
        self.profile = profile
        rules = Self.normalized(profile.rules)
        wordStart = Self.normalized(profile.wordStart ?? [:])
        afterVowel = Self.normalized(profile.afterVowel ?? [:])
        let v = profile.vowels ?? ""
        vowels = Set(v.lowercased() + v.uppercased())
        let keys = Array(rules.keys) + Array(wordStart.keys) + Array(afterVowel.keys)
        maxKeyLength = max(1, keys.map(\.count).max() ?? 1)
        keyChars = Set(keys.joined())
    }

    static func normalize(_ s: String) -> String {
        String(s.lowercased().map { apostrophes.contains($0) ? "'" : $0 })
    }

    private static func normalized(_ d: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in d where !key.isEmpty { result[normalize(key)] = value }
        return result
    }

    /// True for characters that can be part of a word (letters, and anything used in a rule).
    func isWordChar(_ c: Character) -> Bool {
        if c.isLetter { return true }
        let n = Self.normalize(String(c))
        return n.count == 1 && keyChars.contains(n.first!)
    }

    func tokenize(_ raw: String) -> [Token] {
        let chars = Array(raw)
        var tokens: [Token] = []
        var i = 0
        while i < chars.count {
            let prevIsVowel = tokens.last?.out.last.map { vowels.contains($0) } ?? false
            let lettersBefore = chars[0..<i].filter(\.isLetter)
            let allCapsWord = lettersBefore.count >= 2 && lettersBefore.allSatisfy(\.isUppercase)
            var match: (token: Token, length: Int)?
            var length = min(maxKeyLength, chars.count - i)
            while length > 0 && match == nil {
                let chunk = String(chars[i..<i + length])
                if let out = lookup(Self.normalize(chunk), atWordStart: i == 0, afterVowel: prevIsVowel) {
                    match = (Token(raw: chunk, out: Self.matchCase(of: chunk, out, allCapsWord: allCapsWord)), length)
                }
                length -= 1
            }
            if let match {
                tokens.append(match.token)
                i += match.length
            } else {
                tokens.append(Token(raw: String(chars[i]), out: String(chars[i])))
                i += 1
            }
        }
        return tokens
    }

    private func lookup(_ key: String, atWordStart: Bool, afterVowel isAfterVowel: Bool) -> String? {
        if atWordStart, let out = wordStart[key] { return out }
        if isAfterVowel, let out = afterVowel[key] { return out }
        return rules[key]
    }

    /// Converts a whole text exactly as if it were typed key by key (used for previews).
    func convert(_ text: String) -> String {
        let session = TypingSession(engine: self)
        var screen: [Character] = []
        for ch in text {
            switch session.type(ch) {
            case .passThrough:
                screen.append(ch)
            case let .replace(deleteCount, insert):
                screen.removeLast(min(deleteCount, screen.count))
                screen.append(contentsOf: insert)
            }
        }
        return String(screen)
    }

    /// sh -> ш, Sh -> Ш, SH -> Ш, O' -> Oʻ.
    /// Rules typed without letters ('' -> ь) follow the word: SENTYABR'' -> СЕНТЯБРЬ.
    static func matchCase(of raw: String, _ out: String, allCapsWord: Bool = false) -> String {
        let letters = raw.filter(\.isLetter)
        guard let first = letters.first else { return allCapsWord ? out.uppercased() : out }
        guard first.isUppercase else { return out }
        if letters.count > 1 && letters.allSatisfy(\.isUppercase) { return out.uppercased() }
        return out.prefix(1).uppercased() + out.dropFirst()
    }
}

// MARK: - Live typing session

enum KeyAction: Equatable {
    /// Let the original key through unchanged.
    case passThrough
    /// Swallow the key, press Backspace `deleteCount` times, then type `insert`.
    case replace(deleteCount: Int, insert: String)
}

/// Remembers the word being typed and works out what to change on screen after each key.
final class TypingSession {
    let engine: Transliterator
    private var raw: [Character] = []
    private var tokens: [Token] = []
    private var shown: [Character] = []
    static let maxWordLength = 64

    init(engine: Transliterator) { self.engine = engine }

    func reset() {
        raw.removeAll()
        tokens.removeAll()
        shown.removeAll()
    }

    func type(_ ch: Character) -> KeyAction {
        // A leading quote is punctuation, not a tutuq belgisi.
        if (raw.isEmpty && apostrophes.contains(ch)) || !engine.isWordChar(ch) {
            reset()
            return .passThrough
        }
        if raw.count >= Self.maxWordLength { reset() }

        let newRaw = raw + [ch]
        let newTokens = engine.tokenize(String(newRaw))
        let newShown = Array(newTokens.map(\.out).joined())

        var common = 0
        while common < shown.count, common < newShown.count, shown[common] == newShown[common] { common += 1 }
        let deleteCount = shown.count - common
        let insert = String(newShown[common...])

        raw = newRaw
        tokens = newTokens
        shown = newShown

        if deleteCount == 0 && insert == String(ch) { return .passThrough }
        return .replace(deleteCount: deleteCount, insert: insert)
    }

    /// The user pressed Backspace (it is let through and deletes one character).
    func backspace() {
        guard let last = tokens.last, last.out.count == 1 else { reset(); return }
        tokens.removeLast()
        raw = Array(tokens.map(\.raw).joined())
        shown = Array(tokens.map(\.out).joined())
    }
}
