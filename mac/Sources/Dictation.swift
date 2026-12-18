import AVFoundation
import Foundation

/// The language dictation listens for. With `automatic`, Harf tells from the first words which of the three it is.
enum DictationLanguage: String, CaseIterable, Identifiable {
    case automatic = "auto", uzbek = "uz", english = "en", russian = "ru"
    var id: String { rawValue }

    var name: String {
        switch self {
        case .automatic: return tr("mac.dictation.automatic")
        case .uzbek: return tr("mac.dictation.uzbek")
        case .english: return tr("mac.dictation.english")
        case .russian: return tr("mac.dictation.russian")
        }
    }
}

/// How dictated Uzbek is written.
enum UzbekAlphabet: String, CaseIterable, Identifiable {
    case latin, cyrillic, new
    var id: String { rawValue }

    var name: String {
        switch self {
        case .latin: return tr("mac.dictation.latin")
        case .cyrillic: return tr("mac.dictation.cyrillic")
        case .new: return tr("mac.dictation.newAlphabet")
        }
    }

    /// The Uzbek that matches an alphabet someone types in, to start with.
    static func matching(alphabet id: String?) -> UzbekAlphabet {
        switch id {
        case "cyrillic": return .cyrillic
        case "new-latin": return .new
        default: return .latin
        }
    }
}

/// What one dictation is in, once known: which model listens, what it writes and how that is spelled.
enum Spoken: Equatable {
    case uzbek(UzbekAlphabet), english, russian

    /// For a chosen language; nil for `automatic`, which has to listen first.
    init?(_ language: DictationLanguage, uzbek: UzbekAlphabet) {
        switch language {
        case .automatic: return nil
        case .uzbek: self = .uzbek(uzbek)
        case .english: self = .english
        case .russian: self = .russian
        }
    }

    /// From the language detector's code.
    init?(detected code: String, uzbek: UzbekAlphabet) {
        switch code {
        case "uz": self = .uzbek(uzbek)
        case "en": self = .english
        case "ru": self = .russian
        default: return nil
        }
    }

    /// Shown while listening, like the alphabets' badges in the menu bar.
    var badge: String {
        switch self {
        case .uzbek(.latin): return "OʻZ"
        case .uzbek(.cyrillic): return "ЎЗ"
        case .uzbek(.new): return "ÖZ"
        case .english: return "EN"
        case .russian: return "RU"
        }
    }

    /// The model file in Contents/Resources/Models (made by build.sh from tinyasr's models).
    var modelFile: String {
        switch self {
        case .uzbek: return "uz.tzf"
        case .english, .russian: return "en-ru-uk.tzf"
        }
    }

    /// The language tinyasr writes in.
    var code: String {
        switch self {
        case .uzbek(.cyrillic): return "uz-Cyrl"
        case .uzbek: return "uz-Latn"
        case .english: return "en"
        case .russian: return "ru"
        }
    }

    /// The Harf alphabet whose rules turn tinyasr's Latin into the letters wanted (oʻ gʻ ʼ, or ö ğ ş ç).
    var alphabet: String? {
        switch self {
        case .uzbek(.latin): return "latin"
        case .uzbek(.new): return "new-latin"
        default: return nil
        }
    }
}

/// Records from the microphone while right ⌥ Option is held and turns the speech into words as it comes,
/// on this Mac. The audio goes straight to tinyasr and is never kept.
/// Everything here is called on the main thread, and calls back on it.
final class Dictation {
    enum State { case idle, listening, finishing }
    enum Problem: Error {
        /// macOS said no: the person has to allow Harf in Privacy & Security.
        case microphoneDenied
        case noMicrophone
        case failed(Error)
    }

