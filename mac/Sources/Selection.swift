import AppKit

/// Converts the text selected in any app: copies it (⌘C), rewrites it into another alphabet, pastes it back (⌘V),
/// then puts back what was on the clipboard before. Works wherever copy and paste do.
final class SelectionConverter {
    private let hook: KeyboardHook
    private var busy = false

    init(hook: KeyboardHook) {
        self.hook = hook
    }

    /// `target` picks the alphabet to convert to from the one the selection is in.
    func convert(with converter: AlphabetConverter, to target: @escaping (UzbekAlphabet) -> UzbekAlphabet) {
        guard !busy else { return }
        busy = true
        let pasteboard = NSPasteboard.general
        let saved = Self.contents(of: pasteboard)
        let before = pasteboard.changeCount
        hook.pressCommand(Key.c)
        waitForCopy(on: pasteboard, after: before, tries: 25) { [weak self] copied in
            guard let self else { return }
            guard let copied, !copied.isEmpty else {
                // Nothing was selected, so nothing was copied: the clipboard is as it was.
                self.busy = false
                NSSound.beep()
                return
            }
            let converted = converter.convert(copied, to: target(AlphabetConverter.alphabet(of: copied)))
            guard converted != copied else {
                Self.restore(saved, to: pasteboard)
                self.busy = false
                NSSound.beep()
                return
            }
            pasteboard.clearContents()
            pasteboard.setString(converted, forType: .string)
            let ours = pasteboard.changeCount
            self.hook.pressCommand(Key.v)
            // Give the app time to paste before the clipboard gets its old contents back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if pasteboard.changeCount == ours { Self.restore(saved, to: pasteboard) }
                self.busy = false
            }
        }
    }

    private enum Key {
        static let c: CGKeyCode = 8
        static let v: CGKeyCode = 9
    }

    /// Waits up to `tries` × 20 ms for the app to copy the selection.
    private func waitForCopy(on pasteboard: NSPasteboard, after count: Int, tries: Int, then done: @escaping (String?) -> Void) {
        if pasteboard.changeCount != count {
            done(pasteboard.string(forType: .string))
        } else if tries == 0 {
            done(nil)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                self?.waitForCopy(on: pasteboard, after: count, tries: tries - 1, then: done)
            }
        }
    }

    private static func contents(of pasteboard: NSPasteboard) -> [[(NSPasteboard.PasteboardType, Data)]] {
        (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
    }

    private static func restore(_ saved: [[(NSPasteboard.PasteboardType, Data)]], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let items = saved.map { entries -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entries { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }
}
