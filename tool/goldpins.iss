; SPDX-License-Identifier: GPL-3.0-or-later
;
; Inno Setup 6 script for the Goldpins Windows x64 installer.
; Invoked by tool\build_windows_portable.ps1 with:
;   ISCC.exe /DAppVersion=<version> /DAppBuild=<build> /DSourceDir=<staged_dir> /DOutputDir=<out_dir> /DOutputBase=<base_name> tool\goldpins.iss

#ifndef AppVersion
  #define AppVersion "2026.12.1"
#endif
#ifndef AppBuild
  #define AppBuild "1"
#endif
#ifndef SourceDir
  #error "SourceDir must be passed via /DSourceDir=..."
#endif
#ifndef OutputDir
  #define OutputDir "..\build\direct"
#endif
#ifndef OutputBase
  #define OutputBase "Goldpins-windows-x64-setup"
#endif

[Setup]
AppId={{A7E6429B-5F2C-4D81-9F63-8A7C9E1B42F1}
AppName=Goldpins
AppVersion={#AppVersion}
AppVerName=Goldpins {#AppVersion} (build {#AppBuild})
AppPublisher=Luckico
AppPublisherURL=https://github.com/luckico/Goldpins-OSS
AppSupportURL=https://github.com/luckico/Goldpins-OSS/issues
AppUpdatesURL=https://github.com/luckico/Goldpins-OSS/releases
DefaultDirName={autopf}\Goldpins
DefaultGroupName=Goldpins
AllowNoIcons=yes
LicenseFile={#SourceDir}\LICENSE
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBase}
SetupIconFile=..\apps\goldpins\windows\runner\resources\app_icon.ico
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=force
RestartApplications=yes
UninstallDisplayIcon={app}\goldpins.exe

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Goldpins"; Filename: "{app}\goldpins.exe"
Name: "{autodesktop}\Goldpins"; Filename: "{app}\goldpins.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\goldpins.exe"; Description: "{cm:LaunchProgram,Goldpins}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\goldpins.exe"; Flags: nowait skipifnotsilent; Check: ShouldRelaunchAfterSilentUpgrade

[Code]
function ShouldRelaunchAfterSilentUpgrade: Boolean;
begin
  Result := WizardSilent and (Pos('/VERYSILENT', UpperCase(GetCmdTail)) = 0);
end;
