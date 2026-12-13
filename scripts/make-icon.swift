// Draws the app icon (crescent moon inside a ring, like the menu bar picture) and writes a 1024px PNG.
// Usage: swift scripts/make-icon.swift free|pro <out.png>
// scripts/make-icon.sh turns the PNG into an .icns file.
import AppKit

let args = CommandLine.arguments
guard args.count == 3, ["free", "pro"].contains(args[1]) else {
    print("usage: make-icon.swift free|pro <out.png>")
    exit(1)
}
let pro = args[1] == "pro"

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Free: night-blue tile, white moon. Pro: black tile, gold moon and a PRO tag.
let top = pro ? rgb(0x34343A) : rgb(0x3B4FC4)
let bottom = pro ? rgb(0x08080A) : rgb(0x0C1238)
let inkTop = pro ? rgb(0xFFE08A) : rgb(0xFFFFFF)
let inkBottom = pro ? rgb(0xE8A020) : rgb(0xC9D4FF)

// The rounded tile, with a soft shadow under it.
let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.35))
ctx.addPath(tile)
ctx.setFillColor(bottom)
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tile)
ctx.clip()
ctx.drawLinearGradient(CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!,
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
ctx.restoreGState()

// Ring with a gap + crescent, filled with one gradient.
let center = CGPoint(x: 512, y: pro ? 540 : 512)
let ring = CGMutablePath()
// Free: gap at the top right. Pro: gap at the bottom, where the PRO tag sits.
let gapMiddle: CGFloat = pro ? -90 : 50
let start = (gapMiddle - 40) * .pi / 180
ring.addArc(center: center, radius: 268, startAngle: start, endAngle: start - 280 * .pi / 180, clockwise: true)
let ringShape = ring.copy(strokingWithWidth: 50, lineCap: .round, lineJoin: .round, miterLimit: 10)

func drawInk(_ clip: () -> Void) {
    ctx.saveGState()
    clip()
    ctx.drawLinearGradient(CGGradient(colorsSpace: space, colors: [inkTop, inkBottom] as CFArray, locations: [0, 1])!,
                           start: CGPoint(x: 512, y: 830), end: CGPoint(x: 512, y: 230),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

drawInk {
    ctx.addPath(ringShape)
    ctx.clip()
}
drawInk {
    // Everything outside the second circle...
    ctx.addRect(CGRect(x: 0, y: 0, width: size, height: size))
    ctx.addEllipse(in: CGRect(x: center.x + 78 - 152, y: center.y + 48 - 152, width: 304, height: 304))
    ctx.clip(using: .evenOdd)
    // ...and inside the first one.
    ctx.addEllipse(in: CGRect(x: center.x - 18 - 178, y: center.y - 178, width: 356, height: 356))
    ctx.clip()
}

if pro {
    // PRO tag in the gap of the ring.
    let tag = CGRect(x: 512 - 150, y: 172, width: 300, height: 124)
    drawInk {
        ctx.addPath(CGPath(roundedRect: tag, cornerWidth: 62, cornerHeight: 62, transform: nil))
        ctx.clip()
    }
    let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.current = ns
    let text = NSAttributedString(string: "PRO", attributes: [
        .font: NSFont.systemFont(ofSize: 84, weight: .heavy),
        .foregroundColor: NSColor(cgColor: rgb(0x141416))!,
        .kern: 6,
    ])
    let s = text.size()
    text.draw(at: NSPoint(x: tag.midX - s.width / 2 + 3, y: tag.midY - s.height / 2 - 2))
    NSGraphicsContext.current = nil
}

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
