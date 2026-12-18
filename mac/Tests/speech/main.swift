// Checks dictation's live speech recognition (Speech/Recognizer.swift with tinyasr, Sources/SpeechText.swift)
// on recorded speech, and the speech helper Harf runs it in (HARF_SPEECH_HELPER: the harf-speech to start).
// The audio goes in a little at a time, as from a microphone, and the words are "typed" into a pretend
// screen the way Harf types them, backspaces and all, to check that the text shows up while the person
// is still speaking and that the screen ends up with exactly the final text.
// It also checks that the language detector names each recording's language, and how soon.
// build.sh makes the recordings with macOS voices; there is none for Uzbek, so the Uzbek model is
// checked for loading, its languages and silence, and Uzbek speech is left to a person.
// Usage: harf-speech-tests <models folder> <language>=<16 kHz mono .wav>=<words it must contain,…> …
import AVFoundation
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("usage: harf-speech-tests <models folder> <language>=<file.wav>=<word,word,…> …")
    exit(2)
}
let folder = URL(fileURLWithPath: args[1])
var failures = 0
func check(_ ok: Bool, _ what: String) {
    print((ok ? "ok    " : "FAIL  ") + what)
    if !ok { failures += 1 }
}

func load(_ name: String) -> SpeechModel? {
    do {
        return try SpeechModel(asr: folder.appendingPathComponent(name), vad: folder.appendingPathComponent("silero_vad.onnx"))
    } catch {
        check(false, "\(name) loads: \(error.localizedDescription)")
        return nil
    }
}

func samples(_ path: String) -> [Float] {
    guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path), commonFormat: .pcmFormatFloat32, interleaved: false),
          file.processingFormat.sampleRate == 16000, file.processingFormat.channelCount == 1,
          let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
          (try? file.read(into: buffer)) != nil, let data = buffer.floatChannelData else { return [] }
    return Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
}

struct Run {
    var text = ""
    /// Seconds of audio heard when the first word was typed.
    var firstTypedAt: Double?
    var updates = 0
    var backspaces = 0
}

/// Streams `audio` through tinyasr in microphone-sized pieces and types the results like Harf does.
func dictate(_ audio: [Float], with model: SpeechModel, language: String) -> Run? {
    guard let stream = SpeechStream(model: model, languages: language) else { return nil }
    var transcript = LiveTranscript()
    var screen = ScreenText()
    var pretend: [Character] = []
    var run = Run()
    func apply(_ events: [SpeechEvent], at seconds: Double) {
        transcript.apply(events)
        guard let change = screen.update(to: transcript.text) else { return }
        pretend.removeLast(change.delete)
        pretend += change.insert
        run.updates += 1
        run.backspaces += change.delete
        if run.firstTypedAt == nil && !pretend.isEmpty { run.firstTypedAt = seconds }
    }
    let piece = 1600 // 0.1 s
    var at = 0
    while at < audio.count {
        let end = min(at + piece, audio.count)
        apply(SpeechEvent.parse(stream.push(Array(audio[at..<end]))), at: Double(end) / 16000)
        at = end
    }
    apply(SpeechEvent.parse(stream.finish()), at: Double(audio.count) / 16000)
    run.text = String(pretend)
    check(run.text == transcript.text, "\(language): after the corrections the screen shows exactly the final text")
    return run
}

let detector: LanguageDetector?
do {
    detector = try LanguageDetector(model: folder.appendingPathComponent("tinylid.bin"),
                                    vad: folder.appendingPathComponent("silero_vad.onnx"), choices: ["uz", "en", "ru"])
    check(detector?.detect([Float](repeating: 0, count: 32000), lastChance: true) == nil, "the language detector hears no language in silence")
} catch {
    detector = nil
    check(false, "tinylid.bin loads: \(error.localizedDescription)")
}

let uzbek = load("uz.tzf")
let others = load("en-ru-uk.tzf")
if let uzbek {
    check(uzbek.languages.contains("uz-Latn") && uzbek.languages.contains("uz-Cyrl"),
          "Uzbek model loads, in \(uzbek.languages.joined(separator: ", "))")
    let silence = dictate([Float](repeating: 0, count: 16000), with: uzbek, language: "uz-Latn")
    check(silence?.text.isEmpty == true, "a second of silence types nothing")
}
if let others {
    check(others.languages.contains("en") && others.languages.contains("ru"),
          "English-Russian model loads, in \(others.languages.joined(separator: ", "))")
}

