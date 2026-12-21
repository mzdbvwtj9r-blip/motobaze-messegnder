; Windows installer for Motobaze (Inno Setup 6).
; Built by .github/workflows/build.yml after `flutter build windows --release`:
;   iscc /DAppVersion=1.0.0 windows\installer\motobaze.iss

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define BuildDir "..\..\build\windows\x64\runner\Release"

[Setup]
; Keep this AppId forever: Windows uses it to recognise updates of the same app.
AppId={{7C1E5B2A-4F3D-4E8B-9A61-3D2F8B6E0C51}
AppName=Motobaze
AppVersion={#AppVersion}
AppPublisher=Motobaze
AppPublisherURL=https://github.com/mzdbvwtj9r-blip/motobaze-messegnder
DefaultDirName={autopf}\Motobaze
DefaultGroupName=Motobaze
DisableProgramGroupPage=yes
; Lets people install just for themselves without an administrator password.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\motobaze.exe
UninstallDisplayName=Motobaze
OutputDir=..\..\..\dist
OutputBaseFilename=Motobaze-{#AppVersion}-windows-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Motobaze"; Filename: "{app}\motobaze.exe"
Name: "{autodesktop}\Motobaze"; Filename: "{app}\motobaze.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\motobaze.exe"; Description: "{cm:LaunchProgram,Motobaze}"; Flags: nowait postinstall skipifsilent
