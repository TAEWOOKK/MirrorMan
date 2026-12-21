import AppKit
import Darwin
import SwiftUI
import UniformTypeIdentifiers

struct AndroidDevice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    var serial: String? = nil

    var modelName: String {
        let model = name.replacingOccurrences(of: "_", with: "-")
        return model.hasPrefix("SM-F766") ? "Galaxy Z Flip7" : model
    }

    var wireless: Bool { id.contains(":") || id.hasSuffix("._adb-tls-connect._tcp") }
}

enum VideoQuality: String, CaseIterable, Identifiable {
    case automatic, balanced, realtime, responsive, detailed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "자동"
        case .balanced: "균형"
        case .realtime: "Wi-Fi 실시간"
        case .responsive: "Wi-Fi 절약"
        case .detailed: "선명하게"
        }
    }

    func arguments(wireless: Bool) -> [String] {
        switch self {
        case .automatic: (wireless ? VideoQuality.realtime : .balanced).arguments(wireless: wireless)
        case .balanced: ["--max-size=1152", "--max-fps=60", "--video-bit-rate=3M"]
        case .realtime: ["--max-size=768", "--max-fps=60", "--video-bit-rate=1M"]
        case .responsive: ["--max-size=768", "--max-fps=30", "--video-bit-rate=1M"]
        case .detailed: ["--max-size=1920", "--max-fps=60", "--video-bit-rate=6M"]
        }
    }
}

enum PhoneWakeKey: String, CaseIterable, Identifiable {
    case space, f6, f8, disabled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .space: "스페이스바 (잠금 중)"
        case .f6: "F6"
        case .f8: "F8"
        case .disabled: "사용 안 함"
        }
    }
}

enum AppProfile: String, CaseIterable {
    case kakaoTalk = "com.kakao.talk"
    case instagram = "com.instagram.android"

    var title: String {
        switch self {
        case .kakaoTalk: "카카오톡"
        case .instagram: "인스타그램"
        }
    }

    func isForeground(in activities: String) -> Bool {
        let lines = activities.split(separator: "\n")
        // The top-resumed activity identifies the foreground app in split-screen.
        if let top = lines.first(where: { $0.contains("topResumedActivity=") }) {
            return top.contains(" \(rawValue)/")
        }
        let resumed = lines.filter { $0.contains("mResumedActivity:") }
        return resumed.count == 1 && resumed[0].contains(" \(rawValue)/")
    }

    var launchArguments: [String] {
        ["shell", "monkey", "-p", rawValue, "-c", "android.intent.category.LAUNCHER", "1"]
    }
}

