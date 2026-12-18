import Foundation

/// Rewrites Uzbek text that is already written from one alphabet into another: Cyrillic, Latin (oʻ gʻ ʼ) or the
/// new alphabet (ö ğ ş ç). Latin to Cyrillic and to the new alphabet use the person's own rules for those
/// alphabets (the ones Harf types with); Cyrillic to Latin follows the official rules.
struct AlphabetConverter {
    /// Rules that turn Latin into Cyrillic, and Latin into the new alphabet.
    let cyrillic: Transliterator
    let newAlphabet: Transliterator

    /// Which alphabet most of the letters are in.
    static func alphabet(of text: String) -> UzbekAlphabet {
        var cyrillicLetters = 0, latinLetters = 0, newLetters = 0
        for scalar in text.unicodeScalars {
            if (0x0400...0x04FF).contains(scalar.value) { cyrillicLetters += 1 }
            else if CharacterSet.letters.contains(scalar) { latinLetters += 1 }
            if "öğşçÖĞŞÇ".unicodeScalars.contains(scalar) { newLetters += 1 }
        }
        if cyrillicLetters > latinLetters { return .cyrillic }
        return newLetters > 0 ? .new : .latin
    }

    func convert(_ text: String, to target: UzbekAlphabet) -> String {
        let from = Self.alphabet(of: text)
        guard from != target else { return text }
        // Everything goes through Latin.
        let latin: String
        switch from {
        case .latin: latin = text
        case .cyrillic: latin = Self.latin(fromCyrillic: text)
        case .new: latin = Self.latin(fromNew: text)
        }
        switch target {
        case .latin: return latin
        case .cyrillic: return cyrillic.convert(latin)
        case .new: return newAlphabet.convert(latin)
        }
    }

    // MARK: Cyrillic to Latin

    private static let vowels: Set<Character> = ["а", "е", "ё", "и", "о", "у", "э", "ю", "я", "ў", "ы"]
    private static let letters: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "ж": "j", "з": "z", "и": "i", "й": "y", "к": "k",
        "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f",
        "х": "x", "ч": "ch", "ш": "sh", "щ": "sh", "ы": "i", "ь": "", "ъ": "ʼ", "э": "e", "ё": "yo", "ю": "yu",
        "я": "ya", "ў": "oʻ", "қ": "q", "ғ": "gʻ", "ҳ": "h",
    ]

    /// Uzbek Cyrillic to Latin: е is ye at the start of a word and after a vowel (ер → yer, поезд → poyezd),
    /// ц is ts after a vowel and s elsewhere (милиция → militsiya, цирк → sirk), ъ is the tutuq belgisi ʼ,
    /// сҳ keeps the two sounds apart (Исҳоқ → Isʼhoq). Capitals follow the word: Шаҳар → Shahar, ШАҲАР → SHAHAR.
    static func latin(fromCyrillic text: String) -> String {
        let chars = Array(text)
        var out = ""
        for (i, ch) in chars.enumerated() {
            let lower = Character(ch.lowercased())
            let previous = i > 0 ? Character(chars[i - 1].lowercased()) : nil
            let atWordStart = previous.map { !$0.isLetter } ?? true
            var latin: String
            switch lower {
            case "е":
                latin = atWordStart || previous.map { vowels.contains($0) || $0 == "ъ" || $0 == "ь" } == true ? "ye" : "e"
            case "ц":
                latin = previous.map { vowels.contains($0) } == true ? "ts" : "s"
            case "ҳ" where previous == "с":
                latin = "ʼh"
            default:
                guard let mapped = letters[lower] else {
                    out.append(ch)
                    continue
                }
                latin = mapped
            }
            if ch.isUppercase, let first = latin.first {
                // A whole word in capitals stays in capitals: the letters around this one say so.
                let next = i + 1 < chars.count ? chars[i + 1] : nil
                let capitalsAround = (next?.isUppercase ?? false) || (i > 0 && chars[i - 1].isUppercase)
                latin = capitalsAround ? latin.uppercased() : first.uppercased() + latin.dropFirst()
            }
            out += latin
        }
        return out
    }

    // MARK: The new alphabet to Latin

    /// ö ğ ş ç to oʻ gʻ sh ch. A plain "sh" in the new alphabet is two sounds (Ishoq), so it becomes sʼh.
    static func latin(fromNew text: String) -> String {
        var out = ""
        let chars = Array(text)
        for (i, ch) in chars.enumerated() {
            switch ch {
            case "ö": out += "oʻ"
            case "Ö": out += "Oʻ"
            case "ğ": out += "gʻ"
            case "Ğ": out += "Gʻ"
            case "ş": out += "sh"
            case "Ş": out += i + 1 < chars.count && chars[i + 1].isUppercase ? "SH" : "Sh"
            case "ç": out += "ch"
            case "Ç": out += i + 1 < chars.count && chars[i + 1].isUppercase ? "CH" : "Ch"
            case "h", "H":
                if i > 0, "sS".contains(chars[i - 1]) { out += "ʼ" }
                out.append(ch)
            default: out.append(ch)
            }
        }
        return out
    }
}
