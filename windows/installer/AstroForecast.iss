; windows/installer/AstroForecast.iss
;
; Purpose:
;   The Inno Setup script for the per-user Windows installer.
;
; Copyright (c) 2026 David Mercer
; SPDX-License-Identifier: MIT

; Astro Forecast for Windows: a per-user installer (no admin rights), unsigned, for x64.
; Built by .github/workflows/windows.yml:
;   iscc /DAppVersion=1.0.42 /DSourceDir=<published app folder> /DOutputDir=<folder> windows\installer\AstroForecast.iss
; Installs to %LOCALAPPDATA%\Programs\AstroForecast with a Start menu shortcut and an entry in Settings > Apps.
; Uninstalling deletes the evening-alert scheduled task and asks whether to delete the user's places, settings and
; saved forecasts in %LOCALAPPDATA%\AstroForecast (the default keeps them).

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\publish\AstroForecast"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\installer-out"
#endif

[Setup]
AppId={{86B31B6A-052B-47B1-AC30-EC119F51E4EA}
AppName=Astro Forecast
AppVersion={#AppVersion}
AppVerName=Astro Forecast {#AppVersion}
AppPublisher=Astro Forecast
VersionInfoVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\AstroForecast
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir={#OutputDir}
OutputBaseFilename=AstroForecast-Setup-{#AppVersion}-x64
SetupIconFile=..\AstroForecast.App\Assets\AstroForecast.ico
UninstallDisplayIcon={app}\AstroForecast.exe
UninstallDisplayName=Astro Forecast
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
; Signed builds (CI passes /DSign and a "signtool" command with /S when the code-signing certificate is set up):
; the installer and the uninstaller it writes are both signed.
#ifdef Sign
SignTool=signtool
SignedUninstaller=yes
#endif

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"
Name: "nl"; MessagesFile: "compiler:Languages\Dutch.isl"
Name: "ptBR"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[CustomMessages]
en.DeleteData=Also delete your places, settings and saved forecasts?%n%nChoose No to keep them for a later reinstall.
fr.DeleteData=Supprimer aussi vos lieux, vos réglages et les prévisions enregistrées ?%n%nChoisissez Non pour les garder en vue d’une réinstallation.
de.DeleteData=Auch deine Orte, Einstellungen und gespeicherten Vorhersagen löschen?%n%nWähle Nein, um sie für eine spätere Neuinstallation zu behalten.
nl.DeleteData=Ook je plaatsen, instellingen en bewaarde voorspellingen verwijderen?%n%nKies Nee om ze te bewaren voor een latere herinstallatie.
ptBR.DeleteData=Apagar também seus lugares, ajustes e previsões salvas?%n%nEscolha Não para mantê-los para uma reinstalação futura.
es.DeleteData=¿Eliminar también tus lugares, ajustes y previsiones guardadas?%n%nElige No para conservarlos para una futura reinstalación.

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
; The Start menu shortcut from before the app was renamed "Astro Forecast".
Type: files; Name: "{autoprograms}\AstroForecast.lnk"

[Icons]
Name: "{autoprograms}\Astro Forecast"; Filename: "{app}\AstroForecast.exe"

[Run]
Filename: "{app}\AstroForecast.exe"; Description: "{cm:LaunchProgram,Astro Forecast}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
; Removes the notification registration (registry entries that point at the app) while the app is still there.
Filename: "{app}\AstroForecast.exe"; Parameters: "--unregister"; Flags: runhidden waituntilterminated; RunOnceId: "UnregisterNotifications"
; The evening alert's task (see ScheduledTaskService); nothing happens when there is none.
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /F /TN ""Astro Forecast Evening Check"""; Flags: runhidden; RunOnceId: "DeleteEveningTask"
; The task under the app's old name, if a version from before the rename made it.
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /F /TN ""AstroForecast Evening Check"""; Flags: runhidden; RunOnceId: "DeleteLegacyEveningTask"

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DataDir: String;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    DataDir := ExpandConstant('{localappdata}\AstroForecast');
    if DirExists(DataDir) and not UninstallSilent() then
      if MsgBox(CustomMessage('DeleteData'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(DataDir, True, True, True);
  end;
end;
