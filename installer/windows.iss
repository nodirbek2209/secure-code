; Inno Setup script for the Secure Code Windows installer.
; Built by CI: iscc /DAppVersion=1.0.0 installer\windows.iss
#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif

[Setup]
AppId={{6C1C2B7E-4E52-4E8B-9F3A-5C0D3A7B9E21}
AppName=Secure Code
AppVersion={#AppVersion}
AppPublisher=Secure Code Project
DefaultDirName={autopf}\Secure Code
DefaultGroupName=Secure Code
OutputDir=..\dist
OutputBaseFilename=SecureCode-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
WizardStyle=modern

[Files]
Source: "..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\Secure Code"; Filename: "{app}\SecureCode.exe"
Name: "{autodesktop}\Secure Code"; Filename: "{app}\SecureCode.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked

[Run]
Filename: "{app}\SecureCode.exe"; Description: "Launch Secure Code"; Flags: nowait postinstall skipifsilent
