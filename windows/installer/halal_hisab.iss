; Windows installer for Halal Hisab (Inno Setup 6). Built by GitHub Actions:
;   iscc /DAppVersion=0.4.5 /DBuildNumber=30 /DSourceDir=..\..\build\windows\x64\runner\Release halal_hisab.iss
; Installs for the current Windows user only (no administrator rights needed).
; Installing a new version over the old one keeps all data (the data lives in
; %APPDATA%\Nasirul Islam\Halal Hisab, not in the program folder).

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef BuildNumber
  #define BuildNumber "0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{A37BCD8C-DE09-4496-A491-668907829E4D}
AppName=Halal Hisab
AppVersion={#AppVersion}
AppVerName=Halal Hisab {#AppVersion}
AppPublisher=Nasirul Islam
DefaultDirName={localappdata}\Programs\Halal Hisab
DefaultGroupName=Halal Hisab
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\dist
OutputBaseFilename=halal-hisab-{#AppVersion}-build{#BuildNumber}-windows-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\HalalHisab.exe
UninstallDisplayName=Halal Hisab
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Halal Hisab"; Filename: "{app}\HalalHisab.exe"
Name: "{autodesktop}\Halal Hisab"; Filename: "{app}\HalalHisab.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\HalalHisab.exe"; Description: "Open Halal Hisab now"; Flags: nowait postinstall skipifsilent
