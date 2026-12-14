// Draws the Harf icon: two keycaps on a turquoise-to-blue tile, Ў (Cyrillic) behind
// and Ö (new Latin alphabet) in front. Writes the Mac .iconset PNGs, the Windows .ico
// and a preview. Run icon/make-icons.sh rather than this file directly.
import AppKit
import CoreText

enum Platform { case mac, windows }

struct Palette {
    static let tileTop = NSColor(srgbRed: 0.15, green: 0.74, blue: 0.81, alpha: 1)     // turquoise
    static let tileBottom = NSColor(srgbRed: 0.10, green: 0.33, blue: 0.65, alpha: 1)  // deep blue
    static let capTop = NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1)
    static let capBottom = NSColor(srgbRed: 0.91, green: 0.94, blue: 0.97, alpha: 1)
    static let capSide = NSColor(srgbRed: 0.74, green: 0.80, blue: 0.89, alpha: 1)
    static let cyrillic = NSColor(srgbRed: 0.09, green: 0.21, blue: 0.48, alpha: 1)    // navy Ў
    static let newAlphabet = NSColor(srgbRed: 0.05, green: 0.52, blue: 0.62, alpha: 1) // teal Ö
}

func roundedFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let rounded = base.fontDescriptor.withDesign(.rounded), let font = NSFont(descriptor: rounded, size: size) {
        return font
    }
    return base
}

/// Draws text so its visible glyphs are centered on `center`.
func drawText(_ text: String, font: NSFont, color: NSColor, in ctx: CGContext, center: CGPoint) {
    let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    let line = CTLineCreateWithAttributedString(attributed)
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    ctx.textPosition = CGPoint(x: center.x - bounds.midX, y: center.y - bounds.midY)
    CTLineDraw(line, ctx)
}

/// A keycap: a darker base peeking out below a light top face, with a soft shadow.
func drawKeycap(_ rect: NSRect) {
    let radius = rect.width * 0.22
    let depth = rect.width * 0.06

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -rect.width * 0.04)
    shadow.shadowBlurRadius = rect.width * 0.08
    shadow.set()
    Palette.capSide.setFill()
    NSBezierPath(roundedRect: rect.offsetBy(dx: 0, dy: -depth), xRadius: radius, yRadius: radius).fill()
    NSGraphicsContext.restoreGraphicsState()

    let face = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGradient(starting: Palette.capBottom, ending: Palette.capTop)?.draw(in: face, angle: 90)
}

/// Draws the icon in a 1024×1024 coordinate space (origin bottom-left).
func drawIcon(_ ctx: CGContext, platform: Platform, simple: Bool) {
    // macOS icons sit on Apple's grid: an 824 pt tile with room for its shadow.
    // Windows icons fill nearly the whole square.
    let margin: CGFloat = platform == .mac ? 100 : (simple ? 16 : 32)
    let tileRect = NSRect(x: margin, y: margin, width: 1024 - 2 * margin, height: 1024 - 2 * margin)
    let tileRadius = tileRect.width * 0.225
    let tile = NSBezierPath(roundedRect: tileRect, xRadius: tileRadius, yRadius: tileRadius)

    NSGraphicsContext.saveGraphicsState()
    if platform == .mac {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowBlurRadius = 24
        shadow.set()
    }
    Palette.tileBottom.setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: Palette.tileBottom, ending: Palette.tileTop)?.draw(in: tile, angle: 90)

    if simple {
        // Small sizes: the keycaps would be mush, so just the two letters in white.
        drawText("ЎÖ", font: roundedFont(size: tileRect.width * 0.5, weight: .heavy), color: .white,
                 in: ctx, center: CGPoint(x: tileRect.midX, y: tileRect.midY))
        return
    }

    // Two keys, one per alphabet: Ў (Cyrillic) behind, Ö (new alphabet) in front.
    let size = tileRect.width * 0.48
    let inset = tileRect.width * 0.12
    let back = NSRect(x: tileRect.minX + inset, y: tileRect.maxY - inset - size, width: size, height: size)
    let front = NSRect(x: tileRect.maxX - inset - size, y: tileRect.minY + tileRect.width * 0.15, width: size, height: size)
    let font = roundedFont(size: size * 0.62, weight: .heavy)

    drawKeycap(back)
    drawText("Ў", font: font, color: Palette.cyrillic, in: ctx, center: CGPoint(x: back.midX, y: back.midY - size * 0.02))
    drawKeycap(front)
    drawText("Ö", font: font, color: Palette.newAlphabet, in: ctx, center: CGPoint(x: front.midX, y: front.midY - size * 0.02))
}

func renderPNG(pixels: Int, platform: Platform) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let ctx = context.cgContext
    ctx.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    drawIcon(ctx, platform: platform, simple: pixels <= 32)
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

/// A Windows .ico holding PNG images (supported since Windows Vista).
func makeICO(_ images: [(size: Int, png: Data)]) -> Data {
    var data = Data()
    func u16(_ v: Int) { data.append(contentsOf: [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)]) }
    func u32(_ v: Int) { u16(v & 0xFFFF); u16((v >> 16) & 0xFFFF) }
    u16(0); u16(1); u16(images.count)
    var offset = 6 + 16 * images.count
    for image in images {
        data.append(UInt8(image.size >= 256 ? 0 : image.size)) // width (0 means 256)
        data.append(UInt8(image.size >= 256 ? 0 : image.size)) // height
        data.append(0); data.append(0)                          // palette, reserved
        u16(1); u16(32)                                         // planes, bits per pixel
        u32(image.png.count); u32(offset)
        offset += image.png.count
    }
    for image in images { data.append(image.png) }
    return data
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon/build")
let iconset = out.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    try renderPNG(pixels: points, platform: .mac).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try renderPNG(pixels: points * 2, platform: .mac).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
try renderPNG(pixels: 1024, platform: .mac).write(to: out.appendingPathComponent("Harf-mac-1024.png"))
try renderPNG(pixels: 1024, platform: .windows).write(to: out.appendingPathComponent("Harf-windows-1024.png"))

let windowsSizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
let ico = makeICO(windowsSizes.map { ($0, renderPNG(pixels: $0, platform: .windows)) })
try ico.write(to: out.appendingPathComponent("Harf.ico"))
print("Wrote \(iconset.path), Harf.ico and previews to \(out.path)")