    private(set) var state: State = .idle { didSet { onStateChange?(state) } }
    var onStateChange: ((State) -> Void)?
    /// The language this dictation is in, as soon as it is known (with `automatic`, after the first words).
    var onLanguage: ((Spoken) -> Void)?
    /// What tinyasr recognized since the last call.
    var onEvents: (([SpeechEvent]) -> Void)?
    /// How loud the microphone is, 0…1, many times a second while listening.
    var onLevel: ((Float) -> Void)?
    var onProblem: ((Problem) -> Void)?
    /// A recording reached the longest allowed; the owner finishes it as if the key were let go.
    var onTooLong: (() -> Void)?

    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    /// Used on the audio thread while listening.
    private var converter: AVAudioConverter?
    private var stopTimer: Timer?
    private static let longest: TimeInterval = 5 * 60

    /// tinyasr runs here, one call at a time. A model is loaded the first time it is needed and kept
    /// (about 46 MB of memory each); loading it takes a moment, and the audio waits in the queue meanwhile.
    private let queue = DispatchQueue(label: "uz.harf.dictation", qos: .userInitiated)
    private var models: [String: SpeechModel] = [:] // on `queue`
    private var detector: LanguageDetector?         // on `queue`, loaded the first time it is needed (about 31 MB)
    private var stream: SpeechStream?               // on `queue`
    private var streamNumber = 0                    // on `queue`: which dictation `stream` belongs to
    /// On `queue`, with `automatic`: the audio heard before the language is known, the Uzbek alphabet to use
    /// if it is Uzbek (nil once the language is known), and how much audio the detector last looked at.
    private var unsure: [Float] = []
    private var detectingFor: UzbekAlphabet?
    private var triedAt = 0
    /// Counts dictations, so words from one that was cancelled are dropped. Main thread.
    private var number = 0

    private var modelsFolder: URL? { Bundle.main.resourceURL?.appendingPathComponent("Models") }

    /// Starts listening, if macOS lets Harf use the microphone. The first time, macOS asks
    /// and nothing is recorded; holding the key again after allowing it works.
    func start(_ language: DictationLanguage, uzbek: UzbekAlphabet) {
        guard state == .idle else { return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            return
        default:
            onProblem?(.microphoneDenied)
            return
        }

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
              let converter = AVAudioConverter(from: inputFormat, to: format) else {
            onProblem?(.noMicrophone)
            return
        }
        self.converter = converter
        number += 1
        let current = number
        queue.async { [weak self] in
            guard let self else { return }
            self.streamNumber = current
            self.stream = nil
            self.unsure = []
            self.triedAt = 0
            self.detectingFor = nil
            do {
                if let spoken = Spoken(language, uzbek: uzbek) {
                    try self.listen(in: spoken, for: current)
                } else {
                    _ = try self.languageDetector()
                    self.detectingFor = uzbek
                }
            } catch {
                self.failed(error, in: current)
            }
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.heard(buffer, in: current)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            onProblem?(.failed(error))
            return
        }
        state = .listening
        stopTimer = Timer.scheduledTimer(withTimeInterval: Self.longest, repeats: false) { [weak self] _ in
            self?.onTooLong?()
        }
    }

    /// Stops listening; the words still being worked out come in a moment later, then it is idle again.
    func finish() {
        guard state == .listening else { return }
        stopRecording()
        state = .finishing
        let current = number
        queue.async { [weak self] in
            guard let self else { return }
            var events: [SpeechEvent] = []
            if self.streamNumber == current {
                // Let go before the language was clear: the likeliest one, if there was any speech at all.
                if self.stream == nil, let uzbek = self.detectingFor,
                   let code = self.detector?.detect(self.unsure, lastChance: true),
                   let spoken = Spoken(detected: code, uzbek: uzbek) {
                    self.heardLanguage(spoken, for: current)
                }
                events = self.stream?.finish() ?? []
            }
            self.detectingFor = nil
            self.stream = nil
            self.unsure = []
            DispatchQueue.main.async {
                guard current == self.number else { return }
                self.onEvents?(events)
                self.state = .idle
            }
        }
    }

