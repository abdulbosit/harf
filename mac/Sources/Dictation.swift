import AVFoundation
import Foundation

/// The language dictation listens for. With `automatic`, Harf tells from the first words which of the three it is.
enum DictationLanguage: String, CaseIterable, Identifiable {
    case automatic = "auto", uzbek = "uz", english = "en", russian = "ru"
    var id: String { rawValue }

    var name: String {
        switch self {
        case .automatic: return tr("dictation.automatic")
        case .uzbek: return tr("dictation.uzbek")
        case .english: return tr("dictation.english")
        case .russian: return tr("dictation.russian")
        }
    }
}

extension UzbekAlphabet {
    var name: String {
        switch self {
        case .latin: return tr("dictation.latin")
        case .cyrillic: return tr("dictation.cyrillic")
        case .new: return tr("dictation.newAlphabet")
        }
    }
}

extension Spoken {
    /// For a chosen language; nil for `automatic`, which has to listen first.
    init?(_ language: DictationLanguage, uzbek: UzbekAlphabet) {
        switch language {
        case .automatic: return nil
        case .uzbek: self.init(uzbek: uzbek)
        case .english: self = .english
        case .russian: self = .russian
        }
    }
}

/// Records from the microphone while right ⌥ Option is held and turns the speech into words as it comes, on this
/// Mac. The speech is recognized by Harf's helper, harf-speech, which Harf starts for the first dictation and quits
/// after ten minutes without one, so its models (100 to 200 MB of memory) don't stay in memory while Harf only types.
/// The audio goes straight to the helper and is never kept.
/// Everything here is called on the main thread, and calls back on it.
final class Dictation {
    enum State { case idle, listening, finishing }
    enum Problem: Error {
        /// macOS said no: the person has to allow Harf in Privacy & Security.
        case microphoneDenied
        case noMicrophone
        case failed(Error)
    }

    private(set) var state: State = .idle {
        didSet {
            onStateChange?(state)
            if state == .idle { scheduleQuit() } else { quitTimer?.invalidate() }
        }
    }
    var onStateChange: ((State) -> Void)?
    /// The language this dictation is in, as soon as it is known (with `automatic`, after the first words),
    /// and again whenever the speaker switches between English and Russian.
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

    private var helper: SpeechHelper?
    private var quitTimer: Timer?
    /// How long the helper stays after a dictation, for the next one to start at once.
    private static let keepHelper: TimeInterval = 10 * 60
    /// Counts dictations, so words from one that was cancelled are dropped.
    private var number: UInt32 = 0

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
        let helper: SpeechHelper
        do {
            helper = try self.helper ?? startHelper()
        } catch {
            onProblem?(.failed(error))
            return
        }
        self.converter = converter
        number &+= 1
        let current = number
        let request = Spoken(language, uzbek: uzbek)?.rawValue ?? "auto:\(uzbek.rawValue)"
        helper.send(.start, current, Data(request.utf8))
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.heard(buffer, in: current, by: helper)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            helper.send(.cancel, current)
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
        helper?.send(.finish, number)
    }

    /// Stops at once and drops whatever is still on its way (another key or a click came: the cursor may have moved).
    func cancel() {
        guard state != .idle else { return }
        if state == .listening { stopRecording() }
        helper?.send(.cancel, number)
        number &+= 1
        state = .idle
    }

    private func stopRecording() {
        stopTimer?.invalidate()
        stopTimer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    /// On the audio thread: converts the buffer to 16 kHz mono and sends it to the helper.
    private func heard(_ buffer: AVAudioPCMBuffer, in current: UInt32, by helper: SpeechHelper) {
        guard let samples = convert(buffer), !samples.isEmpty else { return }
        helper.send(.audio, current, SpeechLink.audio(samples))
        let level = Self.loudness(samples)
        DispatchQueue.main.async { [weak self] in
            if current == self?.number { self?.onLevel?(level) }
        }
    }

    // MARK: The helper

    private func startHelper() throws -> SpeechHelper {
        guard let executable = Bundle.main.url(forAuxiliaryExecutable: "harf-speech"),
              let models = Bundle.main.resourceURL?.appendingPathComponent("Models") else {
            throw HelperError.missing
        }
        let started = try SpeechHelper(executable: executable, models: models)
        started.onMessage = { [weak self] kind, number, payload in self?.helperSaid(kind, number, payload) }
        started.onExit = { [weak self, weak started] in
            guard let self, let started, self.helper === started else { return }
            self.helper = nil
            if self.state != .idle {
                self.cancel()
                self.onProblem?(.failed(HelperError.stopped))
            }
        }
        helper = started
        return started
    }

    private func helperSaid(_ kind: SpeechLink.Kind, _ said: UInt32, _ payload: Data) {
        guard said == number, state != .idle else { return }
        switch kind {
        case .language:
            if let spoken = Spoken(rawValue: String(decoding: payload, as: UTF8.self)) { onLanguage?(spoken) }
        case .events:
            onEvents?(SpeechEvent.parse(payload))
        case .done:
            if state == .finishing { state = .idle }
        case .problem:
            cancel()
            onProblem?(.failed(HelperError.said(String(decoding: payload, as: UTF8.self))))
        default:
            break
        }
    }

    /// After ten minutes without dictation the helper quits and its memory goes back to macOS.
    private func scheduleQuit() {
        quitTimer?.invalidate()
        quitTimer = Timer.scheduledTimer(withTimeInterval: Self.keepHelper, repeats: false) { [weak self] _ in
            guard let self, self.state == .idle else { return }
            self.helper?.quit()
            self.helper = nil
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
}

enum HelperError: LocalizedError {
    case missing, stopped, said(String)

    var errorDescription: String? {
        switch self {
        case .missing: return "Harf's speech recognition (harf-speech and its models) is missing from the app."
        case .stopped: return "Harf's speech recognition stopped unexpectedly."
        case let .said(message): return message
        }
    }
}

/// The running speech helper: a child process that reads SpeechLink messages on its input and answers on its output.
final class SpeechHelper {
    /// A message from the helper, on the main thread.
    var onMessage: ((SpeechLink.Kind, UInt32, Data) -> Void)?
    /// The helper ended (quit, or crashed), on the main thread.
    var onExit: (() -> Void)?

    private let process = Process()
    private let input: FileHandle
    /// Writes happen in order here, off the main and audio threads: a write waits while the helper is busy.
    private let writer = DispatchQueue(label: "uz.harf.speech-helper")

    init(executable: URL, models: URL) throws {
        let toHelper = Pipe()
        let fromHelper = Pipe()
        process.executableURL = executable
        process.arguments = [models.path]
        process.standardInput = toHelper
        process.standardOutput = fromHelper
        process.standardError = FileHandle.nullDevice
        input = toHelper.fileHandleForWriting
        try process.run()
        let output = fromHelper.fileHandleForReading
        Thread.detachNewThread { [weak self] in
            while let (kind, number, payload) = SpeechLink.read(from: output) {
                DispatchQueue.main.async { self?.onMessage?(kind, number, payload) }
            }
            DispatchQueue.main.async { self?.onExit?() }
        }
    }

    func send(_ kind: SpeechLink.Kind, _ number: UInt32, _ payload: Data = Data()) {
        let message = SpeechLink.message(kind, number, payload)
        // A helper that died fails the write (Harf ignores SIGPIPE); its end is reported by onExit.
        writer.async { [input] in try? input.write(contentsOf: message) }
    }

    /// Closes the helper's input: it finishes what it is doing and quits.
    func quit() {
        writer.async { [input] in try? input.close() }
    }
}
