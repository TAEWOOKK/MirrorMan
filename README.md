# MirrorMan

<img src="docs/brand/mirrorman-mark.png" width="144" alt="페도라를 쓴 남자와 노트북, 스마트폰을 담은 MirrorMan 로고">

**Control your Android from your Mac.**

MirrorMan은 Android 화면을 Mac의 작은 창에 띄우고 키보드와 마우스로 조작하는 앱입니다. USB 또는 Wi-Fi로 연결한 뒤 창 크기와 위치, 불투명도를 조절할 수 있습니다. 카카오톡과 인스타그램에는 앱별 키 입력 설정을 제공합니다. iPhone은 macOS의 기본 iPhone 미러링으로 연결합니다.

[DMG 다운로드](https://github.com/TAEWOOKK/mirrorman/releases/latest) · [브랜드 가이드](docs/brand/README.md)

![MirrorMan의 미러링 창 설정과 실제 Android 16 홈 화면](docs/images/mirrorman-demo.png)

왼쪽은 공개된 Android 16 에뮬레이터 홈 화면 캡처(Paowee, Apache 2.0)이며, 오른쪽은 MirrorMan 설정 UI입니다. [캡처 출처](https://commons.wikimedia.org/wiki/File:Android_16_home_screen_screenshot.png)

## 설치와 사용

1. DMG를 열고 MirrorMan을 Applications로 드래그합니다. 이 DMG는 Apple Silicon의 macOS 27 이상과 Homebrew 런타임이 필요하며, 임시 서명으로 제공됩니다. Sideflip에서 업데이트하는 경우 기존 앱을 종료한 뒤 MirrorMan을 설치하면 저장한 설정을 이어서 사용할 수 있습니다.
2. Homebrew에서 미러링 엔진이 사용하는 라이브러리와 ADB를 설치합니다. 기존 `flip` 설정에서 설치한 ADB도 자동으로 찾습니다.

   ```sh
   brew install scrcpy
   brew install --cask android-platform-tools
   ```

3. USB 디버깅을 허용하거나 MirrorMan의 **연결 → 처음 Wi-Fi로 연결**에서 순서대로 페어링하고 연결하세요. 폰의 페어링 주소와 일반 연결 주소는 서로 다른 포트를 사용합니다. 기기를 선택하고 **미러링 시작**을 누릅니다. 마지막으로 사용한 기기를 다시 찾으면 선택해 둡니다. 연결이 막히면 **고급 연결 설정 → 연결 복구**로 ADB를 다시 시작하고 검색할 수 있습니다.

처음 실행하면 USB, Wi-Fi, iPhone 연결을 설명하는 도움말이 열립니다. 상단의 **?** 버튼으로 언제든 다시 열 수 있습니다. Galaxy 설정 화면에서 눌러야 할 곳을 빨간 박스로 표시했습니다.

블루투스 주소를 지정하면 해당 기기가 연결된 상태에서만 시작합니다. 화면 자체는 USB 또는 Wi-Fi로 전송됩니다. Android가 보호하는 잠금 입력 화면은 미러링에 표시되지 않습니다. 지원되는 갤럭시는 잠금 화면을 위로 밀어 패턴 입력창을 열면 점 가이드를 자동으로 표시합니다. 자동 표시는 기본으로 켜져 있습니다. 가이드가 뜨지 않으면 MirrorMan 상단의 **잠금 입력 도움 → 패턴 가이드 표시**를 누르세요. 폰이 격자 영역을 알려주면 실제 점 위치와 가로·세로 간격을 미러링 화면 크기에 맞춰 표시합니다. 수동으로 조절한 값은 Mac에 저장되며 **폰 화면에 맞추기**로 자동값을 다시 적용할 수 있습니다. 미러링 창에서 마우스를 누른 채 드래그하면 Android에 일반 터치 입력으로 전달됩니다. **패턴 선 표시**를 켜면 드래그하는 동안 연결선과 선택한 점을 볼 수 있습니다. 손을 떼면 선이 지워지며, MirrorMan은 패턴을 저장하지 않습니다. PIN·비밀번호는 폰이 외부 키보드 입력을 받으면 미러링 창에서 입력할 수 있습니다.

기본으로 실제 폰 화면을 꺼두고, 미러링을 종료하거나 다시 시작할 때도 꺼진 화면을 그대로 둡니다. 폰이 잠겼을 때 화면 켜기가 필요하면 상단 **폰 화면 켜기**를 누르거나 지정한 키를 사용하세요. 잠금을 푼 뒤 화면을 끌 수 있습니다. **미러링 창 → 미러링 시작 시 폰 화면도 켜기**에서 시작 동작을 바꿀 수 있습니다. 화면 켜기 키는 잠금 중 스페이스바, F6, F8, 사용 안 함 중에서 선택합니다.

- **미러링 창** — 제목 막대 없이 폰 화면이 표시됩니다. 창 위쪽 가운데에 마우스를 올렸을 때 나타나는 손잡이를 드래그해 창을 옮길 수 있습니다. 소리를 Mac에서 재생할 때는 손잡이 양옆의 **− / +** 버튼으로 미러링 음량을 10%씩 조절합니다. MirrorMan 설정 창의 **미러링 종료** 버튼으로 닫을 수 있습니다. 기본 너비와 시작 위치는 다음 미러링에, 불투명도는 열린 창에 즉시 적용됩니다.
- **전송 성능** — 기본값인 자동은 USB에서 균형(긴 변 1,152픽셀, 최대 60fps, 3Mbps), Wi-Fi에서 절약(768픽셀, 최대 30fps, 1Mbps)을 사용합니다. 영상 품질과 소리는 다음 연결부터 적용됩니다.
- **앱별 설정** — 카카오톡에서 Enter로 전송하도록 설정하거나, 카카오톡을 바로 열 수 있습니다. 카톡 뒤로 보내기를 켜면 MirrorMan에서 다른 Mac 앱으로 이동할 때 안드로이드 홈으로 전환합니다. MirrorMan 설정 창을 열 때는 카톡 화면을 유지합니다. 읽음 상태를 제어하지는 않으며, 전환 직전에 도착한 메시지가 읽힐 수 있습니다.

## iPhone 연결

상단의 **iPhone → iPhone 미러링 열기**를 누르면 macOS 기본 앱이 열립니다. 같은 Apple 계정, Wi-Fi, Bluetooth를 사용하고 iPhone을 잠근 상태로 가까이에 두세요. 처음 암호 입력 요청이 나오면 iPhone에서 직접 인증합니다. Android의 패턴 가이드와 MirrorMan 키 매핑은 Android 연결에 적용됩니다. [Apple의 iPhone 미러링 안내](https://support.apple.com/ko-kr/120421)

## 카카오톡과 인스타그램

![카카오톡과 인스타그램의 앱별 설정 카드](docs/images/mirrorman-apps.png)

카카오톡과 인스타그램의 Enter 전송은 미러링 중에도 바로 켜고 끌 수 있습니다. 인스타그램은 **앱별 설정 → 인스타그램 → DM에서 Enter로 전송**을 켜면 DM 입력칸에 커서가 있고 전송 버튼이 보일 때 동작합니다. 이때 MirrorMan은 현재 보이는 화면의 접근성 구조에서 버튼을 찾습니다. 화면 내용을 저장하지 않습니다.

**앱별 설정 → 카카오톡 → 폰 키패드 숨기기**를 켜면 미러링 중 카톡에서 Mac 키보드로 입력할 수 있습니다. 이미 열린 터치 키보드는 한 번 닫아주세요. 이후 새 입력칸을 열 때 숨김이 적용되고, 다른 Android 앱으로 이동하거나 옵션을 끄면 폰의 키패드 설정을 되돌립니다.

Finder에서 Android 미러링 창에 파일을 하나 놓으면 폰의 **다운로드 → MirrorMan**에 복사하고 카카오톡 공유 화면을 엽니다. 카톡에서 채팅방을 선택한 다음 직접 전송하세요. **앱별 설정 → 카카오톡 → Finder 파일을 카톡 공유로 열기**를 끄면 파일 복사만 합니다. 폴더는 ZIP으로 압축한 뒤 놓을 수 있습니다.

## 키보드와 마우스

![MirrorMan의 키보드와 마우스 설정](docs/images/mirrorman-keyboard.png)

| 입력 | 미러링 창에서 하는 일 |
| --- | --- |
| 우클릭 | Android에 우클릭 그대로 전달 |
| 마우스 옆 버튼 | 네 번째 버튼을 Android 뒤로 가기로 사용 |
| 마우스 앞으로 가기 버튼 | 다섯 번째 버튼을 Android 앞으로 가기로 사용. 앱에서 앞으로 가기를 지원하고 이동할 기록이 있을 때 동작 |
| Command | Android의 Control로 전달. 글자 선택, 복사, 붙여넣기 같은 편집 단축키에 사용 |
| F18 | Shift + 스페이스를 보내 한영 전환. macOS에서 F18을 먼저 처리하면 Shift + 스페이스를 사용 |
| 글자 반복 방지 | 기본으로 사용합니다. 글자, 숫자, 스페이스와 일반 문장부호는 한 번씩 입력하고 방향키와 백스페이스는 누르고 있는 동안 반복합니다. 설정은 다음 연결부터 적용됩니다. |
| Esc | Android 뒤로 가기. 채팅방에서 키보드가 열려 있으면 첫 입력으로 키보드가 닫힐 수 있음 |

각 옵션은 다음 미러링을 시작할 때 적용됩니다.

## DMG 빌드

Xcode Command Line Tools와 `brew install scrcpy meson ninja pkgconf`가 필요합니다. 엔진은 공식 scrcpy 5.1 소스에 [MirrorMan 패치](Engine/sideflip.patch)를 적용해 빌드합니다. Homebrew의 scrcpy 5.1 서버 바이너리를 사용하며, 빌드에서 소스와 서버의 SHA-256을 확인합니다. 앱과 엔진은 임시 서명됩니다. DMG에는 앱, 패치한 엔진, 서버가 포함되고 FFmpeg·SDL3·libusb는 Homebrew에서 불러옵니다.

```sh
scripts/build-dmg.sh
```

README 이미지는 Android 연결 없이 `scripts/render-readme.sh`로 다시 만들 수 있습니다.

앱별 동작은 `App/Session.swift`의 `AppProfile`에 추가할 수 있습니다. scrcpy 관련 라이선스는 [Engine/LICENSE-scrcpy](Engine/LICENSE-scrcpy)를 참고하세요.

## 기존 `flip` 명령어

macOS에서 scrcpy와 Android 무선 디버깅을 이용해 지정한 휴대전화 화면을 표시합니다. 등록한 블루투스 기기가 연결된 경우에만 실행합니다.

## 준비

- scrcpy와 Android platform-tools(adb)를 설치합니다.
- 안드로이드에서 개발자 옵션과 무선 디버깅을 활성화하고 맥과 페어링합니다. 회사 네트워크 사용 정책을 확인하세요.
- 환경변수 `PHONE_SERIAL`과 `BT_ADDRESS`에 각각 기기 일련번호와 블루투스 주소를 설정합니다. 이 값은 저장소에 올리지 마세요.
- 블루투스 연결 확인은 실행 조건일 뿐, 보안 인증을 대체하지 않습니다.

```sh
export PHONE_SERIAL='기기_일련번호'
export BT_ADDRESS='블루투스_주소'
./flip
```

화면은 Wi-Fi로 전송됩니다. 폰 화면을 끈 상태로 미러링하며, 잠금 화면은 보호되어 표시되지 않을 수 있습니다. 기본 창 위치는 2560×1440 화면을 기준으로 정해져 있습니다. 키보드나 마우스의 사용자 지정은 별도의 Karabiner-Elements 설정이 필요합니다.

## 아이콘 출처

- [카카오톡 로고](https://commons.wikimedia.org/wiki/File:KakaoTalk_logo.svg) · Kakao Corp.
- [인스타그램 로고](https://commons.wikimedia.org/wiki/File:Instagram_logo_2022.svg) · Instagram