    /// Stops at once and drops whatever is still on its way (another key or a click came: the cursor may have moved).
    func cancel() {
        guard state != .idle else { return }
        if state == .listening { stopRecording() }
        number += 1
        queue.async { [weak self] in
            self?.stream = nil
            self?.unsure = []
        }
        state = .idle
    }

    private func stopRecording() {
        stopTimer?.invalidate()
        stopTimer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    /// On the audio thread: converts the buffer to 16 kHz mono and passes it on.
    private func heard(_ buffer: AVAudioPCMBuffer, in current: Int) {
        guard let samples = convert(buffer), !samples.isEmpty else { return }
        let level = Self.loudness(samples)
        DispatchQueue.main.async { [weak self] in
            if current == self?.number { self?.onLevel?(level) }
        }
        queue.async { [weak self] in
            guard let self, self.streamNumber == current else { return }
            if let stream = self.stream {
                self.deliver(stream.push(samples), for: current)
                return
            }
            // Still listening for the language: keep the audio, and ask the detector every quarter of a second.
            guard let uzbek = self.detectingFor else { return }
            self.unsure += samples
            guard self.unsure.count - self.triedAt >= 4000 else { return }
            self.triedAt = self.unsure.count
            if let code = self.detector?.detect(self.unsure), let spoken = Spoken(detected: code, uzbek: uzbek) {
                self.heardLanguage(spoken, for: current)
            }
        }
    }

    /// On `queue`: the language is clear. Start recognizing, beginning with the audio kept while finding out.
    private func heardLanguage(_ spoken: Spoken, for current: Int) {
        detectingFor = nil
        do {
            try listen(in: spoken, for: current)
            let kept = unsure
            unsure = []
            if let stream { deliver(stream.push(kept), for: current) }
        } catch {
            failed(error, in: current)
        }
    }

    /// On `queue`: opens tinyasr in that language and says so on the main thread.
    private func listen(in spoken: Spoken, for current: Int) throws {
        let model = try model(spoken.modelFile)
        guard let stream = SpeechStream(model: model, language: spoken.code) else {
            throw SpeechModel.LoadError.unreadable("tinyasr could not start listening in \(spoken.code)")
        }
        self.stream = stream
        DispatchQueue.main.async { [weak self] in
            if current == self?.number { self?.onLanguage?(spoken) }
        }
    }

    private func deliver(_ events: [SpeechEvent], for current: Int) {
        guard !events.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            if current == self?.number { self?.onEvents?(events) }
        }
    }

    private func failed(_ error: Error, in current: Int) {
        stream = nil
        unsure = []
        detectingFor = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, current == self.number else { return }
            self.cancel()
            self.onProblem?(.failed(error))
        }
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        guard let converter else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var given = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let data = out.floatChannelData else { return nil }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
    }

    /// 0 for silence, about 0.5 for quiet speech, 1 for loud.
    private static func loudness(_ samples: [Float]) -> Float {
        let power = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        let decibels = 10 * log10(max(power, 1e-10))
        return min(1, max(0, (decibels + 55) / 40))
    }

    /// Only on `queue`.
    private func languageDetector() throws -> LanguageDetector {
        if let detector { return detector }
        guard let folder = modelsFolder else { throw SpeechModel.LoadError.unreadable("Harf's speech models are missing") }
        let loaded = try LanguageDetector(model: folder.appendingPathComponent("tinylid.bin"),
                                          vad: folder.appendingPathComponent("silero_vad.onnx"), choices: ["uz", "en", "ru"])
        detector = loaded
        return loaded
    }

    /// Only on `queue`.
    private func model(_ file: String) throws -> SpeechModel {
        if let loaded = models[file] { return loaded }
        guard let folder = modelsFolder else { throw SpeechModel.LoadError.unreadable("Harf's speech models are missing") }
        let model = try SpeechModel(asr: folder.appendingPathComponent(file), vad: folder.appendingPathComponent("silero_vad.onnx"))
        models[file] = model
        return model
    }
}
