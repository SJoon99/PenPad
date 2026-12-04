# PenPad Linux 수신기

**개발판** · x86‑64·ARM64 공통 소스와 설치 패키지 · 실제 데스크톱과 탭 연결 미테스트

- **검증** · Ubuntu 24.04 x86‑64·ARM64 VM · TLS 연결과 커서·스크롤·호버·필압 전달

- **환경** · Python 3.10 이상 · OpenSSL · python-evdev · `/dev/uinput`
- **Wi-Fi** · 갤럭시 탭 또는 iPad · PC와 같은 네트워크
- **USB** · 갤럭시 탭 · ADB 및 USB 디버깅
- **입력** · 터치패드 이동·클릭·드래그·스크롤 · 펜 태블릿 호버·필압

## 설치

Ubuntu·Debian 패키지 · 저장소 루트에서 실행

```sh
sh linux/build_deb.sh
sudo apt install ./out/linux/PenPad-Linux.deb
```

소스로 바로 실행할 경우 패키지 대신 의존성과 장치 접근 규칙 설치

```sh
sudo apt install python3-evdev openssl
sudo install -m 644 linux/70-penpad-uinput.rules /etc/udev/rules.d/70-penpad-uinput.rules
sudo install -m 644 linux/penpad.conf /etc/modules-load.d/penpad.conf
```

설치 후 한 번 적용

```sh
sudo udevadm control --reload-rules
sudo modprobe uinput
sudo udevadm trigger --action=add --subsystem-match=misc --sysname-match=uinput
sudo udevadm settle
```

- **권한** · 로컬 데스크톱 로그인 계정으로 실행 · `test -w /dev/uinput`으로 확인
- **선택 패키지** · Wayland 자동 감지 `wayland-utils` · X11 자동 감지 `x11-xserver-utils` · 터미널 QR `qrencode`

## 연결

패키지 설치 시 `penpad-receiver` · 소스로 실행 시 `python3 linux/penpad.py`

**Wi-Fi**

1. `ip -4 -br address`로 탭과 같은 네트워크에 있는 PC 주소 확인
2. `penpad-receiver --bind 192.168.1.10` 실행 · 주소는 PC에 맞게 변경
3. 탭 앱에서 **Wi-Fi** 선택 → QR 스캔 또는 연결 코드 붙여넣기 → **연결**

**Android USB**

1. 케이블 연결 → 탭에서 USB 디버깅 승인 → `adb -d get-state`로 확인
2. `adb -d reverse --no-rebind tcp:47123 tcp:47123`
3. `penpad-receiver --usb` 실행 → 탭 앱에서 **USB** 선택 → 새 연결 코드 입력

## 화면·등록

- **화면 비율** · Wayland 단일 화면 또는 X11 기본 화면 자동 감지 · 직접 지정 시 실행 명령 뒤에 `--display 2560x1440` 추가
- **모니터 여러 대** · 데스크톱의 태블릿 설정에서 `PenPad Tablet`의 출력 선택 · 같은 화면 크기를 `--display`에 지정
- **등록 탭 교체** · 수신기 종료 → 기존 실행 명령 뒤에 `--reset-pairing` 추가 → 새 코드 사용
- **버전 확인** · 시작 화면 또는 `penpad-receiver --version`

[iPadOS 개발판 · 미테스트](../ios/README.ko.md)
