import SwiftUI

struct SetupGuide: View {
    enum Connection: String, CaseIterable {
        case wifi = "Android · Wi-Fi"
        case usb = "Android · USB"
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
                step("2. USB 디버깅과 무선 디버깅 켜기",
                     "Mac과 폰을 같은 Wi-Fi에 연결하세요. Galaxy의 개발자 옵션에서 USB 디버깅과 무선 디버깅을 둘 다 켜세요. USB 케이블은 연결할 필요가 없어요. 무선 디버깅 항목 이름을 눌러 페어링 화면을 여세요.")
                guideImage("galaxy-developer", description: "Galaxy 개발자 옵션의 USB 디버깅과 무선 디버깅 행",
                           highlights: [
                               CGRect(x: 0.022, y: 0.067, width: 0.956, height: 0.42),
                               CGRect(x: 0.022, y: 0.554, width: 0.956, height: 0.42),
                           ])
                step("3. 페어링",
                     "아래 ‘연결 화면 열기’를 누르면 QR 코드가 나와요. 폰의 무선 디버깅에서 ‘QR 코드로 기기 페어링’을 열어 스캔하세요. 코드로 연결하려면 MirrorMan에서 ‘6자리 코드’를 선택하세요.")
                guideImage("galaxy-wireless",
                           description: "Galaxy 무선 디버깅의 연결 주소와 코드로 페어링 버튼. 주소 값은 가려져 있음.",
                           highlights: [
                               CGRect(x: 0.022, y: 0.04, width: 0.956, height: 0.26),
                               CGRect(x: 0.022, y: 0.75, width: 0.956, height: 0.225),
                           ])
                step("4. 폰 연결하고 미러링 시작",
                     "페어링이 끝나면 MirrorMan에서 휴대전화를 선택하고 미러링을 시작하세요. 폰이 목록에 없으면 같은 Wi-Fi에 연결돼 있는지 확인한 뒤 ‘기기 새로고침’을 누르세요.")
            }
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
