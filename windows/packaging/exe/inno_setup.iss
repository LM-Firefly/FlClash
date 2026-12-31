[Setup]
AppId={{APP_ID}}
AppVersion={{APP_VERSION}}
AppName={{DISPLAY_NAME}}
AppPublisher={{PUBLISHER_NAME}}
AppPublisherURL={{PUBLISHER_URL}}
AppSupportURL={{PUBLISHER_URL}}
AppUpdatesURL={{PUBLISHER_URL}}
DefaultDirName={{INSTALL_DIR_NAME}}
DisableProgramGroupPage=yes
OutputDir=.
OutputBaseFilename={{OUTPUT_BASE_FILENAME}}
Compression=lzma
SolidCompression=yes
SetupIconFile={{SETUP_ICON_FILE}}
WizardStyle=modern
PrivilegesRequired=admin
ChangesEnvironment=yes
ArchitecturesAllowed={{ARCH}}
ArchitecturesInstallIn64BitMode={{ARCH}}

[Code]
const
  SYNCHRONIZE = $00100000;
  ENVIRONMENT = 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment';
  ADDED_TO_PATH = 'AddedToPath';

var
  // What this setup or an earlier one put into PATH; what was there before
  // is not the uninstaller's to remove.
  AddedToPath: String;

function OpenProcess(dwDesiredAccess: DWORD; bInheritHandle: BOOL; dwProcessId: DWORD): THandle;
  external 'OpenProcess@kernel32.dll stdcall';
function WaitForSingleObject(hHandle: THandle; dwMilliseconds: DWORD): DWORD;
  external 'WaitForSingleObject@kernel32.dll stdcall';
function CloseHandle(hObject: THandle): BOOL;
  external 'CloseHandle@kernel32.dll stdcall';

// The app passes /updatefrom=<pid> (app_update/windows.rs in services/host)
// and exits on its own, stopping the Core and clearing the system proxy.
function UpdatingAppPid: Integer;
begin
  Result := StrToIntDef(ExpandConstant('{param:updatefrom|0}'), 0);
end;

function IsAppUpdate: Boolean;
begin
  Result := UpdatingAppPid > 0;
end;

procedure WaitForUpdatingApp;
var
  Handle: THandle;
begin
  if not IsAppUpdate then
    Exit;
  Handle := OpenProcess(SYNCHRONIZE, False, UpdatingAppPid);
  if Handle <> 0 then
  begin
    WaitForSingleObject(Handle, 15000);
    CloseHandle(Handle);
  end;
end;

procedure RunHost(Argument: String);
var
  HostPath: String;
  ResultCode: Integer;
