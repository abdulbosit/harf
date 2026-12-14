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
    private let router = SettingsRouter()
    private var statusItem: NSStatusItem!
    private var reloadTimer: Timer?
    private var changes: AnyCancellable?
    private var languageChanges: AnyCancellable?
    private var welcomeWindow: NSWindow?
    private var settingsWindow: NSWindow?

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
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
        ) { [weak self] _ in self?.model.hook.session?.reset() }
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

        menu.addItem(.separator())
        menu.addItem(item(tr("menu.editRules"), #selector(editRules)))
        let settings = item(tr("common.settings"), #selector(showSettings(_:)))
        settings.keyEquivalent = ","
        menu.addItem(settings)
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
            let view = SettingsView(model: model, router: router, onShowWelcome: { [weak self] in self?.showWelcome() })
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
