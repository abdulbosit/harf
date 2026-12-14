import AppKit
import SwiftUI

// Harf's look: the keycaps from the app icon. Rules are drawn as bilingual keys
// (what you press in the corner, what you get in the middle); everything else is plain macOS.

extension Color {
    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}

private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
}

enum Brand {
    static let turquoise = Color(nsColor: rgb(38, 189, 207))
    static let deepBlue = Color(nsColor: rgb(26, 84, 166))
    /// The navy of the Ў key: the letter Harf writes.
    static let ink = Color.adaptive(light: rgb(23, 54, 122), dark: rgb(158, 199, 255))
    /// The teal of the Ö key.
    static let teal = Color.adaptive(light: rgb(13, 133, 158), dark: rgb(92, 214, 230))
    static let tile = LinearGradient(colors: [turquoise, deepBlue], startPoint: .top, endPoint: .bottom)

    static let keyFaceTop = Color.adaptive(light: rgb(255, 255, 255), dark: rgb(84, 90, 102))
    static let keyFaceBottom = Color.adaptive(light: rgb(232, 239, 247), dark: rgb(66, 71, 82))
    static let keySide = Color.adaptive(light: rgb(189, 204, 227), dark: rgb(36, 39, 46))
    static let keyLegend = Color.adaptive(light: rgb(96, 112, 140), dark: rgb(170, 178, 192))

    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// Paints a keycap behind content: a light face sitting on a darker base.
/// When pressed, the face sinks onto the base, like a real key.
struct KeycapBackground: ViewModifier {
    var depth: CGFloat
    var radius: CGFloat
    var pressed = false
    var highlighted = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(LinearGradient(colors: [Brand.keyFaceTop, Brand.keyFaceBottom],
                                                  startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(highlighted ? Brand.teal : Color.black.opacity(0.06),
                                        lineWidth: highlighted ? 2 : 0.5))
            .offset(y: pressed ? depth : 0)
            .background(shape.fill(Brand.keySide).offset(y: depth))
            .padding(.bottom, depth)
            .shadow(color: .black.opacity(pressed ? 0.08 : 0.16), radius: depth * 1.2, y: depth * 0.8)
    }
}

extension View {
    func keycap(depth: CGFloat = 3, radius: CGFloat = 8, pressed: Bool = false, highlighted: Bool = false) -> some View {
        modifier(KeycapBackground(depth: depth, radius: radius, pressed: pressed, highlighted: highlighted))
    }
}

/// Buttons that look and press like keys.
struct KeyButtonStyle: ButtonStyle {
    var depth: CGFloat = 3
    var radius: CGFloat = 9
    var highlighted = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .keycap(depth: depth, radius: radius, pressed: configuration.isPressed, highlighted: highlighted)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A small key with one legend, for writing key presses in text: [s] [h], [right ⌥].
struct Keycap: View {
    let label: String
    var size: CGFloat = 22

    var body: some View {
        Text(label)
            .font(Brand.rounded(size * 0.56, .semibold))
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, size * 0.3)
            .frame(minWidth: size, minHeight: size)
            .keycap(depth: max(2, size * 0.1), radius: size * 0.26)
    }
}

/// Every character of a combination as its own key: "sh" -> [s][h].
struct KeyCombo: View {
    let keys: String
    var size: CGFloat = 22

    var body: some View {
        HStack(spacing: size * 0.18) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, ch in
                Keycap(label: String(ch), size: size)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keys)
    }
}

/// A rule drawn as a bilingual key: the Latin you press in the corner, the letter you get in the middle.
struct RuleKeyFace: View {
    let typed: String
    let result: String
    var width: CGFloat = 66
    var height: CGFloat = 62

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(typed)
                .font(Brand.rounded(max(10, height * 0.19), .semibold))
                .foregroundStyle(Brand.keyLegend)
                .lineLimit(1)
                .padding(.leading, width * 0.12)
                .padding(.top, height * 0.1)
            Text(result)
                .font(Brand.rounded(height * 0.43, .semibold))
                .foregroundStyle(Brand.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .padding(.horizontal, 6)
                .padding(.top, height * 0.22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("key.a11y", typed, result))
    }
}

/// The menu bar badge of an alphabet (ЎЗ, OʻZ, ÖZ) on the icon's gradient.
struct BadgeChip: View {
    let text: String
    var height: CGFloat = 20

    var body: some View {
        Text(text)
            .font(Brand.rounded(height * 0.44, .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, height * 0.16)
            .frame(minWidth: height, minHeight: height, maxHeight: height)
            .background(RoundedRectangle(cornerRadius: height * 0.26, style: .continuous).fill(Brand.tile))
            .accessibilityHidden(true)
    }
}

/// A rounded-square symbol, like the icons in System Settings' sidebar.
struct SidebarSymbol: View {
    let systemName: String
    var color: Color = .gray
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(color.gradient))
            .accessibilityHidden(true)
    }
}

/// Sample text that shows how the alphabets differ.
enum Samples {
    static let words = "o'g'il choy shahar"

    static func convert(_ text: String, with profile: Profile) -> String {
        Transliterator(profile: profile).convert(text)
    }
}
