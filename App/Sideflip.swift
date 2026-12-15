import SwiftUI

#if !SIDEFLIP_DOCS
@main
struct SideflipApp: App {
    @StateObject private var mirror = MirrorSession()

    var body: some Scene {
        Window("Sideflip", id: "main") {
            Dashboard(mirror: mirror)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    mirror.stop()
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
}

struct Dashboard: View {
    @ObservedObject var mirror: MirrorSession
    @StateObject private var form: ConnectionForm
    @AppStorage("videoQuality") private var quality = VideoQuality.balanced
    @AppStorage("mirrorAudio") private var audio = true
    @AppStorage("width") private var width = 328.0
    @AppStorage("placement") private var placement = "bottom"
    @AppStorage("opacity") private var opacity = 1.0
    @AppStorage("screenOff") private var screenOff = true
    @AppStorage("top") private var top = false
    @AppStorage("mouseBack") private var mouseBack = true
    @AppStorage("command") private var command = true
    @AppStorage("hangul") private var hangul = true
    @AppStorage("escape") private var escape = true
    @AppStorage("bluetooth") private var bluetooth = ""
    @AppStorage("kakaoAway") private var kakaoAway = false
    private let accent = Color(red: 0.19, green: 0.40, blue: 0.85)

    init(mirror: MirrorSession, initialTab: String = "connection") {
        self.mirror = mirror
        _form = StateObject(wrappedValue: ConnectionForm(tab: initialTab))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 48, height: 48).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sideflip").font(.system(size: 27, weight: .bold))
                    Text("Android 화면과 입력을 Mac에서").foregroundStyle(.secondary)
                }
                Spacer()
                if mirror.running {
                    Button("미러링 종료", role: .destructive, action: mirror.stop)
                } else {
                    Button("미러링 시작", action: start)
                        .buttonStyle(.borderedProminent)
                        .disabled(mirror.busy || (!hasSelectedDevice && quickAddress == nil))
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            Divider()
            settingsContent
                .padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            HStack(spacing: 10) {
                if mirror.busy || (mirror.running && !mirror.ready) {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: mirror.ready ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(mirror.ready ? accent : Color.secondary)
                        .accessibilityHidden(true)
                }
                Text(mirror.status).font(.callout).textSelection(.enabled)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
        }
        .frame(minWidth: 550, minHeight: 430)
        .tint(accent)
        .task {
            mirror.foregroundProtection = kakaoAway
            #if !SIDEFLIP_DOCS
            await mirror.refresh()
            #endif
        }
        .onChange(of: opacity) { _, value in mirror.setOpacity(value) }
        .onChange(of: kakaoAway) { _, value in mirror.foregroundProtection = value }
    }

    @ViewBuilder
    private var settingsContent: some View {
        #if SIDEFLIP_DOCS
        // Inactive offscreen macOS tab bars cannot be rasterized reliably.
        // Render the real settings pane with its title for the README.
        VStack(alignment: .leading, spacing: 4) {
            Label(form.tab == "keys" ? "키보드와 마우스" : "미러링 창",
                  systemImage: form.tab == "keys" ? "keyboard" : "macwindow")
                .font(.headline)
                .padding(.horizontal, 8).padding(.top, 4)
            if form.tab == "keys" { keys } else { display }
        }
        #else
        TabView(selection: $form.tab) {
            connection.tabItem { Label("연결", systemImage: "link") }.tag("connection")
            display.tabItem { Label("미러링 창", systemImage: "macwindow") }.tag("display")
            keys.tabItem { Label("키보드와 마우스", systemImage: "keyboard") }.tag("keys")
            profiles.tabItem { Label("앱별 설정", systemImage: "square.grid.2x2") }.tag("apps")
        }
        #endif
    }

    private var connection: some View {
        Form {
            Section("연결된 기기") {
                if mirror.devices.count == 1, let phone = mirror.devices.first,
                   phone.id == mirror.selected {
                    LabeledContent("휴대전화", value: phone.modelName)
                } else {
                    Picker("휴대전화", selection: $mirror.selected) {
                        Text("선택하세요").tag("")
                        ForEach(mirror.devices) { item in
                            Text(item.modelName).tag(item.id)
                        }
                    }
                }
                HStack {
                    Button("기기 새로고침") { Task { await mirror.refresh() } }
                    if mirror.devices.isEmpty {
                        Button("연결 복구") { Task { await mirror.repairConnection() } }
                            .help("연결된 기기가 없을 때 ADB를 다시 시작하고 기기를 검색합니다.")
                    }
                }
                TextField("블루투스 주소 (선택)", text: $bluetooth, prompt: Text("00:11:22:33:44:55"))
                hint("주소를 지정하면 해당 블루투스 기기가 연결된 상태에서만 미러링을 시작해요.")
            }
            Section("Wi-Fi 페어링") {
                TextField("페어링 주소", text: $form.pairAddress, prompt: Text("192.168.0.10:37001"))
                SecureField("페어링 코드", text: $form.code)
                Button("이 Mac과 페어링") {
                    let temporaryCode = form.code
                    form.code = ""
                    Task { await mirror.wireless(form.pairAddress.trimmingCharacters(in: .whitespaces), code: temporaryCode) }
                }.disabled(form.pairAddress.isEmpty || form.code.isEmpty)
                hint("폰의 개발자 옵션 → 무선 디버깅 → 페어링 코드로 기기 페어링에 표시되는 주소와 코드를 사용하세요.")
            }
            Section("Wi-Fi 연결") {
                if !mirror.discoveredEndpoints.isEmpty {
                    Picker("검색된 연결 주소", selection: Binding(
                        get: { mirror.discoveredEndpoints.contains(form.address) ? form.address : "" },
                        set: { form.address = $0 }
                    )) {
                        Text("폰과 일치하는 주소 선택").tag("")
                        ForEach(mirror.discoveredEndpoints, id: \.self) { Text($0).tag($0) }
                    }
                }
                TextField("연결 주소", text: $form.address, prompt: Text("192.168.0.10:41001"))
                Button("Wi-Fi로 연결") {
                    Task { await mirror.wireless(form.address.trimmingCharacters(in: .whitespaces)) }
                }.disabled(form.address.isEmpty)
                hint("블루투스나 테더링 연결 뒤에도 폰의 무선 디버깅이 켜져 있어야 해요. 연결 포트가 바뀌면 새 주소를 입력하세요.")
            }
        }
        .formStyle(.grouped)
        .disabled(mirror.busy || mirror.running)
    }

    private var display: some View {
        Form {
            Section("시작할 때") {
                Slider(value: $width, in: 200...600, step: 1) { Text("기본 너비 · \(Int(width)) pt") }
                Picker("시작 위치", selection: $placement) {
                    Text("왼쪽 아래").tag("bottom")
                    Text("자동").tag("auto")
                }
                Slider(value: $opacity, in: 0.35...1, step: 0.05) {
                    Text("불투명도 · \(Int((opacity * 100).rounded()))%")
                }
                Toggle("항상 위에 표시", isOn: $top)
                Toggle("휴대전화 화면 끄기", isOn: $screenOff)
                hint("불투명도는 즉시 적용돼요. 크기와 위치는 다음 미러링부터 적용됩니다.")
            }
            Section("전송 성능") {
                Picker("영상 품질", selection: $quality) {
                    ForEach(VideoQuality.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                Toggle("휴대전화 소리를 Mac에서 재생", isOn: $audio)
                hint("Wi-Fi 영상이 끊기면 ‘Wi-Fi 절약’을 써보세요. 영상 품질과 소리는 다음 미러링부터 적용돼요.")
            }
        }.formStyle(.grouped)
    }

    private var keys: some View {
        Form {
            Section("미러링 창에서만 적용") {
                Toggle("마우스 옆 버튼으로 뒤로 가기", isOn: $mouseBack)
                Toggle("Command를 Android Control로 전달", isOn: $command)
                Toggle("F18 한영 키로 언어 전환", isOn: $hangul)
                Toggle("Esc로 Android 뒤로 가기", isOn: $escape)
                hint("다음 미러링부터 적용돼요. macOS가 F18을 먼저 처리하면 미러링 창에서 Shift + 스페이스로 전환할 수 있어요.")
            }
        }.formStyle(.grouped)
    }

    private var profiles: some View {
        Form {
            ForEach(AppProfile.allCases, id: \.self) { profile in
                Section(profile.title) {
                    Button("휴대전화에서 카카오톡 열기") { Task { await mirror.open(profile) } }
                        .disabled(!mirror.ready)
                    Toggle("다른 Mac 앱으로 이동하면 카톡을 뒤로 보내기", isOn: $kakaoAway)
                    hint("미러링 창에서 벗어날 때 카톡이 폰의 전면에 있으면 홈 화면으로 이동해요. 이미 읽은 메시지의 상태는 되돌릴 수 없어요.")
                }
            }
        }.formStyle(.grouped)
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
                               screenOff: screenOff, top: top, mouseBack: mouseBack,
                               command: command, hangul: hangul, escape: escape, bluetooth: bluetooth,
                               quality: quality, audio: audio)
        }
    }
}
