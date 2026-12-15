import CryptoKit
import Foundation

enum PlatformTools {
    private static let revision = "37.0.4"
    private static let checksum = "afc79bd65189cd57bbd55ee86cecbf5ceac7df986eb44c089fe20b2797112045"
    private static let archive = URL(string: "https://dl.google.com/android/repository/platform-tools_r\(revision)-darwin.zip")!

    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MirrorMan/PlatformTools/\(revision)", isDirectory: true)
    }

    static var adb: URL {
        directory.appendingPathComponent("adb")
    }

    static func install(in directory: URL = directory) async throws -> URL {
        let manager = FileManager.default
        let target = directory.appendingPathComponent("adb")
        if manager.isExecutableFile(atPath: target.path) { return target }

        var request = URLRequest(url: archive, timeoutInterval: 45)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (download, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: download) }

        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200, http.url?.scheme == "https", http.url?.host == archive.host else {
            throw URLError(.badServerResponse)
        }

        return try await Task.detached {
            let manager = FileManager.default
            let archiveData = try Data(contentsOf: download, options: .mappedIfSafe)
            let actual = SHA256.hash(data: archiveData).map { String(format: "%02x", $0) }.joined()
            guard actual == checksum else { throw CocoaError(.fileReadCorruptFile) }

            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            let staged = directory.appendingPathComponent(UUID().uuidString)
            defer { try? manager.removeItem(at: staged) }
            guard manager.createFile(atPath: staged.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown)
            }

            // Extract just the signed adb executable. No archive paths are written to disk.
            let output = try FileHandle(forWritingTo: staged)
            defer { try? output.close() }
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-p", download.path, "platform-tools/adb"]
            unzip.standardOutput = output
            unzip.standardError = FileHandle.nullDevice
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0, try output.offset() > 0 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try output.close()
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: staged.path)
            do {
                if manager.fileExists(atPath: target.path) && !manager.isExecutableFile(atPath: target.path) {
                    _ = try manager.replaceItemAt(target, withItemAt: staged, options: .usingNewMetadataOnly)
                } else {
                    try manager.moveItem(at: staged, to: target)
                }
            } catch {
                // Another process may have finished the same verified installation.
                guard manager.isExecutableFile(atPath: target.path) else { throw error }
            }
            return target
        }.value
    }
}
