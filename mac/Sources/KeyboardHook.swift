import AppKit
import ApplicationServices

/// Watches every key press system-wide (needs Accessibility access) and rewrites
/// letters according to the active TypingSession.
final class KeyboardHook {
    /// nil = off: keys pass through untouched (the toggle key still works).
    var session: TypingSession?
    /// Called when the toggle key (a lone tap of right ⌥ Option) is pressed.
    var onToggle: (() -> Void)?
    /// Return true to leave typing alone for now (e.g. while editing rules in Settings).
    var isSuspended: (() -> Bool)?

    var isRunning: Bool { tap != nil }

    private var tap: CFMachPort?
    private let source = CGEventSource(stateID: .privateState)
    /// Stamped on the events Harf types itself, so it never rewrites its own output.
    private static let marker: Int64 = 0x4841_5246 // "HARF"
    private var rightOptionDownAt: TimeInterval?

    private enum Key {
        static let backspace: Int64 = 51
        static let rightOption: Int64 = 61
        /// Keys that move the cursor or end a word: forget the current word.
        static let wordBreakers: Set<Int64> = [
            36, 76,                  // Return, Enter
            48, 49, 53,              // Tab, Space, Escape
            115, 119, 116, 121, 117, // Home, End, Page Up, Page Down, Forward Delete
            123, 124, 125, 126,      // arrows
        ]
    }

    init() {
        source?.userData = Self.marker
    }

    /// Returns false when macOS refuses (no Accessibility access yet).
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon in
                let hook = Unmanaged<KeyboardHook>.fromOpaque(refcon!).takeUnretainedValue()
                return hook.handle(proxy: proxy, type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        return true
    }

    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            session?.reset()
            return pass
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // A click can move the cursor anywhere.
            rightOptionDownAt = nil
            session?.reset()
            return pass
        case .flagsChanged:
            handleModifier(event)
            return pass
        case .keyDown:
            rightOptionDownAt = nil
            if event.getIntegerValueField(.eventSourceUserData) == Self.marker { return pass }
            return handleKeyDown(proxy: proxy, event: event) ? nil : pass
        default:
            return pass
        }
    }

    /// Returns true when the original key was swallowed.
    private func handleKeyDown(proxy: CGEventTapProxy, event: CGEvent) -> Bool {
        guard let session else { return false }
        if isSuspended?() == true {
            session.reset()
            return false
        }

        // Shortcuts (⌘C, ⌃A, ⌥-letters) are not typing.
        if !event.flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty {
            session.reset()
            return false
        }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if keyCode == Key.backspace {
            session.backspace()
            return false
        }
        if Key.wordBreakers.contains(keyCode) {
            session.reset()
            return false
        }
        guard let text = event.typedText, text.count == 1, let ch = text.first else {
            session.reset()
            return false
        }
        switch session.type(ch) {
        case .passThrough:
            return false
        case let .replace(deleteCount, insert):
            for _ in 0..<deleteCount { post(proxy, keyCode: CGKeyCode(Key.backspace), text: nil) }
            for c in insert { post(proxy, keyCode: 0, text: String(c)) }
            return true
        }
    }

    /// A quick tap of right ⌥ Option on its own toggles Harf on/off.
    private func handleModifier(_ event: CGEvent) {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        guard keyCode == Key.rightOption else {
            rightOptionDownAt = nil
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if event.flags.contains(.maskAlternate) {
            rightOptionDownAt = now
        } else if let downAt = rightOptionDownAt, now - downAt < 0.5 {
            rightOptionDownAt = nil
            DispatchQueue.main.async { self.onToggle?() }
        }
    }

    /// Posts a key press right after this tap, so it lands before any key the user types next.
    private func post(_ proxy: CGEventTapProxy, keyCode: CGKeyCode, text: String?) {
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown) else { continue }
            event.flags = []
            if let text {
                let units = Array(text.utf16)
                units.withUnsafeBufferPointer {
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress)
                }
            }
            event.tapPostEvent(proxy)
        }
    }
}

private extension CGEvent {
    /// The character this key press types with the current keyboard layout.
    var typedText: String? {
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 8)
        keyboardGetUnicodeString(maxStringLength: buffer.count, actualStringLength: &length, unicodeString: &buffer)
        return length > 0 ? String(utf16CodeUnits: buffer, count: length) : nil
    }
}
