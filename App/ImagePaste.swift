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
        let png: Data
        if let data = pasteboard.data(forType: .png), !data.isEmpty {
            png = data
        } else {
            guard let image = NSImage(pasteboard: pasteboard),
                  let data = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: data),
                  let converted = bitmap.representation(using: .png, properties: [:]) else { return nil }
            png = converted
        }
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

    struct Prepared {
        let user: String
        let remote: String
    }

    static func prepare(via adb: URL, device: String) async -> Prepared? {
        guard let helper = Bundle.main.url(forResource: "mirrorman-clipboard", withExtension: "jar",
                                           subdirectory: "Engine") else { return nil }
        let remote = "/data/local/tmp/mirrorman-clipboard-\(UUID().uuidString).jar"
        async let userResult = Bridge.run(adb, ["-s", device, "shell", "am", "get-current-user"],
                                          timeout: 3, requireSuccess: true)
        async let pushResult = Bridge.run(adb, ["-s", device, "push", helper.path, remote],
                                          timeout: 10, requireSuccess: true)
        let (user, push) = await (userResult, pushResult)
        guard Int(user) != nil, push.contains("pushed"), !Task.isCancelled else {
            _ = await Bridge.run(adb, ["-s", device, "shell", "rm", "-f", remote], timeout: 3)
            return nil
        }
        return Prepared(user: user, remote: remote)
    }

    static func cleanup(_ prepared: Prepared, via adb: URL, device: String) {
        Task { _ = await Bridge.run(adb, ["-s", device, "shell", "rm", "-f", prepared.remote], timeout: 3) }
    }

    static func sendFast(_ file: URL, prepared: Prepared, via adb: URL, device: String) async -> Bool {
        guard let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType,
              mime.hasPrefix("image/"),
              mime.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                  (97...122).contains($0) || [43, 45, 46, 47].contains(Int($0)) }) else { return false }
        let ext = file.pathExtension.lowercased()
        guard !ext.isEmpty, ext.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) }) else { return false }
        let name = "MirrorMan-\(UUID().uuidString).\(ext)"
        let command = """
        CLASSPATH=\(prepared.remote) app_process /system/bin ClipboardImageFast \(mime) \(name) \(prepared.user) && \
        (dumpsys activity activities | grep -m 1 'topResumedActivity=' || dumpsys activity activities | grep -m 1 'mResumedActivity:') | grep 'com.kakao.talk/' | grep -qv 'MediaEditorActivity' && \
        input keyevent KEYCODE_PASTE && echo MIRRORMAN_PASTE_OK
        """
        return await Task.detached {
            guard let input = try? FileHandle(forReadingFrom: file) else { return false }
            defer { try? input.close() }
            let child = Process()
            let output = Pipe()
            child.executableURL = adb
            child.arguments = ["-s", device, "shell", "-T", command]
            child.environment = Bridge.processEnvironment
            child.standardInput = input
            child.standardOutput = output
            child.standardError = output
            do { try child.run() } catch { return false }
            let deadline = DispatchWorkItem { if child.isRunning { child.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: deadline)
            defer { deadline.cancel() }
            let result = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            child.waitUntilExit()
            return child.terminationStatus == 0 && result.contains("clipboard image set") && result.contains("MIRRORMAN_PASTE_OK")
        }.value
    }

    static func send(_ image: AndroidFileDrop, prepared: Prepared, via adb: URL, device: String) async -> Bool {
        guard image.mimeType.hasPrefix("image/"), !Task.isCancelled else { return false }
        // Recheck the foreground just before pasting, so switching apps cannot paste into another app.
        let command = """
        CLASSPATH=\(prepared.remote) app_process /system/bin ClipboardImage \(image.uri) \(image.mimeType) \(prepared.user) && \
        (dumpsys activity activities | grep -m 1 'topResumedActivity=' || dumpsys activity activities | grep -m 1 'mResumedActivity:') | grep 'com.kakao.talk/' | grep -qv 'MediaEditorActivity' && \
        input keyevent KEYCODE_PASTE && echo MIRRORMAN_PASTE_OK
        """
        let output = await Bridge.run(adb, ["-s", device, "shell", command], timeout: 8, requireSuccess: true)
        return output.contains("clipboard image set") && output.contains("MIRRORMAN_PASTE_OK")
    }
}
