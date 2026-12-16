# MirrorMan for Windows

[Windows용 ZIP 다운로드](https://github.com/TAEWOOKK/MirrorMan/releases/download/windows-v0.1.1/MirrorMan-Windows-x64.zip)

Windows 10 22H2 또는 Windows 11 x64에서 ZIP을 풀고 `MirrorMan.exe`를 실행하세요. .NET 런타임은 앱에 포함됩니다. 처음에는 필요한 Android 도구와 라이브러리를 공식 scrcpy 배포처에서 받아 검증하므로 인터넷 연결이 필요합니다.

- **USB** 연결 전에 폰에서 개발자 옵션과 USB 디버깅을 켜고 폰의 디버깅 허용 요청을 승인하세요.
- **Wi-Fi**에서는 폰과 PC를 같은 네트워크에 연결한 뒤 폰의 무선 디버깅을 켜세요. 앱의 **기기 추가**에서 QR로 스캔하거나 6자리 코드를 입력합니다. Galaxy에서 USB 디버깅도 함께 켜야 할 수 있습니다.
- 연결된 기기는 목록에 자동 표시됩니다. 선택한 뒤 **미러링 시작**을 누르세요. 키보드 단축키는 Windows의 Ctrl을 사용합니다.
- 본인 확인 화면이 검게 보이면 폰 화면을 켜고 폰에서 직접 인증하세요. 패턴 가이드는 일부 Galaxy 화면에서 사용할 수 있습니다.
- Windows용 앱은 코드 서명 전 상태입니다. [Mac·Windows 기능 비교와 테스트 범위](FEATURE-PARITY.md)

## Windows용 빌드

.NET 10 SDK와 MSYS2 MinGW64 빌드 도구가 필요합니다. Windows와 Mac의 미러링 엔진은 `Engine/sideflip.patch`를 공유하며 앱 코드는 각각 `Windows/`와 `App/`에 있습니다.

MSYS2 MinGW64 셸에서 빌드 도구를 설치합니다.

```sh
pacman -S patch mingw-w64-x86_64-gcc mingw-w64-x86_64-meson mingw-w64-x86_64-ninja mingw-w64-x86_64-pkgconf mingw-w64-x86_64-sdl3 mingw-w64-x86_64-ffmpeg
```

Windows PowerShell에서 빌드합니다.

```powershell
scripts\build-windows.ps1 -MsysRoot C:\msys64
```

기본 빌드는 `dist/MirrorMan-Windows-x64.zip`을 만듭니다. Windows 앱 버전은 `Windows/MirrorMan.Windows.csproj`에서 관리하며 Windows 릴리스 태그는 `windows-v<버전>`입니다.

## 검증

Windows에서 다음 명령으로 연결 화면과 기기 목록, 영상 품질 옵션을 확인합니다.

```powershell
dotnet run --project Windows.Tests
```

테스트용 Android 에뮬레이터에 대한 ADB 주소를 넘기면 Windows 쪽 ADB 연결, 영상 기록과 파일 복사를 검증합니다. 테스트 실행 파일 옆 `Engine` 폴더에는 Windows 빌드에서 생성한 패치 엔진 `scrcpy.exe`가 필요합니다.

```powershell
$env:MIRRORMAN_TEST_RELEASE_FEED = "1"
dotnet run --project Windows.Tests -- 127.0.0.1:15577
```

카톡과 인스타그램 연동은 Android 16의 깨끗한 테스트 에뮬레이터에서 검사합니다. Android SDK 36, Build Tools 36.1.0, JDK가 있는 머신에서 `ANDROID_SDK_ROOT`와 `JAVA_HOME`을 설정한 뒤 테스트 앱을 설치합니다.

```sh
bash Windows.Tests/Fixtures/install.sh emulator-5554
```

Windows에서 같은 테스트 에뮬레이터의 ADB 주소와 `--qa-fixtures`를 함께 전달하면 앱별 Enter 설정, 인스타그램 버튼 클릭, 카톡 키패드 설정 복구와 공유 파일 읽기를 추가로 검사합니다. 여기서 주소는 테스트 에뮬레이터에 실제로 연결되는 주소로 바꿔주세요. 같은 에뮬레이터로 연결되는 두 번째 ADB 주소가 있다면 `MIRRORMAN_TEST_ADB_ALIAS`에 지정해 중복 제거도 검사할 수 있습니다.

```powershell
dotnet run --project Windows.Tests -- 127.0.0.1:15577 --qa-fixtures
```

앱을 배포할 때는 사이트의 `docs/windows-release.json`과 최신 Windows 다운로드 링크를 갱신하세요.
