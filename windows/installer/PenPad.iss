#ifndef AppVersion
  #error Supply AppVersion on the ISCC command line.
#endif
#ifndef PayloadDir
  #error Supply the absolute path to the extracted Windows bundle as PayloadDir.
#endif

#ifndef InstallerAppId
  #define InstallerAppId "SJoon99.PenPad"
#endif
#ifndef InstallerAppName
  #define InstallerAppName "PenPad"
#endif
#ifndef InstallerDirectoryName
  #define InstallerDirectoryName "PenPad"
#endif

#define RepositoryUrl "https://github.com/SJoon99/PenPad"
#define LatestReleaseUrl RepositoryUrl + "/releases/latest"

[Setup]
AppId={#InstallerAppId}
AppName={#InstallerAppName}
AppVersion={#AppVersion}
AppPublisher=SJoon99
AppPublisherURL={#RepositoryUrl}
AppUpdatesURL={#LatestReleaseUrl}
DefaultDirName={localappdata}\Programs\{#InstallerDirectoryName}
DefaultGroupName={#InstallerAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
CloseApplications=yes
CloseApplicationsFilter=PenPad.Receiver.exe
RestartApplications=no
SetupIconFile=..\Assets\PenPad.ico
UninstallDisplayIcon={app}\PenPad.Receiver.exe
VersionInfoVersion={#AppVersion}
OutputBaseFilename=PenPad-Setup-x64
Compression=lzma2
SolidCompression=yes

[Files]
Source: "{#PayloadDir}\PenPad.Receiver.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#PayloadDir}\PenPad-USB.cmd"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#PayloadDir}\README.ko.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#PayloadDir}\Third-party\DotNet-MIT.txt"; DestDir: "{app}\Third-party"; Flags: ignoreversion
Source: "{#PayloadDir}\Third-party\DotNet-Third-Party-Notices.txt"; DestDir: "{app}\Third-party"; Flags: ignoreversion
Source: "{#PayloadDir}\Third-party\QRCoder-MIT.txt"; DestDir: "{app}\Third-party"; Flags: ignoreversion

[Icons]
Name: "{group}\{#InstallerAppName}"; Filename: "{app}\PenPad.Receiver.exe"; WorkingDir: "{app}"
Name: "{group}\{#InstallerAppName} Updates"; Filename: "{#LatestReleaseUrl}"; IconFilename: "{app}\PenPad.Receiver.exe"

[Run]
Filename: "{app}\PenPad.Receiver.exe"; Description: "Launch {#InstallerAppName}"; Flags: nowait postinstall skipifsilent
