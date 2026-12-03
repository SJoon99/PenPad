# PenPad 빠른 시작

PenPad를 연결하면 갤럭시 탭이 빈 S펜 입력판이 됩니다. 연결 화면에서 원하는 입력 방식을 고릅니다.

- **터치패드**에서는 입력면 전체를 사용합니다. S펜을 댄 상태에서 움직이면 PC 커서가 움직입니다. 같은 위치를 짧게 두 번 탭하면 왼쪽 클릭이 한 번 발생합니다. 손가락 한 개를 위아래로 밀면 스크롤됩니다. S펜이 닿아 있는 동안에는 손가락 스크롤이 차단됩니다.
- **펜 태블릿**에서는 선택한 모니터와 같은 비율의 영역을 사용합니다. 펜을 띄우면 커서가 움직이고, 화면에 대면 클릭하거나 드래그할 수 있습니다. Windows Ink를 지원하는 앱에는 필압도 전달됩니다.

Windows 10 버전 1809 이상 또는 Windows 11을 쓰는 x64 PC와 Android 9 이상의 S펜 지원 갤럭시 탭이 필요합니다. Windows 수신기에 실행 환경이 포함되어 있습니다.

## 설치

1. 배포 ZIP을 Windows PC의 한 폴더에 풉니다. PC에서는 `PenPad.Receiver.exe`를 실행합니다.
2. 서명된 `PenPad-Android.apk`를 본인 갤럭시 탭으로 옮긴 뒤 **내 파일**에서 열어 설치합니다. 설치 권한을 묻는 경우 본인이 APK를 연 앱에 한해 허용합니다. USB 도우미의 **3**번으로 설치할 수도 있습니다.

## Wi-Fi로 연결

1. PC와 태블릿을 같은 개인 네트워크에 연결합니다. PC는 같은 공유기에 유선 랜으로 연결해도 됩니다.
2. Windows 수신기에서 **PC 모니터**와 **연결 주소**를 고르고 **연결 열기**를 누릅니다. 방화벽 안내가 뜨면 신뢰하는 **개인 네트워크** 접근을 허용합니다.
3. 태블릿 PenPad 앱에서 **Wi-Fi**를 선택합니다. **QR 스캔**으로 수신기의 QR을 읽거나, PC의 **연결 코드 복사**로 얻은 코드를 탭에 붙여넣은 뒤 **연결**을 누릅니다. 연결 코드는 두 기기 사이에서만 사용하세요.
4. 테두리 안에서 S펜을 움직입니다. 다른 모니터를 쓰려면 수신기에서 **중지**를 누른 뒤 모니터를 바꾸고 다시 연결합니다.

## USB 케이블로 연결

1. Windows용 **Google Android SDK Platform-Tools**를 내려받아 풉니다. `adb.exe`가 든 `platform-tools` 폴더를 `PenPad-USB.cmd` 옆에 둡니다. PC에 이미 Android SDK가 설치되어 있으면 그 안의 Platform-Tools를 사용할 수 있습니다. [Google 공식 다운로드](https://developer.android.com/tools/releases/platform-tools)
2. 갤럭시 탭에서 **설정 → 태블릿 정보 → 소프트웨어 정보 → 빌드번호**를 일곱 번 눌러 개발자 옵션을 표시합니다. **설정 → 개발자 옵션 → USB 디버깅**을 켭니다. 데이터 전송을 지원하는 USB 케이블로 연결한 뒤 태블릿을 잠금 해제하고 PC의 USB 디버깅 연결을 승인합니다. [삼성 개발자 옵션 안내](https://developer.samsung.com/health/data/guide/phone-developer-options.html), [Android USB 디버깅 안내](https://developer.android.com/tools/adb#Enabling)
3. 유선으로만 쓰려면 Windows 수신기의 **연결 주소**에서 **USB만 사용**을 고르고 **연결 열기**를 누릅니다. `PenPad-USB.cmd`를 열어 **1**번을 선택합니다. 태블릿 PenPad 앱에서 **USB**를 고른 뒤 수신기의 QR을 스캔하거나 연결 코드를 붙여넣고 **연결**을 누릅니다. 입력은 USB 케이블로 전달됩니다. [Google ADB 포트 역방향 연결 안내](https://developer.android.com/develop/ui/views/layout/webapps/access-local-server)
4. 케이블을 다시 꽂았을 때 연결이 안 되면 **1**번을 다시 실행합니다. USB 경로를 정리하려면 케이블이 연결된 상태에서 **2**번을 선택합니다.

## 연결 상태 확인

- **USB 연결 실패**가 표시되면 태블릿 잠금을 풀고 디버깅 승인 창을 확인합니다. PC에 다른 Android 기기가 USB로 연결되어 있으면 PenPad에 쓸 탭만 연결한 뒤 다시 시도합니다.
- **다른 탭으로 교체**할 때는 Windows 수신기에서 **탭 등록 해제**를 누르고 새 코드를 사용합니다. PC 한 대에 등록 가능한 탭은 한 대입니다.
- **필압 확인**은 Windows Ink 필압을 사용하는 브러시로 같은 선을 가볍게, 강하게 그려 비교합니다. 실제 필압과 호버 감도는 탭의 S펜과 Windows 앱에 따라 달라질 수 있습니다.
