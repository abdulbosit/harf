import AppKit
import Combine
import SwiftUI

/// What the listening bar shows. Changed on the main thread while dictating.
final class LiveDictation: ObservableObject {
    @Published var state: Dictation.State = .idle
    /// The language's badge (OʻZ, EN…), or "" while Harf is still finding out which language it is.
    @Published private(set) var badge = ""
    /// How loud the voice is, 0…1. It rises at once and falls slowly, so the bars don't flicker.
    @Published private(set) var level: Float = 0

    func begin(badge: String) {
        self.badge = badge
        level = 0
    }

    func heard(badge: String) {
        self.badge = badge
    }

    func hear(level new: Float) {
        level = max(new, level * 0.82)
    }
}

/// A small bar at the bottom of the screen while dictating, drawn as one of Harf's keys: it sinks while right ⌥
/// is held and pops up when it is let go. It shows the language and the voice, not the words: those are typed
/// where the cursor is. It floats over everything, never takes the keyboard and lets clicks through.
final class DictationBar {
    private let live: LiveDictation
    private let panel: NSPanel
    private var watching: AnyCancellable?
    private var hiding: DispatchWorkItem?

    init(live: LiveDictation) {
        self.live = live
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 100),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: DictationBarView(live: live))
        // Published values announce a change before it is made: the panel is on screen before the bar animates in.
        watching = live.$state.removeDuplicates().sink { [weak self] state in self?.willShow(state) }
    }

    private func willShow(_ state: Dictation.State) {
        hiding?.cancel()
        switch state {
        case .listening:
            place()
            panel.orderFrontRegardless()
        case .finishing:
            break
        case .idle:
            // Let the bar animate away first.
            let hide = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
            hiding = hide
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: hide)
        }
    }

    /// Bottom centre of the screen the pointer is on, just above the Dock.
    private func place() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY + 12))
    }
}

struct DictationBarView: View {
    @ObservedObject var live: LiveDictation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: Bool { live.state != .idle }
    private var listening: Bool { live.state == .listening }

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            if shown {
                bar.transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .scale(scale: 0.88, anchor: .bottom).combined(with: .offset(y: 16)).combined(with: .opacity),
                    removal: .offset(y: 10).combined(with: .opacity)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 16) // room for the key's shadow
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.72), value: shown)
    }

    private var bar: some View {
        HStack(spacing: 14) {
            ZStack {
                if live.badge.isEmpty {
                    // Listening for which language it is.
                    Image(systemName: "globe")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 26 * 0.26, style: .continuous).fill(Brand.tile))
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    BadgeChip(text: live.badge, height: 26)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6), value: live.badge)
            VoiceBars(level: listening ? live.level : 0, moving: listening && !reduceMotion)
                .frame(width: 76, height: 26)
        }
        .padding(.leading, 10)
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        .keycap(depth: 5, radius: 15, pressed: listening)
        .animation(.easeOut(duration: 0.12), value: listening)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(listening ? tr("mac.badge.listening") : tr("mac.badge.working"))
    }
}

/// Bars that move with the voice: tallest in the middle, each swaying a little on its own so they look alive.
/// Without `moving` (Reduce Motion, or once the key is let go) they only follow the loudness.
private struct VoiceBars: View {
    let level: Float
    let moving: Bool
    private static let shape: [Double] = [0.4, 0.6, 0.8, 0.95, 1, 0.95, 0.8, 0.6, 0.4]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !moving)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let count = Self.shape.count
                let width: CGFloat = 4
                let gap = (size.width - width * CGFloat(count)) / CGFloat(count - 1)
                let ink = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [Brand.turquoise, Brand.deepBlue]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
                for i in 0..<count {
                    let sway = moving ? 0.7 + 0.3 * sin(time * 9 + Double(i) * 1.3) : 1
                    let amount = max(0.16, Double(level) * Self.shape[i] * sway)
                    let height = max(width, size.height * amount)
                    let rect = CGRect(x: CGFloat(i) * (width + gap), y: (size.height - height) / 2, width: width, height: height)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: ink)
                }
            }
        }
    }
}
