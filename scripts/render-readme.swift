import AppKit
import SwiftUI

private struct SamplePhone: View {
    private let ink = Color(red: 0.12, green: 0.24, blue: 0.29)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    ForEach([Color.red, .orange, .green], id: \.self) { color in
                        Circle().fill(color.opacity(0.85)).frame(width: 9, height: 9)
                    }
                }
                Spacer()
                Text("Sideflip · Android").font(.system(size: 11, weight: .medium))
                Spacer()
                Color.clear.frame(width: 39, height: 1)
            }
            .padding(.horizontal, 12)
            .frame(height: 29)
            .background(Color(red: 0.91, green: 0.94, blue: 0.95))

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("9:41")
                    Spacer()
                    Image(systemName: "wifi")
                    Image(systemName: "battery.100percent")
                }.font(.system(size: 11, weight: .semibold))
                VStack(alignment: .leading, spacing: 5) {
                    Text("오늘 할 일").font(.system(size: 26, weight: .bold))
                    Text("데모 화면").font(.system(size: 12, weight: .medium))
                }
                VStack(alignment: .leading, spacing: 11) {
                    task("산책하기", done: true)
                    task("책 한 챕터 읽기", done: false)
                    task("주말 일정 정리", done: false)
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 15))
                Spacer(minLength: 8)
                HStack {
                    Spacer()
                    RoundedRectangle(cornerRadius: 3)
                        .fill(ink.opacity(0.55)).frame(width: 66, height: 4)
                    Spacer()
                }
            }
            .padding(16)
            .foregroundStyle(ink)
            .background(Color(red: 0.90, green: 0.96, blue: 0.93))
        }
        .frame(width: 214, height: 485)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.black.opacity(0.13)))
    }

    private func task(_ label: String, done: Bool) -> some View {
        Label(label, systemImage: done ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 12, weight: .medium))
    }
}

private struct DemoComposition: View {
    let mirror: MirrorSession

    var body: some View {
        HStack(spacing: 32) {
            SamplePhone()
                .shadow(color: .black.opacity(0.14), radius: 18, y: 9)
            Dashboard(mirror: mirror, initialTab: "display")
                .frame(width: 660, height: 625)
                .background(.background)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.black.opacity(0.10)))
                .shadow(color: .black.opacity(0.12), radius: 23, y: 10)
        }
        .padding(40)
        .background(LinearGradient(colors: [
            Color(red: 0.84, green: 0.91, blue: 0.97),
            Color(red: 0.89, green: 0.95, blue: 0.93)
        ], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

@main
struct ReadmeRenderer {
    @MainActor static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let icon = URL(fileURLWithPath: CommandLine.arguments[2])
        let app = NSApplication.shared
        app.appearance = NSAppearance(named: .aqua)
        app.applicationIconImage = NSImage(contentsOf: icon)

        let preferences = UserDefaults(suiteName: "com.taewookk.sideflip.documentation")!
        preferences.register(defaults: ["mouseBack": true, "command": true, "hangul": true, "escape": true])
        let mock = MirrorSession()
        mock.running = true
        mock.ready = true
        mock.status = "미러링 중"
        try render(DemoComposition(mirror: mock).defaultAppStorage(preferences),
                   size: NSSize(width: 986, height: 705),
                   path: root.appendingPathComponent("sideflip-demo.png"))
        let idle = MirrorSession()
        idle.status = "선택한 설정은 다음 미러링부터 적용돼요."
        try render(Dashboard(mirror: idle, initialTab: "keys").defaultAppStorage(preferences)
            .background(Color(nsColor: .windowBackgroundColor)),
                   size: NSSize(width: 760, height: 440),
                   path: root.appendingPathComponent("sideflip-keyboard.png"))
        try render(Dashboard(mirror: mock, initialTab: "apps").defaultAppStorage(preferences)
            .background(Color(nsColor: .windowBackgroundColor)),
                   size: NSSize(width: 760, height: 580),
                   path: root.appendingPathComponent("sideflip-apps.png"))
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
