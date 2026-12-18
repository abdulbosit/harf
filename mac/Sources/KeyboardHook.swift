import AppKit
import ApplicationServices

/// Watches every key press system-wide (needs Accessibility access) and rewrites
/// letters according to the active TypingSession.
final class KeyboardHook {
    /// nil = off: keys pass through untouched (the toggle key still works).
    var session: TypingSession?
    /// A lone tap of right ⌥ Option: switch Harf on or off.
    var onToggle: (() -> Void)?
    /// Right ⌥ Option held on its own for half a second: start dictating.
    var onHoldStart: (() -> Void)?
    /// The held key was let go, or (hands-free) tapped again: finish dictating.
    var onHoldEnd: (() -> Void)?
    /// Another key or a click came while dictating: it was a shortcut, or the cursor moved, so stop at once.
    var onHoldCancel: (() -> Void)?
    /// Right ⌥ tapped twice: dictate hands-free until it is tapped again.
    var onDoubleTap: (() -> Void)?
    /// ⇧ held and right ⌥ tapped: convert the selected text to the other alphabet.
    var onShiftTap: (() -> Void)?
    /// Set while dictating hands-free: a tap of right ⌥ then stops it, and other keys and clicks cancel it.
    var handsFree = false
    /// Return true to leave typing alone for now (e.g. while editing rules in Settings).
    var isSuspended: (() -> Bool)?
    /// True right after dictation typed something, until a key, a click or another app:
    /// the next dictation then goes on after it with a space.
    var followsDictation = false

    var isRunning: Bool { tap != nil }

    private var tap: CFMachPort?
    private let source = CGEventSource(stateID: .privateState)
    /// Stamped on the events Harf types itself, so it never rewrites its own output.
    private static let marker: Int64 = 0x4841_5246 // "HARF"
    private var rightOptionDownAt: TimeInterval?
    /// A tap is shorter than this; a hold that lasts this long starts dictation.
    private static let holdTime: TimeInterval = 0.5
    private var holdTimer: DispatchWorkItem?
    private var isHolding = false
    /// Two taps closer than this are a double tap. A single tap's toggle waits this long to be sure.
    private static let doubleTapTime: TimeInterval = 0.35
    private var lastTapAt: TimeInterval?
    private var pendingToggle: DispatchWorkItem?
    private var shiftWithOption = false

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
            toggleNow()
            interruptHold()
            followsDictation = false
            session?.reset()
            return pass
        case .flagsChanged:
            handleModifier(event)
            return pass
        case .keyDown:
            if event.getIntegerValueField(.eventSourceUserData) == Self.marker { return pass }
            // A tap's toggle still waiting for a second tap happens now, before this key is typed.
            toggleNow()
            interruptHold()
            followsDictation = false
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

    /// Right ⌥ Option on its own: a tap toggles Harf on/off, a double tap dictates hands-free, holding it dictates
    /// until it is let go. With ⇧ held, a tap converts the selected text.
    private func handleModifier(_ event: CGEvent) {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        guard keyCode == Key.rightOption else {
            // Another modifier with right ⌥ (⌘⌥, ⌃⌥…) is the start of a shortcut; while dictating hands-free,
            // it is the start of typing. (⇧ pressed first, then a tap of right ⌥, is the convert shortcut.)
            interruptHold()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if event.flags.contains(.maskAlternate) {
            rightOptionDownAt = now
            shiftWithOption = event.flags.contains(.maskShift)
            guard !shiftWithOption else { return }
            let timer = DispatchWorkItem { [weak self] in
                guard let self, self.rightOptionDownAt == now else { return }
                self.isHolding = true
                self.toggleNow()
                self.onHoldStart?()
            }
            holdTimer?.cancel()
            holdTimer = timer
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdTime, execute: timer)
            return
        }
        holdTimer?.cancel()
        holdTimer = nil
        if isHolding {
            isHolding = false
            rightOptionDownAt = nil
            DispatchQueue.main.async { self.onHoldEnd?() }
            return
        }
        guard let downAt = rightOptionDownAt, now - downAt < Self.holdTime else { return }
        rightOptionDownAt = nil
        if shiftWithOption {
            DispatchQueue.main.async { self.onShiftTap?() }
        } else if handsFree {
            lastTapAt = nil
            DispatchQueue.main.async { self.onHoldEnd?() }
        } else if let last = lastTapAt, now - last < Self.doubleTapTime {
            lastTapAt = nil
            pendingToggle?.cancel()
            pendingToggle = nil
            DispatchQueue.main.async { self.onDoubleTap?() }
        } else {
            lastTapAt = now
            let toggle = DispatchWorkItem { [weak self] in
                self?.pendingToggle = nil
                self?.onToggle?()
            }
            pendingToggle = toggle
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.doubleTapTime, execute: toggle)
        }
    }

    /// A single tap's toggle that is still waiting for a possible second tap happens at once.
    private func toggleNow() {
        guard let toggle = pendingToggle else { return }
        pendingToggle = nil
        lastTapAt = nil
        toggle.cancel()
        onToggle?()
    }

    /// Right ⌥ was part of something else, or the cursor may have moved: no toggle, and no dictation.
    private func interruptHold() {
        rightOptionDownAt = nil
        holdTimer?.cancel()
        holdTimer = nil
        if isHolding || handsFree {
            isHolding = false
            DispatchQueue.main.async { self.onHoldCancel?() }
        }
    }

    /// Changes what dictation typed: `delete` backspaces, then `insert`, as if from the keyboard.
    /// The text goes a few characters per key event: some apps drop longer ones.
    func replaceTyped(delete: Int, insert: String) {
        session?.reset()
        for _ in 0..<delete { postOutside(keyCode: CGKeyCode(Key.backspace), units: []) }
        var chunk: [UInt16] = []
        for character in insert {
            let units = Array(String(character).utf16)
            if chunk.count + units.count > 16 {
                postOutside(keyCode: 0, units: chunk)
                chunk.removeAll()
            }
            chunk += units
        }
        if !chunk.isEmpty { postOutside(keyCode: 0, units: chunk) }
    }

    /// Presses ⌘ and a key (C to copy, V to paste) in the app in front.
    func pressCommand(_ keyCode: CGKeyCode) {
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown) else { continue }
            event.flags = .maskCommand
            event.post(tap: .cgSessionEventTap)
        }
    }

    /// Posts a key press from outside the tap. With no flags, so a held ⌥ doesn't turn Backspace into "delete word".
    private func postOutside(keyCode: CGKeyCode, units: [UInt16]) {
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown) else { continue }
            event.flags = []
            if !units.isEmpty {
                units.withUnsafeBufferPointer {
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress)
                }
            }
            event.post(tap: .cgSessionEventTap)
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
