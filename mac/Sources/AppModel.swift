import AppKit
import Combine
import ServiceManagement

/// Everything the menu bar item and the windows show: the alphabets, which one is on,
/// and whether macOS lets Harf read the keyboard.
final class AppModel: ObservableObject {
    let store = ProfileStore()
    let hook = KeyboardHook()
    private let defaults = UserDefaults.standard
    private var accessTimer: Timer?

    @Published private(set) var profiles: [Profile] = []
    /// The alphabet being typed in, or nil when Harf is off.
    @Published private(set) var activeId: String?
    /// Set by startHook (internal so previews can show both states).
    @Published var hasAccess = false
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled
    /// The language of Harf's menus and windows (an id from strings.json).
    @Published var language: String {
        didSet {
            Strings.current = language
            defaults.set(language, forKey: "language")
        }
    }

    /// What the toggle key switches back on.
    private var lastId: String? {
        get { defaults.string(forKey: "lastProfile") }
        set { defaults.set(newValue, forKey: "lastProfile") }
    }

    var didShowWelcome: Bool {
        get { defaults.bool(forKey: "didShowWelcome") }
        set { defaults.set(newValue, forKey: "didShowWelcome") }
    }

    // MARK: Dictation settings

    let dictation = Dictation()
    /// What the listening bar shows. Kept apart, so its many updates don't redraw everything else.
    let live = LiveDictation()
    @Published private(set) var dictationState: Dictation.State = .idle
    /// Something went wrong while dictating; the app shows it and clears it.
    @Published var dictationProblem: Dictation.Problem?

    /// Holding right ⌥ Option dictates. On unless switched off in Settings.
    @Published var dictationOn: Bool {
        didSet { defaults.set(dictationOn, forKey: "dictationOn") }
    }
    /// Automatic unless a language is picked in Settings or the menu.
    @Published var dictationLanguage: DictationLanguage {
        didSet { defaults.set(dictationLanguage.rawValue, forKey: "dictationSpeaks") }
    }
    @Published var uzbekAlphabet: UzbekAlphabet {
        didSet { defaults.set(uzbekAlphabet.rawValue, forKey: "dictationAlphabet") }
    }

    init() {
        // The language chosen before, or else the best match for this Mac's languages.
        let saved = UserDefaults.standard.string(forKey: "language")
        language = saved.flatMap { Strings.supports($0) ? $0 : nil } ?? Strings.match(Locale.preferredLanguages)
        dictationOn = UserDefaults.standard.object(forKey: "dictationOn") as? Bool ?? true
        let stored = UserDefaults.standard
        dictationLanguage = stored.string(forKey: "dictationSpeaks").flatMap(DictationLanguage.init) ?? .automatic
        // At first, the Uzbek of the alphabet being typed in, or the one picked in Harf 0.1's dictation menu.
        let typingIn = stored.string(forKey: "activeProfile") ?? stored.string(forKey: "lastProfile")
        let picked = ["uz-Latn": UzbekAlphabet.latin, "uz-Cyrl": .cyrillic, "uz-new": .new][stored.string(forKey: "dictationLanguage") ?? ""]
        uzbekAlphabet = stored.string(forKey: "dictationAlphabet").flatMap(UzbekAlphabet.init)
            ?? picked ?? UzbekAlphabet.matching(alphabet: typingIn)
        Strings.current = language
        activeId = defaults.string(forKey: "activeProfile")
        hook.onToggle = { [weak self] in self?.toggle() }
        hook.onHoldStart = { [weak self] in self?.startDictation(handsFree: false) }
        hook.onDoubleTap = { [weak self] in self?.startDictation(handsFree: true) }
        hook.onShiftTap = { [weak self] in self?.convertSelection(to: nil) }
        hook.onHoldEnd = { [weak self] in self?.dictation.finish() }
        hook.onHoldCancel = { [weak self] in self?.dictation.cancel() }
        dictation.onStateChange = { [weak self] state in
            self?.dictationState = state
            self?.live.state = state
            if state != .listening { self?.hook.handsFree = false }
        }
        dictation.onLanguage = { [weak self] in self?.speaks($0) }
        dictation.onEvents = { [weak self] in self?.heard($0) }
        dictation.onLevel = { [weak self] in self?.live.hear(level: $0) }
        dictation.onProblem = { [weak self] in self?.dictationProblem = $0 }
        dictation.onTooLong = { [weak self] in self?.dictation.finish() }
    }

    // MARK: Alphabets

    func profile(withId id: String?) -> Profile? {
        guard let id else { return nil }
        return profiles.first { $0.id == id }
    }

    var activeProfile: Profile? { profile(withId: activeId) }

    func loadRules() throws {
        defer { profiles = store.profiles; applyMode() }
        try store.load()
        // First run: start in the first alphabet.
        if activeId == nil && lastId == nil {
            activeId = store.profiles.first?.id
            defaults.set(activeId, forKey: "activeProfile")
        }
    }

    func useBuiltInRules() {
        store.useBuiltIn()
        profiles = store.profiles
        applyMode()
    }

    func select(_ id: String?) {
        if let current = activeId, current != id { lastId = current }
        setActive(id)
    }

    func toggle() {
        if let current = activeId {
            lastId = current
            setActive(nil)
        } else {
            setActive(profile(withId: lastId)?.id ?? profiles.first?.id)
        }
    }

    private func setActive(_ id: String?) {
        activeId = id
        defaults.set(id, forKey: "activeProfile")
        applyMode()
    }