begin
  HostPath := ExpandConstant('{app}\host\FlClash.exe');
  if FileExists(HostPath) then
  begin
    if IsUninstaller then
      Exec(HostPath, Argument, '', SW_HIDE, ewWaitUntilTerminated, ResultCode)
    else
      ExecAsOriginalUser(HostPath, Argument, '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  end;
end;

// It runs without the app too. One that is quitting already is waited for.
procedure QuitHost;
begin
  RunHost('--quit');
end;

// Another FlClash installation ships processes of the same names, so a name
// alone would also end that installation's.
procedure KillProcesses;
var
  AppDir: String;
  ResultCode: Integer;
begin
  AppDir := AddBackslash(ExpandConstant('{app}'));
  StringChangeEx(AppDir, '''', '''''', True);
  Exec('powershell.exe',
    '-NoProfile -NonInteractive -Command "Get-Process -Name FlClash,FlClashCore,FlClashHelperService,flc -ErrorAction SilentlyContinue | ' +
    'Where-Object { $_.Path -and $_.Path.StartsWith(''' + AppDir + ''', [StringComparison]::OrdinalIgnoreCase) } | Stop-Process -Force"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
end;

procedure UnregisterHelperService;
var
  HelperPath: String;
  ResultCode: Integer;
begin
  HelperPath := ExpandConstant('{app}\\FlClashHelperService.exe');
  if FileExists(HelperPath) then
  begin
    Exec(HelperPath, 'uninstall', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  end;
end;

procedure ClearStaleProxy;
begin
  RunHost('--clear-stale-proxy');
end;

function PointsIntoApp(Value: String): Boolean;
begin
  Result := Pos(Lowercase(AddBackslash(ExpandConstant('{app}'))), Lowercase(Value)) > 0;
end;

// The value name is APP and the schemes are SCHEMES, both in
// services/host/src/desktop. DISPLAY_NAME follows appName in lib/common.
function ProtocolSchemes: TArrayOfString;
begin
  Result := ['clash', 'clashmeta', 'flclash'];
end;

// Formats match run_value and url_command in services/host, which rewrites
// both when the app next starts; this covers a reboot before that.
procedure RepointUserRegistrations;
var
  AppPath: String;
  Schemes: TArrayOfString;
  Value: String;
  i: Integer;
begin
  AppPath := ExpandConstant('{app}\{{EXECUTABLE_NAME}}');
  if RegQueryStringValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', '{{DISPLAY_NAME}}', Value) and PointsIntoApp(Value) then
  begin
    RegWriteStringValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', '{{DISPLAY_NAME}}', '"' + AppPath + '" --login');
  end;

  Schemes := ProtocolSchemes;
  for i := 0 to GetArrayLength(Schemes)-1 do
  begin
    if RegQueryStringValue(HKCU, 'Software\Classes\' + Schemes[i] + '\shell\open\command', '', Value) and PointsIntoApp(Value) then
    begin
      RegWriteStringValue(HKCU, 'Software\Classes\' + Schemes[i] + '\shell\open\command', '', '"' + AppPath + '" "%1"');
    end;
  end;
end;

procedure RemoveUserRegistrations;
var
  Schemes: TArrayOfString;
  Value: String;
  i: Integer;
begin
  if RegQueryStringValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', '{{DISPLAY_NAME}}', Value) and PointsIntoApp(Value) then
  begin
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', '{{DISPLAY_NAME}}');
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', '{{DISPLAY_NAME}}');
  end;

  Schemes := ProtocolSchemes;
  for i := 0 to GetArrayLength(Schemes)-1 do
  begin
    if RegQueryStringValue(HKCU, 'Software\Classes\' + Schemes[i] + '\shell\open\command', '', Value) and PointsIntoApp(Value) then
    begin
      RegDeleteKeyIncludingSubkeys(HKCU, 'Software\Classes\' + Schemes[i]);
    end;
  end;
end;

function CliDir: String;
begin
  Result := ExpandConstant('{app}\bin');
end;

// Where Dir starts in Path, or 0.
function FindInPath(Dir, Path: String): Integer;
begin
  Result := Pos(';' + Lowercase(Dir) + ';', ';' + Lowercase(Path) + ';');
end;

// Services search the system's PATH, so a directory any user may write to
// does not go there.
procedure AddCliToPath;
var
  Path: String;
begin
  if (Pos(Lowercase(AddBackslash(ExpandConstant('{commonpf}'))), Lowercase(CliDir)) <> 1) or (Pos(';', CliDir) > 0) then
    Exit;
  // One that cannot be read is not to be replaced.
  if RegQueryStringValue(HKLM, ENVIRONMENT, 'Path', Path) and (FindInPath(CliDir, Path) = 0) and
    RegWriteExpandStringValue(HKLM, ENVIRONMENT, 'Path', Path + ';' + CliDir) then
  begin
    AddedToPath := CliDir;
  end;
end;

// Runs once the files are in place, on a new uninstall key.
procedure RegisterPreviousData(PreviousDataKey: Integer);
begin
  AddCliToPath;
  SetPreviousData(PreviousDataKey, ADDED_TO_PATH, AddedToPath);
end;

procedure RemoveFromPath(Root: Integer; Key, Dir: String);
var
  Path: String;
  Start: Integer;
begin
  if (Dir = '') or not RegQueryStringValue(Root, Key, 'Path', Path) then
    Exit;
  Start := FindInPath(Dir, Path);
  if Start = 0 then
    Exit;
  // With the separator before it, or the one after it where it is the first.
  if Start > 1 then
    Start := Start - 1;
  Delete(Path, Start, Length(Dir) + 1);
  RegWriteExpandStringValue(Root, Key, 'Path', Path);
end;

procedure RemoveCliFromPath;
begin
  RemoveFromPath(HKLM, ENVIRONMENT, GetPreviousData(ADDED_TO_PATH, ''));
  // The app adds it there when the user asks.
  RemoveFromPath(HKCU, 'Environment', CliDir);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  WaitForUpdatingApp;
  QuitHost;
  UnregisterHelperService;
  KillProcesses;
  Result := '';
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  // The uninstall key that holds it is made anew during the installation.
  if CurStep = ssInstall then
  begin
    AddedToPath := GetPreviousData(ADDED_TO_PATH, '');
  end;

  if CurStep = ssPostInstall then
  begin
    ClearStaleProxy;
    RepointUserRegistrations;
  end;
end;

// path_provider names these folders after CompanyName and ProductName in
// windows/runner/Runner.rc.
procedure RemoveUserData;
begin
  DelTree(ExpandConstant('{userappdata}\com.follow\clash'), True, True, True);
  DelTree(ExpandConstant('{localappdata}\com.follow\clash'), True, True, True);
  RemoveDir(ExpandConstant('{userappdata}\com.follow'));
  RemoveDir(ExpandConstant('{localappdata}\com.follow'));
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  // InitializeUninstall runs before the confirmation the user may decline.
  if CurUninstallStep = usUninstall then
  begin
    QuitHost;
    UnregisterHelperService;
    KillProcesses;
    ClearStaleProxy;
    RemoveCliFromPath;
  end;

  if CurUninstallStep = usPostUninstall then
  begin
    RemoveUserRegistrations;
    if not UninstallSilent and (MsgBox(CustomMessage('RemoveUserData'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES) then
    begin
      RemoveUserData;
    end;
  end;
end;

[Languages]
Name: "chineseSimplified"; MessagesFile: "{{CHINESE_SIMPLIFIED_MESSAGES}}"
Name: "english"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
english.RemoveUserData=Also delete your profiles and settings?

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
[InstallDelete]
Type: files; Name: "{app}\\rust_api.dll"
Type: files; Name: "{app}\\native.dll"
Type: files; Name: "{app}\\concord_tsnet.dll"
[Files]
Source: "{{SOURCE_DIR}}\\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; NOTE: Don't use "Flags: ignoreversion" on any shared system files

[Icons]
Name: "{autoprograms}\\{{DISPLAY_NAME}}"; Filename: "{app}\\{{EXECUTABLE_NAME}}"
Name: "{autodesktop}\\{{DISPLAY_NAME}}"; Filename: "{app}\\{{EXECUTABLE_NAME}}"; Tasks: desktopicon
[Run]
Filename: "{app}\\{{EXECUTABLE_NAME}}"; Description: "{cm:LaunchProgram,{{DISPLAY_NAME}}}"; Flags: runascurrentuser nowait postinstall skipifsilent
Filename: "{app}\\{{EXECUTABLE_NAME}}"; Flags: runascurrentuser nowait; Check: IsAppUpdate
