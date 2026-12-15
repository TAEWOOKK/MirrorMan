import AppKit
import SwiftUI

struct AndroidDevice: Identifiable, Sendable {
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
    case balanced, responsive, detailed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .balanced: "균형"
        case .responsive: "Wi-Fi 절약"
        case .detailed: "선명하게"
        }
    }

    var arguments: [String] {
        switch self {
        case .balanced: ["--max-size=1152", "--max-fps=60", "--video-bit-rate=3M"]
        case .responsive: ["--max-size=960", "--max-fps=45", "--video-bit-rate=2M"]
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
    static var adb: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".local/share/flip-mirror/adb").path,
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

    static func wirelessEndpoints(_ output: String) -> [String] {
        let endpoints = output.split(separator: "\n").compactMap { line -> String? in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 3, fields[1] == "_adb-tls-connect._tcp" else { return nil }
            return String(fields[2])
        }
        return Array(Set(endpoints)).sorted()
    }

    static func bonjourEndpoints() async -> [String] {
        let dns = URL(fileURLWithPath: "/usr/bin/dns-sd")
        let records = await run(dns, ["-Z", "_adb-tls-connect._tcp", "local."], timeout: 1.5)
        let services = records.split(separator: "\n").compactMap { line -> (String, Int)? in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 6, fields[0].hasSuffix("._adb-tls-connect._tcp"),
                  fields[1] == "SRV", let port = Int(fields[4]), (1...65535).contains(port),
                  fields[5].hasSuffix(".local.") else { return nil }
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
    @Published var foregroundProtection = false

    private var process: Process?
    private var device = ""
    private var isFocused = false
    private var blurTask: Task<Void, Never>?
    private var pendingOutput = Data()
    private var lastOutput = ""
    private var opacityFile: URL?
    private var powerFile: URL?
    private var wakeLockFile: URL?
    private var wakeLockWatcher: Task<Void, Never>?
    private var wakeRequested = false
    private var powerRevision = 0
    private var guideFile: URL?
    private var enterReplyFile: URL?
    private var enterPending: UInt64?
    private var kakaoEnterEnabled = false
    private var instagramEnterEnabled = false
    private var instagramSendRevision: UInt64?
    private var guideRevision = 0
    private var guideWatch: Task<Void, Never>?
    private var automaticGuideWatch: Task<Void, Never>?
    private var automaticGuideVisible = false
    private var suppressGuideUntilPromptCloses = false
    private var guideCenter = 0.60
    private var guideGap = 0.27
    private var guideShowsTrace = true
    private var initialScreenOff = false
    private var unlockTask: Task<Void, Never>?

    func refresh(report: Bool = true, preferred: String? = nil) async {
        guard let adb = Bridge.adb else {
            status = "ADB를 찾지 못했어요. Android Platform Tools를 설치하세요."
            return
        }
        let transports = Bridge.devices(await Bridge.run(adb, ["devices", "-l"]))
        let lastDevice = UserDefaults.standard.string(forKey: "lastMirrorDevice")
        let preferredTransport = preferred ?? (selected.isEmpty ? lastDevice ?? "" : selected)
        devices = await Bridge.physicalDevices(transports, adb: adb, preferred: preferredTransport)
        let services = await Bridge.run(adb, ["mdns", "services"])
        var endpoints = Bridge.wirelessEndpoints(services)
        if endpoints.isEmpty && !devices.contains(where: \.wireless) {
            endpoints = await Bridge.bonjourEndpoints()
        }
        discoveredEndpoints = endpoints.filter {
            Self.validEndpoint($0) && !transports.map(\.id).contains($0)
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
                    ? "ADB 기기를 찾지 못했어요. 폰의 무선 디버깅 첫 화면에 표시된 연결 주소를 입력하세요."
                    : "무선 디버깅이 검색됐어요. 폰에 표시된 주소와 일치하는 항목을 선택하세요.")
                : "연결할 휴대전화를 선택하세요."
        }
    }

    func repairConnection() async {
        guard let adb = Bridge.adb, !busy, !running else { return }
        busy = true
        defer { busy = false }
        let active = Bridge.devices(await Bridge.run(adb, ["devices", "-l"]))
        guard active.isEmpty else {
            await refresh()
            return
        }
        _ = await Bridge.run(adb, ["kill-server"])
        _ = await Bridge.run(adb, ["start-server"])
        await refresh()
    }

    static func validEndpoint(_ text: String) -> Bool {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let port = Int(parts[1]), (1...65535).contains(port) else { return false }
        let octets = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets.allSatisfy { UInt8($0) != nil }
    }

    func wireless(_ address: String, code: String? = nil) async {
        guard let adb = Bridge.adb, !busy, !running else { return }
        guard Self.validEndpoint(address) else {
            status = "폰에 표시된 IPv4 주소와 포트를 입력하세요."
            return
        }
        if let code, code.range(of: "^[0-9]{6}$", options: .regularExpression) == nil {
            status = "폰에 표시된 페어링 코드 6자리를 입력하세요."
            return
        }
        busy = true
        defer { busy = false }
        if let code {
            let result = await Bridge.run(adb, ["pair", address], input: code + "\n")
            status = result.contains("Successfully paired")
                ? "페어링 완료. 무선 디버깅 첫 화면의 주소로 연결하세요."
                : "페어링에 실패했어요. 코드 화면을 열어둔 상태에서 다시 시도하세요."
        } else {
            let result = await Bridge.run(adb, ["connect", address])
            await refresh(report: false, preferred: address)
            if devices.contains(where: { $0.id == address }) {
                selected = address
                status = "Wi-Fi 연결 완료. 미러링을 시작할 수 있어요."
            } else {
                let reason = result.lowercased()
                if reason.contains("authenticate") || reason.contains("unauthorized") {
                    status = "이 맥과 폰을 먼저 페어링하세요."
                } else if reason.contains("refused") {
                    status = "폰이 이 포트에서 응답하지 않아요. 무선 디버깅 첫 화면의 현재 포트를 확인하세요."
                } else if reason.contains("timed out") || reason.contains("no route") {
                    status = "폰에 도달하지 못했어요. 같은 Wi-Fi인지, 기기끼리 통신할 수 있는지 확인하세요."
                } else {
                    status = "Wi-Fi 연결 실패. 폰의 무선 디버깅과 현재 연결 주소를 확인하세요."
                }
            }
        }
    }

    func start(width: Int, placement: String, opacity: Double, screenOff: Bool,
               top: Bool, mouseBack: Bool, command: Bool, hangul: Bool, escape: Bool,
               bluetooth: String, quality: VideoQuality, audio: Bool, kakaoEnter: Bool,
               instagramEnter: Bool, wakeKey: PhoneWakeKey) async {
        guard !running, !busy, let adb = Bridge.adb, !selected.isEmpty else { return }
        busy = true
        defer { busy = false }
        let target = selected
        let bt = bluetooth.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !bt.isEmpty {
            let info = await Bridge.run(URL(fileURLWithPath: "/usr/sbin/system_profiler"), ["SPBluetoothDataType"])
            guard bt.range(of: "^([0-9A-F]{2}:){5}[0-9A-F]{2}$", options: .regularExpression) != nil,
                  let connected = info.components(separatedBy: "\n      Connected:\n").dropFirst().first,
                  connected.components(separatedBy: "\n      Not Connected:").first?
                    .split(separator: "\n").contains(where: {
                        $0.trimmingCharacters(in: .whitespaces).uppercased() == "ADDRESS: \(bt)"
                    }) == true else {
                status = "등록한 블루투스 기기가 연결되어 있는지 확인하세요."
                return
            }
        }
        guard devices.contains(where: { $0.id == target }),
              await Bridge.run(adb, ["-s", target, "get-state"]) == "device" else {
            status = "선택한 휴대전화가 연결되어 있지 않아요."
            return
        }
        let serial = await Bridge.run(adb, ["-s", target, "shell", "getprop", "ro.serialno"])
        guard let engine = Bundle.main.url(forResource: "scrcpy", withExtension: nil, subdirectory: "Engine") else {
            status = "미러링 엔진을 찾을 수 없어요."
            return
        }
        var args = ["--serial=\(target)", "--window-title=Sideflip · Android",
                    "--window-width=\(width)", "--keyboard=uhid", "--shortcut-mod=ralt"]
        if placement == "bottom", let screen = NSScreen.screens.first {
            let usable = screen.visibleFrame
            let size = await Bridge.run(adb, ["-s", target, "shell", "wm", "size"])
            let pair = size.split(whereSeparator: \.isWhitespace).last?.split(separator: "x").compactMap { Double($0) }
            let aspect = pair.flatMap { $0.count == 2 && $0[0] > 0 ? $0[1] / $0[0] : nil } ?? 2.33
            let safeWidth = min(width, max(100, Int((usable.height - 65) / aspect)))
            args[2] = "--window-width=\(safeWidth)"
            let y = max(screen.frame.maxY - usable.maxY + 32,
                        screen.frame.maxY - usable.minY - Double(safeWidth) * aspect - 50)
            args += ["--window-x=\(Int(usable.minX) + 12)", "--window-y=\(Int(y))"]
        }
        args += quality.arguments
        if !audio { args.append("--no-audio") }
        initialScreenOff = screenOff
        if screenOff { args.append("--no-power-on") }
        if top { args.append("--always-on-top") }
        if mouseBack { args.append("--mouse-bind=bhbn:++++") }

        let child = Process()
        let pipe = Pipe()
        child.executableURL = engine
        child.arguments = args
        child.standardOutput = pipe
        child.standardError = pipe
        var env = ProcessInfo.processInfo.environment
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
        kakaoEnterEnabled = kakaoEnter
        instagramEnterEnabled = instagramEnter
        let enterFile = kakaoEnter || instagramEnter ? opacityFile.appendingPathExtension("enter") : nil
        enterReplyFile = enterFile
        env["SIDEFLIP_ENTER_FILE"] = enterFile?.path
        env["SIDEFLIP_GUIDE_FILE"] = guideFile.path
        env["SIDEFLIP_POWER_FILE"] = powerFile.path
        env["SIDEFLIP_OPACITY_FILE"] = opacityFile.path
        env["SIDEFLIP_OPACITY"] = String(opacity)
        env["SIDEFLIP_COMMAND"] = command ? "1" : nil
        env["SIDEFLIP_HANGUL"] = hangul ? "1" : nil
        env["SIDEFLIP_ESCAPE"] = escape ? "1" : nil
        child.environment = env
        pendingOutput.removeAll()
        lastOutput = ""
        device = target
        isFocused = false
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
            UserDefaults.standard.set(target, forKey: "lastMirrorDevice")
            if serial.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil {
                UserDefaults.standard.set(serial, forKey: "lastMirrorSerial")
            }
            running = true
            watchWakeLock()
            status = "미러링 화면을 여는 중…"
            Task {
                for await chunk in stream where process === child { consume(chunk) }
                child.waitUntilExit()
                guard process === child else { return }
                blurTask?.cancel()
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
                if initialScreenOff && !wakeRequested { setPhoneDisplay(on: false) }
            case "SIDEFLIP_WAKE":
                wakePhoneDisplay()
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
            case "SIDEFLIP_FOCUS":
                isFocused = true
                blurTask?.cancel()
            case "SIDEFLIP_BLUR":
                instagramSendRevision = nil
                guard isFocused && foregroundProtection else { continue }
                isFocused = false
                blurTask?.cancel()
                blurTask = Task {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard !Task.isCancelled, let adb = Bridge.adb else { return }
                    let target = device
                    let active = await Bridge.run(adb, ["-s", target, "shell", "dumpsys", "activity", "activities"])
                    guard !Task.isCancelled, running, !isFocused, foregroundProtection,
                          AppProfile.kakaoTalk.isForeground(in: active) else { return }
                    _ = await Bridge.run(adb, ["-s", target, "shell", "input", "keyevent", "KEYCODE_HOME"])
                }
            default:
                if line.contains("ERROR") || line.contains("dyld") || line.contains("Library not loaded") {
                    lastOutput = String(line.prefix(260))
                }
            }
        }
    }

    private func resolveAppEnter(revision: UInt64) {
        guard let adb = Bridge.adb, let child = process, let file = enterReplyFile else { return }
        let target = device
        enterPending = revision
        instagramSendRevision = instagramEnterEnabled ? revision : nil
        Task {
            let active = await Bridge.run(adb, ["-s", target, "shell", "dumpsys", "activity", "activities"],
                                          timeout: 0.4, requireSuccess: true)
            guard process === child, enterReplyFile == file, enterPending == revision else { return }
            let disposition: Int
            if instagramSendRevision == revision && AppProfile.instagram.isForeground(in: active) {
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
            let active = await Bridge.run(adb, ["-s", target, "shell", "dumpsys", "activity", "activities"],
                                          timeout: 0.4, requireSuccess: true)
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
                let output = await Bridge.run(adb, ["-s", target, "shell", "dumpsys", "trust"],
                                              timeout: 2, requireSuccess: true)
                guard !Task.isCancelled, process === child else { return }
                let locked = Bridge.lockedUser(output) == true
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
                let output = await Bridge.run(adb, ["-s", target, "shell", "dumpsys", "trust"], timeout: 3)
                guard !Task.isCancelled, process === child else { return }
                switch Bridge.lockedUser(output) {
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

    func showPatternGuide(center: Double, gap: Double) async {
        guard ready, !guideBusy, let adb = Bridge.adb, let child = process else { return }
        guideBusy = true
        defer { guideBusy = false }
        let target = device
        let output = await Bridge.run(adb, ["-s", target, "shell", "dumpsys", "trust"], timeout: 3)
        guard process === child else { return }
        guard Bridge.lockedUser(output) == true else {
            status = "휴대전화가 잠겨 있을 때 패턴 가이드를 사용할 수 있어요."
            return
        }
        guard writeGuide(visible: true, center: center, gap: gap) else { return }
        automaticGuideVisible = false
        status = "미러링 창의 점을 따라 드래그하세요."
        guideWatch?.cancel()
        guideWatch = Task {
            for _ in 0..<120 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, process === child, guideVisible else { return }
                let output = await Bridge.run(adb, ["-s", target, "shell", "dumpsys", "trust"], timeout: 3)
                guard !Task.isCancelled, process === child else { return }
                guard Bridge.lockedUser(output) == true else {
                    hidePatternGuide()
                    if Bridge.lockedUser(output) == false {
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
            while !Task.isCancelled && process === child {
                let lock = await Bridge.run(adb, ["-s", target, "shell", "dumpsys", "trust"], timeout: 3)
                guard !Task.isCancelled, process === child else { return }
                let locked = Bridge.lockedUser(lock)
                var visible: Bool?
                if locked == true {
                    let prompt = await Bridge.run(adb, [
                        "-s", target, "shell", "dumpsys", "activity", "service",
                        "com.android.systemui/.SystemUIService", "KeyguardSecUpdateMonitorImpl"
                    ], timeout: 3)
                    guard !Task.isCancelled, process === child else { return }
                    visible = Bridge.credentialPromptVisible(prompt)
                }
                if visible == true {
                    if !guideVisible && !suppressGuideUntilPromptCloses
                        && writeGuide(visible: true, center: guideCenter, gap: guideGap) {
                        automaticGuideVisible = true
                        status = "패턴 입력 화면을 감지했어요. 미러링 창에서 패턴을 그리세요."
                    }
                } else {
                    if automaticGuideVisible {
                        hidePatternGuide()
                        status = locked == true ? "휴대전화 잠금 대기 중" : "미러링 중"
                    }
                    if visible == false || locked == false { suppressGuideUntilPromptCloses = false }
                }
                try? await Task.sleep(for: locked == true ? .milliseconds(600) : .seconds(2))
            }
        }
    }

    func updatePatternGuide(center: Double, gap: Double, showsTrace: Bool) {
        guideCenter = center
        guideGap = gap
        guideShowsTrace = showsTrace
        if guideVisible { _ = writeGuide(visible: true, center: center, gap: gap) }
    }

    func hidePatternGuide(manual: Bool = false) {
        guideWatch?.cancel()
        automaticGuideVisible = false
        if manual { suppressGuideUntilPromptCloses = true }
        if guideVisible { _ = writeGuide(visible: false, center: 0.60, gap: 0.27) }
    }

    private func writeGuide(visible: Bool, center: Double, gap: Double) -> Bool {
        guard let guideFile else { return false }
        guideRevision += 1
        do {
            // Only persist the visual grid geometry. Pointer events remain in scrcpy's normal input path.
            try Data("\(guideRevision) \(visible ? 1 : 0) \(center) \(gap) \(guideShowsTrace ? 1 : 0)".utf8)
                .write(to: guideFile, options: .atomic)
            guideVisible = visible
            return true
        } catch {
            status = "패턴 가이드를 업데이트하지 못했어요."
            return false
        }
    }

    private func clearDisplayState() {
        wakeLockWatcher?.cancel()
        if let wakeLockFile { try? FileManager.default.removeItem(at: wakeLockFile) }
        wakeLockFile = nil
        wakeRequested = false
        if let enterReplyFile { try? FileManager.default.removeItem(at: enterReplyFile) }
        enterReplyFile = nil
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

    func stop() {
        wakeLockWatcher?.cancel()
        instagramSendRevision = nil
        guideWatch?.cancel()
        automaticGuideWatch?.cancel()
        unlockTask?.cancel()
        blurTask?.cancel()
        process?.terminate()
    }

    func open(_ profile: AppProfile) async {
        guard ready, let adb = Bridge.adb else { return }
        let result = await Bridge.run(adb, ["-s", device] + profile.launchArguments)
        if !result.contains("Events injected: 1") { status = "\(profile.title)을 열지 못했어요." }
    }
}
