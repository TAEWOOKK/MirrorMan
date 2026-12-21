import SwiftUI

#if !SIDEFLIP_DOCS
@main
struct MirrorManApp: App {
    @StateObject private var mirror = MirrorSession()
    @StateObject private var updates = MirrorManUpdates()

    var body: some Scene {
        Window("MirrorMan", id: "main") {
            Dashboard(mirror: mirror)
                .alert(item: $updates.notice, content: updateAlert)
                .task { await checkForUpdates() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    mirror.stop()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { event in
                    if let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                        mirror.macAppDidActivate(app)
                    }
                }
        }
        .defaultSize(width: 760, height: 620)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("업데이트 확인…") {
                    Task { updates.notice = await updates.check(manual: true) }
                }
                .disabled(updates.checking || updates.notice != nil)
            }
        }
    }

    private func checkForUpdates() async {
        while !Task.isCancelled {
            _ = await updates.check()
            while !Task.isCancelled, updates.pending != nil {
                if NSApp.isActive, let window = NSApp.keyWindow,
                   window.attachedSheet == nil, !mirror.running, !mirror.busy, updates.notice == nil {
                    updates.notice = updates.takePendingNotice()
                } else {
                    try? await Task.sleep(for: .seconds(3))
                }
            }
            try? await Task.sleep(for: .seconds(6 * 60 * 60))
        }
    }

    private func updateAlert(_ notice: MirrorManUpdates.Notice) -> Alert {
        switch notice {
        case .available(let release):
            return Alert(
                title: Text("MirrorMan \(release.tagName) 업데이트"),
                message: Text("새 DMG를 받아 응용 프로그램 폴더의 MirrorMan을 교체하세요."),
                primaryButton: .default(Text("DMG 다운로드")) { NSWorkspace.shared.open(release.downloadURL) },
                secondaryButton: .cancel(Text("나중에"))
            )
        case .upToDate:
            return Alert(title: Text("최신 버전을 사용 중이에요"))
        case .unavailable:
            return Alert(title: Text("업데이트를 확인할 수 없어요"),
                         message: Text("인터넷 연결을 확인한 뒤 다시 시도하세요."))
        }
    }
}

#endif

enum PairingMode: Hashable {
    case qr
    case code
}

final class ConnectionForm: ObservableObject {
    @Published var tab: String

    init(tab: String = "connection") {
        self.tab = tab
        #if SIDEFLIP_DOCS
        if tab == "pairing" { pairingMode = .code }
        #endif
    }
    @Published var pairAddress = ""
    @Published var code = ""
    @Published var showUnlockHelp = false
    @Published var showSetupGuide = false
    @Published var setupConnection = SetupGuide.Connection.wifi
    @Published var openPairingAfterGuide = false
    @Published var showPairing = false
    @Published var pairingError: String?
    @Published var pairingMode: PairingMode = .qr
    @Published var qrOffer = WiFiPairingOffer()
    @Published var showPairAddress = false
    @Published var pairingImage: NSImage?
    @Published var platform = "android"
    @Published var iPhoneStatus = "Apple의 iPhone 미러링에서 연결을 이어갑니다."
}

