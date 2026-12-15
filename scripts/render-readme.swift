import AppKit
import SwiftUI

private struct CapturedPhone: View {
    let screen: NSImage

    var body: some View {
        Image(nsImage: screen)
            .resizable()
            .scaledToFit()
            .frame(width: 230)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.black.opacity(0.13)))
            .accessibilityLabel("Android 에뮬레이터에서 캡처한 화면")
    }
}

private struct DemoComposition: View {
    let mirror: MirrorSession
    let screen: NSImage

    var body: some View {
        HStack(spacing: 32) {
            CapturedPhone(screen: screen)
                .shadow(color: .black.opacity(0.14), radius: 18, y: 9)
            Dashboard(mirror: mirror, initialTab: "connection")
                .frame(width: 720, height: 545)
                .background(.background)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.black.opacity(0.10)))
                .shadow(color: .black.opacity(0.12), radius: 23, y: 10)
        }
        .padding(40)
        .background(Color(nsColor: MirrorManBrand.paper))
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
        guard let screen = NSImage(contentsOf: root.appendingPathComponent("android-demo-capture.png")) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let connection = MirrorSession()
        connection.devices = [AndroidDevice(id: "demo", name: "Galaxy Z Flip7")]
        connection.selected = "demo"
        connection.status = "플립7이 연결됐어요."
        try render(DemoComposition(mirror: connection, screen: screen).defaultAppStorage(preferences),
                   size: NSSize(width: 1062, height: 625),
                   path: root.appendingPathComponent("mirrorman-demo.png"))
        try render(Dashboard(mirror: MirrorSession(), initialTab: "keys").defaultAppStorage(preferences)
            .background(Color(nsColor: .windowBackgroundColor)),
                   size: NSSize(width: 760, height: 565),
                   path: root.appendingPathComponent("mirrorman-keyboard.png"))
        try render(Dashboard(mirror: mock, initialTab: "apps").defaultAppStorage(preferences)
            .background(Color(nsColor: .windowBackgroundColor)),
                   size: NSSize(width: 760, height: 620),
                   path: root.appendingPathComponent("mirrorman-apps.png"))
    }

    @MainActor private static func render<Content: View>(_ view: Content, size: NSSize, path: URL) throws {
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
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
