import Foundation

// What Harf and its speech helper share: which language a dictation is in, tinyasr's words and events,
// which words to type, and the messages between the two.

/// How dictated Uzbek is written.
enum UzbekAlphabet: String, CaseIterable, Identifiable {
    case latin, cyrillic, new
    var id: String { rawValue }

    /// The Uzbek that matches an alphabet someone types in, to start with.
    static func matching(alphabet id: String?) -> UzbekAlphabet {
        switch id {
        case "cyrillic": return .cyrillic
        case "new-latin": return .new
        default: return .latin
        }
    }
}

/// What one dictation is in, once known: which model listens, for what, and how its words are spelled.
enum Spoken: String {
    case uzbekLatin = "uz-latin", uzbekCyrillic = "uz-cyrillic", uzbekNew = "uz-new", english = "en", russian = "ru"

    init(uzbek: UzbekAlphabet) {
        switch uzbek {
        case .latin: self = .uzbekLatin
        case .cyrillic: self = .uzbekCyrillic
        case .new: self = .uzbekNew
        }
    }

    /// From the language detector's code, or tinyasr's when it goes over to another language.
    init?(detected code: String, uzbek: UzbekAlphabet) {
        switch code {
        case "uz": self.init(uzbek: uzbek)
        case "en": self = .english
        case "ru": self = .russian
        default: return nil
        }
    }

    /// Shown while listening, like the alphabets' badges in the menu bar.
    var badge: String {
        switch self {
        case .uzbekLatin: return "OʻZ"
        case .uzbekCyrillic: return "ЎЗ"
        case .uzbekNew: return "ÖZ"
        case .english: return "EN"
        case .russian: return "RU"
        }
    }

    /// The model file in Contents/Resources/Models (made by build.sh from tinyasr's models).
    var modelFile: String {
        switch self {
        case .uzbekLatin, .uzbekCyrillic, .uzbekNew: return "uz.tzf"
        case .english, .russian: return "en-ru-uk.tzf"
        }
    }

    /// What tinyasr listens for. People switch languages as they speak, so each reaches the other two:
    /// in Uzbek Cyrillic tinyasr writes English in Latin and Russian as Russian; its Uzbek Latin with Russian
    /// writes Russian words in Cyrillic and English too; English and Russian go back and forth by sentence.
    var languages: String {
        switch self {
        case .uzbekLatin, .uzbekNew: return "uz-Latin-Russian"
        case .uzbekCyrillic: return "uz-Cyrl"
        case .english: return "en,ru"
        case .russian: return "ru,en"
        }
    }

    /// The Harf alphabet whose rules turn tinyasr's Uzbek Latin into the letters wanted (oʻ gʻ ʼ, or ö ğ ş ç).
    var alphabet: String? {
        switch self {
        case .uzbekLatin: return "latin"
        case .uzbekNew: return "new-latin"
        default: return nil
        }
    }
}

/// One word as tinyasr writes it, punctuation included ("Salom,"), with when it was said.
struct SpeechWord: Decodable, Equatable {
    let text: String
    /// Seconds from the start of the recording.
    let start: Double
    let end: Double
    /// Written straight after the word before it, with no space (Chinese, Khmer).
    var join: Bool? = nil
    /// Set by Harf's speech helper on the words of a sentence it is sure was English, inside Uzbek dictation:
    /// they keep their English spelling.
    var english: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case text, start, end, join, english = "en"
    }

    var middle: Double { (start + end) / 2 }

    /// True for a word with letters Uzbek Latin doesn't use (w, or a c that isn't part of ch): a foreign word,
    /// such as an English one, that should keep its spelling in the new alphabet (check, show, Coca-Cola).
    static func isForeign(_ text: String) -> Bool {
        let letters = Array(text.lowercased())
        for (i, letter) in letters.enumerated() {
            if letter == "w" { return true }
            if letter == "c" && (i + 1 == letters.count || letters[i + 1] != "h") { return true }
        }
        return false
    }
    /// The word without capitals or punctuation, to tell whether two readings wrote the same word.
    var bare: String { String(text.lowercased().filter { $0.isLetter || $0.isNumber }) }
}

enum SpeechEvent: Equatable {
    /// Final words, which come after the final words before them.
    case commit([SpeechWord])
    /// The sentence being said, replacing the last one: `open` is tinyasr's full-context reading of it (re-read
    /// about every third of a second), `tail` the newest words after it, a quicker guess that changes more often.
    case partial(open: [SpeechWord], tail: [SpeechWord])
    /// Allowed several languages, tinyasr went over to this one ("en", "ru").
    case language(String)

    private struct Raw: Decodable {
        let type: String
        let words: [SpeechWord]?
        let open: [SpeechWord]?
        let tail: [SpeechWord]?
        let lang: String?
    }

    /// tinyasr's events, from the JSON its sessions return.
    static func parse(_ json: Data) -> [SpeechEvent] {
        let raw = (try? JSONDecoder().decode([Raw].self, from: json)) ?? []
        return raw.compactMap { event in
            switch event.type {
            case "commit": return .commit(event.words ?? [])
            case "partial": return .partial(open: event.open ?? [], tail: event.tail ?? [])
            case "language": return event.lang.map { .language($0) }
            // "eou" doesn't change the text; "replace" needs tinypar, which Harf doesn't load.
            default: return nil
            }
        }
    }
}

