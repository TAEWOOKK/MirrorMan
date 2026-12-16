import AppKit
import SwiftUI

private struct CapturedPhone: View {
    let screen: NSImage

    var body: some View {
        Image(nsImage: screen)
            .resizable()
            .scaledToFit()
            .frame(width: 238)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.black.opacity(0.13)))
            .accessibilityLabel("Galaxy Z Flip7에서 캡처한 실제 화면")
    }
}

private struct DemoComposition: View {
    let mirror: MirrorSession
    let screen: NSImage

    var body: some View {
        HStack(spacing: 36) {
            Dashboard(mirror: mirror, initialTab: "connection")
                .frame(width: 570, height: 430)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.15)))
                .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
            CapturedPhone(screen: screen)
                .shadow(color: .black.opacity(0.55), radius: 20, y: 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RadialGradient(colors: [Color(red: 0.21, green: 0.29, blue: 0.43),
                                    Color(red: 0.055, green: 0.07, blue: 0.10)],
                           center: .topTrailing, startRadius: 25, endRadius: 780)
        }
    }
}

@main
struct ReadmeRenderer {
    @MainActor static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let app = NSApplication.shared
        app.appearance = NSAppearance(named: .aqua)

        let preferences = UserDefaults(suiteName: "com.taewookk.sideflip.documentation")!
        preferences.register(defaults: ["mouseBack": true, "command": true, "hangul": true, "escape": true])
        let mock = MirrorSession()
        mock.running = true
        mock.ready = true
        mock.status = "미러링 중"
        guard let screen = NSImage(contentsOf: root.appendingPathComponent("galaxy-flip7-display.png")) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let connection = MirrorSession()
        connection.devices = [AndroidDevice(id: "demo", name: "Galaxy Z Flip7")]
        connection.selected = "demo"
        connection.status = "미러링 중"
        connection.running = true
        connection.ready = true
        try render(DemoComposition(mirror: connection, screen: screen).defaultAppStorage(preferences),
                   size: NSSize(width: 948, height: 615),
                   path: root.appendingPathComponent("mirrorman-demo.png"), appearance: .darkAqua)
        try render(Dashboard(mirror: MirrorSession(), initialTab: "pairing").defaultAppStorage(preferences)
            .background(Color(nsColor: .windowBackgroundColor)),
                   size: NSSize(width: 550, height: 430),
                   path: root.appendingPathComponent("mirrorman-pairing.png"), appearance: .darkAqua)
        try render(Dashboard(mirror: MirrorSession(), initialTab: "keys").defaultAppStorage(preferences)
            .background(Color(nsColor: .windowBackgroundColor)),
                   size: NSSize(width: 760, height: 565),
                   path: root.appendingPathComponent("mirrorman-keyboard.png"))
        try render(Dashboard(mirror: mock, initialTab: "apps").defaultAppStorage(preferences)
            .background(Color(nsColor: .windowBackgroundColor)),
                   size: NSSize(width: 760, height: 620),
                   path: root.appendingPathComponent("mirrorman-apps.png"))
    }

    @MainActor private static func render<Content: View>(_ view: Content, size: NSSize, path: URL,
                                                          appearance: NSAppearance.Name = .aqua) throws {
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.setFrameOrigin(NSPoint(x: -8000, y: -8000))
        window.makeKeyAndOrderFront(nil)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = frame
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: frame) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: frame, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: path, options: .atomic)
        window.close()
    }
}
