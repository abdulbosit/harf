import Foundation

// The speech helper's side of dictation: tinyasr's models, its live recognition and its language detector.
// Built into harf-speech (Speech/main.swift) and the speech tests, not into Harf itself, so the models' memory
// goes back to macOS when the helper quits. tinyasr's C API comes in through tinyasr-bridge.h.

/// Speech to text on this Mac, with tinyasr (github.com/dkaraush/tinyasr, GPL-3.0-or-later).
/// Nothing is sent anywhere: the model runs on the CPU and the audio stays in memory.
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
        guard let heard = listen(audio), heard.seconds >= (lastChance ? 0.3 : 0.8) else { return nil }
        // Sure, or as sure as it will get: waiting longer would only hold the typing back.
        return lastChance || heard.sure || heard.seconds >= 2 ? heard.best : nil
    }

    /// True only when the detector is sure `audio` holds a second or more of speech in `code`
    /// (to tell an English sentence inside Uzbek dictation, where a wrong yes would misspell Uzbek).
    func isSurely(_ code: String, _ audio: [Float]) -> Bool {
        guard let heard = listen(audio) else { return false }
        return heard.seconds >= 1 && heard.sure && heard.best == code
    }

    private func listen(_ audio: [Float]) -> (best: String, sure: Bool, seconds: Double)? {
        var speech = [Float](repeating: 0, count: audio.count)
        let found = Int(tinylid_speech(pointer, audio, audio.count, &speech))
        let seconds = Double(max(found, 0)) / 16000
        guard found > 0 else { return nil }
        var probabilities = [Float](repeating: 0, count: codes.count)
        guard tinylid_predict(pointer, speech, found, 16000, 0, &probabilities) == 0,
              tinylid_restrict(pointer, probabilities, choices.joined(separator: ","), &probabilities) == 0 else { return nil }
        // Narrowed to `choices`, the rest of the probability goes to "other": compare the choices with each other.
        let scores = choices.map { code in codes.firstIndex(of: code).map { probabilities[$0] } ?? 0 }
        let total = scores.reduce(0, +)
        guard total > 0, let best = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return nil }
        return (choices[best], total >= 0.3 && scores[best] / total >= 0.85, seconds)
    }
}

/// Live recognition: audio goes in while the person speaks and words come back as they are recognized.
/// Not for two threads at once.
final class SpeechStream {
    private let session: OpaquePointer
    /// The session reads the model's memory, so the model lives as long as the session.
    private let model: SpeechModel

    /// `languages`: one of the model's `languages`, or several separated by commas, each sentence then in the one
    /// tinyasr is surest of (that many times the work). It starts in the first.
    init?(model: SpeechModel, languages: String) {
        let first = languages.components(separatedBy: ",")[0]
        guard let session = tinyasr_session_new(model.pointer, languages, first, nil, 4, 0) else { return nil }
        self.session = session
        self.model = model
    }

    deinit { tinyasr_session_free(session) }

    /// Mono 16 kHz samples in [-1, 1], any amount at a time. Returns tinyasr's events as JSON (see SpeechEvent).
    func push(_ samples: [Float]) -> Data {
        guard !samples.isEmpty else { return Data("[]".utf8) }
        return Self.data(samples.withUnsafeBufferPointer { tinyasr_session_push(session, $0.baseAddress, $0.count) })
    }

    /// The speech has ended: the words still open become final.
    func finish() -> Data {
        Self.data(tinyasr_session_finish(session))
    }

    private static func data(_ json: UnsafePointer<CChar>?) -> Data {
        guard let json else { return Data("[]".utf8) }
        return Data(bytes: json, count: strlen(json))
    }
}
