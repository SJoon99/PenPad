# PenPad

갤럭시 탭을 Windows PC용 S펜 입력판으로 쓰는 개인용 도구입니다. 터치패드 모드에서는 탭의 입력면 전체에 S펜을 대고 움직여 마우스 커서를 이동하고, 짧게 두 번 탭해 왼쪽 클릭을 한 번 보냅니다. 손가락 한 개를 위아래로 밀면 스크롤됩니다. 펜 태블릿 모드는 선택한 모니터와 같은 비율의 입력 영역에서 호버·클릭·드래그·Windows Ink 필압을 전달합니다.

## 설치와 연결

1. 최신 릴리스에서 `PenPad-Setup-x64.exe`를 받아 실행하고, 시작 메뉴에서 **PenPad**를 엽니다. ZIP을 쓰려면 압축을 풀고 `PenPad.Receiver.exe`를 실행합니다. [GitHub Releases](https://github.com/SJoon99/PenPad/releases/latest)
2. PC에서 **PC 모니터**를 고릅니다. 탭에는 릴리스의 Android APK를 설치합니다.
3. 같은 Wi‑Fi에서 PC 수신기의 **연결 열기**를 누릅니다. 탭에서 QR을 스캔하고 **연결**을 누릅니다. PC에 등록한 탭 한 대가 입력을 보낼 수 있습니다.
4. USB를 쓰려면 수신기에서 **USB만 사용**을 고릅니다. 탭에서 USB 디버깅을 승인한 뒤 `PenPad-USB.cmd`의 **1**번을 실행하고 탭 앱에서 **USB**로 연결합니다.

단계별 화면과 USB 준비 방법은 [빠른 시작](delivery/README.ko.md)을 참고하세요.

설치 프로그램을 사용했다면 시작 메뉴의 **PenPad Updates**에서 최신 릴리스를 열 수 있습니다. 새 설치 프로그램을 실행하면 같은 폴더의 수신기가 업데이트되고 등록한 탭과 USB 도구는 유지됩니다. 탭에는 새 APK를 기존 앱 위에 설치합니다.

## 소스

- `windows/`에는 C#/.NET 8 WinForms 수신기와 Windows 펜 입력 코드가 있습니다.
- `windows/installer/PenPad.iss`는 Windows 설치 프로그램 정의입니다.
- `android/`에는 Java Android 앱과 S펜 입력 영역, QR 스캐너 코드가 있습니다.
- `delivery/`에는 USB 도우미와 설치 안내가 있습니다.

[빌드 방법](BUILD.ko.md) · [변경 기록](CHANGELOG.md)
