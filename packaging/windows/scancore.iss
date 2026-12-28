; Inno Setup script for the Windows installer. The release workflow passes
; /DAppVersion=x.y.z, /DSourceDir=<windeployqt output> and /DArch=x64 or
; arm64. Both are one app to Windows (the same AppId), so either installer
; takes the place of the other.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\dist\windows"
#endif
#ifndef Arch
  #define Arch "x64"
#endif

[Setup]
AppId={{6B0C7E9E-2D51-4C1B-9E1B-5C0A3E2D7F41}
AppName=SCANCORE
AppVersion={#AppVersion}
AppPublisher=Medium Dev
AppPublisherURL=https://github.com/medium-gh/scancore
AppSupportURL=https://github.com/medium-gh/scancore/issues
DefaultDirName={autopf}\SCANCORE
DefaultGroupName=SCANCORE
DisableProgramGroupPage=yes
OutputBaseFilename=SCANCORE-{#AppVersion}-windows-{#Arch}-setup
SetupIconFile=scancore.ico
UninstallDisplayIcon={app}\scancore.exe
Compression=lzma2/max
SolidCompression=yes
#if Arch == "arm64"
; Windows 11: extensions run in an x64 Java, which Windows 10 on ARM does
; not start.
ArchitecturesAllowed=arm64
ArchitecturesInstallIn64BitMode=arm64
MinVersion=10.0.22000
#else
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
#endif
PrivilegesRequiredOverridesAllowed=dialog
WizardStyle=modern
ChangesAssociations=yes
; A running SCANCORE (an in-app update quits it as the installer starts) is
; closed through the Restart Manager, and ended if it does not close: up
; to 2.16.20 quitting could take minutes. [Run] starts the new version, so
; the Restart Manager starts nothing again.
CloseApplications=force
RestartApplications=no
LicenseFile=..\..\LICENSE

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Registry]
; .sct theme files open in SCANCORE, which offers to use the theme.
Root: HKA; Subkey: "Software\Classes\.sct"; ValueType: string; ValueName: ""; ValueData: "SCANCORE.Theme"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\Classes\SCANCORE.Theme"; ValueType: string; ValueName: ""; ValueData: "SCANCORE theme"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\SCANCORE.Theme\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\scancore.exe,0"
Root: HKA; Subkey: "Software\Classes\SCANCORE.Theme\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\scancore.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\Applications\scancore.exe\SupportedTypes"; ValueType: string; ValueName: ".sct"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\Applications\scancore.exe\SupportedTypes"; ValueType: string; ValueName: ".cbz"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\Applications\scancore.exe\SupportedTypes"; ValueType: string; ValueName: ".epub"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\Applications\scancore.exe\SupportedTypes"; ValueType: string; ValueName: ".fb2"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\Applications\scancore.exe\SupportedTypes"; ValueType: string; ValueName: ".mobi"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\Applications\scancore.exe\SupportedTypes"; ValueType: string; ValueName: ".azw3"; ValueData: ""

; The name and picture of its notifications, which SCANCORE writes itself.
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\MediumDev.SCANCORE"; Flags: dontcreatekey uninsdeletekey

; Links SCANCORE answers: its own and the one-tap "add repository" links
; repository pages publish for Mihon, Tachiyomi, Aniyomi and LNReader.
Root: HKA; Subkey: "Software\Classes\scancore"; ValueType: string; ValueName: ""; ValueData: "URL:scancore link"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\scancore"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\scancore\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\scancore.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\tachiyomi"; ValueType: string; ValueName: ""; ValueData: "URL:tachiyomi link"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\tachiyomi"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\tachiyomi\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\scancore.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\mihon"; ValueType: string; ValueName: ""; ValueData: "URL:mihon link"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\mihon"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\mihon\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\scancore.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\aniyomi"; ValueType: string; ValueName: ""; ValueData: "URL:aniyomi link"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\aniyomi"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\aniyomi\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\scancore.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\lnreader"; ValueType: string; ValueName: ""; ValueData: "URL:lnreader link"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\lnreader"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\lnreader\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\scancore.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\cloudstreamrepo"; ValueType: string; ValueName: ""; ValueData: "URL:cloudstreamrepo link"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\cloudstreamrepo"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\cloudstreamrepo\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\scancore.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\mana"; ValueType: string; ValueName: ""; ValueData: "URL:mana link"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\mana"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\mana\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\scancore.exe"" ""%1"""

[Icons]
Name: "{autoprograms}\SCANCORE"; Filename: "{app}\scancore.exe"
Name: "{autodesktop}\SCANCORE"; Filename: "{app}\scancore.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\scancore.exe"; Description: "{cm:LaunchProgram,SCANCORE}"; Flags: nowait postinstall skipifsilent
; In-app updates run the installer silently; start the new version afterwards,
; as you, not as the administrator the installer may have become.
Filename: "{app}\scancore.exe"; Flags: nowait skipifnotsilent runasoriginaluser

[Code]
// SCANCORE can be installed twice, for you and for everyone, in two folders.
// An update then went to one copy while your shortcut kept opening the other,
// so every start offered the same update again. Once this install is done,
// the other copy goes, unless it is newer. Your library and settings live in
// AppData, not in either folder, so they stay.
const
  UninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{6B0C7E9E-2D51-4C1B-9E1B-5C0A3E2D7F41}_is1';

// The next number of a dotted version, taken off its front.
function TakeNumber(var Version: String): Integer;
var
  Dot: Integer;
begin
  Dot := Pos('.', Version);
  if Dot = 0 then begin
    Result := StrToIntDef(Version, 0);
    Version := '';
  end else begin
    Result := StrToIntDef(Copy(Version, 1, Dot - 1), 0);
    Delete(Version, 1, Dot);
  end;
end;

function NotNewer(Other, Ours: String): Boolean;
var
  I, A, B: Integer;
begin
  Result := True;
  for I := 1 to 4 do begin
    A := TakeNumber(Other);
    B := TakeNumber(Ours);
    if A <> B then begin
      Result := A < B;
      Exit;
    end;
  end;
end;

procedure RemoveOtherCopy;
var
  Root, Code: Integer;
  Location, Version, Uninstaller: String;
begin
  // The copy for everyone can only be removed as an administrator.
  if IsAdminInstallMode then
    Root := HKCU
  else if IsAdmin then
    Root := HKLM
  else
    Exit;
  if not RegKeyExists(Root, UninstallKey) then
    Exit;
  if not RegQueryStringValue(Root, UninstallKey, 'InstallLocation', Location) then
    Location := '';
  if (Location <> '') and (CompareText(RemoveBackslashUnlessRoot(Location), RemoveBackslashUnlessRoot(ExpandConstant('{app}'))) = 0) then
    Exit;
  if not RegQueryStringValue(Root, UninstallKey, 'UninstallString', Uninstaller) then
    Uninstaller := '';
  Uninstaller := RemoveQuotes(Uninstaller);
  // A record of a copy that is not there (an empty key 2.20 left, a folder
  // deleted by hand): only the record goes, so it is not taken for an
  // install again.
  if (Location = '') or not FileExists(AddBackslash(Location) + 'scancore.exe') or (Uninstaller = '') or not FileExists(Uninstaller) then begin
    Log('Removing the record of a copy of SCANCORE that is not there: ' + Location);
    RegDeleteKeyIncludingSubkeys(Root, UninstallKey);
    Exit;
  end;
  if not RegQueryStringValue(Root, UninstallKey, 'DisplayVersion', Version) then
    Version := '0';
  if not NotNewer(Version, '{#AppVersion}') then
    Exit;
  Log('Removing the other copy of SCANCORE ' + Version + ' in ' + Location);
  if not Exec(Uninstaller, '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART', '', SW_HIDE, ewWaitUntilTerminated, Code) then
    Log('Could not start its uninstaller');
end;

// What the copy being replaced deployed goes before the new files come:
// a file an older version left that this one no longer ships (an old Qt
// plugin, a renamed library) can keep SCANCORE from starting. Only in a
// folder with scancore.exe in it, and only what SCANCORE puts there; your
// library and settings are in AppData, not here.
procedure ClearOldFiles;
var
  App, Names, Name: String;
  Comma: Integer;
begin
  App := RemoveBackslashUnlessRoot(ExpandConstant('{app}'));
  if not FileExists(App + '\scancore.exe') then
    Exit;
  Log('Clearing the files of the copy being replaced in ' + App);
  Names := 'generic,iconengines,imageformats,multimedia,networkinformation,platforms,plugins,position,qml,qmltooling,'
    + 'resources,sqldrivers,styles,texttospeech,tls,translations,webview,licenses,';
  while Names <> '' do begin
    Comma := Pos(',', Names);
    Name := Copy(Names, 1, Comma - 1);
    Delete(Names, 1, Comma);
    if DirExists(App + '\' + Name) then
      DelTree(App + '\' + Name, True, True, True);
  end;
  // The libraries SCANCORE ships, by name.
  Names := 'Qt6*.dll,av*.dll,sw*.dll,lib*.dll,icu*.dll,d3dcompiler*.dll,dx*.dll,opengl32sw.dll,msvcp*.dll,'
    + 'vcruntime*.dll,concrt*.dll,vc_redist*.exe,';
  while Names <> '' do begin
    Comma := Pos(',', Names);
    Name := Copy(Names, 1, Comma - 1);
    Delete(Names, 1, Comma);
    DelTree(App + '\' + Name, False, True, False);
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
// /DOldInstaller (packaging/windows/test-update.ps1) builds it as installers
// were before 3.0, without these steps.
#ifndef OldInstaller
  if CurStep = ssInstall then
    ClearOldFiles;
  if CurStep = ssPostInstall then
    RemoveOtherCopy;
#endif
end;
