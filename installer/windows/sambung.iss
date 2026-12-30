; Installer Windows. Dijalankan setelah `flutter build windows --release`:
;   iscc /DVersion=1.0.0 /DRedist=<folder Microsoft.VC*.CRT> installer\windows\sambung.iss
; Terpasang untuk pengguna yang sedang masuk, jadi tidak butuh hak admin.
; Brankas di %APPDATA%\Sambung tidak dihapus saat aplikasi dicopot.

[Setup]
AppId=dev.sambung.sambung
AppName=Sambung
AppVersion={#Version}
AppVerName=Sambung {#Version}
AppPublisher=gmbelart
AppPublisherURL=https://github.com/gmbelart/sambung
VersionInfoVersion={#Version}
DefaultDirName={autopf}\Sambung
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
AppMutex=dev.sambung.sambung
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\sambung.exe
UninstallDisplayName=Sambung
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputDir=..\..\dist
OutputBaseFilename=Sambung-{#Version}-Windows

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[InstallDelete]
; Buang sisa versi lama supaya pustaka lama tidak ikut termuat.
Type: filesandordirs; Name: "{app}\data"

[Files]
; dartjni hanya dipakai di Android.
Source: "..\..\build\windows\x64\runner\Release\*"; Excludes: "dartjni.*,*.pdb,*.lib,*.exp"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
; Pustaka Visual C++ yang belum tentu ada di Windows yang baru dipasang.
Source: "{#Redist}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Redist}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Redist}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Sambung"; Filename: "{app}\sambung.exe"
Name: "{autodesktop}\Sambung"; Filename: "{app}\sambung.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\sambung.exe"; Description: "{cm:LaunchProgram,Sambung}"; Flags: nowait postinstall skipifsilent