struct Dashboard: View {
    @ObservedObject var mirror: MirrorSession
    @StateObject private var form: ConnectionForm
    @FocusState private var codeEntryFocused: Bool
    @AppStorage("videoQuality") private var quality = VideoQuality.automatic
    @AppStorage("hasSeenSetupGuide") private var hasSeenSetupGuide = false
    @AppStorage("mirrorAudio") private var audio = true
    @AppStorage("width") private var width = 328.0
    @AppStorage("placement") private var placement = "bottom"
    @AppStorage("autoPatternGuide") private var autoPatternGuide = true
    @AppStorage("patternShowsTrace") private var patternShowsTrace = true
    @AppStorage("patternCenter") private var patternCenter: Double?
    @AppStorage("patternGap") private var patternGap: Double?
    @AppStorage("opacity") private var opacity = 1.0
    @AppStorage("screenOff") private var screenOff = true
    @AppStorage("phoneWakeKey") private var wakeKey = PhoneWakeKey.space
    @AppStorage("top") private var top = false
    @AppStorage("rightClickLongPress") private var rightClickLongPress = true
    @AppStorage("scrollSensitivity") private var scrollSensitivity = 1.0
    @AppStorage("scrollMomentum") private var scrollMomentum = false
    @AppStorage("mouseBack") private var mouseBack = true
    @AppStorage("mouseForward") private var mouseForward = true
    @AppStorage("command") private var command = true
    @AppStorage("hangul") private var hangul = true
    @AppStorage("stableTyping") private var stableTyping = true
    @AppStorage("escape") private var escape = true
    @AppStorage("instagramEnter") private var instagramEnter = false
    @AppStorage("kakaoEnter") private var kakaoEnter = false
    @AppStorage("hidePhoneKeyboard") private var hidePhoneKeyboard = true
    @AppStorage("kakaoFileDrop") private var kakaoFileDrop = true
    @AppStorage("kakaoAway") private var kakaoAway = false
    private let accent = Color(nsColor: MirrorManBrand.action)

    init(mirror: MirrorSession, initialTab: String = "connection") {
        self.mirror = mirror
        _form = StateObject(wrappedValue: ConnectionForm(tab: initialTab))
    }

    var body: some View {
        settingsContent
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(minWidth: 550, minHeight: 430)
        .tint(accent)
        .sheet(isPresented: $form.showSetupGuide, onDismiss: {
            if form.openPairingAfterGuide {
                form.openPairingAfterGuide = false
                form.showPairing = true
            }
        }) {
            SetupGuide(connection: $form.setupConnection) { isIPhone, showWiFi in
                form.tab = "connection"
                form.platform = isIPhone ? "iphone" : "android"
                form.openPairingAfterGuide = showWiFi && !mirror.running
            }
        }
        .sheet(isPresented: $form.showPairing, onDismiss: {
            form.pairAddress = ""
            form.code = ""
            form.pairingError = nil
            form.showPairAddress = false
            form.pairingMode = .qr
            form.qrOffer = WiFiPairingOffer()
            form.pairingImage = nil
        }) {
            pairingSheet
        }
        .task {
            mirror.setScrollSensitivity(scrollSensitivity)
            mirror.setScrollMomentum(scrollMomentum)
            mirror.foregroundProtection = kakaoAway
            mirror.setPhoneKeyboardHidden(hidePhoneKeyboard)
            mirror.openKakaoOnFileDrop = kakaoFileDrop
            updateAppEnter()
            #if !SIDEFLIP_DOCS
            if !hasSeenSetupGuide {
                hasSeenSetupGuide = true
                if UserDefaults.standard.string(forKey: "lastMirrorDevice") == nil {
                    form.showSetupGuide = true
                }
            }
            await mirror.refresh()
            await mirror.watchDevices()
            #endif
        }
        .onChange(of: mirror.ready) { _, _ in
            updateGuide()
            mirror.watchForPatternPrompt(enabled: autoPatternGuide)
        }
        .onChange(of: autoPatternGuide) { _, enabled in mirror.watchForPatternPrompt(enabled: enabled) }
        .onChange(of: patternShowsTrace) { _, _ in updateGuide() }
        .onChange(of: patternCenter) { _, _ in updateGuide() }
        .onChange(of: patternGap) { _, _ in updateGuide() }
        .onChange(of: opacity) { _, value in mirror.setOpacity(value) }
        .onChange(of: scrollSensitivity) { _, value in mirror.setScrollSensitivity(value) }
        .onChange(of: scrollMomentum) { _, value in mirror.setScrollMomentum(value) }
        .onChange(of: kakaoAway) { _, value in mirror.foregroundProtection = value }
        .onChange(of: hidePhoneKeyboard) { _, value in mirror.setPhoneKeyboardHidden(value) }
        .onChange(of: kakaoFileDrop) { _, value in mirror.openKakaoOnFileDrop = value }
        .onChange(of: kakaoEnter) { _, _ in updateAppEnter() }
        .onChange(of: instagramEnter) { _, _ in updateAppEnter() }
    }

