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

    init() {
        // The language chosen before, or else the best match for this Mac's languages.
        let saved = UserDefaults.standard.string(forKey: "language")
        language = saved.flatMap { Strings.supports($0) ? $0 : nil } ?? Strings.match(Locale.preferredLanguages)
        Strings.current = language
        activeId = defaults.string(forKey: "activeProfile")
        hook.onToggle = { [weak self] in self?.toggle() }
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
