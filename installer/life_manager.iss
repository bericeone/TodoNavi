#ifndef AppVersion
  #error AppVersion must be passed by build-installer.ps1
#endif
#define BundleDir "..\build\windows\x64\runner\Release"

[Setup]
AppId={{8C3E7B4A-17A4-42D7-8C45-EBB4C79B6941}
AppName=TodoNavi
AppVersion={#AppVersion}
VersionInfoVersion={#AppVersion}
AppPublisher=Hussam Alkhatib
DefaultDirName={localappdata}\Programs\Life Manager
DefaultGroupName=TodoNavi
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
OutputDir=..\release
OutputBaseFilename=TodoNavi-{#AppVersion}-win-x64-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\TodoNavi.exe
Compression=lzma2
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion; Excludes: "life_manager.exe,life_manager_widget.exe,TodoPilot.exe,TodoPilotWidget.exe,Todorbit.exe,TodorbitWidget.exe,*.pdb,*.ilk,*.sqlite,*.sqlite-wal,*.sqlite-shm,*.db,*.db-wal,*.db-shm"
Source: "..\THIRD_PARTY_NOTICES.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\third_party\*"; DestDir: "{app}\third_party"; Flags: recursesubdirs createallsubdirs ignoreversion

[InstallDelete]
Type: files; Name: "{app}\TodoPilot.exe"
Type: files; Name: "{app}\TodoPilotWidget.exe"
Type: files; Name: "{group}\TodoPilot.lnk"
Type: files; Name: "{autodesktop}\TodoPilot.lnk"
Type: files; Name: "{app}\Todorbit.exe"
Type: files; Name: "{app}\TodorbitWidget.exe"
Type: files; Name: "{group}\Todorbit.lnk"
Type: files; Name: "{autodesktop}\Todorbit.lnk"

[Icons]
Name: "{group}\TodoNavi"; Filename: "{app}\TodoNavi.exe"
Name: "{autodesktop}\TodoNavi"; Filename: "{app}\TodoNavi.exe"; Tasks: desktopicon

[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"; Flags: unchecked

[Run]
Filename: "{app}\TodoNavi.exe"; Description: "Launch TodoNavi"; Flags: nowait postinstall skipifsilent

[Code]
// A previous installed TodoPilot used the legacy Life Manager profile. A
// fresh install never opts into it merely because the old database exists.
var WasTodoPilotUpgrade: Boolean;

procedure UpdateWidgetStartup(Installing: Boolean);
var
  Names: TArrayOfString;
  Index: Integer;
  Name: String;
  NewName: String;
  Value: String;
  RunKey: String;
  Expected: String;
begin
  RunKey := 'Software\Microsoft\Windows\CurrentVersion\Run';
  Expected := '"' + ExpandConstant('{app}\TodoNaviWidget.exe') + '" --widget';
  if not RegGetValueNames(HKCU, RunKey, Names) then exit;
  for Index := 0 to GetArrayLength(Names) - 1 do
  begin
    Name := Names[Index];
    if (Name = 'Life Manager Widget') or (Pos('Todorbit Widget ', Name) = 1) or
      (Pos('TodoNavi Widget ', Name) = 1) then
    begin
      if RegQueryStringValue(HKCU, RunKey, Name, Value) then
      begin
        if Installing then
        begin
          if (CompareText(Value, '"' + ExpandConstant('{app}\TodoPilotWidget.exe') + '" --widget') = 0) or
            (CompareText(Value, '"' + ExpandConstant('{app}\TodorbitWidget.exe') + '" --widget') = 0) then
          begin
            NewName := Name;
            if Pos('Todorbit Widget ', Name) = 1 then
              NewName := 'TodoNavi' + Copy(Name, Length('Todorbit') + 1, Length(Name));
            if RegWriteStringValue(HKCU, RunKey, NewName, Expected) and (NewName <> Name) then
              RegDeleteValue(HKCU, RunKey, Name);
          end;
        end else if CompareText(Value, Expected) = 0 then
          RegDeleteValue(HKCU, RunKey, Name);
      end;
    end;
  end;
end;

function IsInstalledTodoPilotUpgrade: Boolean;
var
  InstallDir: String;
  DisplayName: String;
  UninstallKey: String;
begin
  UninstallKey := 'Software\Microsoft\Windows\CurrentVersion\Uninstall\' +
    '{8C3E7B4A-17A4-42D7-8C45-EBB4C79B6941}_is1';
  Result := RegQueryStringValue(HKCU, UninstallKey, 'InstallLocation', InstallDir) and
    RegQueryStringValue(HKCU, UninstallKey, 'DisplayName', DisplayName) and
    (Pos('TodoPilot', DisplayName) = 1) and
    (CompareText(AddBackslash(InstallDir),
      AddBackslash(ExpandConstant('{app}'))) = 0) and
    FileExists(ExpandConstant('{app}\TodoPilot.exe'));
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ProfileDir: String;
  Marker: String;
begin
  if CurStep = ssInstall then
  begin
    ProfileDir := ExpandConstant('{%APPDATA}\TodoPilot');
    Marker := ProfileDir + '\legacy-profile.json';
    WasTodoPilotUpgrade := IsInstalledTodoPilotUpgrade and
      FileExists(ExpandConstant('{%APPDATA}\Life Manager\life_manager.sqlite')) and
      not FileExists(ProfileDir + '\life_manager.sqlite') and
      not FileExists(Marker);
  end;
  if (CurStep = ssPostInstall) and WasTodoPilotUpgrade then
  begin
    if not ForceDirectories(ProfileDir) or
      not SaveStringToFile(Marker,
        '{"profile":"todopilot-upgrade-v1"}', False) then
      MsgBox('TodoNavi could not select the previous TodoPilot profile. ' +
        'Your data is unchanged. Open Backups and import the old database ' +
        'explicitly before adding new data.', mbError, MB_OK);
  end;
  if CurStep = ssPostInstall then UpdateWidgetStartup(True);
end;

// User data is never part of the installer or removed on uninstall.
// Remove only a sign-in entry owned by the executable being uninstalled.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then UpdateWidgetStartup(False);
end;
