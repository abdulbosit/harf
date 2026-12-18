import AppKit
import Combine
import SwiftUI

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private static var instance: AppDelegate!

    static func main() {
        let app = NSApplication.shared
        instance = AppDelegate()
        app.delegate = instance
        app.setActivationPolicy(.accessory) // menu bar only, no Dock icon
        app.run()
    }

    private let model = AppModel()
    private let updater = Updater()
    private var updateChanges: AnyCancellable?
    private let router = SettingsRouter()
    private var statusItem: NSStatusItem!
    private var reloadTimer: Timer?
    private var changes: AnyCancellable?
    private var languageChanges: AnyCancellable?
    private var dictationProblems: AnyCancellable?
    private var dictationBar: DictationBar?
    private var welcomeWindow: NSWindow?
    private var settingsWindow: NSWindow?

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Writing to a speech helper that has died must fail, not end Harf.
        signal(SIGPIPE, SIG_IGN)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        NSApp.mainMenu = makeMainMenu()

        do {
            try model.loadRules()
        } catch {
            model.useBuiltInRules()
            showError(tr("error.readBuiltIn"), error)
        }

        changes = model.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.updateBadge() }
        }
        // The menus and window titles are AppKit's, so they are rewritten when the language changes.
        languageChanges = model.$language.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.languageDidChange()
        }
        dictationBar = DictationBar(live: model.live)
        updater.onAvailable = { [weak self] release in self?.offerUpdate(release) }
        updater.onFailed = { [weak self] error, release in self?.updateFailed(error, release) }
        updater.start()
        dictationProblems = model.$dictationProblem.compactMap { $0 }.receive(on: DispatchQueue.main).sink { [weak self] problem in
            self?.model.dictationProblem = nil
            self?.showDictationProblem(problem)
        }
        // While Settings is in front, keys are left alone so rules can be typed in plain Latin.
        model.hook.isSuspended = { [weak self] in self?.settingsWindow?.isKeyWindow == true }

        // The welcome window explains the Accessibility step; macOS's own alert is for later launches.
        model.startHook(prompt: model.didShowWelcome)
        updateBadge()
        if !model.didShowWelcome { showWelcome() }

        reloadTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.reloadIfFileChanged()
        }
        // Switching apps moves the cursor: forget the half-typed word.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.model.hook.session?.reset()
            self?.model.hook.followsDictation = false
        }
    }

    /// Opening Harf again from Finder or Launchpad shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showSettings(nil) }
        return true
    }

    private func languageDidChange() {
        NSApp.mainMenu = makeMainMenu()
        welcomeWindow?.title = tr("welcome.windowTitle")
        settingsWindow?.title = tr("settings.windowTitle")
        updateBadge()
    }

    private func updateBadge() {
        guard let button = statusItem?.button else { return }
        // While dictating, a microphone: red while listening, grey while turning speech into text.
        if model.dictationState != .idle {
            let listening = model.dictationState == .listening
            let symbol = NSImage(systemSymbolName: listening ? "mic.fill" : "ellipsis.circle",
                                 accessibilityDescription: tr(listening ? "mac.badge.listening" : "mac.badge.working"))
            button.image = symbol?.withSymbolConfiguration(.init(pointSize: 14, weight: .semibold))
            button.contentTintColor = listening ? .systemRed : .secondaryLabelColor
            button.imagePosition = .imageOnly
            button.toolTip = tr(listening ? "mac.badge.listening" : "mac.badge.working")
            return
        }
        button.image = nil
        button.contentTintColor = nil
        button.imagePosition = .noImage
        let active = model.activeProfile
        let text: String
        let color: NSColor
        if !model.hasAccess {
            text = "⚠︎ Harf"
            color = .systemOrange
            button.toolTip = tr("mac.badge.noAccess")
        } else if let active {
            text = active.badge
            color = .labelColor
            button.toolTip = tr("mac.badge.on", active.name)
        } else {
            text = "EN"
            color = .secondaryLabelColor
            button.toolTip = tr("mac.badge.off")
        }
        button.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: color,
        ])
    }

    // MARK: Rules file

    private func reloadIfFileChanged() {
        guard model.store.fileChanged else { return }
        do {
            try model.loadRules()
        } catch {
            showError(tr("error.readKept"), error)
        }
    }

    // MARK: Menu bar menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        switch updater.status {
        case let .available(version):
            menu.addItem(item(tr("mac.update.menu", version), #selector(installUpdate)))
            menu.addItem(.separator())
        case let .downloading(version, percent):
            let note = NSMenuItem(title: tr("mac.update.downloading", version, percent), action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
            menu.addItem(.separator())
        default:
            break
        }

        if !model.hasAccess {
            let note = NSMenuItem(title: tr("mac.menu.noAccess"), action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
            menu.addItem(item(tr("mac.menu.allowAccess"), #selector(allowAccess)))
            menu.addItem(.separator())
        }

        let off = item(tr("menu.off"), #selector(selectProfile(_:)))
        off.state = model.activeId == nil ? .on : .off
        menu.addItem(off)
        for profile in model.profiles {
            let entry = item("\(profile.name)   \(profile.badge)", #selector(selectProfile(_:)))
            entry.representedObject = profile.id
            entry.state = profile.id == model.activeId ? .on : .off
            menu.addItem(entry)
        }

        menu.addItem(.separator())
        let hint = NSMenuItem(title: tr("mac.menu.hint"), action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        if model.dictationOn {
            let dictationHint = NSMenuItem(title: tr("mac.menu.dictationHint"), action: nil, keyEquivalent: "")
            dictationHint.isEnabled = false
            menu.addItem(dictationHint)
        }

        menu.addItem(.separator())
        let convertMenu = NSMenu()
        for alphabet in [UzbekAlphabet.cyrillic, .latin, .new] {
            let entry = item(alphabet.name, #selector(convertSelection(_:)))
            entry.representedObject = alphabet.rawValue
            convertMenu.addItem(entry)
        }
        convertMenu.addItem(.separator())
        let convertHint = NSMenuItem(title: tr("mac.menu.convertHint"), action: nil, keyEquivalent: "")
        convertHint.isEnabled = false
        convertMenu.addItem(convertHint)
        let convert = submenu(convertMenu, tr("mac.menu.convert"))
        convert.isEnabled = model.hasAccess
        menu.addItem(convert)

        let dictationMenu = NSMenu()
        for language in DictationLanguage.allCases {
            let entry = item(language.name, #selector(selectDictationLanguage(_:)))
            entry.representedObject = language.rawValue
            entry.state = model.dictationOn && model.dictationLanguage == language ? .on : .off
            dictationMenu.addItem(entry)
        }
        // How Uzbek is written: under its own heading, as it applies to detected Uzbek too.
        dictationMenu.addItem(.separator())
        let alphabetHeading = NSMenuItem(title: tr("dictation.alphabet"), action: nil, keyEquivalent: "")
        alphabetHeading.isEnabled = false
        dictationMenu.addItem(alphabetHeading)
        for alphabet in UzbekAlphabet.allCases {
            let entry = item(alphabet.name, #selector(selectUzbekAlphabet(_:)))
            entry.representedObject = alphabet.rawValue
            entry.state = model.uzbekAlphabet == alphabet ? .on : .off
            entry.indentationLevel = 1
            dictationMenu.addItem(entry)
        }
        dictationMenu.addItem(.separator())
        let dictationOff = item(tr("dictation.off"), #selector(selectDictationLanguage(_:)))
        dictationOff.state = model.dictationOn ? .off : .on
        dictationMenu.addItem(dictationOff)
        menu.addItem(submenu(dictationMenu, tr("dictation.title")))

        menu.addItem(.separator())
        menu.addItem(item(tr("menu.editRules"), #selector(editRules)))
        let settings = item(tr("common.settings"), #selector(showSettings(_:)))
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(item(tr("mac.update.check"), #selector(checkForUpdates)))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: tr("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func selectProfile(_ sender: NSMenuItem) {
        model.select(sender.representedObject as? String)
    }

    /// A language turns dictation on in it; the item without one turns dictation off.
    @objc private func selectDictationLanguage(_ sender: NSMenuItem) {
        if let language = (sender.representedObject as? String).flatMap(DictationLanguage.init) {
            model.dictationLanguage = language
            model.dictationOn = true
        } else {
            model.dictationOn = false
        }
    }

    /// The menu closes first, so the app with the selection is in front again when Harf copies it.
    @objc private func convertSelection(_ sender: NSMenuItem) {
        guard let alphabet = (sender.representedObject as? String).flatMap(UzbekAlphabet.init) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.model.convertSelection(to: alphabet)
        }
    }

    @objc private func selectUzbekAlphabet(_ sender: NSMenuItem) {
        if let alphabet = (sender.representedObject as? String).flatMap(UzbekAlphabet.init) {
            model.uzbekAlphabet = alphabet
        }
    }

    // MARK: Updates

    @objc private func checkForUpdates() {
        updater.check(byHand: true)
        // By hand, "nothing new" is said too.
        updateChanges = updater.$status.dropFirst().first { $0 != .checking }.receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, status == .upToDate else { return }
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = tr("mac.update.latest", self.updater.version)
                alert.addButton(withTitle: tr("common.ok"))
                alert.runModal()
            }
    }

    @objc private func installUpdate() {
        if let release = updater.release { updater.install(release) }
    }

    private func offerUpdate(_ release: Updater.Release) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.icon = NSApp.applicationIconImage
        alert.messageText = tr("mac.update.available", release.version)
        alert.informativeText = tr("mac.update.availableBody", updater.version)
        alert.addButton(withTitle: tr("mac.update.install"))
        alert.addButton(withTitle: tr("mac.update.later"))
        alert.addButton(withTitle: tr("mac.update.notes"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: updater.install(release)
        case .alertThirdButtonReturn: NSWorkspace.shared.open(release.page)
        default: break
        }
    }

    private func updateFailed(_ error: Error, _ release: Updater.Release?) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = tr(release == nil ? "mac.update.checkFailed" : "mac.update.failed")
        alert.informativeText = describe(error) + (release == nil ? "" : "\n\n" + tr("mac.update.manual"))
        alert.addButton(withTitle: tr("mac.update.openPage"))
        alert.addButton(withTitle: tr("common.cancel"))
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release?.page ?? Updater.downloads) }
    }

    private func showDictationProblem(_ problem: Dictation.Problem) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        switch problem {
        case .microphoneDenied:
            alert.messageText = tr("mac.dictation.micDenied")
            alert.informativeText = tr("mac.dictation.micDeniedNote")
            alert.addButton(withTitle: tr("mac.openSystemSettings"))
            alert.addButton(withTitle: tr("common.cancel"))
            if alert.runModal() == .alertFirstButtonReturn { model.openMicrophoneSettings() }
            return
        case .noMicrophone:
            alert.messageText = tr("dictation.noMic")
        case let .failed(error):
            alert.messageText = tr("dictation.failed")
            alert.informativeText = describe(error)
        }
        alert.addButton(withTitle: tr("common.ok"))
        alert.runModal()
    }

    @objc private func allowAccess() {
        if model.didShowWelcome {
            model.openAccessibilitySettings()
        } else {
            showWelcome()
        }
    }

    @objc private func editRules() {
        router.page = .alphabet(model.activeId ?? model.profiles.first?.id ?? "")
        showSettings(nil)
    }

    // MARK: Windows

    private func showWelcome() {
        if welcomeWindow == nil {
            let view = WelcomeView(model: model, onFinish: { [weak self] in
                self?.model.didShowWelcome = true
                self?.welcomeWindow?.close()
            }, onOpenSettings: { [weak self] in
                self?.model.didShowWelcome = true
                self?.welcomeWindow?.close()
                self?.showSettings(nil)
            })
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 620),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.title = tr("welcome.windowTitle")
            window.isMovableByWindowBackground = true
            window.contentView = NSHostingView(rootView: view)
            welcomeWindow = setUp(window)
        }
        present(welcomeWindow!)
    }

    @objc private func showSettings(_ sender: Any?) {
        if settingsWindow == nil {
            let view = SettingsView(model: model, updater: updater, router: router,
                                    onShowWelcome: { [weak self] in self?.showWelcome() })
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = tr("settings.windowTitle")
            window.contentViewController = NSHostingController(rootView: view)
            window.setContentSize(NSSize(width: 860, height: 620))
            window.toolbarStyle = .unified
            window.setFrameAutosaveName("HarfSettings")
            settingsWindow = setUp(window)
        }
        present(settingsWindow!)
    }

    private func setUp(_ window: NSWindow) -> NSWindow {
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    /// While a window is open Harf shows in the Dock and ⌘-Tab, like a normal app.
    private func present(_ window: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === welcomeWindow { model.didShowWelcome = true }
        DispatchQueue.main.async {
            let open = [self.welcomeWindow, self.settingsWindow].contains { $0?.isVisible == true }
            if !open { NSApp.setActivationPolicy(.accessory) }
        }
    }

    /// The menus shown while a window is open; Edit makes copy and paste work in text fields.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let app = NSMenu()
        app.addItem(withTitle: tr("settings.about"), action: #selector(showAbout), keyEquivalent: "").target = self
        app.addItem(withTitle: tr("mac.update.check"), action: #selector(checkForUpdates), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: tr("common.settings"), action: #selector(showSettings(_:)), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: tr("mac.menu.hide"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: tr("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu(app, "Harf"))

        let edit = NSMenu(title: tr("mac.menu.edit"))
        edit.addItem(withTitle: tr("mac.menu.undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: tr("mac.menu.redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: tr("mac.menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("mac.menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("mac.menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("mac.menu.selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu(edit, tr("mac.menu.edit")))

        let window = NSMenu(title: tr("mac.menu.window"))
        window.addItem(withTitle: tr("mac.menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: tr("mac.menu.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(submenu(window, tr("mac.menu.window")))
        NSApp.windowsMenu = window
        return main
    }

    private func submenu(_ menu: NSMenu, _ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @objc private func showAbout() {
        router.page = .about
        showSettings(nil)
    }

    private func showError(_ title: String, _ error: Error) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = describe(error)
        alert.addButton(withTitle: tr("common.ok"))
        alert.runModal()
    }
}
