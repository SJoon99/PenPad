<p align="center">
  <img src="android/src/main/res/mipmap-xxxhdpi/ic_penpad.png" width="88" height="88" alt="PenPad 아이콘">
</p>

<h1 align="center">PenPad</h1>

<p align="center">PC 화면을 보며 갤럭시 탭과 iPad를 펜 입력판으로</p>

<p align="center">
  <a href="https://github.com/SJoon99/PenPad/releases/latest">Windows·Android 다운로드</a>
  · <a href="delivery/README.ko.md">빠른 시작</a>
  · <a href="linux/README.ko.md">Linux 개발판</a>
  · <a href="macos/README.ko.md">macOS 개발판</a>
  · <a href="ios/README.ko.md">iPadOS 개발판</a>
  · <a href="CHANGELOG.md">변경 기록</a>
</p>

## PC 수신기 호환성

| 운영체제 | x86‑64 | ARM64 |
| --- | --- | --- |
| Windows | 수신기·설치 파일 빌드 확인 · 기존 조합 사용 확인 | 네이티브 수신기·설치 파일 빌드 확인 · 실기기 **미테스트** |
| [Linux](linux/README.ko.md) | Ubuntu VM 입력 검증 · 실제 데스크톱·탭 **미테스트** | Ubuntu VM 입력 검증 · 실제 데스크톱·탭 **미테스트** |
| [macOS 15 이상](macos/README.ko.md) | Intel Mac · 빌드·실기기 **미테스트** | Apple Silicon · 빌드·실기기 **미테스트** |

> **iOS/iPadOS 미테스트** · iPad 송신기 개발판 · Xcode 빌드와 실기기 검증 대기. [iPad 설치·연결 안내](ios/README.ko.md)

## 실행 화면

| Windows 수신기 · 예시 QR | 갤럭시 탭 연결 화면 |
| :---: | :---: |
| <img src="docs/images/windows-receiver.png" width="360" alt="PenPad Windows 수신기의 모니터 선택 및 연결 화면"> | <img src="docs/images/android-connect.png" width="440" alt="갤럭시 탭용 PenPad 앱의 Wi-Fi·USB와 입력 모드 선택 화면"> |

## Windows·갤럭시 탭 설치·연결

- **지원 기기** — Windows 10(1809 이상)·11 x64 · Android 9 이상 S펜 지원 갤럭시 탭
- **PC** — `PenPad-Setup-x64.exe` 실행 → 시작 메뉴 **PenPad** → PC 모니터 선택. ARM64 설치 파일은 [소스 빌드](BUILD.ko.md#windows-x64arm64)
- **탭** — APK 열기 → **설치** 또는 **업데이트**

```mermaid
flowchart LR
    tab["갤럭시 탭 · iPad"] -->|"Wi-Fi 또는 Android USB"| pc["Windows · Linux · macOS 수신기"]
    pc --> output["PC의 커서 · 스크롤 · 필압"]
```

| 연결 | 순서 |
| --- | --- |
| **Wi-Fi** | PC와 탭을 같은 네트워크에 연결 → PC **연결 열기** → 탭 **Wi-Fi** → QR 스캔 → **연결** |
| **USB** | 탭 USB 디버깅 승인 → PC **USB만 사용 → 연결 열기** → **USB 통로 준비됨** → 탭 **USB** 연결 |

**USB 자동 복구** — Windows 수신기 0.2.4 이상 · 케이블을 다시 꽂으면 수신기가 통로 복구 · 탭에서 **연결**. [Platform-Tools 준비·이전 버전 안내](delivery/README.ko.md)

## 조작

| 모드 | 입력 | 동작 |
| --- | --- | --- |
| 터치패드 | S펜을 대고 이동 | 커서 이동 |
| 터치패드 | 같은 곳에 S펜 빠르게 두 번 탭 | 왼쪽 클릭 |
| 터치패드 | 두 번째 탭에서 펜을 댄 채 이동 | 드래그 · 펜을 떼면 놓기 |
| 터치패드 | 손가락 한두 개로 위아래 밀기 | 세로 스크롤 |
| 펜 태블릿 | 펜을 띄우거나 화면에 대기 | 호버 · 클릭 · 드래그 · 필압 |

- **터치패드** — 탭 입력면 전체 사용 · 펜 접촉 중 손가락 스크롤 일시 중지
- **펜 태블릿** — 선택한 PC 모니터 비율에 맞춘 입력 영역

## 업데이트·버전 확인

- **업데이트** — 시작 메뉴 **PenPad Updates** → Windows 설치 파일 실행 → 탭 APK **업데이트**
- **버전 확인** — Windows 창 제목 · macOS 창의 버전 표시 · 갤럭시 탭 연결 화면과 상태 줄 · Linux 시작 화면

[소스 빌드](BUILD.ko.md) · [변경 기록](CHANGELOG.md)
