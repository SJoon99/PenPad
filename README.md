# PenPad

갤럭시 탭을 Windows PC용 S펜 입력판으로 쓰는 개인용 도구입니다. 터치패드 모드에서는 탭의 입력면 전체에 S펜을 대고 움직여 마우스 커서를 이동하고, 짧게 두 번 탭해 왼쪽 클릭을 한 번 보냅니다. 손가락 한 개를 위아래로 밀면 스크롤됩니다. 펜 태블릿 모드는 선택한 모니터와 같은 비율의 입력 영역에서 호버·클릭·드래그·Windows Ink 필압을 전달합니다.

## 설치와 연결

1. [GitHub Releases](https://github.com/SJoon99/PenPad/releases)에서 Windows·Android 배포 ZIP을 내려받아 풉니다.
2. PC에서 `PenPad.Receiver.exe`를 실행하고 **PC 모니터**를 고릅니다. 탭에는 `PenPad-Android.apk`를 설치합니다.
3. 같은 Wi‑Fi에서 PC 수신기의 **연결 열기**를 누릅니다. 탭에서 QR을 스캔하고 **연결**을 누릅니다. PC에 등록한 탭 한 대가 입력을 보낼 수 있습니다.
4. USB를 쓰려면 수신기에서 **USB만 사용**을 고릅니다. 탭에서 USB 디버깅을 승인한 뒤 `PenPad-USB.cmd`의 **1**번을 실행하고 탭 앱에서 **USB**로 연결합니다.

단계별 화면과 USB 준비 방법은 [빠른 시작](delivery/README.ko.md)을 참고하세요.

## 소스

- `windows/`에는 C#/.NET 8 WinForms 수신기와 Windows 펜 입력 코드가 있습니다.
- `android/`에는 Java Android 앱과 S펜 입력 영역, QR 스캐너 코드가 있습니다.
- `delivery/`에는 USB 도우미와 설치 안내가 있습니다.

[빌드 방법](BUILD.ko.md) · [변경 기록](CHANGELOG.md)
