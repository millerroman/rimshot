// Малює іконку Rimshot 1024×1024: swift assets/make_icon.swift assets/icon.png
import AppKit

let S: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func c(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

// Тло — скруглений квадрат за сіткою іконок macOS (824 у полі 1024)
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: c(0x000000, 0.35).cgColor)
c(0x15112a).setFill(); bodyPath.fill()
ctx.restoreGState()
ctx.saveGState()
bodyPath.addClip()
NSGradient(colors: [c(0x2a2350), c(0x120f24)])!.draw(in: body, angle: -90)
// легке світіння зверху
NSGradient(colors: [c(0xffffff, 0.10), c(0xffffff, 0)])!
    .draw(in: NSRect(x: 100, y: 600, width: 824, height: 324), angle: -90)
ctx.restoreGState()

// Трекпад
let pad = NSRect(x: 232, y: 282, width: 560, height: 460)
let padPath = NSBezierPath(roundedRect: pad, xRadius: 64, yRadius: 64)
NSGradient(colors: [c(0x3b3466), c(0x241f45)])!.draw(in: padPath, angle: -90)
c(0xffffff, 0.10).setStroke(); padPath.lineWidth = 4; padPath.stroke()

// Світні краї: ліворуч — бурштин (яскравість), праворуч — бірюза (гучність)
func edge(x: CGFloat, from: UInt32, to: UInt32) {
    let r = NSRect(x: x - 14, y: pad.minY + 70, width: 28, height: pad.height - 140)
    let p = NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 46, color: c(from, 0.95).cgColor)
    NSGradient(colors: [c(to), c(from)])!.draw(in: p, angle: -90)
    ctx.restoreGState()
    NSGradient(colors: [c(to), c(from)])!.draw(in: p, angle: -90)
}
edge(x: pad.minX + 58, from: 0xffb020, to: 0xff5f3a)
edge(x: pad.maxX - 58, from: 0x2ee6d6, to: 0x3b82ff)

// «Удари» у верхніх кутах — іскри
func spark(at p: NSPoint, color: UInt32) {
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 30, color: c(color).cgColor)
    c(0xffffff).setFill()
    NSBezierPath(ovalIn: NSRect(x: p.x - 22, y: p.y - 22, width: 44, height: 44)).fill()
    ctx.restoreGState()
    let ray = NSBezierPath(); ray.lineWidth = 12; ray.lineCapStyle = .round
    for i in 0..<8 {
        let a = CGFloat(i) * .pi / 4 + .pi / 8
        ray.move(to: NSPoint(x: p.x + cos(a) * 44, y: p.y + sin(a) * 44))
        ray.line(to: NSPoint(x: p.x + cos(a) * (i % 2 == 0 ? 74 : 62), y: p.y + sin(a) * (i % 2 == 0 ? 74 : 62)))
    }
    c(color).setStroke(); ray.stroke()
}
spark(at: NSPoint(x: pad.minX + 4, y: pad.maxY - 4), color: 0xffb020)
spark(at: NSPoint(x: pad.maxX - 4, y: pad.maxY - 4), color: 0x2ee6d6)

// Палець-удар у центрі: кільце
let ring = NSBezierPath(ovalIn: NSRect(x: 512 - 52, y: 512 - 52, width: 104, height: 104))
ring.lineWidth = 10; c(0xffffff, 0.85).setStroke(); ring.stroke()
let ring2 = NSBezierPath(ovalIn: NSRect(x: 512 - 92, y: 512 - 92, width: 184, height: 184))
ring2.lineWidth = 6; c(0xffffff, 0.25).setStroke(); ring2.stroke()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Іконка: \(out)")