    private func updateAppEnter() {
        mirror.setAppEnter(kakao: kakaoEnter, instagram: instagramEnter)
    }

    @ViewBuilder
    private var settingsContent: some View {
        #if SIDEFLIP_DOCS
        // Inactive offscreen macOS tab bars cannot be rasterized reliably.
        // Render the real settings pane with its title for the README.
        VStack(alignment: .leading, spacing: 4) {
            switch form.tab {
            case "connection":
                connectionTab
            case "pairing":
                pairingSheet
            case "apps":
                appSettings
            case "keys":
                Label("키보드와 마우스", systemImage: "keyboard")
                    .font(.headline)
                    .padding(.horizontal, 8).padding(.top, 4)
                keys
            default:
                Label("미러링 창", systemImage: "macwindow")
                    .font(.headline)
                    .padding(.horizontal, 8).padding(.top, 4)
                display
            }
        }
        #else
        TabView(selection: $form.tab) {
            connectionTab.tabItem { Label("연결", systemImage: "link") }.tag("connection")
            display.tabItem { Label("미러링 창", systemImage: "macwindow") }.tag("display")
            keys.tabItem { Label("키보드와 마우스", systemImage: "keyboard") }.tag("keys")
            appSettings.tabItem { Label("앱별 설정", systemImage: "square.grid.2x2") }.tag("apps")
        }
        #endif
    }

    private var connectionTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("휴대전화 종류", selection: $form.platform) {
                    Text("Android").tag("android")
                    Text("iPhone").tag("iphone")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 208)
                .disabled(mirror.running || mirror.busy)

                Spacer(minLength: 0)
                Button {
                    form.setupConnection = form.platform == "iphone" ? .iphone : .wifi
                    form.showSetupGuide = true
                } label: {
                    Label("연결 도움말", systemImage: "questionmark.circle")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)

