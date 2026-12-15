# Sideflip

Sideflip은 Android 화면을 Mac에서 열고 키보드와 마우스로 조작하는 macOS 앱입니다. USB나 Android 무선 디버깅으로 연결할 수 있습니다.

## 설치와 사용

1. DMG를 열고 Sideflip을 Applications로 드래그합니다. 이 DMG는 Apple Silicon의 macOS 27 이상과 Homebrew 런타임을 요구하며 Apple 공증은 적용하지 않았습니다.
2. Homebrew에서 미러링 엔진이 사용하는 라이브러리와 ADB를 설치합니다. 기존 `flip` 설정에서 설치한 ADB도 자동으로 찾습니다.

   ```sh
   brew install scrcpy
   brew install --cask android-platform-tools
   ```

3. USB 디버깅을 허용하거나 Sideflip의 **연결** 탭에서 Wi-Fi로 페어링하세요. 폰의 페어링 주소와 일반 연결 주소는 서로 다른 포트를 사용합니다. 기기를 선택하고 **미러링 시작**을 누릅니다. 마지막으로 사용한 기기를 다시 찾으면 선택해 둡니다. 연결된 기기가 없으면 **연결 복구**로 ADB를 다시 시작하고 검색할 수 있습니다.

블루투스 주소를 지정하면 해당 기기가 연결된 상태에서만 시작합니다. 화면 자체는 USB 또는 Wi-Fi로 전송됩니다. 패턴 입력과 같이 Android가 보호하는 화면은 미러링에 표시되지 않습니다.

- **미러링 창** — 시작 너비, 왼쪽 아래 배치, 불투명도, 항상 위 표시 및 폰 화면 끄기를 선택합니다. 불투명도는 열린 창에 즉시 적용됩니다. 크기와 위치는 다음 미러링에 적용됩니다.
- **전송 성능** — 기본 균형 모드는 긴 변 1,152픽셀, 최대 60fps, 3Mbps입니다. Wi-Fi 절약은 960픽셀, 최대 45fps, 2Mbps입니다. 소리 전송도 끌 수 있습니다.
- **키보드와 마우스** — Command를 Android Control로 보내거나, F18을 Shift + 스페이스로 바꾸거나, Esc와 마우스 옆 버튼을 뒤로 가기로 설정합니다. 시스템이 F18을 먼저 가져가면 Shift + 스페이스로 전환할 수 있습니다.
- **앱별 설정** — 카카오톡을 열거나 미러링 창이 포커스를 잃으면 전면의 카카오톡을 홈 화면 뒤로 보냅니다. 읽음 상태를 제어하지는 않으며, 전환 직전에 도착한 메시지가 읽힐 수 있습니다.

## DMG 빌드

Xcode Command Line Tools와 `brew install scrcpy meson ninja pkgconf`가 필요합니다. 엔진은 공식 scrcpy 5.1 소스에 [Sideflip 패치](Engine/sideflip.patch)를 적용해 빌드합니다. Homebrew의 scrcpy 5.1 서버 바이너리를 사용하며, 빌드에서 소스와 서버의 SHA-256을 확인합니다. 앱과 엔진은 임시 서명됩니다. DMG에는 앱, 패치한 엔진, 서버가 포함되고 FFmpeg·SDL3·libusb는 Homebrew에서 불러옵니다.

```sh
scripts/build-dmg.sh
```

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