enum Bridge {
    static var processEnvironment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        #if !MIRRORMAN_TEST_ADB
        // A different ADB server can miss the USB device or use a different pairing store.
        environment.removeValue(forKey: "ADB_SERVER_SOCKET")
        environment.removeValue(forKey: "ANDROID_ADB_SERVER_ADDRESS")
        environment.removeValue(forKey: "ANDROID_ADB_SERVER_PORT")
        #endif
        return environment
    }

    static var adb: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [PlatformTools.adb.path, home.appendingPathComponent(".local/share/flip-mirror/adb").path,
                home.appendingPathComponent("Library/Android/sdk/platform-tools/adb").path,
                "/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
            .first(where: FileManager.default.isExecutableFile(atPath:))
            .map { URL(fileURLWithPath: $0) }
    }

    static func run(_ url: URL, _ args: [String], input: String? = nil, timeout: Double = 10, requireSuccess: Bool = false) async -> String {
        await Task.detached {
            let process = Process()
            let output = Pipe()
            let stdin = Pipe()
            process.executableURL = url
            process.arguments = args
            process.environment = processEnvironment
            process.standardOutput = output
            process.standardError = output
            process.standardInput = stdin
            do {
                try process.run()
                if let input {
                    try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                }
                try stdin.fileHandleForWriting.close()
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    if process.isRunning { process.terminate() }
                }
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                if requireSuccess && process.terminationStatus != 0 { return "" }
                return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                return error.localizedDescription
            }
        }.value
    }

    static func lockedUser(_ output: String) -> Bool? {
        guard let currentUser = output.split(separator: "\n").first(where: { $0.contains("(current):") }),
              let state = currentUser.range(of: #"\bdeviceLocked=[01]\b"#, options: .regularExpression) else {
            return nil
        }
        return currentUser[state].last == "1"
    }

    static func foregroundActivity(_ adb: URL, device: String) async -> String {
        // Filter on Android, so a large task/window dump doesn't compete with mirroring over ADB.
        let command = """
        dumpsys activity activities | grep -m 1 'topResumedActivity=' ||
        dumpsys activity activities | grep 'mResumedActivity:'
        """
        return await run(adb, ["-s", device, "shell", command], timeout: 1.5, requireSuccess: true)
    }

    static func credentialPromptVisible(_ output: String) -> Bool? {
        let prefix = "mPrimaryBouncerFullyShown="
        let states = output.split(separator: "\n").compactMap { line -> Bool? in
            let field = line.trimmingCharacters(in: .whitespaces)
            guard field.hasPrefix(prefix) else { return nil }
            switch field.dropFirst(prefix.count) {
            case "true": return true
            case "false": return false
            default: return nil
            }
        }
        return states.isEmpty ? nil : states.contains(true)
    }

    static func patternPromptVisible(_ adb: URL, device: String) async -> Bool? {
        let output = await run(adb, [
            "-s", device, "shell", "dumpsys", "activity", "service",
            "com.android.systemui/.SystemUIService", "KeyguardSecUpdateMonitorImpl"
        ], timeout: 3)
        return credentialPromptVisible(output)
    }

    static func hasPatternCredential(_ adb: URL, device: String) async -> Bool {
        // Only read the current user's credential type. A generic keyguard prompt also opens for PIN or password.
        let command = #"""
        user=$(am get-current-user) &&
        dumpsys lock_settings 2>/dev/null | awk -v user="$user" '
            $1 == "User" && $2 ~ /^[0-9]+$/ && NF == 2 { current = ($2 == user) }
            current && $1 == "CredentialType:" { print $2; exit }
        '
        """#
        return await run(adb, ["-s", device, "shell", command], timeout: 2, requireSuccess: true) == "PATTERN"
    }

    static func wirelessEndpoints(_ output: String) -> [String] {
        let endpoints = output.split(separator: "\n").compactMap { line -> String? in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 3, fields[1].trimmingCharacters(in: CharacterSet(charactersIn: ".")) == "_adb-tls-connect._tcp" else { return nil }
            return String(fields[2])
        }
        return Array(Set(endpoints)).sorted()
    }

    static func bonjourEndpoints(serviceType: String = "_adb-tls-connect._tcp",
                                 matchingInstance: (String) -> Bool = { _ in true }) async -> [String] {
        let dns = URL(fileURLWithPath: "/usr/bin/dns-sd")
        let records = await run(dns, ["-Z", serviceType, "local."], timeout: 1.5)
        let services = records.split(separator: "\n").compactMap { line -> (String, Int)? in
            let fields = line.split(whereSeparator: \.isWhitespace)
            let suffix = "." + serviceType
            guard fields.count >= 6, fields[0].hasSuffix(suffix),
                  fields[1] == "SRV", let port = Int(fields[4]), (1...65535).contains(port),
                  fields[5].hasSuffix(".local."),
                  matchingInstance(String(fields[0].dropLast(suffix.count))) else { return nil }
            return (String(fields[5]), port)
        }
        return await withTaskGroup(of: [String].self, returning: [String].self) { group in
            for (host, port) in services {
                group.addTask {
                    let output = await run(dns, ["-G", "v4", host], timeout: 1.5)
                    return output.split(separator: "\n").compactMap { line in
                        let fields = line.split(whereSeparator: \.isWhitespace)
                        guard fields.count >= 7, fields[1] == "Add", fields[4] == host else { return nil }
                        return "\(fields[5]):\(port)"
                    }
                }
            }
            var addresses = Set<String>()
            for await result in group { addresses.formUnion(result) }
            return addresses.sorted()
        }
    }

    static func physicalDevices(_ transports: [AndroidDevice], adb: URL,
                                preferred: String) async -> [AndroidDevice] {
        let identified = await withTaskGroup(of: (Int, AndroidDevice).self) { group in
            for (index, transport) in transports.enumerated() {
                group.addTask {
                    var device = transport
                    let serial = await run(adb, ["-s", device.id, "shell", "getprop", "ro.serialno"], timeout: 3)
                    if serial.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil {
                        device.serial = serial
                    }
                    return (index, device)
                }
            }
            var results: [(Int, AndroidDevice)] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
        var indices: [String: Int] = [:]
        var result: [AndroidDevice] = []
        for device in identified {
            guard let serial = device.serial else {
                result.append(device)
                continue
            }
            if let index = indices[serial] {
                if device.id == preferred { result[index] = device }
            } else {
                indices[serial] = result.count
                result.append(device)
            }
        }
        return result
    }

    static func devices(_ output: String) -> [AndroidDevice] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count > 1, fields[1] == "device" else { return nil }
            let model = fields.first { $0.hasPrefix("model:") }.map { String($0.dropFirst(6)) }
            return AndroidDevice(id: String(fields[0]), name: model ?? "Android")
        }
        .sorted { !$0.wireless && $1.wireless }
    }
}

@MainActor
private final class DeviceLockState {
    private var probe: Task<Bool?, Never>?
    private var recent: (value: Bool, time: ContinuousClock.Instant)?

    func read(adb: URL, device: String, fresh: Bool = false) async -> Bool? {
        if !fresh, let recent {
            let maxAge: Duration = recent.value ? .milliseconds(400) : .milliseconds(1100)
            if recent.time.duration(to: .now) < maxAge { return recent.value }
        }
        if let probe { return await probe.value }

        let request = Task {
            let command = "dumpsys trust | grep -m 1 '(current):'"
            let output = await Bridge.run(adb, ["-s", device, "shell", command], timeout: 2, requireSuccess: true)
            return Bridge.lockedUser(output)
        }
        probe = request
        let value = await request.value
        if let value { recent = (value, .now) }
        probe = nil
        return value
    }
}

@MainActor
final class MirrorSession: ObservableObject {
    @Published var devices: [AndroidDevice] = []
    @Published var selected = ""
    @Published var discoveredEndpoints: [String] = []
    @Published var status = "연결할 휴대전화를 선택하세요."
    @Published var busy = false
    @Published var running = false
    @Published var ready = false
    @Published private(set) var waitingForUnlock = false
    @Published private(set) var displayOffRequested = false
    @Published private(set) var guideVisible = false
    @Published private(set) var guideBusy = false
    @Published private(set) var patternLayout = PatternGuideLayout.fallback
    @Published var foregroundProtection = false
    var openKakaoOnFileDrop = true

    private var process: Process?
    private var device = ""
    private var wasUsingSideflip = false
    private var blurTask: Task<Void, Never>?
    private var hidePhoneKeyboard = true
    private var phoneKeyboard: PhoneKeyboard?
    private var fileDropTask: Task<Void, Never>?
    private var imagePasteMarker: URL?
    private var imagePasteWatcher: Task<Void, Never>?
    private var pendingOutput = Data()
    private var lastOutput = ""
    private var scrollFile: URL?
    private var scrollSensitivity = 1.0
    private var scrollMomentum = false
    private var opacityFile: URL?
    private var powerFile: URL?
    private var wakeLockFile: URL?
    private var wakeLockWatcher: Task<Void, Never>?
    private var wakeRequested = false
    private var powerRevision = 0
    private var guideFile: URL?
    private var enterReplyFile: URL?
    private var enterEnabledFile: URL?
    private var enterPending: UInt64?
    private var kakaoEnterEnabled = false
    private var instagramEnterEnabled = false
    private var instagramSendRevision: UInt64?
    private var guideRevision = 0
    private var guideWatch: Task<Void, Never>?
    private var automaticGuideWatch: Task<Void, Never>?
    private var automaticGuideVisible = false
    private var suppressGuideUntilPromptCloses = false
    private var guideCenter: Double?
    private var guideGap: Double?
    private var guideShowsTrace = true
    private var initialScreenOff = false
    private var unlockTask: Task<Void, Never>?
    private var deviceLockState = DeviceLockState()

    private var lastTransports: [AndroidDevice]?
    private var refreshRevision = 0
    private var foregroundRefreshes = 0

    func watchDevices() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                break
            }
            guard !busy, !running else { continue }
            await refresh(background: true)
        }
    }

    func refresh(report: Bool = true, preferred: String? = nil, background: Bool = false, searchBonjour: Bool = true) async {
        if background {
            guard foregroundRefreshes == 0 else { return }
        } else {
            foregroundRefreshes += 1
            refreshRevision += 1
        }
        defer {
            if !background { foregroundRefreshes -= 1 }
        }
        let revision = refreshRevision
        let adb: URL
        if let installed = Bridge.adb {
            adb = installed
        } else {
            guard !background, !busy else { return }
            busy = true
            status = "처음 연결에 필요한 Android 연결 도구를 내려받는 중…"
            defer { busy = false }
            do {
                adb = try await PlatformTools.install()
            } catch {
                status = "Android 연결 도구를 준비하지 못했어요. 인터넷 연결을 확인한 뒤 ‘기기 새로고침’을 눌러주세요."
                return
            }
        }

        // Check cheaply in the background. Resolve serials and discovery only when needed.
        let output = await Bridge.run(adb, ["devices", "-l"], timeout: 3, requireSuccess: true)
        guard !Task.isCancelled, revision == refreshRevision else { return }
        guard output.contains("List of devices attached") else {
            if !background, report { status = "Android 연결 도구에서 기기 목록을 가져오지 못했어요." }
            return
        }
        let transports = Bridge.devices(output)
        if background && transports == lastTransports { return }

        let lastDevice = UserDefaults.standard.string(forKey: "lastMirrorDevice")
        let preferredTransport = preferred ?? (selected.isEmpty ? lastDevice ?? "" : selected)
        async let resolvedDevices = Bridge.physicalDevices(transports, adb: adb, preferred: preferredTransport)
        async let services = Bridge.run(adb, ["mdns", "services"], timeout: 3)
        let identified = await resolvedDevices
        var endpoints = Bridge.wirelessEndpoints(await services)
        // The Bonjour fallback can wait on every service on the network. Reserve it for explicit refreshes.
        if searchBonjour && !background && endpoints.isEmpty && !identified.contains(where: \.wireless) {
            endpoints = await Bridge.bonjourEndpoints()
        }
        guard !Task.isCancelled, revision == refreshRevision,
              !background || (!busy && !running) else { return }

        lastTransports = transports
        devices = identified
        discoveredEndpoints = endpoints.filter { endpoint in
            Self.validEndpoint(endpoint) && !transports.contains(where: { $0.id == endpoint })
        }
        if !devices.contains(where: { $0.id == selected }) {
            let prefs = UserDefaults.standard
            let lastSerial = prefs.string(forKey: "lastMirrorSerial")
            let known = devices.first { item in
                item.id == lastDevice || lastSerial.map { serial in
                    item.serial == serial || item.id == serial || item.id.hasPrefix("adb-\(serial)-")
                } == true
            }
            selected = known?.id ?? (lastDevice == nil && devices.count == 1 ? devices[0].id : "")
        }
        if report {
            status = devices.isEmpty
                ? (discoveredEndpoints.isEmpty
                    ? "기기를 찾지 못했어요. USB를 확인하거나 ‘기기 추가’에서 Wi-Fi로 연결하세요."
                    : "무선 디버깅 기기를 찾았어요. 처음 연결한다면 ‘기기 추가’를 누르세요.")
                : (selected.isEmpty ? "연결할 휴대전화를 선택하세요." : "미러링을 시작할 수 있어요.")
        }
    }

    static func validEndpoint(_ text: String) -> Bool {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let port = Int(parts[1]), (1...65535).contains(port) else { return false }
        let octets = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets.allSatisfy { UInt8($0) != nil }
    }

    private func pairingEndpoints(_ adb: URL, searchBonjour: Bool = true,
                                  matching instance: (String) -> Bool) async -> [String] {
        let services = await Bridge.run(adb, ["mdns", "services"], timeout: 2)
        let known = WiFiPairingOffer.endpoints(in: services, matching: instance).filter(Self.validEndpoint)
        guard searchBonjour, known.isEmpty, !Task.isCancelled else { return known }
        return await Bridge.bonjourEndpoints(serviceType: WiFiPairingOffer.serviceType, matchingInstance: instance)
            .filter(Self.validEndpoint)
    }

    func waitForQRPairing(_ offer: WiFiPairingOffer) async -> Bool? {
        if Bridge.adb == nil { await refresh(report: false) }
        guard let adb = Bridge.adb else {
            status = "Android 연결 도구를 준비한 뒤 새 QR 코드를 만들어 주세요."
            return false
        }
        let deadline = ContinuousClock.now + .seconds(90)
        var nextBonjourCheck = ContinuousClock.now + .seconds(1)
        while !Task.isCancelled && ContinuousClock.now < deadline {
            let searchBonjour = ContinuousClock.now >= nextBonjourCheck
            if searchBonjour { nextBonjourCheck = ContinuousClock.now + .seconds(4) }
            let endpoints = await pairingEndpoints(adb, searchBonjour: searchBonjour) { $0 == offer.serviceName }
            guard !Task.isCancelled else { return nil }
            if endpoints.count == 1 {
                return await finishPairing(adb, address: endpoints[0], password: offer.password)
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard !Task.isCancelled else { return nil }
        status = "QR 코드가 만료됐어요. 휴대전화와 Mac이 같은 Wi-Fi에 연결됐는지 확인해 주세요."
        return false
    }

    func pairWireless(_ address: String, code: String) async -> Bool {
        guard !busy, !running else { return false }
        guard let adb = Bridge.adb else {
            status = "Android 연결 도구를 준비한 뒤 다시 시도하세요."
            return false
        }
        guard (address.isEmpty || Self.validEndpoint(address)),
              code.range(of: "^[0-9]{6}$", options: .regularExpression) != nil else {
            status = "폰에 표시된 6자리 코드와 페어링 주소를 확인하세요."
            return false
        }

        if !address.isEmpty {
            return await finishPairing(adb, address: address, password: code)
        }

        busy = true
        let endpoints = await pairingEndpoints(adb) { $0.hasPrefix("adb-") }
        busy = false
        guard endpoints.count == 1 else {
            status = endpoints.isEmpty
                ? "페어링 화면을 열어둔 뒤 다시 시도하거나, 폰에 표시된 페어링 주소를 입력하세요."
                : "페어링할 기기가 여러 대예요. 연결할 폰의 페어링 주소를 입력하세요."
            return false
        }
        return await finishPairing(adb, address: endpoints[0], password: code)
    }

    private func finishPairing(_ adb: URL, address: String, password: String) async -> Bool {
        guard !busy, !running, !Task.isCancelled else { return false }
        busy = true
        defer { busy = false }

        let result = await Bridge.run(adb, ["pair", address], input: password + "\n")
        guard result.contains("Successfully paired") else {
            status = "페어링에 실패했어요. 폰의 페어링 화면을 열어둔 상태에서 다시 시도하세요."
            return false
        }

        let hostPrefix = address.prefix(while: { $0 != ":" }) + ":"
        let serviceID = result.range(of: #"(?<=\[guid=)[^\]\s]+"#, options: .regularExpression)
            .map { String(result[$0]) }
        func matches(_ device: AndroidDevice) -> Bool {
            device.wireless && (device.id.hasPrefix(hostPrefix)
                || serviceID.map { device.id == $0 + "._adb-tls-connect._tcp" } == true)
        }

        // Pairing confirms trust. ADB may still be bringing up the separate connection transport.
        let started = ContinuousClock.now
        let deadline = started + .seconds(3)
        var connected: AndroidDevice?
        var attemptedEndpoints: Set<String> = []
        var searchedBonjour = false
        while !Task.isCancelled && ContinuousClock.now < deadline {
            let transports = Bridge.devices(await Bridge.run(adb, ["devices", "-l"], timeout: 2))
            guard !Task.isCancelled else { return false }
            if let phone = transports.first(where: matches) {
                connected = phone
                break
            }

            let services = await Bridge.run(adb, ["mdns", "services"], timeout: 2)
            var endpoints = Bridge.wirelessEndpoints(services).filter { $0.hasPrefix(hostPrefix) }
            if endpoints.isEmpty, !searchedBonjour, let serviceID,
               started.duration(to: .now) >= .milliseconds(600), !Task.isCancelled {
                searchedBonjour = true
                endpoints = await Bridge.bonjourEndpoints { $0 == serviceID }
            }
            if !Task.isCancelled,
               let endpoint = endpoints.first(where: { $0.hasPrefix(hostPrefix) && Self.validEndpoint($0) }),
               attemptedEndpoints.insert(endpoint).inserted {
                _ = await Bridge.run(adb, ["connect", endpoint], timeout: 2)
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard !Task.isCancelled else { return false }
        await refresh(report: false, preferred: connected?.id, searchBonjour: false)
        if let phone = devices.first(where: matches) {
            selected = phone.id
            status = "Wi-Fi 연결 완료. 미러링을 시작할 수 있어요."
        } else {
            status = "페어링 완료. 휴대전화가 Wi-Fi에 연결되면 목록에 자동으로 표시돼요."
        }
        return true
    }

    func wireless(_ address: String) async {
        guard let adb = Bridge.adb, !busy, !running, Self.validEndpoint(address) else { return }
        busy = true
        defer { busy = false }

        let result = await Bridge.run(adb, ["connect", address])
        await refresh(report: false, preferred: address, searchBonjour: false)
        if devices.contains(where: { $0.id == address }) {
            selected = address
            status = "Wi-Fi 연결 완료. 미러링을 시작할 수 있어요."
        } else if result.localizedCaseInsensitiveContains("authenticate")
                    || result.localizedCaseInsensitiveContains("unauthorized") {
            status = "먼저 ‘기기 추가’에서 이 Mac과 휴대전화를 페어링하세요."
        } else {
            status = "Wi-Fi 연결을 확인할 수 없어요. 같은 Wi-Fi에서 무선 디버깅을 켠 뒤 다시 시도하세요."
        }
    }

    func start(width: Int, placement: String, opacity: Double, screenOff: Bool,
               top: Bool, mouseBack: Bool, mouseForward: Bool, rightClickLongPress: Bool, command: Bool, hangul: Bool,
               stableTyping: Bool, escape: Bool,
               quality: VideoQuality, audio: Bool, wakeKey: PhoneWakeKey) async {
        guard !running, !busy, let adb = Bridge.adb, !selected.isEmpty else { return }
        busy = true
        defer { busy = false }
        let target = selected
        guard let phone = devices.first(where: { $0.id == target }),
              await Bridge.run(adb, ["-s", target, "get-state"], timeout: 3, requireSuccess: true) == "device" else {
            status = "선택한 휴대전화가 연결되어 있지 않아요."
            return
        }
        let automaticPlacement = placement == "bottom"
        let serialCommand = "printf 'serial=%s\\n' \"$(getprop ro.serialno)\""
        let sdkCommand = "printf 'sdk=%s\\n' \"$(getprop ro.build.version.sdk)\""
        let commands = [serialCommand, audio ? sdkCommand : "", automaticPlacement ? "wm size" : ""]
        let facts = await Bridge.run(adb, ["-s", target, "shell", commands.filter { !$0.isEmpty }.joined(separator: "; ")],
                                     timeout: 3, requireSuccess: true)
        let lines = facts.split(separator: "\n")
        let serial = lines.first(where: { $0.hasPrefix("serial=") && $0.count > 7 }).map { String($0.dropFirst(7)) } ?? phone.serial ?? ""
        let sdk = lines.first(where: { $0.hasPrefix("sdk=") }).flatMap { Int($0.dropFirst(4)) }
        guard let engine = Bundle.main.url(forResource: "scrcpy", withExtension: nil, subdirectory: "Engine") else {
            status = "미러링 엔진을 찾을 수 없어요."
            return
        }
        var args = ["--serial=\(target)", "--window-title=MirrorMan · Android",
                    "--window-width=\(width)", "--keyboard=uhid", "--shortcut-mod=ralt",
                    "--window-borderless"]
        if automaticPlacement, let screen = NSScreen.screens.first {
            let usable = screen.visibleFrame
            let size = lines.last { $0.contains(" size:") }
            let pair = size?.split(whereSeparator: \.isWhitespace).last?.split(separator: "x").compactMap { Double($0) }
            let aspect = pair.flatMap { $0.count == 2 && $0[0] > 0 ? $0[1] / $0[0] : nil } ?? 2.33
            let safeWidth = min(width, max(100, Int((usable.height - 65) / aspect)))
            args[2] = "--window-width=\(safeWidth)"
            let y = max(screen.frame.maxY - usable.maxY + 32,
                        screen.frame.maxY - usable.minY - Double(safeWidth) * aspect - 50)
            args += ["--window-x=\(Int(usable.minX) + 12)", "--window-y=\(Int(y))"]
        }
        args += quality.arguments(wireless: phone.wireless)
        if audio {
            if let sdk, sdk >= 33 {
                // Playback duplication keeps Android's current output (including earbuds) active.
                args.append("--audio-dup")
            }
        } else {
            args.append("--no-audio")
        }
        initialScreenOff = screenOff
        if screenOff {
            // scrcpy's cleanup normally restores the physical display to ON when the session ends.
            // Sideflip does not use the cleanup-managed touch, stay-awake, or screen-timeout options.
            args += ["--no-power-on", "--no-cleanup"]
        }
        if top { args.append("--always-on-top") }
        let backBinding = mouseBack ? "b" : "-"
        let forwardBinding = mouseForward ? "f" : "n"
        args.append("--mouse-bind=+h\(backBinding)\(forwardBinding):++++")

        let child = Process()
        let pipe = Pipe()
        child.executableURL = engine
        child.arguments = args
        child.standardOutput = pipe
        child.standardError = pipe
        var env = Bridge.processEnvironment
        env["ADB"] = adb.path
        env["SCRCPY_SERVER_PATH"] = engine.deletingLastPathComponent().appendingPathComponent("scrcpy-server").path
        let opacityFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("Sideflip-opacity-\(UUID().uuidString)")
        self.opacityFile = opacityFile
        setOpacity(opacity)
        let powerFile = opacityFile.appendingPathExtension("power")
        self.powerFile = powerFile
        let wakeLockFile = wakeKey == .space ? opacityFile.appendingPathExtension("lock") : nil
        self.wakeLockFile = wakeLockFile
        wakeRequested = false
        env["SIDEFLIP_WAKE_KEY"] = wakeKey == .disabled ? nil : wakeKey.rawValue
        env["SIDEFLIP_WAKE_LOCK_FILE"] = wakeLockFile?.path
        powerRevision = 0
        waitingForUnlock = false
        displayOffRequested = false
        let guideFile = opacityFile.appendingPathExtension("guide")
        self.guideFile = guideFile
        guideRevision = 0
        patternLayout = PatternGuideLayout.initial(for: phone)
        let enterFile = opacityFile.appendingPathExtension("enter")
        let enterEnabledFile = enterFile.appendingPathExtension("enabled")
        enterReplyFile = enterFile
        self.enterEnabledFile = enterEnabledFile
        updateEnterEnabledFile()
        env["SIDEFLIP_ENTER_FILE"] = enterFile.path
        env["SIDEFLIP_FILE_DROP"] = "1"
        let imageMarker = opacityFile.appendingPathExtension("image-paste")
        imagePasteMarker = imageMarker
        env["SIDEFLIP_IMAGE_PASTE_READY"] = imageMarker.path
        env["SIDEFLIP_ENTER_ENABLED_FILE"] = enterEnabledFile.path
        env["SIDEFLIP_GUIDE_FILE"] = guideFile.path
        env["SIDEFLIP_POWER_FILE"] = powerFile.path
        let scrollFile = opacityFile.appendingPathExtension("scroll")
        self.scrollFile = scrollFile
        setScrollSensitivity(scrollSensitivity)
        env["SIDEFLIP_SCROLL_FILE"] = scrollFile.path
        env["SIDEFLIP_OPACITY_FILE"] = opacityFile.path
        env["SIDEFLIP_OPACITY"] = String(opacity)
        env["SIDEFLIP_RIGHT_LONG_PRESS"] = rightClickLongPress ? "1" : nil
        env["SIDEFLIP_COMMAND"] = command ? "1" : nil
        env["SIDEFLIP_HANGUL"] = hangul ? "1" : nil
        env["SIDEFLIP_STABLE_TYPING"] = stableTyping ? "1" : nil
        env["SIDEFLIP_ESCAPE"] = escape ? "1" : nil
        child.environment = env
        pendingOutput.removeAll()
        lastOutput = ""
        device = target
        // Consume bytes in transport order, including lines split across reads.
        let stream = AsyncStream<Data> { continuation in
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    continuation.finish()
                } else {
                    continuation.yield(data)
                }
            }
        }
        do {
            try child.run()
            process = child
            wasUsingSideflip = isSideflipApplication(NSWorkspace.shared.frontmostApplication)
            UserDefaults.standard.set(target, forKey: "lastMirrorDevice")
            if serial.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil {
                UserDefaults.standard.set(serial, forKey: "lastMirrorSerial")
            }
            running = true
            watchImagePaste()
            watchWakeLock()
            status = "미러링 화면을 여는 중…"
            Task {
                for await chunk in stream where process === child { consume(chunk) }
                child.waitUntilExit()
                guard process === child else { return }
                blurTask?.cancel()
                fileDropTask?.cancel()
                fileDropTask = nil
                unlockTask?.cancel()
                clearDisplayState()
                try? FileManager.default.removeItem(at: opacityFile)
                self.opacityFile = nil
                process = nil
                running = false
                ready = false
                status = child.terminationStatus == 0 || child.terminationReason == .uncaughtSignal
                    ? "미러링이 종료됐어요."
                    : (lastOutput.isEmpty ? "미러링 연결이 끊겼어요." : lastOutput)
            }
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            clearDisplayState()
            try? FileManager.default.removeItem(at: opacityFile)
            self.opacityFile = nil
            status = "미러링을 시작할 수 없어요. \(error.localizedDescription)"
        }
    }

    private func consume(_ chunk: Data) {
        pendingOutput.append(chunk)
        while let end = pendingOutput.firstIndex(of: 10) {
            let line = String(decoding: pendingOutput[..<end], as: UTF8.self)
            pendingOutput.removeSubrange(...end)
            switch line {
            case "SIDEFLIP_READY":
                ready = true
                status = "미러링 중"
                updatePhoneKeyboard()
                if initialScreenOff && !wakeRequested { setPhoneDisplay(on: false) }
            case "SIDEFLIP_ENGINE_EXITING":
                if let child = process {
                    status = "미러링 연결을 정리하고 있어요."
                    finishUnresponsiveEngine(child)
                }
            case "SIDEFLIP_IMAGE_PASTE":
                pasteClipboardImage()
            case "SIDEFLIP_WAKE":
                wakePhoneDisplay()
            case let request where request.hasPrefix("SIDEFLIP_DROP "):
                if let file = AndroidFileDrop.localFile(from: request.dropFirst("SIDEFLIP_DROP ".count)) {
                    acceptFileDrop(file)
                }
            case let request where request.hasPrefix("SIDEFLIP_ENTER "):
                if let revision = UInt64(request.dropFirst("SIDEFLIP_ENTER ".count)) {
                    resolveAppEnter(revision: revision)
                }
            case let response where response.hasPrefix("SIDEFLIP_SEND_ACCEPTED "):
                if let revision = UInt64(response.dropFirst("SIDEFLIP_SEND_ACCEPTED ".count)) {
                    tapInstagramSend(revision: revision)
                }
            case "SIDEFLIP_ENTER_CANCEL":
                instagramSendRevision = nil
            case "SIDEFLIP_BLUR":
                instagramSendRevision = nil
            default:
                if line.contains("ERROR") || line.contains("dyld") || line.contains("Library not loaded") {
                    lastOutput = String(line.prefix(260))
                }
            }
        }
    }

    private func isSideflipApplication(_ app: NSRunningApplication?) -> Bool {
        guard let pid = app?.processIdentifier else { return false }
        return pid == ProcessInfo.processInfo.processIdentifier || pid == process?.processIdentifier
    }

    func macAppDidActivate(_ app: NSRunningApplication) {
        guard let child = process else { return }
        let leftSideflip = wasUsingSideflip
        wasUsingSideflip = isSideflipApplication(app)
        if wasUsingSideflip { blurTask?.cancel() }
        guard leftSideflip, !wasUsingSideflip, ready, foregroundProtection,
              fileDropTask == nil, let adb = Bridge.adb else { return }
        blurTask?.cancel()
        let target = device
        blurTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let active = await Bridge.foregroundActivity(adb, device: target)
            guard !Task.isCancelled, process === child, foregroundProtection,
                  !isSideflipApplication(NSWorkspace.shared.frontmostApplication),
                  AppProfile.kakaoTalk.isForeground(in: active) else { return }
            _ = await Bridge.run(adb, ["-s", target, "shell", "input", "keyevent", "KEYCODE_HOME"])
        }
    }

    private func watchImagePaste() {
        imagePasteWatcher?.cancel()
        guard let marker = imagePasteMarker, let child = process else { return }
        imagePasteWatcher = Task {
            var lastChange = -1
            while !Task.isCancelled && process === child {
                let change = NSPasteboard.general.changeCount
                if change != lastChange {
                    lastChange = change
                    if ImagePaste.hasImage() {
                        try? Data().write(to: marker, options: .atomic)
                    } else {
                        try? FileManager.default.removeItem(at: marker)
                    }
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    private func pasteClipboardImage() {
        guard ready, let child = process, let adb = Bridge.adb else { return }
        guard fileDropTask == nil else {
            status = "이미지를 복사하는 중이에요. 완료 후 다시 시도하세요."
            return
        }
        guard let image = ImagePaste.clipboardImage() else {
            status = "복사한 이미지를 읽지 못했어요."
            return
        }
        let target = device
        status = "복사한 이미지를 카카오톡에 붙이는 중…"
        fileDropTask = Task {
            defer {
                if image.temporary { try? FileManager.default.removeItem(at: image.url) }
                if process === child { fileDropTask = nil }
            }
            let active = await Bridge.foregroundActivity(adb, device: target)
            guard process === child, AppProfile.kakaoTalk.isForeground(in: active) else {
                status = "카카오톡 채팅방을 열고 다시 붙여넣어 주세요."
                return
            }
            guard let prepared = await ImagePaste.prepare(via: adb, device: target) else {
                status = "이미지 붙여넣기를 준비하지 못했어요."
                return
            }
            defer { ImagePaste.cleanup(prepared, via: adb, device: target) }
            guard !Task.isCancelled, process === child else { return }
            var sent = await ImagePaste.sendFast(image.url, prepared: prepared, via: adb, device: target)
            if !sent, !Task.isCancelled, process === child {
                let active = await Bridge.foregroundActivity(adb, device: target)
                guard AppProfile.kakaoTalk.isForeground(in: active),
                      !active.contains("MediaEditorActivity"),
                      let copied = await AndroidFileDrop.copy(image.url, via: adb, device: target),
                      !Task.isCancelled, process === child else {
                    status = "이미지를 폰에 복사하지 못했어요."
                    return
                }
                sent = await ImagePaste.send(copied, prepared: prepared, via: adb, device: target)
            }
            guard process === child, !Task.isCancelled else { return }
            status = sent ? "카카오톡에서 사진을 확인하세요." : "이미지를 붙이지 못했어요. 채팅방을 확인해 주세요."
        }
    }

    private func acceptFileDrop(_ file: URL) {
        guard ready, let child = process, let adb = Bridge.adb else { return }
        guard fileDropTask == nil else {
            status = "파일을 복사 중이에요. 완료되면 다음 파일을 놓아주세요."
            return
        }
        let target = device
        let share = openKakaoOnFileDrop
        blurTask?.cancel()
        status = "파일을 폰의 다운로드 → MirrorMan에 복사하는 중…"
        fileDropTask = Task {
            defer {
                if process === child { fileDropTask = nil }
            }
            async let fileResult = AndroidFileDrop.prepare(file)
            async let helperResult = ImagePaste.prepare(via: adb, device: target)
            let (source, helper) = await (fileResult, helperResult)
            defer {
                if let directory = source?.temporaryDirectory { try? FileManager.default.removeItem(at: directory) }
                if let helper { ImagePaste.cleanup(helper, via: adb, device: target) }
            }
            guard let source, !Task.isCancelled, process === child else {
                status = "파일을 준비하지 못했어요."
                return
            }
            // Pictures can be pasted into the currently focused KakaoTalk conversation without
            // opening the recipient picker. Confirm the editor actually appeared before reporting success.
            if share, let helper,
               UTType(filenameExtension: source.url.pathExtension)?.conforms(to: .image) == true {
                let active = await Bridge.foregroundActivity(adb, device: target)
                if AppProfile.kakaoTalk.isForeground(in: active), !active.contains("MediaEditorActivity"),
                   !Task.isCancelled, process === child,
                   await ImagePaste.sendFast(source.url, prepared: helper, via: adb, device: target) {
                    for _ in 0..<12 {
                        guard !Task.isCancelled, process === child else { return }
                        let current = await Bridge.foregroundActivity(adb, device: target)
                        if current.contains("com.kakao.talk/.media.edit.MediaEditorActivity") {
                            status = "카카오톡에서 사진을 확인하세요."
                            return
                        }
                        guard AppProfile.kakaoTalk.isForeground(in: current) else {
                            status = "사진을 폰에 복사했어요. 채팅방에서 다시 시도해 주세요."
                            return
                        }
                        try? await Task.sleep(for: .milliseconds(200))
                    }
                }
            }
            var copied: AndroidFileDrop?
            if let helper { copied = await AndroidFileDrop.copyFast(source.url, prepared: helper, via: adb, device: target) }
            if copied == nil && !Task.isCancelled && process === child {
                copied = await AndroidFileDrop.copy(source.url, via: adb, device: target)
            }
            guard !Task.isCancelled, process === child else { return }
            guard let copied else {
                status = "파일을 복사하지 못했어요."
                return
            }
            guard share else {
                status = "폰의 다운로드 → MirrorMan에 복사했어요."
                return
            }
            let foreground = await Bridge.foregroundActivity(adb, device: target)
            guard !Task.isCancelled, process === child else { return }
            let targetKakao = AppProfile.kakaoTalk.isForeground(in: foreground)
            let opened = await copied.openShare(via: adb, device: target, targetKakao: targetKakao)
            guard !Task.isCancelled, process === child else { return }
            if opened {
                status = targetKakao ? "카톡 공유 화면에서 채팅방을 선택하세요." : "휴대전화에서 공유할 앱을 선택하세요."
            } else {
                status = "공유 화면을 열지 못했어요. 다운로드 → MirrorMan에서 파일을 첨부하세요."
            }
        }
    }

    func setAppEnter(kakao: Bool, instagram: Bool) {
        kakaoEnterEnabled = kakao
        instagramEnterEnabled = instagram
        if !instagram { instagramSendRevision = nil }
        if !kakao && !instagram { enterPending = nil }
        updateEnterEnabledFile()
    }

    func setPhoneKeyboardHidden(_ enabled: Bool) {
        hidePhoneKeyboard = enabled
        updatePhoneKeyboard()
    }

    private func updatePhoneKeyboard() {
        guard ready, let adb = Bridge.adb else { return }
        if let phoneKeyboard {
            phoneKeyboard.setHidden(hidePhoneKeyboard)
            return
        }
        guard hidePhoneKeyboard else { return }
        do {
            phoneKeyboard = try PhoneKeyboard(adb: adb, device: device, hidden: hidePhoneKeyboard)
        } catch {
            status = "폰 키보드 숨기기를 시작하지 못했어요."
        }
    }

    private func updateEnterEnabledFile() {
        guard let enterEnabledFile else { return }
        do {
            if kakaoEnterEnabled || instagramEnterEnabled {
                try Data().write(to: enterEnabledFile, options: .atomic)
            } else if FileManager.default.fileExists(atPath: enterEnabledFile.path) {
                try FileManager.default.removeItem(at: enterEnabledFile)
            }
        } catch {
            status = "Enter 전송 설정을 적용하지 못했어요."
        }
    }

    private func resolveAppEnter(revision: UInt64) {
        guard let adb = Bridge.adb, let child = process, let file = enterReplyFile else { return }
        enterPending = revision
        guard kakaoEnterEnabled || instagramEnterEnabled else {
            try? Data("\(revision) 0".utf8).write(to: file, options: .atomic)
            return
        }
        let target = device
        instagramSendRevision = instagramEnterEnabled ? revision : nil
        Task {
            let active = await Bridge.foregroundActivity(adb, device: target)
            guard process === child, enterReplyFile == file, enterPending == revision else { return }
            let disposition: Int
            if instagramEnterEnabled && instagramSendRevision == revision && AppProfile.instagram.isForeground(in: active) {
                disposition = 2 // Engine consumes Enter and acknowledges before the app taps Send.
            } else if kakaoEnterEnabled && AppProfile.kakaoTalk.isForeground(in: active) {
                disposition = 1
            } else {
                disposition = 0
            }
            try? Data("\(revision) \(disposition)".utf8).write(to: file, options: .atomic)
        }
    }

    private func tapInstagramSend(revision: UInt64) {
        guard instagramSendRevision == revision, let adb = Bridge.adb, let child = process else { return }
        let target = device
        Task {
            let frames = await Bridge.run(adb, ["-s", target, "exec-out", "uiautomator", "dump", "/dev/tty"],
                                          timeout: 3, requireSuccess: true)
            guard process === child, instagramSendRevision == revision else { return }
            guard let point = InstagramComposer.sendPoint(in: frames) else {
                instagramSendRevision = nil
                status = "인스타 DM에서 전송 버튼을 확인하지 못했어요. 화면의 전송 버튼을 눌러주세요."
                return
            }
            let active = await Bridge.foregroundActivity(adb, device: target)
            guard process === child, instagramSendRevision == revision else { return }
            instagramSendRevision = nil
            guard AppProfile.instagram.isForeground(in: active) else { return }
            let failure = await Bridge.run(adb, ["-s", target, "shell", "input", "tap",
                                                String(Int(point.x)), String(Int(point.y))], timeout: 1)
            if process === child {
                status = failure.isEmpty ? "미러링 중" : "인스타 DM 전송 버튼을 누르지 못했어요."
            }
        }
    }

    func setScrollSensitivity(_ value: Double) {
        guard value.isFinite else { return }
        scrollSensitivity = min(max(value, 0.25), 3.0)
        updateScrollSettings()
    }

    func setScrollMomentum(_ enabled: Bool) {
        scrollMomentum = enabled
        updateScrollSettings()
    }

    private func updateScrollSettings() {
        guard let scrollFile else { return }
        do {
            try Data("\(scrollSensitivity) \(scrollMomentum ? 1 : 0)".utf8)
                .write(to: scrollFile, options: .atomic)
        } catch {
            status = "스크롤 설정을 적용하지 못했어요."
        }
    }

    func setOpacity(_ opacity: Double) {
        guard let opacityFile else { return }
        do {
            try Data(String(opacity).utf8).write(to: opacityFile, options: .atomic)
        } catch {
            status = "창 불투명도를 적용하지 못했어요."
        }
    }

    private func watchWakeLock() {
        wakeLockWatcher?.cancel()
        guard let wakeLockFile, let adb = Bridge.adb, let child = process else { return }
        let target = device
        wakeLockWatcher = Task {
            var last: Bool?
            while !Task.isCancelled && process === child {
                let state = await deviceLockState.read(adb: adb, device: target)
                guard !Task.isCancelled, process === child else { return }
                let locked = state == true
                if last != locked {
                    do {
                        try Data(locked ? [49] : [48]).write(to: wakeLockFile, options: .atomic)
                        last = locked
                    } catch {
                        // A missing state file leaves Space available to Android.
                        try? FileManager.default.removeItem(at: wakeLockFile)
                    }
                }
                try? await Task.sleep(for: locked ? .milliseconds(450) : .seconds(2))
            }
        }
    }

    func wakePhoneDisplay() {
        guard running, let adb = Bridge.adb, let child = process else { return }
        let target = device
        wakeRequested = true
        Task {
            _ = await Bridge.run(adb, ["-s", target, "shell", "input", "keyevent", "KEYCODE_WAKEUP"])
            guard process === child else { return }
            if ready { sendDisplayRequest(on: true) }
        }
    }

    func setPhoneDisplay(on: Bool) {
        guard ready, let adb = Bridge.adb, let child = process else { return }
        if on {
            wakePhoneDisplay()
            return
        }

        unlockTask?.cancel()
        let target = device
        unlockTask = Task {
            for _ in 0..<60 {
                guard !Task.isCancelled, process === child else { return }
                let locked = await deviceLockState.read(adb: adb, device: target, fresh: true)
                guard !Task.isCancelled, process === child else { return }
                switch locked {
                case false?:
                    hidePatternGuide()
                    waitingForUnlock = false
                    sendDisplayRequest(on: false)
                    status = "미러링 중"
                    return
                case true?:
                    waitingForUnlock = true
                    if !guideVisible { status = "폰에서 잠금을 풀면 폰 화면을 끌게요." }
                case nil:
                    waitingForUnlock = false
                    status = "폰의 잠금 상태를 확인하지 못했어요. 잠금을 푼 뒤 화면 끄기를 다시 눌러주세요."
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
            waitingForUnlock = false
            status = "잠금 해제 대기가 끝났어요. 폰 화면 끄기를 다시 누를 수 있어요."
        }
    }

    private func sendDisplayRequest(on: Bool) {
        guard let powerFile else { return }
        powerRevision += 1
        do {
            try Data("\(powerRevision) \(on ? 1 : 0)".utf8).write(to: powerFile, options: .atomic)
            displayOffRequested = !on
        } catch {
            status = "폰 화면 켜기 또는 끄기 요청을 보낼 수 없어요."
        }
    }

    func showPatternGuide() async {
        guard ready, !guideBusy, let adb = Bridge.adb, let child = process else { return }
        guideBusy = true
        defer { guideBusy = false }
        let target = device
        let locked = await deviceLockState.read(adb: adb, device: target, fresh: true)
        guard process === child else { return }
        guard locked == true else {
            status = "휴대전화가 잠겨 있을 때 패턴 가이드를 사용할 수 있어요."
            return
        }
        let measured = await PatternGuideLayout.measure(adb: adb, device: target)
        guard !Task.isCancelled, process === child else { return }
        if let measured { patternLayout = measured }
        guard writeGuide(visible: true) else { return }
        automaticGuideVisible = false
        status = "미러링 창의 점을 따라 드래그하세요."
        guideWatch?.cancel()
        guideWatch = Task {
            for _ in 0..<120 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, process === child, guideVisible else { return }
                let locked = await deviceLockState.read(adb: adb, device: target)
                guard !Task.isCancelled, process === child else { return }
                guard locked == true else {
                    hidePatternGuide()
                    if locked == false {
                        status = "미러링 중"
                    } else {
                        status = "잠금 상태를 확인하지 못해 패턴 가이드를 닫았어요."
                    }
                    return
                }
            }
            hidePatternGuide()
            status = "패턴 가이드가 닫혔어요. 필요하면 다시 열 수 있어요."
        }
    }

    func watchForPatternPrompt(enabled: Bool) {
        automaticGuideWatch?.cancel()
        guard enabled, ready, let adb = Bridge.adb, let child = process else {
            if automaticGuideVisible { hidePatternGuide() }
            return
        }
        let target = device
        automaticGuideWatch = Task {
            var isPatternPrompt: Bool?
            while !Task.isCancelled && process === child {
                let locked = await deviceLockState.read(adb: adb, device: target)
                guard !Task.isCancelled, process === child else { return }
                var visible: Bool?
                if locked == true {
                    visible = await Bridge.patternPromptVisible(adb, device: target)
                    guard !Task.isCancelled, process === child else { return }
                }
                if visible == true {
                    if isPatternPrompt == nil {
                        isPatternPrompt = await Bridge.hasPatternCredential(adb, device: target)
                        guard !Task.isCancelled, process === child else { return }
                    }
                    if isPatternPrompt == true && !guideVisible && !guideBusy && !suppressGuideUntilPromptCloses {
                        let measured = await PatternGuideLayout.measure(adb: adb, device: target)
                        guard !Task.isCancelled, process === child else { return }
                        let stillVisible = await Bridge.patternPromptVisible(adb, device: target)
                        guard !Task.isCancelled, process === child else { return }
                        if stillVisible == true && !guideVisible && !guideBusy && !suppressGuideUntilPromptCloses {
                            if let measured { patternLayout = measured }
                            if writeGuide(visible: true) {
                                automaticGuideVisible = true
                                status = "패턴 입력 화면을 감지했어요. 미러링 창에서 패턴을 그리세요."
                            }
                        }
                    }
                } else {
                    if automaticGuideVisible {
                        hidePatternGuide()
                        status = locked == true ? "휴대전화 잠금 대기 중" : "미러링 중"
                    }
                    if visible == false || locked == false {
                        isPatternPrompt = nil
                        suppressGuideUntilPromptCloses = false
                    }
                }
                try? await Task.sleep(for: locked == true ? .milliseconds(600) : .seconds(2))
            }
        }
    }

    func updatePatternGuide(center: Double?, gap: Double?, showsTrace: Bool) {
        guideCenter = center
        guideGap = gap
        guideShowsTrace = showsTrace
        if guideVisible { _ = writeGuide(visible: true) }
    }

    func hidePatternGuide(manual: Bool = false) {
        guideWatch?.cancel()
        automaticGuideVisible = false
        if manual { suppressGuideUntilPromptCloses = true }
        if guideVisible { _ = writeGuide(visible: false) }
    }

    private func writeGuide(visible: Bool) -> Bool {
        guard let guideFile else { return false }
        guideRevision += 1
        do {
            // Only persist the visual grid geometry. Pointer events remain in scrcpy's normal input path.
            let grid = patternLayout.adjusted(center: guideCenter, gap: guideGap)
            let value = "\(guideRevision) \(visible ? 1 : 0) \(grid.centerX) \(grid.centerY) \(grid.stepX) \(grid.stepY) \(guideShowsTrace ? 1 : 0)"
            try Data(value.utf8)
                .write(to: guideFile, options: .atomic)
            guideVisible = visible
            return true
        } catch {
            status = "패턴 가이드를 업데이트하지 못했어요."
            return false
        }
    }

    private func clearDisplayState() {
        if let scrollFile { try? FileManager.default.removeItem(at: scrollFile) }
        scrollFile = nil
        imagePasteWatcher?.cancel()
        imagePasteWatcher = nil
        if let imagePasteMarker { try? FileManager.default.removeItem(at: imagePasteMarker) }
        imagePasteMarker = nil
        deviceLockState = DeviceLockState()
        phoneKeyboard = nil
        wakeLockWatcher?.cancel()
        if let wakeLockFile { try? FileManager.default.removeItem(at: wakeLockFile) }
        wakeLockFile = nil
        wakeRequested = false
        if let enterReplyFile { try? FileManager.default.removeItem(at: enterReplyFile) }
        enterReplyFile = nil
        if let enterEnabledFile { try? FileManager.default.removeItem(at: enterEnabledFile) }
        enterEnabledFile = nil
        enterPending = nil
        instagramSendRevision = nil
        guideWatch?.cancel()
        automaticGuideWatch?.cancel()
        automaticGuideVisible = false
        suppressGuideUntilPromptCloses = false
        if let guideFile { try? FileManager.default.removeItem(at: guideFile) }
        guideFile = nil
        guideVisible = false
        guideBusy = false
        if let powerFile { try? FileManager.default.removeItem(at: powerFile) }
        powerFile = nil
        waitingForUnlock = false
        displayOffRequested = false
    }

    private func finishUnresponsiveEngine(_ child: Process) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard process === child, child.isRunning else { return }
            kill(child.processIdentifier, SIGKILL)
        }
    }

    func stop() {
        wakeLockWatcher?.cancel()
        fileDropTask?.cancel()
        instagramSendRevision = nil
        guideWatch?.cancel()
        automaticGuideWatch?.cancel()
        unlockTask?.cancel()
        blurTask?.cancel()
        if let child = process, child.isRunning {
            child.terminate()
            finishUnresponsiveEngine(child)
        }
    }

    func open(_ profile: AppProfile) async {
        guard ready, let adb = Bridge.adb else { return }
        let result = await Bridge.run(adb, ["-s", device] + profile.launchArguments)
        if !result.contains("Events injected: 1") { status = "\(profile.title)을 열지 못했어요." }
    }
}
