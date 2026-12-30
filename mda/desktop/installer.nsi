Unicode True

!ifndef VERSION
  !define VERSION "0.0.0"
!endif
!ifndef APP_DIR
  !error "APP_DIR is required"
!endif
!ifndef OUT_FILE
  !error "OUT_FILE is required"
!endif

Name "OpenBot (MDA & Co) ${VERSION}"
OutFile "${OUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\OpenBot MDA"
RequestExecutionLevel user
SetCompressor /SOLID lzma

!include "MUI2.nsh"
!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Section "OpenBot (MDA & Co)" SecMain
  SetShellVarContext current
  SetOutPath "$INSTDIR"
  File /r "${APP_DIR}\*"

  CreateDirectory "$SMPROGRAMS\OpenBot (MDA & Co)"
  CreateShortCut "$SMPROGRAMS\OpenBot (MDA & Co)\OpenBot (MDA & Co).lnk" "$INSTDIR\OpenBot MDA.exe" "" "$INSTDIR\OpenBot.exe" 0 SW_SHOWNORMAL
  CreateShortCut "$DESKTOP\OpenBot (MDA & Co).lnk" "$INSTDIR\OpenBot MDA.exe" "" "$INSTDIR\OpenBot.exe" 0 SW_SHOWNORMAL

  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortCut "$SMPROGRAMS\OpenBot (MDA & Co)\Uninstall OpenBot (MDA & Co).lnk" "$INSTDIR\Uninstall.exe"

  WriteRegStr HKCU "Software\Classes\openbot" "" "URL:OpenBot"
  WriteRegStr HKCU "Software\Classes\openbot" "URL Protocol" ""
  WriteRegStr HKCU "Software\Classes\openbot\shell\open\command" "" '"$INSTDIR\OpenBot MDA.exe" "%1"'
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Delete "$DESKTOP\OpenBot (MDA & Co).lnk"
  Delete "$SMPROGRAMS\OpenBot (MDA & Co)\OpenBot (MDA & Co).lnk"
  Delete "$SMPROGRAMS\OpenBot (MDA & Co)\Uninstall OpenBot (MDA & Co).lnk"
  RMDir "$SMPROGRAMS\OpenBot (MDA & Co)"
  DeleteRegKey HKCU "Software\Classes\openbot"
  RMDir /r "$INSTDIR"
SectionEnd
