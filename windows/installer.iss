; Inno Setup script for the s-comm Windows installer.
; Build with: scripts/package-windows.ps1

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

#ifndef BuildDir
  #define BuildDir "..\build\windows\x64\runner\Release"
#endif

[Setup]
; Never change the AppId again! Inno Setup uses it to detect an existing
; installation, so that a new installer updates it in place. s-comm has its
; own, so it installs alongside FluffyChat instead of over it.
AppId={{7C2E5B1A-93D4-4F6E-A8B0-2D51C9E3F7A4}
AppName=s-comm
AppVersion={#AppVersion}
AppVerName=s-comm {#AppVersion}
AppPublisher=s-comm contributors
AppPublisherURL=https://github.com/LibertyLutherMoffitt/s-comm
AppSupportURL=https://github.com/LibertyLutherMoffitt/s-comm/issues
AppUpdatesURL=https://github.com/LibertyLutherMoffitt/s-comm/releases
VersionInfoVersion={#AppVersion}
; Per-user installation into %LOCALAPPDATA%\Programs, so that neither the
; installation nor updates require admin rights.
PrivilegesRequired=lowest
DefaultDirName={autopf}\s-comm
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=yes
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\s-comm.exe
LicenseFile=..\LICENSE
OutputDir=..\build\windows\installer
OutputBaseFilename=s-comm-windows-x64-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "german"; MessagesFile: "compiler:Languages\German.isl"
Name: "french"; MessagesFile: "compiler:Languages\French.isl"
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "italian"; MessagesFile: "compiler:Languages\Italian.isl"
Name: "dutch"; MessagesFile: "compiler:Languages\Dutch.isl"
Name: "polish"; MessagesFile: "compiler:Languages\Polish.isl"
Name: "portuguese"; MessagesFile: "compiler:Languages\Portuguese.isl"
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "ukrainian"; MessagesFile: "compiler:Languages\Ukrainian.isl"
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"
Name: "japanese"; MessagesFile: "compiler:Languages\Japanese.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Remove assets of the previous version, which might not exist anymore.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\s-comm"; Filename: "{app}\s-comm.exe"
Name: "{autodesktop}\s-comm"; Filename: "{app}\s-comm.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\s-comm.exe"; Description: "{cm:LaunchProgram,s-comm}"; Flags: nowait postinstall skipifsilent
; s-comm: start it again after an update from the app (lib/s_comm/updater.dart),
; which runs this installer quietly.
Filename: "{app}\s-comm.exe"; Flags: nowait; Check: WizardSilent
