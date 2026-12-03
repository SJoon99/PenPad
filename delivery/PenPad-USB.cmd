@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "PENPAD_PORT=tcp:47123"
set "PENPAD_APK=%~dp0PenPad-Android.apk"
set "PENPAD_ADB="
set "PENPAD_INTERACTIVE=0"
set "PENPAD_RESULT=0"

if "%~1"=="" set "PENPAD_INTERACTIVE=1"
if exist "%~dp0platform-tools\adb.exe" set "PENPAD_ADB=%~dp0platform-tools\adb.exe"
if not defined PENPAD_ADB if defined ANDROID_HOME if exist "%ANDROID_HOME%\platform-tools\adb.exe" set "PENPAD_ADB=%ANDROID_HOME%\platform-tools\adb.exe"
if not defined PENPAD_ADB if defined ANDROID_SDK_ROOT if exist "%ANDROID_SDK_ROOT%\platform-tools\adb.exe" set "PENPAD_ADB=%ANDROID_SDK_ROOT%\platform-tools\adb.exe"
if not defined PENPAD_ADB if exist "%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe" set "PENPAD_ADB=%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"
if not defined PENPAD_ADB for /f "delims=" %%A in ('where.exe $PATH:adb.exe 2^>nul') do if not defined PENPAD_ADB set "PENPAD_ADB=%%A"
if not defined PENPAD_ADB goto missing_adb

if "%PENPAD_INTERACTIVE%"=="1" goto menu
if /i "%~1"=="connect" goto connect
if /i "%~1"=="disconnect" goto disconnect
if /i "%~1"=="install" goto install_apk
echo Usage: PenPad-USB.cmd [connect^|disconnect^|install]
exit /b 2

:menu
echo.
echo PenPad USB
echo 1. Connect the USB route
echo 2. Remove the USB route
echo 3. Install or update PenPad-Android.apk
echo Q. Quit
"%SystemRoot%\System32\choice.exe" /N /C 123Q /M "Select an action [1/2/3/Q]: "
if errorlevel 4 exit /b %PENPAD_RESULT%
if errorlevel 3 goto install_apk
if errorlevel 2 goto disconnect
if errorlevel 1 goto connect
exit /b %PENPAD_RESULT%

:connect
call :check_usb
if errorlevel 1 goto failed
call :check_route
if errorlevel 1 goto failed
if /i "%PENPAD_ROUTE%"=="matching" goto connected
if /i "%PENPAD_ROUTE%"=="different" goto occupied
"%PENPAD_ADB%" -d reverse --no-rebind %PENPAD_PORT% %PENPAD_PORT%
if errorlevel 1 goto failed

:connected
echo USB route is ready. Start the Windows receiver and choose USB in the tablet app.
goto succeeded

:disconnect
call :check_usb
if errorlevel 1 goto failed
call :check_route
if errorlevel 1 goto failed
if /i "%PENPAD_ROUTE%"=="different" goto occupied
if /i "%PENPAD_ROUTE%"=="missing" goto disconnected
"%PENPAD_ADB%" -d reverse --remove %PENPAD_PORT%
if errorlevel 1 goto failed

:disconnected
echo PenPad USB route is clear.
goto succeeded

:install_apk
if not exist "%PENPAD_APK%" goto missing_apk
call :check_usb
if errorlevel 1 goto failed
"%PENPAD_ADB%" -d install -r "%PENPAD_APK%"
if errorlevel 1 goto failed
echo PenPad APK installation completed.
goto succeeded

:check_usb
set "PENPAD_DEVICE_READY="
for /f "delims=" %%A in ('^""%PENPAD_ADB%" -d get-state^"') do if "%%A"=="device" set "PENPAD_DEVICE_READY=1"
if defined PENPAD_DEVICE_READY exit /b 0
echo Connect only your tablet by USB, unlock it, and approve this PC for USB debugging.
echo Attached ADB devices:
"%PENPAD_ADB%" devices -l
exit /b 1

:check_route
set "PENPAD_ROUTE=missing"
set "PENPAD_ROUTE_READ="
for /f "tokens=1-3" %%A in ('^""%PENPAD_ADB%" -d reverse --list ^&^& echo PENPAD_ROUTE_OK^"') do (
    if "%%A"=="PENPAD_ROUTE_OK" set "PENPAD_ROUTE_READ=1"
    if "%%B"=="%PENPAD_PORT%" (
        if "%%C"=="%PENPAD_PORT%" (
            set "PENPAD_ROUTE=matching"
        ) else (
            set "PENPAD_ROUTE=different"
        )
    )
)
if not defined PENPAD_ROUTE_READ exit /b 1
exit /b 0

:occupied
echo Port 47123 is assigned to a different ADB reverse route. Check adb -d reverse --list.
goto failed

:missing_apk
echo Place PenPad-Android.apk next to this USB helper and try again.
goto failed

:missing_adb
echo Google Android SDK Platform-Tools is required for USB.
echo Download it from https://developer.android.com/tools/releases/platform-tools
echo Put the extracted platform-tools folder next to this file or add it to PATH.
if "%PENPAD_INTERACTIVE%"=="1" pause
exit /b 1

:failed
set "PENPAD_RESULT=1"
if "%PENPAD_INTERACTIVE%"=="1" goto menu
exit /b 1

:succeeded
set "PENPAD_RESULT=0"
if "%PENPAD_INTERACTIVE%"=="1" goto menu
exit /b 0
