import SwiftUI

struct SetupGuide: View {
    enum Connection: String, CaseIterable {
        case usb = "Android · USB"
        case wifi = "Android · Wi-Fi"
        case iphone = "iPhone"
    }

    @Environment(\.dismiss) private var dismiss
    @Binding var connection: Connection
    let openConnection: (Bool, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text("처음 사용 도움말")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Picker("연결 방식", selection: $connection) {
                    ForEach(Connection.allCases, id: \.self) { method in
                        Text(method.rawValue).tag(method)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(20)

            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if connection == .iphone {
                        iPhoneSteps
                    } else {
                        androidSteps
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            Divider()

            HStack {
                Spacer()
                Button("닫기") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("연결 화면 열기") {
                    openConnection(connection == .iphone, connection == .wifi)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(minWidth: 470, idealWidth: 590, minHeight: 410, idealHeight: 535)
    }

    private var androidSteps: some View {
        Group {
            if Bridge.adb == nil {
                step("Mac에 연결 도구 설치",
                     "Homebrew를 설치한 뒤 터미널에서 아래 명령을 한 줄씩 실행하세요.")
                Text("brew install scrcpy\nbrew install --cask android-platform-tools")
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                Link("Homebrew 설치 안내", destination: URL(string: "https://brew.sh/")!)
            } else {
                step("Mac에서 ADB 확인", "안드로이드 연결 도구를 찾았어요.")
            }
            step("1. 폰에서 개발자 옵션 열기",
                 "Galaxy에서 설정 → 휴대전화 정보 → 소프트웨어 정보 → 빌드번호를 7번 누르세요. 폰에서 인증한 뒤 설정 목록 아래쪽의 개발자 옵션을 여세요.")
            if connection == .usb {
                step("2. USB 디버깅 켜기",
                     "아래 USB 디버깅을 켜고 데이터 전송이 되는 USB 케이블로 Mac에 연결하세요. 폰에 USB 디버깅 허용 창이 뜨면 허용을 누르세요.")
                guideImage("galaxy-developer", description: "Galaxy 개발자 옵션의 USB 디버깅 행",
                           highlights: [CGRect(x: 0.022, y: 0.067, width: 0.956, height: 0.42)])
                step("3. MirrorMan에서 미러링 시작",
                     "연결 화면에서 휴대전화를 선택하고 미러링 시작을 누르세요. 기기가 안 보이면 기기 새로고침을 누르세요.")
            } else {
                step("2. 무선 디버깅 켜기",
                     "Mac과 폰을 같은 Wi-Fi에 연결하세요. 폰에서 무선 디버깅을 켠 뒤 항목 이름을 눌러 상세 화면을 여세요.")
                guideImage("galaxy-developer", description: "Galaxy 개발자 옵션의 무선 디버깅 행",
                           highlights: [CGRect(x: 0.022, y: 0.554, width: 0.956, height: 0.42)])
                step("3. 이 Mac과 페어링",
                     "폰에서 ‘페어링 코드로 기기 페어링’을 여세요. 팝업에 나온 주소와 6자리 코드를 MirrorMan의 ‘처음 Wi-Fi로 연결’에 입력한 뒤 ‘이 Mac과 페어링’을 누르세요.")
                guideImage("galaxy-wireless",
                           description: "Galaxy 무선 디버깅의 연결 주소와 코드로 페어링 버튼. 주소 값은 가려져 있음.",
                           highlights: [
                               CGRect(x: 0.022, y: 0.04, width: 0.956, height: 0.26),
                               CGRect(x: 0.022, y: 0.75, width: 0.956, height: 0.225),
                           ])
                step("4. 폰 연결하고 미러링 시작",
                     "페어링 팝업을 닫고 무선 디버깅 첫 화면의 IP 주소와 포트를 MirrorMan의 ‘연결 주소’에 입력하세요. ‘Wi-Fi로 연결’을 누른 뒤 미러링을 시작하세요. 두 화면의 포트는 서로 달라요.")
                Text("회사 Wi-Fi에서 기기끼리 통신할 수 없다면 USB로 연결하세요.")
                    .foregroundStyle(.secondary)
            }
            step("잠금 패턴 입력",
                 "지원되는 갤럭시는 잠금 화면을 위로 밀어 패턴 입력창을 열면 미러링 창에 점 가이드가 자동으로 떠요. 가이드가 안 뜨면 MirrorMan 상단의 ‘잠금 입력 도움 → 패턴 가이드 표시’를 누르세요.")
        }
    }

    private var iPhoneSteps: some View {
        Group {
            step("1. iPhone과 Mac 준비",
                 "같은 Apple 계정으로 로그인하고 Wi-Fi와 Bluetooth를 켜세요. iPhone을 잠근 상태로 Mac 가까이에 두세요.")
            step("2. iPhone 미러링 열기",
                 "연결 화면에서 iPhone 미러링 열기를 누르세요. Apple 미러링 앱이 암호를 요청하면 안내에 따라 처음 연결을 완료하세요.")
            Link("Apple의 iPhone 미러링 설정 안내", destination: URL(string: "https://support.apple.com/ko-kr/120421")!)
        }
    }

    private func step(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(.secondary)
        }
    }

    private func guideImage(_ name: String, description: String, highlights: [CGRect]) -> some View {
        Group {
            if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "GuideImages"),
               let screenshot = NSImage(contentsOf: url) {
                Image(nsImage: screenshot)
                    .resizable()
                    .scaledToFit()
                    .overlay {
                        GeometryReader { layout in
                            let size = layout.size
                            ForEach(highlights.indices, id: \.self) { index in
                                let box = highlights[index]
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(Color(red: 1, green: 0.27, blue: 0.25), lineWidth: 3)
                                    .frame(width: size.width * box.width, height: size.height * box.height)
                                    .position(x: size.width * box.midX, y: size.height * box.midY)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel(description)
            }
        }
    }
}
