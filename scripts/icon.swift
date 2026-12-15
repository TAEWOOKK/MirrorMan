import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let isInstaller = CommandLine.arguments.dropFirst(2).first == "installer"

func draw(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: Double(size) / 1024, y: Double(size) / 1024)
    if isInstaller {
        let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 115, width: 824, height: 310), xRadius: 100, yRadius: 100)
        NSGradient(starting: NSColor(srgbRed: 0.28, green: 0.36, blue: 0.51, alpha: 1),
                   ending: NSColor(srgbRed: 0.66, green: 0.75, blue: 0.85, alpha: 1))!.draw(in: body, angle: 90)
        let face = NSBezierPath(roundedRect: NSRect(x: 100, y: 174, width: 824, height: 264), xRadius: 91, yRadius: 91)
        NSGradient(starting: NSColor(srgbRed: 0.51, green: 0.65, blue: 0.80, alpha: 1),
                   ending: NSColor(srgbRed: 0.88, green: 0.94, blue: 0.99, alpha: 1))!.draw(in: face, angle: 90)
        NSColor(srgbRed: 0.12, green: 0.23, blue: 0.37, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 200, y: 154, width: 175, height: 17), xRadius: 8, yRadius: 8).fill()
        NSColor(srgbRed: 0.53, green: 0.91, blue: 0.86, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 784, y: 149, width: 31, height: 31)).fill()
        context.cgContext.translateBy(x: 174, y: 242)
        context.cgContext.scaleBy(x: 0.66, y: 0.66)
    }
    let tile = NSBezierPath(roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840), xRadius: 184, yRadius: 184)
    NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.18, blue: 0.43, alpha: 1),
               ending: NSColor(srgbRed: 0.23, green: 0.46, blue: 0.90, alpha: 1))!.draw(in: tile, angle: 54)
    let phone = NSBezierPath(roundedRect: NSRect(x: 275, y: 235, width: 290, height: 545), xRadius: 62, yRadius: 62)
    NSColor.white.withAlphaComponent(0.93).setStroke()
    phone.lineWidth = 38
    phone.stroke()
    let hinge = NSBezierPath()
    hinge.move(to: NSPoint(x: 295, y: 520))
    hinge.line(to: NSPoint(x: 545, y: 520))
    hinge.lineWidth = 25
    NSColor.white.withAlphaComponent(0.55).setStroke()
    hinge.stroke()
    let window = NSBezierPath(roundedRect: NSRect(x: 449, y: 320, width: 309, height: 330), xRadius: 55, yRadius: 55)
    NSColor(srgbRed: 0.53, green: 0.91, blue: 0.86, alpha: 1).setFill()
    window.fill()
    NSColor(srgbRed: 0.13, green: 0.37, blue: 0.54, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 496, y: 583, width: 216, height: 14), xRadius: 7, yRadius: 7).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try draw(size: size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size: size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
