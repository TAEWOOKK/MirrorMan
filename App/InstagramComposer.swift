import Foundation
import CoreGraphics

// Keep only the focused composer bounds and candidate send-button bounds.
final class InstagramComposer: NSObject, XMLParserDelegate {
    private static let package = "com.instagram.android"
    private static let composerID = "\(package):id/row_thread_composer_edittext"
    private static let sendLabels: Set<String> = ["send", "send message", "보내기", "메시지 보내기", "전송", "메시지 전송"]
    private var composer: CGRect?
    private var candidates: [CGRect] = []

    static func sendPoint(in dump: String) -> CGPoint? {
        guard let start = dump.range(of: "<hierarchy"),
              let end = dump.range(of: "</hierarchy>", range: start.lowerBound..<dump.endIndex) else { return nil }
        let inspector = InstagramComposer()
        let parser = XMLParser(data: Data(dump[start.lowerBound..<end.upperBound].utf8))
        parser.delegate = inspector
        guard parser.parse(), let composer = inspector.composer else { return nil }
        let matches = inspector.candidates.filter {
            abs($0.midY - composer.midY) <= max(32, composer.height / 2 + $0.height / 2)
                && $0.midX > composer.midX
        }
        guard matches.count == 1, let button = matches.first else { return nil }
        return CGPoint(x: button.midX, y: button.midY)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        guard elementName == "node", attributes["package"] == Self.package,
              attributes["enabled"] == "true",
              let bounds = Self.bounds(attributes["bounds"]) else { return }
        let id = attributes["resource-id"] ?? ""
        let isComposer = id == Self.composerID
            || (id.hasPrefix(Self.package + ":id/") &&
                id.contains("composer") && attributes["class"] == "android.widget.EditText")
        if isComposer && attributes["focused"] == "true" {
            composer = bounds
        }
        guard attributes["clickable"] == "true" else { return }
        let name = (attributes["content-desc"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let text = (attributes["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let explicitID = id.hasPrefix(Self.package + ":id/") && id.contains("composer") && id.contains("send")
        if (explicitID || Self.sendLabels.contains(name) || Self.sendLabels.contains(text))
            && !candidates.contains(bounds) {
            candidates.append(bounds)
        }
    }

    private static func bounds(_ value: String?) -> CGRect? {
        guard let value else { return nil }
        let parts = value.split(whereSeparator: { "[],".contains($0) }).compactMap { Int($0) }
        guard parts.count == 4, parts[0] >= 0, parts[1] >= 0,
              parts[2] > parts[0], parts[3] > parts[1],
              parts[2] < 20_000, parts[3] < 20_000 else { return nil }
        return CGRect(x: parts[0], y: parts[1], width: parts[2] - parts[0], height: parts[3] - parts[1])
    }
}
