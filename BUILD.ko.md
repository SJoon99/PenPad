# PenPad 소스 빌드

Windows 수신기는 .NET 8 SDK와 WinForms를 사용합니다. Windows x64 단일 실행 파일을 생성하려면 소스 폴더에서 다음 명령을 실행합니다.

```powershell
dotnet publish windows/PenPad.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -o publish
```

## Windows 설치 프로그램

위 명령으로 만든 `publish` 폴더에 설치 안내, USB 도우미와 사용권 문서를 넣습니다. Inno Setup 7의 `ISCC.exe`를 실행할 수 있는 PowerShell에서 다음 명령을 실행합니다.

```powershell
$version = ([xml](Get-Content -Raw windows/PenPad.csproj)).Project.PropertyGroup.Version
$payload = (Resolve-Path publish).Path
$output = (New-Item -ItemType Directory -Path release -Force).FullName
Copy-Item -LiteralPath delivery/PenPad-USB.cmd,delivery/README.ko.md -Destination $payload
Copy-Item -LiteralPath Third-party -Destination $payload -Recurse -Force
ISCC.exe "/DAppVersion=$version" "/DPayloadDir=$payload" "/O$output" windows/installer/PenPad.iss
```

`release/PenPad-Setup-x64.exe`를 해당 버전의 GitHub 릴리스에 첨부합니다. 기존 설치를 갱신할 수 있도록 `AppId`는 버전이 바뀌어도 유지합니다.

## Android APK

Android 앱 빌드에는 Python, JDK 17, Android SDK Platform 35의 `android.jar`, Build-Tools 35.0.0, ZXing Core 3.5.3 JAR가 필요합니다. 본인 키스토어에 `penpad` 별칭을 만들고, 키스토어와 개인 키에 같은 비밀번호를 지정합니다. 비밀번호는 `PENPAD_KEY_PASSWORD` 환경 변수로 전달합니다.

```powershell
python build_android.py --jdk <JDK폴더> --android-jar <android.jar> --build-tools <Build-Tools폴더> --zxing <ZXing-JAR> --zxing-license Third-party/ZXing-Apache-2.0.txt --keystore <penpad.p12> --output PenPad-Android.apk
```

같은 앱을 덮어쓰려면 이전 APK와 같은 서명 키를 써야 합니다. 배포 ZIP에는 개인 서명 키나 페어링 정보를 담지 않습니다.
