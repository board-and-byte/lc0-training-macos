import AppKit

let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill(using: .copy)

let field = NSBezierPath(roundedRect: NSRect(x: 82, y: 82, width: 860, height: 860), xRadius: 190, yRadius: 190)
NSGradient(starting: NSColor(red: 0.14, green: 0.36, blue: 0.28, alpha: 1),
           ending: NSColor(red: 0.035, green: 0.10, blue: 0.075, alpha: 1))?.draw(in: field, angle: -69)

let mint = NSColor(red: 0.69, green: 0.93, blue: 0.79, alpha: 1)
mint.setFill()
let crown = NSBezierPath()
crown.move(to: NSPoint(x: 290, y: 664))
crown.line(to: NSPoint(x: 400, y: 550))
crown.line(to: NSPoint(x: 512, y: 719))
crown.line(to: NSPoint(x: 624, y: 550))
crown.line(to: NSPoint(x: 734, y: 664))
crown.line(to: NSPoint(x: 652, y: 418))
crown.line(to: NSPoint(x: 372, y: 418))
crown.close()
crown.fill()
for dot in [NSPoint(x: 284, y: 699), NSPoint(x: 512, y: 757), NSPoint(x: 740, y: 699)] {
    NSBezierPath(ovalIn: NSRect(x: dot.x - 25, y: dot.y - 25, width: 50, height: 50)).fill()
}
NSBezierPath(roundedRect: NSRect(x: 343, y: 348, width: 338, height: 38), xRadius: 19, yRadius: 19).fill()
NSBezierPath(roundedRect: NSRect(x: 304, y: 262, width: 416, height: 58), xRadius: 28, yRadius: 28).fill()

NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
