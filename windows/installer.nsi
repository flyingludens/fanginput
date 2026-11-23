Unicode true
!include "MUI2.nsh"
!include "x64.nsh"

!define APPNAME "小方输入法 fang-input"
!define APPVER  "0.1"
!define PUBLISHER "flyingludens"
!define CLSIDKEY  "Software\Microsoft\Windows\CurrentVersion\Uninstall\fang-input"

Name "${APPNAME}"
OutFile "build\fang-input-setup.exe"
InstallDir "$LOCALAPPDATA\fang-input"
RequestExecutionLevel admin
SetCompressor /SOLID lzma

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

Section "Install"
  SetOutPath "$INSTDIR"
  File "build\fang-input.dll"
  File "INSTALL_README.txt"

  ; 注册 TSF 文本服务（DllRegisterServer）；关闭 WOW64 重定向以调用 64 位 regsvr32
  ${DisableX64FSRedirection}
  ExecWait 'regsvr32 /s "$INSTDIR\fang-input.dll"'
  ${EnableX64FSRedirection}

  WriteUninstaller "$INSTDIR\uninstall.exe"
  WriteRegStr HKCU "${CLSIDKEY}" "DisplayName" "${APPNAME}"
  WriteRegStr HKCU "${CLSIDKEY}" "DisplayVersion" "${APPVER}"
  WriteRegStr HKCU "${CLSIDKEY}" "Publisher" "${PUBLISHER}"
  WriteRegStr HKCU "${CLSIDKEY}" "UninstallString" "$INSTDIR\uninstall.exe"
SectionEnd

Section "RimeData"
  SetOutPath "$APPDATA\Rime"
  File /r "rime-data\*.*"
SectionEnd

Section "Uninstall"
  ${DisableX64FSRedirection}
  ExecWait 'regsvr32 /u /s "$INSTDIR\fang-input.dll"'
  ${EnableX64FSRedirection}
  Delete "$INSTDIR\fang-input.dll"
  Delete "$INSTDIR\INSTALL_README.txt"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "${CLSIDKEY}"
SectionEnd
