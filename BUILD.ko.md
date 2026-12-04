# 소스 빌드

## Windows x64·ARM64

- 준비물 — .NET 8 SDK · Inno Setup 7 (`ISCC.exe`)
- 실행 위치 — 저장소 루트

```powershell
$version = ([xml](Get-Content -Raw windows/PenPad.csproj)).Project.PropertyGroup.Version
$output = (New-Item -ItemType Directory -Path release -Force).FullName
foreach ($arch in 'x64', 'arm64') {
    $rid = "win-$arch"
    $publish = "publish/$rid"
    dotnet publish windows/PenPad.csproj -c Release -r $rid --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -o $publish
    if ($LASTEXITCODE -ne 0) { throw "Publish failed for $rid" }

    $payload = (Resolve-Path $publish).Path
    Copy-Item -LiteralPath delivery/PenPad-USB.cmd,delivery/README.ko.md -Destination $payload
    Copy-Item -LiteralPath Third-party -Destination $payload -Recurse -Force
    ISCC.exe "/DAppVersion=$version" "/DPayloadDir=$payload" "/DTargetArchitecture=$arch" "/O$output" windows/installer/PenPad.iss
    if ($LASTEXITCODE -ne 0) { throw "Installer build failed for $rid" }
}
```

- 산출물 — `release/PenPad-Setup-x64.exe` · `release/PenPad-Setup-arm64.exe`
- 덮어쓰기 조건 — 기존 `AppId` 유지

## Android APK

- 준비물 — Python · JDK 17 · SDK Platform 35 · Build-Tools 35.0.0 · ZXing Core 3.5.3
- 키스토어 별칭 — `penpad`
- 키스토어·개인 키 비밀번호 — 같은 값, `PENPAD_KEY_PASSWORD` 환경 변수

```powershell
python build_android.py --jdk <JDK폴더> --android-jar <android.jar> --build-tools <Build-Tools폴더> --zxing <ZXing-JAR> --zxing-license Third-party/ZXing-Apache-2.0.txt --keystore <penpad.p12> --output PenPad-Android.apk
```

- 산출물 — `PenPad-Android.apk`
- 덮어쓰기 조건 — 이전 APK와 같은 서명 키
- 배포 제외 — 개인 서명 키 · 페어링 정보

## iPadOS 개발판

- Xcode 프로젝트 — `ios/PenPad.xcodeproj`
- iOS/iPadOS 미테스트 · [빌드 및 설치 안내](ios/README.ko.md)

## Linux 개발판

- Debian·Ubuntu 패키지 — `sh linux/build_deb.sh` → `out/linux/PenPad-Linux.deb` · x86‑64·ARM64 공통
- 소스 실행 — `python3 linux/penpad.py` · [설치 및 연결 안내](linux/README.ko.md)
- 호환성 테스트 — `python3 -m unittest discover -s linux/tests -v`

## macOS 개발판

- 준비물 — macOS 15 이상 · Xcode 16 이상
- Universal 2 빌드 — `bash macos/build.sh` → `out/macos/PenPad.app`
- 아키텍처 확인 — `lipo -archs out/macos/PenPad.app/Contents/MacOS/PenPadReceiver`
- 서명 — 로컬용 임시 서명 기본 · 배포용 서명 지정 `PENPAD_CODESIGN_IDENTITY`
- 연결 규격 테스트 — `mkdir -p out && swiftc macos/PenPadReceiver/Wire.swift macos/tests/main.swift -o out/penpad-wire-tests && out/penpad-wire-tests`
- 연결·손쉬운 사용 권한 — [macOS 설치 및 연결 안내](macos/README.ko.md)
