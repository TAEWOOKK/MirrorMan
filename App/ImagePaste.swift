import AppKit
import UniformTypeIdentifiers

enum ImagePaste {
    static func clipboardImage() -> (url: URL, temporary: Bool)? {
        let pasteboard = NSPasteboard.general
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            guard urls.count == 1, let url = urls.first,
                  let type = UTType(filenameExtension: url.pathExtension),
                  type.conforms(to: .image),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
            return (url, false)
        }
        guard let image = NSImage(pasteboard: pasteboard),
              let data = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: data),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MirrorMan-clipboard-\(UUID().uuidString).png")
        do {
            try png.write(to: url, options: .atomic)
            return (url, true)
        } catch { return nil }
    }

    static func hasImage(on board: NSPasteboard = .general) -> Bool {
        if let urls = board.readObjects(forClasses: [NSURL.self],
                                       options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return urls.count == 1 && urls.first.flatMap {
                UTType(filenameExtension: $0.pathExtension)
            }?.conforms(to: .image) == true
        }
        return board.canReadObject(forClasses: [NSImage.self], options: nil)
    }

    static func send(_ image: AndroidFileDrop, via adb: URL, device: String) async -> Bool {
        guard let helper = Bundle.main.url(forResource: "mirrorman-clipboard", withExtension: "jar",
                                           subdirectory: "Engine") else { return false }
        let user = await Bridge.run(adb, ["-s", device, "shell", "am", "get-current-user"],
                                    timeout: 3, requireSuccess: true)
        guard Int(user) != nil, image.mimeType.hasPrefix("image/") else { return false }
        let remote = "/data/local/tmp/mirrorman-clipboard-\(UUID().uuidString).jar"
        let push = await Bridge.run(adb, ["-s", device, "push", helper.path, remote],
                                    timeout: 10, requireSuccess: true)
        guard push.contains("pushed") else { return false }
        defer {
            Task { _ = await Bridge.run(adb, ["-s", device, "shell", "rm", "-f", remote], timeout: 3) }
        }
        let activity = await Bridge.foregroundActivity(adb, device: device)
        guard !Task.isCancelled, AppProfile.kakaoTalk.isForeground(in: activity) else { return false }
        let command = "CLASSPATH=\(remote) app_process /system/bin ClipboardImage \(image.uri) \(image.mimeType) \(user)"
        let result = await Bridge.run(adb, ["-s", device, "shell", command],
                                      timeout: 8, requireSuccess: true)
        guard result.contains("clipboard image set") else { return false }
        let current = await Bridge.foregroundActivity(adb, device: device)
        guard !Task.isCancelled, AppProfile.kakaoTalk.isForeground(in: current) else { return false }
        let pasted = await Bridge.run(adb, ["-s", device, "shell",
                                           "input keyevent KEYCODE_PASTE && echo MIRRORMAN_PASTE_OK"],
                                      timeout: 3, requireSuccess: true)
        return pasted.contains("MIRRORMAN_PASTE_OK")
    }
}
