// Draws the app icon: a stack of shots sliding out of the right edge. Usage: swift scripts/make-icon.swift Resources
import AppKit

let n = 1024.0
let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
func c(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
func card(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ top: NSColor, _ bottom: NSColor) {
    let p = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: 54, yRadius: 54)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: -10, height: -16), blur: 46, color: c(0, 0.05, 0.2, 0.4).cgColor)
    bottom.setFill(); p.fill()
    ctx.restoreGState()
    NSGradient(starting: top, ending: bottom)!.draw(in: p, angle: -90)
    c(1, 1, 1, 0.55).setStroke(); p.lineWidth = 5; p.stroke()
}
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
tile.addClip()
NSGradient(colors: [c(0.42, 0.80, 0.98), c(0.20, 0.45, 0.95), c(0.24, 0.20, 0.72)])!.draw(in: tile, angle: -65)
card(560, 590, 560, 220, c(1, 1, 1, 0.45), c(1, 1, 1, 0.25))
card(560, 214, 560, 220, c(1, 1, 1, 0.45), c(1, 1, 1, 0.25))
card(300, 352, 820, 320, c(1, 1, 1), c(0.88, 0.94, 1))
let hill = NSBezierPath()
hill.move(to: NSPoint(x: 350, y: 402)); hill.line(to: NSPoint(x: 520, y: 560)); hill.line(to: NSPoint(x: 630, y: 462))
hill.line(to: NSPoint(x: 720, y: 540)); hill.line(to: NSPoint(x: 880, y: 402)); hill.close()
hill.lineJoinStyle = .round; hill.lineWidth = 26
c(0.22, 0.47, 0.95).setFill(); c(0.22, 0.47, 0.95).setStroke(); hill.fill(); hill.stroke()
c(1, 0.72, 0.30).setFill(); NSBezierPath(ovalIn: NSRect(x: 690, y: 560, width: 74, height: 74)).fill()
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/icon.png"))
