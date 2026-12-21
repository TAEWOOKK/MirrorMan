import AppKit
import Foundation

// These stubs isolate clipboard classification from the Android transport.
struct AndroidFileDrop { let mimeType: String; let uri: String }
enum AppProfile {
    case kakaoTalk
    func isForeground(in activity: String) -> Bool { false }
}
enum Bridge {
    static func run(_ executable: URL, _ arguments: [String], timeout: Double,
                    requireSuccess: Bool = false) async -> String { "" }
    static func foregroundActivity(_ adb: URL, device: String) async -> String { "" }
}

@main struct ImagePasteClipboardTests {
    static func main() {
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
        print("Clipboard image classification passed")
    }
}
