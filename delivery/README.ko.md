# PenPad 빠른 시작

Windows 10(1809 이상)·11 x64 · Android 9 이상 S펜 지원 갤럭시 탭

## 설치·업데이트

1. **PC 먼저** → `PenPad-Setup-x64.exe` 실행 → 시작 메뉴 **PenPad**
2. **탭** → APK 열기 → **설치** 또는 **업데이트**

- 다음 업데이트 → 시작 메뉴 **PenPad Updates** → 새 설치 파일
- 버전 확인 → PC 창 제목 · 탭 연결 화면과 상태 줄
- [최신 설치 파일](https://github.com/SJoon99/PenPad/releases/latest)

## 연결

**Wi-Fi**

1. PC·탭 → 같은 공유기
2. PC → 모니터·주소 선택 → **연결 열기**
3. 탭 → **Wi-Fi** → QR 스캔 또는 연결 코드 붙여넣기 → **연결**

**USB**

1. PC → `platform-tools` 폴더를 `PenPad-USB.cmd` 옆에 배치 [다운로드](https://developer.android.com/tools/releases/platform-tools)
2. 탭 → **설정 → 태블릿 정보 → 소프트웨어 정보 → 빌드번호** 7회 탭
3. 탭 → **설정 → 개발자 옵션 → USB 디버깅** → 데이터 케이블 연결 → 디버깅 승인
4. PC → **USB만 사용 → 연결 열기** → **USB 통로 준비됨** 확인 (Windows 수신기 0.2.4 이상)
5. 탭 → **USB** → QR 스캔 또는 연결 코드 붙여넣기 → **연결**

## 조작

- **터치패드**
  - 커서 → S펜을 대고 움직이기
  - 클릭 → 같은 곳에 빠르게 두 번 탭
  - 드래그 → 두 번째 탭에서 펜을 댄 채 이동, 떼서 놓기
  - 세로 스크롤 → 손가락 한 개나 두 개로 밀기
- **펜 태블릿** → 모니터 비율에 맞춘 영역 · 호버·클릭·드래그·필압(Windows Ink)

## 연결 문제

- Windows 수신기 0.2.5 이상 → 포트 자동 선택 · 저장된 포트와 다르면 **연결 열기** 후 QR 다시 스캔
- 케이블 재연결 → Windows 수신기에서 USB 통로 자동 복구 → 탭에서 **연결**
- Windows 수신기 0.2.3 이하 → `PenPad-USB.cmd` **1번**으로 USB 통로 열기
- 탭 교체 → PC의 **탭 등록 해제** → 새 QR로 연결
