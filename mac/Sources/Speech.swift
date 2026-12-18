import Foundation

/// Speech to text on this Mac, with tinyasr (github.com/dkaraush/tinyasr, GPL-3.0-or-later).
/// Nothing is sent anywhere: the model runs on the CPU and the audio stays in memory.
/// Its C API comes in through tinyasr-bridge.h, which build.sh passes as the bridging header.
final class SpeechModel {
    /// The model's language codes, from its file: "uz-Latn", "uz-Cyrl", "en", "ru", …
    let languages: [String]
    fileprivate let pointer: OpaquePointer

    enum LoadError: LocalizedError {
        case unreadable(String)
        var errorDescription: String? {
            switch self { case let .unreadable(reason): return reason }
        }
    }

    /// `asr`: a recognizer (.tzf, uncompressed). `vad`: Silero VAD (.onnx), which finds the speech in the audio.
    init(asr: URL, vad: URL) throws {
        let asrData = try Data(contentsOf: asr)
        let vadData = try Data(contentsOf: vad)
        var reason = [CChar](repeating: 0, count: 512)
        let loaded = asrData.withUnsafeBytes { a in
            vadData.withUnsafeBytes { v in
                tinyasr_load(a.bindMemory(to: UInt8.self).baseAddress, a.count,
                             v.bindMemory(to: UInt8.self).baseAddress, v.count, &reason, reason.count)
            }
        }
        guard let loaded else { throw LoadError.unreadable(String(cString: reason)) }
        pointer = loaded
        tinyasr_set_threads(loaded, UInt32(Self.performanceCores))
        languages = (0..<tinyasr_lang_count(loaded)).compactMap { tinyasr_lang(loaded, $0).map { String(cString: $0) } }
    }

    deinit { tinyasr_free(pointer) }

    /// tinyasr runs fastest on the performance cores alone (its notes: Apple M5 Pro, 4 threads, ~2x).
    private static var performanceCores: Int {
        func sysctl(_ name: String) -> Int? {
            var value: Int32 = 0
            var size = MemoryLayout<Int32>.size
            return sysctlbyname(name, &value, &size, nil, 0) == 0 && value > 0 ? Int(value) : nil
        }
        let cores = sysctl("hw.perflevel0.physicalcpu") ?? sysctl("hw.physicalcpu") ?? 2
        return min(cores, 6)
    }
}

/// Tells which language someone is speaking, with tinylid (part of tinyasr), from their first words.
/// Only on one thread at a time.
final class LanguageDetector {
    private let pointer: OpaquePointer
    private let codes: [String]
    /// The languages Harf can write: anything else counts as the closest of these.
    let choices: [String]

    init(model: URL, vad: URL, choices: [String]) throws {
        let modelData = try Data(contentsOf: model)
        let vadData = try Data(contentsOf: vad)
        guard let loaded = modelData.withUnsafeBytes({ tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }) else {
            throw SpeechModel.LoadError.unreadable("\(model.lastPathComponent) is not a tinylid model")
        }
        pointer = loaded
        let vadSet = vadData.withUnsafeBytes { tinylid_set_vad(loaded, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        guard vadSet == 0 else {
            tinylid_free(loaded)
            throw SpeechModel.LoadError.unreadable("\(vad.lastPathComponent) is not a Silero VAD")
        }
        codes = (0..<tinylid_num_languages(loaded)).map { String(cString: tinylid_language(loaded, $0)) }
        self.choices = choices
    }

    deinit { tinylid_free(pointer) }

    /// The language of the speech in 16 kHz `audio`, one of `choices`, once it is clear enough;
    /// nil while there is too little speech to tell. With `lastChance` it takes the likeliest of whatever there is.
    func detect(_ audio: [Float], lastChance: Bool = false) -> String? {
        var speech = [Float](repeating: 0, count: audio.count)
        let found = Int(tinylid_speech(pointer, audio, audio.count, &speech))
        let seconds = Double(max(found, 0)) / 16000
        guard seconds >= (lastChance ? 0.3 : 0.8) else { return nil }
        var probabilities = [Float](repeating: 0, count: codes.count)
        guard tinylid_predict(pointer, speech, found, 16000, 0, &probabilities) == 0,
              tinylid_restrict(pointer, probabilities, choices.joined(separator: ","), &probabilities) == 0 else { return nil }
        // Narrowed to `choices`, the rest of the probability goes to "other": compare the choices with each other.
        let scores = choices.map { code in codes.firstIndex(of: code).map { probabilities[$0] } ?? 0 }
        let total = scores.reduce(0, +)
        guard total > 0, let best = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return nil }
        let sure = total >= 0.3 && scores[best] / total >= 0.85
        // Sure, or as sure as it will get: waiting longer would only hold the typing back.
        return lastChance || sure || seconds >= 2 ? choices[best] : nil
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

    var middle: Double { (start + end) / 2 }
    /// The word without capitals or punctuation, to tell whether two readings wrote the same word.
    var bare: String { String(text.lowercased().filter { $0.isLetter || $0.isNumber }) }
}

enum SpeechEvent: Equatable {
    /// Final words, which come after the final words before them.
    case commit([SpeechWord])
    /// The sentence being said, replacing the last one: `open` is tinyasr's full-context reading of it (re-read
    /// about every third of a second), `tail` the newest words after it, a quicker guess that changes more often.
    case partial(open: [SpeechWord], tail: [SpeechWord])
}

/// Live recognition: audio goes in while the person speaks and words come back as they are recognized.
/// Not for two threads at once.
final class SpeechStream {
    private let session: OpaquePointer
    /// The session reads the model's memory, so the model lives as long as the session.
    private let model: SpeechModel

    /// `language`: one of the model's `languages`.
    init?(model: SpeechModel, language: String) {
        guard let session = tinyasr_session_new(model.pointer, language, language, nil, 4, 0) else { return nil }
        self.session = session
        self.model = model
    }

    deinit { tinyasr_session_free(session) }

    /// Mono 16 kHz samples in [-1, 1], any amount at a time.
    func push(_ samples: [Float]) -> [SpeechEvent] {
        guard !samples.isEmpty else { return [] }
        return Self.events(samples.withUnsafeBufferPointer { tinyasr_session_push(session, $0.baseAddress, $0.count) })
    }

    /// The speech has ended: the words still open become final.
    func finish() -> [SpeechEvent] {
        Self.events(tinyasr_session_finish(session))
    }

    private struct Raw: Decodable {
        let type: String
        let words: [SpeechWord]?
        let open: [SpeechWord]?
        let tail: [SpeechWord]?
    }

    private static func events(_ json: UnsafePointer<CChar>?) -> [SpeechEvent] {
        guard let json else { return [] }
        let raw = (try? JSONDecoder().decode([Raw].self, from: Data(bytes: json, count: strlen(json)))) ?? []
        return raw.compactMap { event in
            switch event.type {
            case "commit": return .commit(event.words ?? [])
            case "partial": return .partial(open: event.open ?? [], tail: event.tail ?? [])
            // "language" and "eou" don't change the text; "replace" needs tinypar, which Harf doesn't load.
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
    var text: String { Self.join(final + typedOpen) }

    private static func join(_ words: [SpeechWord]) -> String {
        var text = ""
        for word in words where !word.text.isEmpty {
            if !text.isEmpty && word.join != true { text += " " }
            text += word.text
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