/// The words of one dictation so far, kept up to date from tinyasr's events, and which of them to type.
///
/// tinyasr re-reads the whole sentence being said about every third of a second, so a word in its middle can
/// change several times ("Syrillic", "Cyrillic", "Zerilic"). Typing every reading would retype the rest of the
/// sentence each time. So while a sentence is being said its words are only added, never taken back: a word is
/// typed once another word follows it. When tinyasr makes the sentence final (at a pause, or when the key is let
/// go), what was typed is put right in one go.
struct LiveTranscript {
    private(set) var final: [SpeechWord] = []
    private(set) var open: [SpeechWord] = []
    private(set) var tail: [SpeechWord] = []
    /// The words of the sentence being said that have been typed, in the reading they were typed from.
    private(set) var typedOpen: [SpeechWord] = []

    mutating func apply(_ events: [SpeechEvent]) {
        for event in events {
            switch event {
            case let .commit(words):
                final += words
                // tinyasr made the first open words final; the rest stay open until its next partial.
                open.removeFirst(min(words.count, open.count))
                // Typed words from the part now final give way to the final words.
                if let last = words.last {
                    let through = Self.find(last, in: typedOpen) ?? typedOpen.lastIndex { $0.middle < last.end }
                    if let through { typedOpen.removeFirst(through + 1) }
                }
            case let .partial(open, tail):
                self.open = open
                self.tail = tail
                // Type the words after the last typed one, all but the newest, which is the likeliest to change.
                let candidates = Array(open.dropLast())
                var next = 0
                if let last = typedOpen.last {
                    if let same = Self.find(last, in: candidates) {
                        next = same + 1
                    } else {
                        // This reading has another word there: go by time.
                        next = candidates.firstIndex { $0.middle > last.end } ?? candidates.count
                    }
                }
                if next < candidates.count { typedOpen += candidates[next...].filter { !$0.text.isEmpty } }
            case .language:
                break
            }
        }
    }

    /// Where `word` is in `words`: the same word, said at about the same time. Readings move a word's time a little.
    private static func find(_ word: SpeechWord, in words: [SpeechWord]) -> Int? {
        let key = word.bare
        return words.indices
            .filter { words[$0].bare == key && abs(words[$0].start - word.start) < 0.7 }
            .min { abs(words[$0].start - word.start) < abs(words[$1].start - word.start) }
    }

    /// What to type: the final words, then the words of the sentence being said that are typed so far.
    var text: String { text { $0.text } }

    /// The same, with each word written by `spell`.
    func text(_ spell: (SpeechWord) -> String) -> String {
        var text = ""
        for word in final + typedOpen where !word.text.isEmpty {
            if !text.isEmpty && word.join != true { text += " " }
            text += spell(word)
        }
        return text
    }
}

/// What dictation has typed so far, so a word that changes is fixed with as few backspaces as possible.
struct ScreenText {
    private(set) var shown: [Character] = []

    /// The backspaces and the text that turn what is shown into `text`, or nil when nothing changes.
    mutating func update(to text: String) -> (delete: Int, insert: String)? {
        let target = Array(text)
        var common = 0
        while common < shown.count, common < target.count, shown[common] == target[common] { common += 1 }
        guard common < shown.count || common < target.count else { return nil }
        let change = (delete: shown.count - common, insert: String(target[common...]))
        shown = target
        return change
    }
}

/// Messages between Harf and its speech helper, harf-speech, over the helper's standard input and output.
/// Each is a kind byte, the dictation's number and the payload's length (little-endian 32-bit), then the payload.
/// Harf sends start (payload: "auto:<UzbekAlphabet>" or a Spoken), audio (16 kHz mono Float32 samples), finish
/// and cancel. The helper answers with language (a Spoken), events (tinyasr's JSON), done after finish, and problem
/// (a message) when something fails.
enum SpeechLink {
    enum Kind: UInt8 {
        case start = 0x53, audio = 0x41, finish = 0x46, cancel = 0x43
        case language = 0x4C, events = 0x45, done = 0x44, problem = 0x58
    }

    static func message(_ kind: Kind, _ number: UInt32, _ payload: Data = Data()) -> Data {
        var data = Data([kind.rawValue])
        for value in [number, UInt32(payload.count)] {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        return data + payload
    }

    static func audio(_ samples: [Float]) -> Data {
        samples.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func samples(_ data: Data) -> [Float] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    /// The next message, waiting for it; nil once the other side has closed its end.
    static func read(from handle: FileHandle) -> (kind: Kind, number: UInt32, payload: Data)? {
        guard let head = exactly(9, from: handle), let kind = Kind(rawValue: head[0]) else { return nil }
        let number = head.subdata(in: 1..<5).withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) }
        let length = head.subdata(in: 5..<9).withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) }
        guard let payload = exactly(Int(length), from: handle) else { return nil }
        return (kind, number, payload)
    }

    private static func exactly(_ count: Int, from handle: FileHandle) -> Data? {
        var data = Data()
        while data.count < count {
            guard let more = try? handle.read(upToCount: count - data.count), !more.isEmpty else { return count == 0 ? data : nil }
            data += more
        }
        return data
    }
}
