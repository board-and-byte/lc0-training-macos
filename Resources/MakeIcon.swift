import AppKit

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift Resources/MakeIcon.swift output.png\n", stderr)
    exit(64)
}

let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
guard let artwork = NSImage(contentsOf: resources.appendingPathComponent("BoardAndByte.png")) else {
    throw CocoaError(.fileReadCorruptFile)
}

let size = 1024
guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    throw CocoaError(.fileWriteUnknown)
}

let canvas = NSRect(x: 0, y: 0, width: size, height: size)
let tile = canvas.insetBy(dx: 82, dy: 82)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high
NSColor.clear.setFill()
canvas.fill(using: .copy)
NSBezierPath(roundedRect: tile, xRadius: 190, yRadius: 190).addClip()
artwork.draw(in: tile, from: .zero, operation: .sourceOver, fraction: 1)
NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else {
    throw CocoaError(.fileWriteUnknown)
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
