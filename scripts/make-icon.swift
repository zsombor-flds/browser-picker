// Renders the 1024×1024 app icon PNG. Used by scripts/make-icon.sh.
import AppKit

let out = CommandLine.arguments[1]
let px = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let canvas = NSRect(x: 0, y: 0, width: px, height: px)
let tile = canvas.insetBy(dx: 100, dy: 100) // macOS icon grid: 824pt tile on a 1024pt canvas
let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
NSGradient(
    starting: NSColor(srgbRed: 0.24, green: 0.56, blue: 1.00, alpha: 1),
    ending: NSColor(srgbRed: 0.36, green: 0.27, blue: 0.86, alpha: 1)
)!.draw(in: shape, angle: -90)

let config = NSImage.SymbolConfiguration(pointSize: 470, weight: .regular)
if let symbol = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
    let size = symbol.size
    let white = NSImage(size: size, flipped: false) { rect in
        symbol.draw(in: rect)
        NSColor.white.set()
        rect.fill(using: .sourceAtop)
        return true
    }
    white.draw(in: NSRect(x: canvas.midX - size.width / 2, y: canvas.midY - size.height / 2,
                          width: size.width, height: size.height))
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
