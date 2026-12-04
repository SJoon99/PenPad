# PenPad macOS 수신기

**개발판 · Intel Mac·Apple Silicon 미테스트** · macOS 15 이상 · Xcode 빌드와 실기기 연결 검증 대기

## 빌드·실행

Xcode 16 이상 · 저장소 루트

```sh
bash macos/build.sh
open out/macos/PenPad.app
```

- **앱** · Universal 2 · Intel `x86_64`와 Apple Silicon `arm64` 포함 대상
- **입력 권한** · 시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용 → PenPad 허용

## 연결

- **Wi-Fi** · Mac과 갤럭시 탭 또는 iPad를 같은 네트워크에 연결 → Mac에서 모니터·주소 선택 → **연결 열기** → 탭에서 QR 스캔
- **Android USB** · Android SDK Platform-Tools와 탭 USB 디버깅 준비 → `adb -d reverse --no-rebind tcp:47123 tcp:47123` → Mac과 탭에서 **USB** 선택 → QR 또는 연결 코드 사용
- **등록 교체** · **탭 등록 해제** → 다시 **연결 열기** → 새 코드 사용

**입력** · 커서·클릭·드래그·스크롤 · 펜 태블릿 모드 호버·필압 이벤트 · macOS 앱별 입력 인식 미테스트

[iPadOS 개발판 · 미테스트](../ios/README.ko.md)
