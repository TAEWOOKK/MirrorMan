import Foundation

enum ImagePaste { struct Prepared { let user: String; let remote: String } }
enum AppProfile: String { case kakaoTalk = "com.kakao.talk" }

@main struct FileDropTests {
    static func main() async {
        func check(_ result: @autoclosure () -> Bool, _ label: String) {
            guard result() else { fputs("FAIL: \(label)\n", stderr); exit(1) }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MirrorMan-file-test-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("시험 폴더", isDirectory: true)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = folder.appendingPathComponent("파일.txt")
        try! Data("test contents".utf8).write(to: original)
        let prepared = await AndroidFileDrop.prepare(folder)
        check(prepared?.url.pathExtension == "zip", "folder becomes ZIP")
        guard let prepared else { exit(1) }
        defer { if let directory = prepared.temporaryDirectory { try? FileManager.default.removeItem(at: directory) } }
        let extract = root.appendingPathComponent("extract")
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        child.arguments = ["-x", "-k", prepared.url.path, extract.path]
        try! child.run(); child.waitUntilExit()
        check(child.terminationStatus == 0, "ZIP extracts")
        check((try? Data(contentsOf: extract.appendingPathComponent("시험 폴더/파일.txt"))) == Data("test contents".utf8), "folder name and contents preserved")
        let copiedFile = root.appendingPathComponent("received")
        let adb = root.appendingPathComponent("adb")
        let script = "#!/bin/sh\ncat > \"$MIRRORMAN_TEST_RECEIVED\"\nprintf 'MIRRORMAN_URI=content://media/external/downloads/123\\n'\n"
        try! script.write(to: adb, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: adb.path)
        setenv("MIRRORMAN_TEST_RECEIVED", copiedFile.path, 1)
        defer { unsetenv("MIRRORMAN_TEST_RECEIVED") }
        let result = await AndroidFileDrop.copyFast(original, prepared: .init(user: "0", remote: "/data/local/tmp/test.jar"), via: adb, device: "test")
        check(result?.uri == "content://media/external/downloads/123", "external volume URI recognized")
        check((try? Data(contentsOf: copiedFile)) == Data("test contents".utf8), "fast transfer preserves content")
        let argsFile = root.appendingPathComponent("share-args")
        let shareADB = root.appendingPathComponent("share-adb")
        let shareScript = "#!/bin/sh\nprintf '%s\\n' \"$*\" > \"$MIRRORMAN_TEST_SHARE_ARGS\"\nprintf 'Status: ok\\n'\n"
        try! shareScript.write(to: shareADB, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shareADB.path)
        setenv("MIRRORMAN_TEST_SHARE_ARGS", argsFile.path, 1)
        defer { unsetenv("MIRRORMAN_TEST_SHARE_ARGS") }
        let item = AndroidFileDrop(uri: "content://media/external/downloads/123", mimeType: "application/pdf")
        let genericOpened = await item.openShare(via: shareADB, device: "test", targetKakao: false)
        check(genericOpened, "system share opens")
        let genericArgs = try! String(contentsOf: argsFile, encoding: .utf8)
        check(!genericArgs.contains("com.kakao.talk"), "system share is not restricted to KakaoTalk")
        let kakaoOpened = await item.openShare(via: shareADB, device: "test", targetKakao: true)
        check(kakaoOpened, "KakaoTalk share opens")
        let kakaoArgs = try! String(contentsOf: argsFile, encoding: .utf8)
        check(kakaoArgs.contains("com.kakao.talk"), "KakaoTalk share remains targeted")
        print("Folder ZIP, file transfer and share routing passed")
    }
}
