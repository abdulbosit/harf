// harf-speech: Harf's speech helper. Harf starts it for the first dictation, sends it the microphone's audio and
// gets words back (see SpeechLink in Sources/SpeechText.swift). Harf closes its input after a while without
// dictation; the helper then quits, and the memory of its models goes back to macOS.
// Usage: harf-speech <folder with uz.tzf, en-ru-uk.tzf, silero_vad.onnx and tinylid.bin>
import Foundation

let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let output = FileHandle.standardOutput
var models: [String: SpeechModel] = [:]
var detector: LanguageDetector?

/// The dictation going on.
var current: UInt32 = 0
var stream: SpeechStream?
/// While the language isn't known yet: the audio so far, how much the detector last looked at,
/// and the Uzbek alphabet to use if it is Uzbek.
var unsure: [Float] = []
var triedAt = 0
var detectingFor: UzbekAlphabet?
/// Allowed English and Russian: the one tinyasr reads in now, and the one Harf was last told about.
var reading: String?
var announced: String?
/// The language of the dictation, and its audio so far (from the start of tinyasr's session, whose word times
/// count from there): in Uzbek, each finished sentence's audio is checked for English.
var speaking: Spoken?
var heard: [Float] = []

func send(_ kind: SpeechLink.Kind, _ payload: Data = Data()) {
    try? output.write(contentsOf: SpeechLink.message(kind, current, payload))
}

func sendEvents(_ json: Data) {
    guard json != Data("[]".utf8) else { return }
    var json = json
    // Allowed English and Russian, tinyasr says when it reads in the other. Its quick re-readings go back and
    // forth, so Harf is told only when a sentence is finished in the other language.
    for event in SpeechEvent.parse(json) {
        switch event {
        case let .language(code):
            reading = code
        case let .commit(words):
            if let reading, reading != announced, let spoken = Spoken(detected: reading, uzbek: .latin) {
                announced = reading
                send(.language, Data(spoken.rawValue.utf8))
            }
            if speaking?.alphabet != nil, isEnglish(words) { json = markedEnglish(json, from: words[0].start) }
        default:
            break
        }
    }
    send(.events, json)
}

/// Whether the detector is sure a finished sentence of Uzbek dictation was said in English.
func isEnglish(_ words: [SpeechWord]) -> Bool {
    guard let first = words.first, let last = words.last else { return false }
    if detector == nil {
        detector = try? LanguageDetector(model: folder.appendingPathComponent("tinylid.bin"),
                                         vad: folder.appendingPathComponent("silero_vad.onnx"), choices: ["uz", "en", "ru"])
    }
    let from = max(0, Int((first.start - 0.15) * 16000)), to = min(heard.count, Int((last.end + 0.15) * 16000))
    guard let detector, to - from > 16000 else { return false }
    return detector.isSurely("en", Array(heard[max(from, to - 15 * 16000)..<to]))
}

/// The same events, with "en": true on the words of the commit that starts at `start`.
func markedEnglish(_ json: Data, from start: Double) -> Data {
    guard var events = (try? JSONSerialization.jsonObject(with: json)) as? [[String: Any]] else { return json }
    for (i, event) in events.enumerated() {
        guard event["type"] as? String == "commit", var words = event["words"] as? [[String: Any]],
              (words.first?["start"] as? Double).map({ abs($0 - start) < 0.001 }) == true else { continue }
        for j in words.indices { words[j]["en"] = true }
        events[i]["words"] = words
    }
    return (try? JSONSerialization.data(withJSONObject: events)) ?? json
}

func model(_ file: String) throws -> SpeechModel {
    if let loaded = models[file] { return loaded }
    let loaded = try SpeechModel(asr: folder.appendingPathComponent(file), vad: folder.appendingPathComponent("silero_vad.onnx"))
    models[file] = loaded
    return loaded
}

/// Starts recognizing in `spoken`, beginning with any audio kept while finding out the language.
func listen(in spoken: Spoken) throws {
    detectingFor = nil
    guard let opened = SpeechStream(model: try model(spoken.modelFile), languages: spoken.languages) else {
        throw SpeechModel.LoadError.unreadable("tinyasr could not start listening in \(spoken.languages)")
    }
    stream = opened
    speaking = spoken
    heard = []
    reading = nil
    announced = spoken == .english ? "en" : spoken == .russian ? "ru" : nil
    send(.language, Data(spoken.rawValue.utf8))
    let kept = unsure
    unsure = []
    if !kept.isEmpty {
        heard += kept
        sendEvents(opened.push(kept))
    }
}

func handle(_ kind: SpeechLink.Kind, _ payload: Data) throws {
    switch kind {
    case .start:
        stream = nil
        speaking = nil
        heard = []
        unsure = []
        triedAt = 0
        detectingFor = nil
        let request = String(decoding: payload, as: UTF8.self)
        if request.hasPrefix("auto:") {
            if detector == nil {
                detector = try LanguageDetector(model: folder.appendingPathComponent("tinylid.bin"),
                                                vad: folder.appendingPathComponent("silero_vad.onnx"), choices: ["uz", "en", "ru"])
            }
            detectingFor = UzbekAlphabet(rawValue: String(request.dropFirst(5))) ?? .latin
        } else if let spoken = Spoken(rawValue: request) {
            try listen(in: spoken)
        }
    case .audio:
        let samples = SpeechLink.samples(payload)
        if let stream {
            heard += samples
            sendEvents(stream.push(samples))
        } else if let uzbek = detectingFor {
            // Ask the detector every quarter of a second of new audio until it is sure.
            unsure += samples
            if unsure.count - triedAt >= 4000 {
                triedAt = unsure.count
                if let code = detector?.detect(unsure), let spoken = Spoken(detected: code, uzbek: uzbek) {
                    try listen(in: spoken)
                }
            }
        }
    case .finish:
        // Let go before the language was clear: the likeliest one, if there was any speech at all.
        if stream == nil, let uzbek = detectingFor, let code = detector?.detect(unsure, lastChance: true),
           let spoken = Spoken(detected: code, uzbek: uzbek) {
            try listen(in: spoken)
        }
        if let stream { sendEvents(stream.finish()) }
        stream = nil
        heard = []
        unsure = []
        detectingFor = nil
        send(.done)
    case .cancel:
        stream = nil
        heard = []
        unsure = []
        detectingFor = nil
    default:
        break
    }
}

while let (kind, number, payload) = SpeechLink.read(from: .standardInput) {
    // Words of a dictation Harf has moved on from aren't wanted: only its newest counts.
    if kind == .start { current = number } else if number != current { continue }
    do {
        try handle(kind, payload)
    } catch {
        stream = nil
        unsure = []
        detectingFor = nil
        send(.problem, Data(error.localizedDescription.utf8))
    }
}
