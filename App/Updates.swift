import AppKit
import Combine

struct MirrorManRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let state: String
    }

    let tagName: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    func isUpdate(from installedVersion: String) -> Bool {
        guard !draft, !prerelease, tagName.hasPrefix("v"),
              assets.contains(where: { $0.name == "MirrorMan.dmg" && $0.state == "uploaded" }),
              let available = Self.versionParts(String(tagName.dropFirst())),
              let installed = Self.versionParts(installedVersion) else { return false }
        return installed.lexicographicallyPrecedes(available)
    }

    private static func versionParts(_ text: String) -> [Int]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == parts.count ? numbers : nil
    }

    var downloadURL: URL {
        Self.releasesURL.appendingPathComponent("download/\(tagName)/MirrorMan.dmg")
    }

    private static let releasesURL = URL(string: "https://github.com/TAEWOOKK/MirrorMan/releases")!
}

@MainActor
final class MirrorManUpdates: ObservableObject {
    enum Notice: Identifiable {
        case available(MirrorManRelease)
        case upToDate
        case unavailable

        var id: String {
            switch self {
            case .available(let release): release.tagName
            case .upToDate: "up-to-date"
            case .unavailable: "unavailable"
            }
        }
    }

    @Published var notice: Notice?
    @Published private(set) var checking = false
    private(set) var pending: MirrorManRelease?
    private let defaults = UserDefaults.standard
    private let lastPromptedKey = "lastPromptedMirrorManRelease"

    func check(manual: Bool = false) async -> Notice? {
        guard !checking else { return nil }
        checking = true
        defer { checking = false }

        let endpoint = URL(string: "https://api.github.com/repos/TAEWOOKK/MirrorMan/releases/latest")!
        var request = URLRequest(url: endpoint, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
                return manual ? .unavailable : nil
            }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let release = try decoder.decode(MirrorManRelease.self, from: data)
            guard release.isUpdate(from: current) else {
                pending = nil
                return manual ? .upToDate : nil
            }
            guard manual || defaults.string(forKey: lastPromptedKey) != release.tagName else { return nil }
            pending = release
            return manual ? takePendingNotice() : nil
        } catch {
            return manual && !Task.isCancelled ? .unavailable : nil
        }
    }

    func takePendingNotice() -> Notice? {
        guard let release = pending else { return nil }
        pending = nil
        defaults.set(release.tagName, forKey: lastPromptedKey)
        return .available(release)
    }
}
