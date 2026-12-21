import AppKit
import Foundation

// These stubs isolate clipboard classification from the Android transport.
struct AndroidFileDrop { let mimeType: String; let uri: String }
enum AppProfile {
    case kakaoTalk
    func isForeground(in activity: String) -> Bool { false }
}
enum Bridge {
    static var processEnvironment: [String: String] { ProcessInfo.processInfo.environment }
    static func run(_ executable: URL, _ arguments: [String], timeout: Double,
                    requireSuccess: Bool = false) async -> String { "" }
    static func foregroundActivity(_ adb: URL, device: String) async -> String { "" }
}

@main struct ImagePasteClipboardTests {
    static func main() async {
        let board = NSPasteboard(name: NSPasteboard.Name("MirrorMan-image-test-\(UUID())"))
        defer { board.releaseGlobally() }
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            guard condition() else { fputs("FAIL: \(label)\n", stderr); exit(1) }
        }
        board.clearContents()
        board.setString("ordinary text", forType: .string)
        check(!ImagePaste.hasImage(on: board), "ordinary text")
        board.clearContents()
        let picture = URL(fileURLWithPath: "/tmp/example.png") as NSURL
        board.writeObjects([picture])
        check(ImagePaste.hasImage(on: board), "single image file")
        board.clearContents()
        board.writeObjects([URL(fileURLWithPath: "/tmp/example.pdf") as NSURL])
        check(!ImagePaste.hasImage(on: board), "non-image file")
        board.clearContents()
        board.writeObjects([picture, URL(fileURLWithPath: "/tmp/other.jpg") as NSURL])
        check(!ImagePaste.hasImage(on: board), "multiple image files")
        board.clearContents()
        let image = NSImage(size: NSSize(width: 2, height: 2))
        image.lockFocus(); NSColor.blue.setFill(); NSRect(x: 0, y: 0, width: 2, height: 2).fill(); image.unlockFocus()
        board.writeObjects([image])
        check(ImagePaste.hasImage(on: board), "copied image data")
        board.clearContents()
        board.setString("ordinary text again", forType: .string)
        check(!ImagePaste.hasImage(on: board), "image to text transition")
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("MirrorMan-test-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let imageFile = temporary.appendingPathComponent("test.png")
        let imageBytes = Data([1, 2, 3, 4, 5])
        try! imageBytes.write(to: imageFile)
        let copiedFile = temporary.appendingPathComponent("received")
        let fakeADB = temporary.appendingPathComponent("adb")
        let script = "#!/bin/sh\ncat > \"$MIRRORMAN_TEST_RECEIVED\"\nprintf 'clipboard image set\\nMIRRORMAN_PASTE_OK\\n'\n"
        try! script.write(to: fakeADB, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fakeADB.path)
        setenv("MIRRORMAN_TEST_RECEIVED", copiedFile.path, 1)
        defer { unsetenv("MIRRORMAN_TEST_RECEIVED") }
        let result = await ImagePaste.sendFast(imageFile, prepared: .init(user: "0", remote: "/data/local/tmp/test.jar"), via: fakeADB, device: "test-device")
        check(result, "fast transfer reports success")
        check((try? Data(contentsOf: copiedFile)) == imageBytes, "fast transfer preserves image bytes")
        print("Clipboard classification and fast transfer passed")
    }
}
