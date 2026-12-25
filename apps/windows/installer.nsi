Unicode true
!include "MUI2.nsh"
!include "x64.nsh"
Name "WWP"
OutFile "${OUTPUT}"
InstallDir "$LOCALAPPDATA\Programs\WWP"
RequestExecutionLevel user
SetCompressor /SOLID lzma
!define KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\WWP"
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK "请使用 64 位 Windows。"
    Abort
  ${EndIf}
FunctionEnd

Section
  SetOutPath "$INSTDIR"
  SetOverwrite on
  File /r /x "._*" /x ".DS_Store" "${PAYLOAD}/*"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$DESKTOP\WWP.lnk" "$INSTDIR\WWP.exe"
  CreateShortcut "$SMPROGRAMS\WWP.lnk" "$INSTDIR\WWP.exe"
  WriteRegStr HKCU "${KEY}" "DisplayName" "WWP"
  WriteRegStr HKCU "${KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${KEY}" "DisplayIcon" "$INSTDIR\WWP.exe"
  WriteRegStr HKCU "${KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
SectionEnd
Section "Uninstall"
  !include "${REMOVE_LIST}"
  Delete "$DESKTOP\WWP.lnk"
  Delete "$SMPROGRAMS\WWP.lnk"
  Delete "$INSTDIR\Uninstall.exe"
  DeleteRegKey HKCU "${KEY}"
  RMDir "$INSTDIR"
SectionEnd
