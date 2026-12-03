# PenPad for iPad

> **iOS/iPadOS 미테스트** — Xcode 빌드·시뮬레이터·실기기 검증 대기.

PC 화면을 보며 iPad를 Apple Pencil 입력판으로 사용. Windows 수신기와 같은 로컬 네트워크에서 연결.

## 준비

- iPadOS 18 이상 · iPad와 호환되는 Apple Pencil
- Windows PenPad 수신기 0.2.2 이상 · [최신 Windows 설치 파일](https://github.com/SJoon99/PenPad/releases/latest)
- Mac의 Xcode 16 이상 · 개인 기기 서명용 Apple 계정

## 설치·연결

1. Xcode에서 `PenPad.xcodeproj` 열기 → **Signing & Capabilities** → 본인 팀 선택
2. 기기 목록에서 연결한 iPad 선택 → **Run**
3. PC와 iPad를 같은 Wi-Fi에 연결 → Windows 수신기에서 모니터·로컬 주소 선택 → **연결 열기**
4. iPad에서 로컬 네트워크 접근 허용 → PC에 표시된 QR 스캔 또는 연결 코드 붙여넣기 → **연결**

## 입력

| 모드 | 조작 |
| --- | --- |
| 터치패드 | Pencil을 대고 커서 이동 · 두 번 탭으로 클릭 · 두 번째 탭을 유지한 채 드래그 |
| 스크롤 | 손가락 한두 개로 위아래 밀기 |
| 펜 태블릿 | PC 모니터 비율에 맞춘 입력 영역 · 접촉·드래그 · 지원 기기에서 호버·필압 |

QR 스캔이 어려운 기기에서는 PC의 **연결 코드 복사** 사용. PC당 등록 탭 한 대. 기기 교체 시 Windows의 **탭 등록 해제** 후 새 QR로 연결.
