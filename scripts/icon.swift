import AppKit

let args = CommandLine.arguments
guard args.count >= 3, let mark = NSImage(contentsOfFile: args[1]) else {
    fputs("Usage: swift scripts/icon.swift MARK.png OUTPUT.iconset [installer]\n", stderr)
    exit(1)
}

let folder = URL(fileURLWithPath: args[2], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let isInstaller = args.dropFirst(3).first == "installer"

func draw(size: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                        isPlanar: false, colorSpaceName: .deviceRGB,
                                        bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw CocoaError(.fileWriteUnknown)
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let scale = CGFloat(size) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)

    if isInstaller {
        let base = NSRect(x: 100, y: 98, width: 824, height: 296)
        NSColor(srgbRed: 74 / 255, green: 73 / 255, blue: 69 / 255, alpha: 1).setFill()
        NSBezierPath(roundedRect: base, xRadius: 82, yRadius: 82).fill()
        NSColor(srgbRed: 185 / 255, green: 182 / 255, blue: 174 / 255, alpha: 1).setFill()
        NSBezierPath(roundedRect: base.offsetBy(dx: 0, dy: 50), xRadius: 82, yRadius: 82).fill()
        NSColor(srgbRed: 245 / 255, green: 243 / 255, blue: 238 / 255, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 782, y: 119, width: 32, height: 18)).fill()
    }

    let tile = isInstaller ? NSRect(x: 222, y: 304, width: 580, height: 580)
                           : NSRect(x: 80, y: 80, width: 864, height: 864)
    let radius = tile.width * 0.22
    NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius).addClip()
    mark.draw(in: tile)

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return png
}

for size in [16, 32, 128, 256, 512] {
    try draw(size: size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size: size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
