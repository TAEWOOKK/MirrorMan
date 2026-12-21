import Foundation
import UniformTypeIdentifiers

struct AndroidFileDrop {
    private static let downloads = "content://media/external_primary/downloads"
    static let folder = "Download/MirrorMan/"

    let uri: String
    let mimeType: String

    static func localFile(from encodedPath: Substring) -> URL? {
        guard !encodedPath.isEmpty, encodedPath.count.isMultiple(of: 2) else { return nil }
        var bytes = Data()
        var index = encodedPath.startIndex
        while index < encodedPath.endIndex {
            let end = encodedPath.index(index, offsetBy: 2)
            guard let byte = UInt8(encodedPath[index..<end], radix: 16), byte != 0 else { return nil }
            bytes.append(byte)
            index = end
        }
        guard let path = String(data: bytes, encoding: .utf8), path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path)
    }

    struct PreparedFile {
        let url: URL
        let temporaryDirectory: URL?
    }

    static func prepare(_ source: URL) async -> PreparedFile? {
        await Task.detached {
            guard let values = try? source.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey]) else { return nil }
            if values.isRegularFile == true { return PreparedFile(url: source, temporaryDirectory: nil) }
            guard values.isDirectory == true else { return nil }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MirrorMan-drop-\(UUID().uuidString)", isDirectory: true)
            do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
            catch { return nil }
            let archive = directory.appendingPathComponent(source.lastPathComponent + ".zip")
            let child = Process()
            child.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
            child.arguments = ["--format", "zip", "-cf", archive.path, "-C", source.deletingLastPathComponent().path,
                               "--", source.lastPathComponent]
            child.standardOutput = FileHandle.nullDevice
            child.standardError = FileHandle.nullDevice
            do {
                try child.run()
                child.waitUntilExit()
                guard child.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
                return PreparedFile(url: archive, temporaryDirectory: directory)
            } catch {
                try? FileManager.default.removeItem(at: directory)
                return nil
            }
        }.value
    }

    static func copyFast(_ file: URL, prepared: ImagePaste.Prepared, via adb: URL, device: String) async -> AndroidFileDrop? {
        await Task.detached {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, let size = values.fileSize,
                  let input = try? FileHandle(forReadingFrom: file) else { return nil }
            defer { try? input.close() }
            let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            guard mime.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                (97...122).contains($0) || [43, 45, 46, 47].contains(Int($0)) }) else { return nil }
            let encoded = Data(file.lastPathComponent.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            let command = "CLASSPATH=\(prepared.remote) app_process /system/bin FileTransferFast \(mime) \(encoded) \(size) \(prepared.user)"
            guard let result = shell(adb, device, ["sh", "-c", command], input: input, timeout: 300),
                  let line = result.split(separator: "\n").first(where: { $0.hasPrefix("MIRRORMAN_URI=") }) else { return nil }
            let uri = String(line.dropFirst("MIRRORMAN_URI=".count))
            guard uri.wholeMatch(of: #/content:\/\/media\/external(?:_primary)?\/downloads\/[0-9]+/#) != nil else { return nil }
            return AndroidFileDrop(uri: uri, mimeType: mime)
        }.value
    }

    static func copy(_ file: URL, via adb: URL, device: String) async -> AndroidFileDrop? {
        await Task.detached {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, let size = values.fileSize,
                  let input = try? FileHandle(forReadingFrom: file) else { return nil }
            defer { try? input.close() }

            let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType
                ?? "application/octet-stream"
            let path = folder + UUID().uuidString + "/"
            guard shell(adb, device, ["content", "insert", "--uri", downloads,
                                      "--bind", "_display_name:s:\(file.lastPathComponent)",
                                      "--bind", "mime_type:s:\(mime)", "--bind", "relative_path:s:\(path)",
                                      "--bind", "is_pending:i:1"]) != nil,
                  let row = shell(adb, device, ["content", "query", "--uri", downloads + "?includePending=1",
                                               "--projection", "_id", "--where", "relative_path='\(path)'"]),
                  let match = row.wholeMatch(of: #/Row: 0 _id=([0-9]+)\s*/#) else { return nil }
            let uri = downloads + "/" + String(match.1)
            var published = false
            defer {
                if !published { _ = shell(adb, device, ["content", "delete", "--uri", uri]) }
            }
            guard shell(adb, device, ["content", "write", "--uri", uri], input: input, timeout: 300) != nil,
                  shell(adb, device, ["content", "update", "--uri", uri, "--bind", "is_pending:i:0"]) != nil,
                  let output = shell(adb, device, ["content", "query", "--uri", uri, "--projection", "_size"]),
                  let match = output.wholeMatch(of: #/Row: 0 _size=([0-9]+)\s*/#),
                  Int(match.1) == size else { return nil }
            published = true
            return AndroidFileDrop(uri: uri, mimeType: mime)
        }.value
    }

    func openShare(via adb: URL, device: String, targetKakao: Bool) async -> Bool {
        await Task.detached {
            // Treat text documents as attachments so apps do not interpret them as message text.
            let type = mimeType.hasPrefix("text/") ? "application/octet-stream" : mimeType
            var arguments = ["am", "start", "-W", "-a", "android.intent.action.SEND",
                             "-d", uri, "-t", type, "--eu", "android.intent.extra.STREAM", uri,
                             "--grant-read-uri-permission"]
            if targetKakao { arguments += ["-p", AppProfile.kakaoTalk.rawValue] }
            let output = Self.shell(adb, device, arguments)
            return output?.split(separator: "\n").contains("Status: ok") == true
        }.value
    }

    private static func shell(_ adb: URL, _ device: String, _ arguments: [String],
                              input: FileHandle? = nil, timeout: Double = 8) -> String? {
        let child = Process()
        let output = Pipe()
        child.executableURL = adb
        child.arguments = ["-s", device, "shell", "-T", arguments.map {
            "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }.joined(separator: " ")]
        child.standardInput = input ?? FileHandle.nullDevice
        child.standardOutput = output
        child.standardError = output
        do { try child.run() } catch { return nil }
        let deadline = DispatchWorkItem { if child.isRunning { child.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
        defer { deadline.cancel() }
        let result = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        child.waitUntilExit()
        guard child.terminationStatus == 0,
              !result.contains("Error"), !result.contains("Exception") else { return nil }
        return result
    }
}