            if form.platform == "iphone" {
                iPhoneConnection
            } else {
                connection
            }
            statusBar(iPhone: form.platform == "iphone")
        }
    }

    private func statusBar(iPhone: Bool = false) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                if !iPhone && (mirror.busy || (mirror.running && !mirror.ready)) {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: !iPhone && mirror.ready ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Text(iPhone ? form.iPhoneStatus : mirror.status)
                    .font(.callout)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }

    private var iPhoneConnection: some View {
        Form {
            Section("iPhone 연결 준비") {
                Label("iPhone과 Mac을 같은 Apple 계정에 로그인하세요.", systemImage: "person.crop.circle")
                Label("두 기기 모두 Wi-Fi와 Bluetooth를 켜세요.", systemImage: "wifi")
                Label("iPhone을 잠근 상태로 Mac 가까이에 두세요.", systemImage: "lock.iphone")
                HStack {
                    Spacer()
                    Button("iPhone 미러링 열기", action: openIPhoneMirroring)
                        .buttonStyle(.borderedProminent)
                }
            }
            Section("잠금 및 인증") {
                Text("처음 연결할 때 macOS에서 요청하면 iPhone에서 직접 암호를 입력하세요. 연결된 뒤에는 iPhone이 잠긴 상태로 유지돼요.")
                Text("이 연결의 창 설정, 키보드 조작 및 인증은 Apple의 iPhone 미러링에서 관리합니다.")
                    .foregroundStyle(.secondary)
                Link("Apple의 iPhone 미러링 도움말", destination: URL(string: "https://support.apple.com/ko-kr/120421")!)
            }
        }
        .formStyle(.grouped)
    }

    private func openIPhoneMirroring() {
        guard let application = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.apple.ScreenContinuity"
        ) else {
            form.iPhoneStatus = "이 Mac에서 iPhone 미러링 앱을 찾을 수 없어요. macOS Sequoia 이상이 필요합니다."
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        form.iPhoneStatus = "iPhone 미러링을 여는 중…"
        Task { @MainActor in
            do {
                _ = try await NSWorkspace.shared.openApplication(at: application, configuration: config)
                form.iPhoneStatus = "Apple의 iPhone 미러링에서 연결을 이어가세요."
            } catch {
                form.iPhoneStatus = "iPhone 미러링을 열지 못했어요. 응용 프로그램 폴더에서 열어보세요."
            }
        }
    }

    private var unlockHelp: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("잠금 입력 도움").font(.headline)
            Text("폰에서 패턴 입력 화면을 열면 가이드가 점 위치와 간격을 폰 화면에 맞춰요. 창에서 마우스를 누른 채 패턴을 그리면 입력이 Android로 전달돼요.")
                .fixedSize(horizontal: false, vertical: true)
            Toggle("패턴 입력 화면에서 자동으로 표시", isOn: $autoPatternGuide)
            Text("기본으로 켜져 있어요. 지원되는 갤럭시에서 잠금 화면을 위로 밀어 패턴 입력창을 열면 점 가이드가 나타나요. 자동으로 뜨지 않으면 아래 버튼으로 여세요.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if mirror.guideVisible {
                Button("패턴 가이드 닫기") { mirror.hidePatternGuide(manual: true) }
            } else {
                Button("패턴 가이드 표시") {
                    Task {
                        await mirror.showPatternGuide()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(mirror.guideBusy)
            }
            Toggle("패턴 선 표시", isOn: $patternShowsTrace)
            Text("드래그하는 동안만 연결선을 보여줘요.")
                .font(.callout).foregroundStyle(.secondary)
            Slider(value: Binding(get: { patternCenter ?? mirror.patternLayout.centerY },
                                  set: { patternCenter = $0 }), in: 0.10...0.90) { Text("점 위치 (위·아래)") }
            Slider(value: Binding(get: { patternGap ?? mirror.patternLayout.stepX },
                                  set: { patternGap = $0 }), in: 0.05...0.40) { Text("점 간격") }
            Button("폰 화면에 맞추기") {
                patternCenter = nil
                patternGap = nil
            }
            Divider()
            Text("PIN이나 비밀번호는 폰에서 입력 화면을 열고, 미러링 창에 포커스를 둔 상태에서 키보드로 입력하세요. 기기에서 키보드 입력을 허용할 때 사용할 수 있어요.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 380)
    }

    private func updateGuide() {
        mirror.updatePatternGuide(center: patternCenter, gap: patternGap, showsTrace: patternShowsTrace)
    }

    private var connection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: "iphone")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(accent)
                            .frame(width: 40, height: 40)
                            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(connectionTitle).font(.headline)
                            hint(connectionDetail)
                        }
                        Spacer(minLength: 8)
                        if !mirror.running {
                            Button {
                                form.showPairing = true
                            } label: {
                                Label("기기 추가", systemImage: "plus")
                            }
                            .buttonStyle(.bordered)
                            .disabled(mirror.busy)
                        }
                    }

                    if mirror.devices.count > 1 || (mirror.devices.count == 1 && !hasSelectedDevice) {
                        Picker("휴대전화", selection: $mirror.selected) {
                            Text("기기 선택").tag("")
                            ForEach(mirror.devices) { item in
                                Text(item.modelName).tag(item.id)
                            }
                        }
                        .disabled(mirror.running || mirror.busy)
                    }

                    Divider()
                    connectionActions
                }
                .padding(18)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.62))
                        .allowsHitTesting(false)
                }

                if mirror.waitingForUnlock {
                    Label("휴대전화에서 잠금을 풀거나 ‘잠금 입력 도움’을 열어보세요.", systemImage: "lock")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
    }

    private var connectionTitle: String {
        if let phone = mirror.devices.first(where: { $0.id == mirror.selected }) {
            return phone.modelName
        }
        if mirror.devices.isEmpty && quickAddress != nil { return "Wi-Fi 기기를 찾았어요" }
        return "휴대전화 연결"
    }

    private var connectionDetail: String {
        if mirror.ready { return "미러링 중" }
        if mirror.running { return "미러링을 시작하는 중…" }
        if let phone = mirror.devices.first(where: { $0.id == mirror.selected }) {
            return phone.wireless ? "Wi-Fi 연결됨" : "USB 연결됨"
        }
        if !mirror.devices.isEmpty { return "미러링할 기기를 선택하세요." }
        if quickAddress != nil { return "이미 페어링했다면 바로 미러링을 시작할 수 있어요." }
        return "USB로 연결하거나 기기를 추가해 Wi-Fi로 연결하세요."
    }

    private var connectionActions: some View {
        HStack(spacing: 8) {
            if mirror.running {
                if mirror.ready {
                    Button("잠금 입력 도움") { form.showUnlockHelp.toggle() }
                        .popover(isPresented: $form.showUnlockHelp) { unlockHelp }
                    Button(mirror.displayOffRequested || mirror.waitingForUnlock ? "폰 화면 켜기" : "폰 화면 끄기") {
                        mirror.setPhoneDisplay(on: mirror.displayOffRequested || mirror.waitingForUnlock)
                    }
                } else {
                    Button("폰 화면 켜기", action: mirror.wakePhoneDisplay)
                }
                Spacer(minLength: 8)
                Button("미러링 종료", role: .destructive, action: mirror.stop)
            } else {
                Button {
                    Task { await mirror.refresh() }
                } label: {
                    Label("기기 새로고침", systemImage: "arrow.clockwise")
                }
                .disabled(mirror.busy)
                Spacer(minLength: 8)
                Button("미러링 시작", action: start)
                    .buttonStyle(.borderedProminent)
                    .disabled(mirror.busy || (!hasSelectedDevice && quickAddress == nil))
            }
        }
        .buttonStyle(.bordered)
    }

    private var pairingSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Wi-Fi로 기기 추가").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            Picker("페어링 방식", selection: $form.pairingMode) {
                Text("QR 코드").tag(PairingMode.qr)
                Text("6자리 코드").tag(PairingMode.code)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(mirror.busy)
            .onChange(of: form.pairingMode) { _, _ in
                form.pairingError = nil
            }

            if form.pairingMode == .qr {
                qrPairingContent
            } else {
                codePairingContent
            }

            if let error = form.pairingError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                if mirror.busy {
                    ProgressView().controlSize(.small)
                    hint("휴대전화와 페어링하는 중…")
                }
                Spacer()
                Button("취소") { form.showPairing = false }
                    .keyboardShortcut(.cancelAction)
                    .disabled(mirror.busy)
                if form.pairingMode == .code {
                    Button("페어링", action: pairWithPhone)
                        .buttonStyle(.borderedProminent)
                        .disabled(!canPair)
                }
            }
        }
        .padding(24)
        .frame(width: 445)
        .interactiveDismissDisabled(mirror.busy)
        .task(id: form.pairingMode == .qr ? form.qrOffer : nil) {
            guard form.pairingMode == .qr else { return }
            let offer = form.qrOffer
            form.pairingImage = offer.makeImage()
            guard form.pairingImage != nil else {
                form.pairingError = "QR 코드를 만들지 못했어요. 6자리 코드로 연결할 수 있어요."
                return
            }
            guard let paired = await mirror.waitForQRPairing(offer), !Task.isCancelled else { return }
            if paired { form.showPairing = false }
            else { form.pairingError = mirror.status }
        }
    }

    private var qrPairingContent: some View {
        VStack(spacing: 12) {
            Text("휴대전화의 무선 디버깅에서 ‘QR 코드로 기기 페어링’을 열고 스캔하세요.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let image = form.pairingImage {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 174, height: 174)
                    .padding(14)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Android 무선 디버깅 페어링 QR 코드")
            }
            if form.pairingError == nil && !mirror.busy {
                hint("스캔을 기다리는 중")
            } else if form.pairingError != nil {
                Button("새 QR 코드") {
                    form.pairingError = nil
                    form.qrOffer = WiFiPairingOffer()
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var codePairingContent: some View {
        VStack(spacing: 14) {
            Text("휴대전화의 무선 디버깅에서 ‘페어링 코드로 기기 페어링’을 열고 아래에 코드를 입력하세요.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 7) {
                Text("6자리 코드")
                    .font(.callout.weight(.semibold))
                    .accessibilityHidden(true)
                pairingCodeField
            }

            if form.showPairAddress {
                VStack(alignment: .leading, spacing: 5) {
                    Text("페어링 주소")
                        .font(.callout.weight(.medium))
                        .accessibilityHidden(true)
                    TextField("페어링 주소", text: $form.pairAddress, prompt: Text("192.168.0.10:37001"))
                        .accessibilityLabel("페어링 주소")
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                }
                .frame(maxWidth: 300)
            } else {
                Button("주소 직접 입력") { form.showPairAddress = true }
                    .buttonStyle(.link)
                    .font(.callout)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .controlSize(.large)
        .onSubmit(pairWithPhone)
        .disabled(mirror.busy)
    }

    private var pairingCodeField: some View {
        let digits = Array(form.code)
        return HStack(spacing: 7) {
            ForEach(0..<6) { index in
                let filled = index < digits.count
                let next = codeEntryFocused && index == digits.count
                Text(filled ? String(digits[index]) : "·")
                    .font(.system(size: 24, weight: .semibold, design: .monospaced))
                    .foregroundStyle(filled ? Color.primary : Color.secondary.opacity(0.7))
                    .frame(width: 42, height: 48)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(next ? accent : Color(nsColor: .separatorColor), lineWidth: next ? 2 : 1)
                    }
            }
        }
        .accessibilityHidden(true)
        .overlay {
            TextField("6자리 코드", text: $form.code)
                .labelsHidden()
                .textFieldStyle(.plain)
                .accessibilityLabel("6자리 코드")
                .focused($codeEntryFocused)
                .foregroundStyle(.clear)
                .opacity(0.02)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { codeEntryFocused = true }
                .onAppear { codeEntryFocused = true }
                .onChange(of: form.code) { _, value in
                    let digits = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6))
                    if value != digits { form.code = digits }
                }
        }
    }

    private var canPair: Bool {
        let address = form.pairAddress.trimmingCharacters(in: .whitespaces)
        return !mirror.busy && form.code.count == 6
            && (!form.showPairAddress || MirrorSession.validEndpoint(address))
    }

    private func pairWithPhone() {
        guard canPair else { return }
        let address = form.showPairAddress ? form.pairAddress.trimmingCharacters(in: .whitespaces) : ""
        let code = form.code
        form.pairingError = nil
        Task {
            if await mirror.pairWireless(address, code: code) {
                form.showPairing = false
            } else {
                form.pairingError = mirror.status
            }
        }
    }

    private var display: some View {
        Form {
            Section("시작할 때") {
                Slider(value: $width, in: 200...600, step: 1) { Text("기본 너비 · \(Int(width)) pt") }
                Picker("시작 위치", selection: $placement) {
                    Text("왼쪽 아래").tag("bottom")
                    Text("자동").tag("auto")
                }
                hint("미러링 창 위쪽 가운데의 손잡이를 드래그해 창을 옮길 수 있어요. 양옆의 − / + 버튼으로 휴대전화 음량을 조절할 수 있어요.")
                Slider(value: $opacity, in: 0.35...1, step: 0.05) {
                    Text("불투명도 · \(Int((opacity * 100).rounded()))%")
                }
                Toggle("항상 위에 표시", isOn: $top)
                Toggle("미러링 시작 시 폰 화면도 켜기", isOn: Binding(
                    get: { !screenOff }, set: { screenOff = !$0 }
                ))
                Picker("폰 화면 켜기 키", selection: $wakeKey) {
                    ForEach(PhoneWakeKey.allCases) { key in
                        Text(key.title).tag(key)
                    }
                }
                hint("이 옵션을 끄면 미러링을 종료하거나 다시 시작할 때 꺼진 폰 화면을 그대로 둬요. 잠금 해제가 필요하면 ‘폰 화면 켜기’를 누르세요.")
                hint("불투명도는 즉시, 시작 설정과 화면 켜기 키는 다음 미러링부터 적용돼요.")
            }
            Section("전송 성능") {
                Picker("영상 품질", selection: $quality) {
                    ForEach(VideoQuality.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                Toggle("휴대전화 소리를 Mac에서 재생", isOn: $audio)
                hint("끄면 휴대전화나 휴대전화에 연결된 이어폰에서 재생돼요. Android 13 이상에서는 켜도 휴대전화의 오디오 출력이 유지돼요.")
                hint("자동은 Wi-Fi에서 실시간(최대 60fps), USB에서 균형을 사용해요. 무선 연결이 불안정하면 Wi-Fi 절약을 선택하세요. 영상 품질과 소리는 다음 미러링부터 적용돼요.")
            }
        }.formStyle(.grouped)
    }

    private var keys: some View {
        Form {
            Section("미러링 창에서만 적용") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("스크롤 감도")
                        Spacer()
                        Text(scrollSensitivity.formatted(.number.precision(.fractionLength(2))) + "배")
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: $scrollSensitivity, in: 0.25...3.0, step: 0.05) { Text("스크롤 감도") }
                        .labelsHidden()
                    hint("휠과 트랙패드 이동량을 조절해요. 미러링 중 바로 적용돼요.")
                }
                Toggle("마우스 휠 관성 보정", isOn: $scrollMomentum)
                hint("휠을 멈춘 뒤 짧게 이어 움직여요. 트랙패드나 지도에서 과하게 움직이면 꺼주세요.")
                Toggle("마우스 옆 버튼으로 뒤로 가기", isOn: $mouseBack)
                Toggle("마우스 옆 버튼으로 앞으로 가기", isOn: $mouseForward)
                hint("앞으로 가기는 방문 기록과 앞으로 가기를 지원하는 앱에서 동작해요.")
                Toggle("우클릭으로 길게 누르기", isOn: $rightClickLongPress)
                hint("우클릭하면 해당 위치를 길게 눌러 폰의 메뉴를 열어요.")
                Toggle("Command를 Android Control로 전달", isOn: $command)
                Toggle("F18 한영 키로 언어 전환", isOn: $hangul)
                Toggle("맥 키보드 사용 중 폰 키보드 숨기기", isOn: $hidePhoneKeyboard)
                hint("검색창과 채팅창을 포함한 모든 앱에 적용돼요. 설정은 즉시 반영돼요.")
                Toggle("글자 반복 방지", isOn: $stableTyping)
                hint("글자와 숫자는 한 번씩 입력해요. 백스페이스와 방향키는 길게 누를 수 있어요.")
                Toggle("Esc로 Android 뒤로 가기", isOn: $escape)
                hint("다음 미러링부터 적용돼요. macOS가 F18을 먼저 처리하면 미러링 창에서 Shift + 스페이스로 전환할 수 있어요.")
            }
        }.formStyle(.grouped)
    }

    private var appSettings: some View {
        VStack(spacing: 0) {
            profiles
            if mirror.running {
                statusBar()
            }
        }
    }

    private var profiles: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("앱별 설정").font(.title3.bold())
                    hint("미러링 중 앱마다 다르게 동작할 옵션을 선택하세요.")
                }
                .padding(.bottom, 3)
                profileCard(.kakaoTalk) {
                    profileOption("Enter로 전송", icon: "return",
                                  detail: "카카오톡에서 Enter를 Shift + Enter로 전달해요.",
                                  enabled: $kakaoEnter)
                    Divider()
                    profileOption("Finder 파일 첨부 돕기", icon: "paperclip",
                                  detail: "카톡 채팅방에서는 사진을 바로 첨부해요. 지원하지 않는 파일과 다른 앱은 공유 화면을 열어요. 끄면 폰에 복사만 해요.",
                                  enabled: $kakaoFileDrop)
                    Divider()
                    profileOption("다른 Mac 앱으로 이동하면 카톡 뒤로 보내기", icon: "rectangle.portrait.and.arrow.right",
                                  detail: "MirrorMan에서 다른 Mac 앱으로 이동할 때 카톡이 열려 있으면 폰을 홈으로 보내요.",
                                  enabled: $kakaoAway)
                }
                profileCard(.instagram) {
                    profileOption("DM에서 Enter로 전송", icon: "paperplane",
                                  detail: "DM 입력칸에 커서가 있고 전송 버튼이 보일 때 동작해요.",
                                  enabled: $instagramEnter)
                }
                hint("Enter 전송 설정은 미러링 중에도 바로 적용돼요.")
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, 6)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
        }
    }

    private func profileCard<Content: View>(_ app: AppProfile,
                                             @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                profileIcon(app)
                Text(app.title).font(.headline)
                Spacer(minLength: 12)
                Button { Task { await mirror.open(app) } } label: {
                    Label("폰에서 열기", systemImage: "arrow.up.right")
                }
                .buttonStyle(.bordered)
                .disabled(!mirror.ready)
                .accessibilityLabel("휴대전화에서 \(app.title) 열기")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            Divider()
            VStack(alignment: .leading, spacing: 0, content: content)
                .padding(.horizontal, 16)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.62))
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
    }

    private func profileIcon(_ app: AppProfile) -> some View {
        let name = app == .kakaoTalk ? "KakaoTalk" : "Instagram"
        #if SIDEFLIP_DOCS
        let url: URL? = URL(fileURLWithPath: "App/BrandIcons/\(name).png")
        #else
        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "BrandIcons")
        #endif
        return Group {
            if let url, let icon = NSImage(contentsOf: url) {
                Image(nsImage: icon).resizable().scaledToFit()
            } else {
                Image(systemName: app == .kakaoTalk ? "bubble.left.fill" : "camera")
                    .font(.title3)
            }
        }
        .frame(width: 42, height: 42)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    private func profileOption(_ title: String, icon: String, detail: String,
                               enabled: Binding<Bool>) -> some View {
        Toggle(isOn: enabled) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.body.weight(.medium))
                    hint(detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .padding(.vertical, 11)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
    }

    private var hasSelectedDevice: Bool {
        mirror.devices.contains { $0.id == mirror.selected }
    }

    private var quickAddress: String? {
        if mirror.devices.isEmpty && mirror.discoveredEndpoints.count == 1 {
            return mirror.discoveredEndpoints[0]
        }
        return nil
    }

    private func start() {
        Task {
            if !hasSelectedDevice, let address = quickAddress {
                await mirror.wireless(address)
                guard mirror.selected == address, hasSelectedDevice else { return }
            }
            await mirror.start(width: Int(width), placement: placement, opacity: opacity,
                               screenOff: screenOff, top: top, mouseBack: mouseBack, mouseForward: mouseForward,
                               rightClickLongPress: rightClickLongPress, command: command, hangul: hangul, stableTyping: stableTyping,
                               escape: escape,
                               quality: quality, audio: audio, wakeKey: wakeKey)
        }
    }
}