    private func applyMode() {
        if let profile = activeProfile {
            hook.session = TypingSession(engine: Transliterator(profile: profile))
        } else {
            hook.session = nil
            if activeId != nil { setActive(nil) }
        }
    }

    // MARK: Dictation

    /// The words of the dictation going on, and what of them is typed.
    private var transcript = LiveTranscript()
    private var screen = ScreenText()
    /// Turns tinyasr's text into the letters chosen (its Uzbek Latin into oʻ gʻ ʼ or ö ğ ş ç).
    private var spell: (String) -> String = { $0 }
    /// A space before the first word when this dictation goes on from the last one.
    private var lead = ""

    private func startDictation(handsFree: Bool) {
        guard dictationOn, hasAccess, hook.isSuspended?() != true, dictationState == .idle else { return }
        transcript = LiveTranscript()
        screen = ScreenText()
        lead = hook.followsDictation ? " " : ""
        spell = { $0 }
        // With automatic, the bar shows a globe until the language is heard.
        live.begin(badge: Spoken(dictationLanguage, uzbek: uzbekAlphabet)?.badge ?? "")
        dictation.start(dictationLanguage, uzbek: uzbekAlphabet)
        hook.handsFree = handsFree && dictation.state == .listening
    }

    /// The dictation's language is known: spell its words with that alphabet, and show its badge.
    /// With English and Russian this comes again when the speaker switches; the spelling stays as it is.
    private func speaks(_ spoken: Spoken) {
        // The person's own rules for that alphabet if they changed them, else Harf's. tinyasr's Uzbek Latin can
        // write ş ç ğ ö (mostly in Russian words): back to sh ch gʻ oʻ first, which the new alphabet's rules turn
        // into ş ç ğ ö again.
        if let id = spoken.alphabet, let alphabet = profile(withId: id) ?? original(of: id) {
            let engine = Transliterator(profile: alphabet)
            spell = { engine.convert(Self.plainLatin($0)) }
        } else {
            spell = { $0 }
        }
        live.heard(badge: spoken.badge)
    }

    private static func plainLatin(_ text: String) -> String {
        var plain = ""
        for character in text {
            switch character {
            case "ş": plain += "sh"
            case "Ş": plain += "Sh"
            case "ç": plain += "ch"
            case "Ç": plain += "Ch"
            case "ğ": plain += "g'"
            case "Ğ": plain += "G'"
            case "ö": plain += "o'"
            case "Ö": plain += "O'"
            default: plain.append(character)
            }
        }
        return plain
    }

    /// New words from tinyasr: type what changed.
    private func heard(_ events: [SpeechEvent]) {
        transcript.apply(events)
        // English words in Uzbek dictation keep their spelling: those of a sentence the helper heard as English,
        // and words with letters Uzbek Latin doesn't use.
        let text = transcript.text { word in
            word.english == true || SpeechWord.isForeign(word.text) ? word.text : self.spell(word.text)
        }
        if let change = screen.update(to: text.isEmpty ? "" : lead + text) {
            hook.replaceTyped(delete: change.delete, insert: change.insert)
        }
        hook.followsDictation = !screen.shown.isEmpty
    }

    // MARK: Converting selected text

    private lazy var selection = SelectionConverter(hook: hook)

    /// Rewrites the text selected in the app in front into `target`, or with nil into the other alphabet:
    /// Cyrillic becomes Latin (the new alphabet if that is what Harf types in), Latin becomes Cyrillic.
    func convertSelection(to target: UzbekAlphabet?) {
        guard hasAccess else { return }
        let rules = { (id: String) in self.profile(withId: id) ?? self.original(of: id) ?? ProfileStore.builtIn()[0] }
        let converter = AlphabetConverter(cyrillic: Transliterator(profile: rules("cyrillic")),
                                          newAlphabet: Transliterator(profile: rules("new-latin")))
        let typesNew = activeId == "new-latin" || (activeId == nil && lastId == "new-latin")
        selection.convert(with: converter) { from in
            if let target { return target }
            return from == .cyrillic ? (typesNew ? .new : .latin) : .cyrillic
        }
    }

    func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Editing rules

    func update(_ profile: Profile) throws {
        var all = profiles
        guard let index = all.firstIndex(where: { $0.id == profile.id }) else { return }
        all[index] = profile
        try save(all)
    }

    /// The rules this alphabet came with, if Harf ships one with this id.
    func original(of id: String) -> Profile? {
        ProfileStore.builtIn().first { $0.id == id }
    }

    func restoreOriginal(_ id: String) throws {
        guard let original = original(of: id) else { return }
        try update(original)
    }

    private func save(_ all: [Profile]) throws {
        defer { profiles = store.profiles; applyMode() }
        try store.save(all)
    }

    // MARK: Accessibility access

    /// Starts reading the keyboard, or keeps checking until macOS allows it.
    /// With `prompt`, macOS also adds Harf to the Accessibility list and shows its own alert.
    func startHook(prompt: Bool) {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) && hook.start() {
            hasAccess = true
            return
        }
        hasAccess = false
        guard accessTimer == nil else { return }
        accessTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self, AXIsProcessTrusted(), self.hook.start() else { return }
            timer.invalidate()
            self.accessTimer = nil
            self.hasAccess = true
        }
    }

    func openAccessibilitySettings() {
        // Asking with a prompt also puts Harf in the list (switched off), so there is something to turn on.
        startHook(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Login item

    func setOpensAtLogin(_ on: Bool) throws {
        defer { opensAtLogin = SMAppService.mainApp.status == .enabled }
        if on {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    func refreshLoginItem() {
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