for case_ in args.dropFirst(2) {
    let parts = case_.components(separatedBy: "=")
    guard parts.count == 3, let model = parts[0].hasPrefix("uz") ? uzbek : others else { continue }
    // Half a second of quiet on each side, as a real recording has between pressing the key and speaking.
    let quiet = [Float](repeating: 0, count: 8000)
    let speech = samples(parts[1])
    let seconds = Double(speech.count) / 16000 + 1
    let start = Date()
    guard !speech.isEmpty, let run = dictate(quiet + speech + quiet, with: model, language: parts[0]) else {
        check(false, "\(parts[0]): \(parts[1]) could not be read")
        continue
    }
    let took = Date().timeIntervalSince(start)
    let lower = run.text.lowercased()
    let missing = parts[2].split(separator: ",").map(String.init).filter { !lower.contains($0) }
    check(missing.isEmpty, "\(parts[0]): \"\(run.text)\"" + (missing.isEmpty ? "" : ", missing: \(missing.joined(separator: ", "))"))
    if let detector {
        // As Harf does it: a try every quarter of a second of new audio until the detector is sure.
        let audio = quiet + speech
        var decided: (String, Double)?
        var heard = 4000
        while decided == nil && heard <= audio.count {
            if let code = detector.detect(Array(audio[..<heard])) { decided = (code, Double(heard) / 16000 - 0.5) }
            heard += 4000
        }
        let base = String(parts[0].prefix(2))
        check(decided?.0 == base, String(format: "%@: the detector says %@ after %.1f s of speech", base, decided?.0 ?? "nothing",
                                         decided?.1 ?? 0))
    }
    let first = run.firstTypedAt ?? seconds
    check(first < seconds - 1, String(format: "%@: typing starts %.1f s into %.1f s of audio, while the speaker is still talking "
        + "(%d updates, %d backspaces to fix words; recognized in %.2f s)", parts[0], first, seconds, run.updates, run.backspaces, took))
}

/// Dictates `audio` through the helper the way Harf does; returns the languages it named, the text and how many
/// of its final words the helper marked as English.
func throughHelper(_ helper: String, _ request: String, _ audio: [Float]) -> (languages: [String], text: String, english: Int)? {
    let process = Process()
    let toHelper = Pipe(), fromHelper = Pipe()
    process.executableURL = URL(fileURLWithPath: helper)
    process.arguments = [folder.path]
    process.standardInput = toHelper
    process.standardOutput = fromHelper
    guard (try? process.run()) != nil else { return nil }
    let input = toHelper.fileHandleForWriting
    try? input.write(contentsOf: SpeechLink.message(.start, 7, Data(request.utf8)))
    var at = 0
    while at < audio.count {
        let end = min(at + 1600, audio.count)
        try? input.write(contentsOf: SpeechLink.message(.audio, 7, SpeechLink.audio(Array(audio[at..<end]))))
        at = end
    }
    try? input.write(contentsOf: SpeechLink.message(.finish, 7))
    var languages: [String] = []
    var transcript = LiveTranscript()
    while let (kind, number, payload) = SpeechLink.read(from: fromHelper.fileHandleForReading), number == 7 {
        switch kind {
        case .language: languages.append(String(decoding: payload, as: UTF8.self))
        case .events: transcript.apply(SpeechEvent.parse(payload))
        case .problem: print("        helper: \(String(decoding: payload, as: UTF8.self))")
        default: break
        }
        if kind == .done || kind == .problem { break }
    }
    try? input.close()
    process.waitUntilExit()
    return (languages, transcript.text, transcript.final.filter { $0.english == true }.count)
}

if let helper = ProcessInfo.processInfo.environment["HARF_SPEECH_HELPER"], args.count >= 4 {
    let quiet = [Float](repeating: 0, count: 8000)
    let english = samples(args[2].components(separatedBy: "=")[1])
    let russian = samples(args[3].components(separatedBy: "=")[1])
    let auto = throughHelper(helper, "auto:latin", quiet + english + quiet)
    check(auto?.languages.first == "en" && auto?.text.lowercased().contains("tashkent") == true,
          "the helper hears English by itself and writes it: \(auto?.languages ?? []) \"\(auto?.text ?? "")\"")
    // Uzbek dictation in the new alphabet: an English sentence keeps its English spelling, a Russian one isn't English.
    let inUzbek = throughHelper(helper, "uz-new", quiet + english + quiet)
    check(inUzbek.map { $0.english > 0 && $0.english == $0.text.split(separator: " ").count } == true,
          "an English sentence in Uzbek dictation is marked English: \(inUzbek?.english ?? 0) words of \"\(inUzbek?.text ?? "")\"")
    let russianInUzbek = throughHelper(helper, "uz-new", quiet + russian + quiet)
    check(russianInUzbek?.english == 0, "a Russian sentence in Uzbek dictation is not: \"\(russianInUzbek?.text ?? "")\"")
    let mixed = throughHelper(helper, "en", quiet + english + quiet + quiet + russian + quiet)
    let text = mixed?.text.lowercased() ?? ""
    check(text.contains("tashkent") && text.contains("привет") && mixed?.languages.contains("ru") == true,
          "English then Russian in one dictation, each in its own letters: \(mixed?.languages ?? []) \"\(mixed?.text ?? "")\"")
}

print(failures == 0 ? "All speech checks passed." : "\(failures) speech check(s) failed.")
exit(failures == 0 ? 0 : 1)
