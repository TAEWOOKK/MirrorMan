import SwiftUI

#if !SIDEFLIP_DOCS
@main
struct MirrorManApp: App {
    @StateObject private var mirror = MirrorSession()

    var body: some Scene {
        Window("MirrorMan", id: "main") {
            Dashboard(mirror: mirror)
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
    }
}

#endif

final class ConnectionForm: ObservableObject {
    @Published var tab: String

    init(tab: String = "connection") {
        self.tab = tab
    }
    @Published var pairAddress = ""
    @Published var code = ""
    @Published var address = ""
    @Published var showUnlockHelp = false
    @Published var showSetupGuide = false
    @Published var setupConnection = SetupGuide.Connection.usb
    @Published var wirelessExpanded = false
    @Published var platform = "android"
    @Published var iPhoneStatus = "Apple의 iPhone 미러링에서 연결을 이어갑니다."
}

struct Dashboard: View {
    @ObservedObject var mirror: MirrorSession
    @StateObject private var form: ConnectionForm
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
    @AppStorage("mouseBack") private var mouseBack = true
    @AppStorage("mouseForward") private var mouseForward = true
    @AppStorage("command") private var command = true
    @AppStorage("hangul") private var hangul = true
    @AppStorage("stableTyping") private var stableTyping = true
    @AppStorage("escape") private var escape = true
    @AppStorage("bluetooth") private var bluetooth = ""
    @AppStorage("instagramEnter") private var instagramEnter = false
    @AppStorage("kakaoEnter") private var kakaoEnter = false
    @AppStorage("hideKakaoKeyboard") private var hideKakaoKeyboard = false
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
        .sheet(isPresented: $form.showSetupGuide) {
            SetupGuide(connection: $form.setupConnection) { isIPhone, showWiFi in
                form.tab = "connection"
                form.platform = isIPhone ? "iphone" : "android"
                form.wirelessExpanded = showWiFi
            }
        }
        .task {
            mirror.foregroundProtection = kakaoAway
            mirror.setKakaoKeyboardHidden(hideKakaoKeyboard)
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
        .onChange(of: kakaoAway) { _, value in mirror.foregroundProtection = value }
        .onChange(of: hideKakaoKeyboard) { _, value in mirror.setKakaoKeyboardHidden(value) }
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
                    form.setupConnection = form.platform == "iphone" ? .iphone : .usb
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
        Form {
            Section("휴대전화 연결") {
                if mirror.devices.count == 1, let phone = mirror.devices.first,
                   phone.id == mirror.selected {
                    LabeledContent("휴대전화", value: phone.modelName)
                } else if !mirror.devices.isEmpty {
                    Picker("휴대전화", selection: $mirror.selected) {
                        Text("선택하세요").tag("")
                        ForEach(mirror.devices) { item in
                            Text(item.modelName).tag(item.id)
                        }
                    }
                    .disabled(mirror.running || mirror.busy)
                } else if mirror.discoveredEndpoints.count == 1 {
                    Label("Wi-Fi 기기를 찾았어요.", systemImage: "wifi")
                    hint("이전에 페어링한 휴대전화라면 미러링 시작을 누르세요.")
                } else {
                    Label("USB 케이블로 연결하거나 Wi-Fi를 설정하세요.", systemImage: "iphone")
                    hint("USB로 처음 연결하면 폰에서 USB 디버깅 허용을 눌러주세요.")
                }
                connectionActions
            }

            if mirror.waitingForUnlock {
                Section("휴대전화 잠금 해제") {
                    Label("휴대전화가 잠겨 있어요.", systemImage: "lock")
                    hint("폰에서 직접 풀거나 ‘잠금 입력 도움’을 열어보세요. 잠금이 풀리면 폰 화면만 꺼져요.")
                }
            }
            if !mirror.running {
                Section {
                    DisclosureGroup("처음 Wi-Fi로 연결", isExpanded: $form.wirelessExpanded) {
                        hint("휴대전화와 Mac을 같은 Wi-Fi에 연결하세요. 폰의 설정 → 개발자 옵션 → 무선 디버깅을 열어주세요.")
                        LabeledContent("1. 이 Mac과 페어링") {
                            Text("폰에서 ‘페어링 코드로 기기 페어링’을 열어주세요.")
                        }
                        TextField("페어링 주소", text: $form.pairAddress, prompt: Text("192.168.0.10:37001"))
                        SecureField("페어링 코드", text: $form.code)
                        Button("이 Mac과 페어링") {
                            let temporaryCode = form.code
                            form.code = ""
                            Task { await mirror.wireless(form.pairAddress.trimmingCharacters(in: .whitespaces), code: temporaryCode) }
                        }.disabled(form.pairAddress.isEmpty || form.code.isEmpty)
                        LabeledContent("2. 휴대전화 연결") {
                            Text("무선 디버깅 첫 화면의 IP 주소와 포트를 입력하세요.")
                        }
                        manualWiFi
                    }
                }
                Section {
                    DisclosureGroup("고급 연결 설정") {
                        TextField("블루투스 주소 (선택)", text: $bluetooth, prompt: Text("00:11:22:33:44:55"))
                        hint("주소를 지정하면 등록한 블루투스 기기가 연결돼 있을 때만 시작해요.")
                        if !mirror.discoveredEndpoints.isEmpty {
                            Picker("검색된 무선 주소", selection: Binding(
                                get: { mirror.discoveredEndpoints.contains(form.address) ? form.address : "" },
                                set: { form.address = $0 }
                            )) {
                                Text("주소 선택").tag("")
                                ForEach(mirror.discoveredEndpoints, id: \.self) { Text($0).tag($0) }
                            }
                        }
                        manualWiFi
                        Button("연결 복구") { Task { await mirror.repairConnection() } }
                            .help("활성 기기가 없다면 ADB를 다시 시작하고 검색합니다.")
                    }
                }
                .disabled(mirror.busy)
            }
        }
        .formStyle(.grouped)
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
                Button("기기 새로고침") { Task { await mirror.refresh() } }
                    .disabled(mirror.busy)
                Spacer(minLength: 8)
                Button("미러링 시작", action: start)
                    .buttonStyle(.borderedProminent)
                    .disabled(mirror.busy || (!hasSelectedDevice && quickAddress == nil))
            }
        }
        .buttonStyle(.bordered)
    }

    private var manualWiFi: some View {
        Group {
            TextField("연결 주소", text: $form.address, prompt: Text("192.168.0.10:41001"))
            Button("Wi-Fi로 연결") {
                Task { await mirror.wireless(form.address.trimmingCharacters(in: .whitespaces)) }
            }.disabled(form.address.isEmpty || mirror.busy)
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
                hint("자동은 USB에서 균형, Wi-Fi에서 절약을 사용해요. 영상 품질과 소리 설정은 다음 미러링부터 적용돼요.")
            }
        }.formStyle(.grouped)
    }

    private var keys: some View {
        Form {
            Section("미러링 창에서만 적용") {
                Toggle("마우스 옆 버튼으로 뒤로 가기", isOn: $mouseBack)
                Toggle("마우스 옆 버튼으로 앞으로 가기", isOn: $mouseForward)
                hint("앞으로 가기는 방문 기록과 앞으로 가기를 지원하는 앱에서 동작해요.")
                hint("우클릭은 Android에 그대로 전달해요.")
                Toggle("Command를 Android Control로 전달", isOn: $command)
                Toggle("F18 한영 키로 언어 전환", isOn: $hangul)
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
                    profileOption("폰 키패드 숨기기", icon: "keyboard.chevron.compact.down",
                                  detail: "카톡에서 맥 키보드로 입력해요. 이미 열린 폰 키패드는 한 번 닫아주세요.",
                                  enabled: $hideKakaoKeyboard)
                    Divider()
                    profileOption("Finder 파일을 카톡 공유로 열기", icon: "paperclip",
                                  detail: "미러링 창에 파일을 하나 놓고, 카톡에서 채팅방과 전송을 확인하세요. 끄면 폰에 복사만 해요.",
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
        let manuallyEntered = form.address.trimmingCharacters(in: .whitespaces)
        if MirrorSession.validEndpoint(manuallyEntered) { return manuallyEntered }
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
                               command: command, hangul: hangul, stableTyping: stableTyping,
                               escape: escape, bluetooth: bluetooth,
                               quality: quality, audio: audio, wakeKey: wakeKey)
        }
    }
}
