;=#
; 
; WAMP Portable Control Panel
; Developed by daemon.devin (daemon.devin@gmail.com)
;
; Build from this folder:
; makensis WampControl.nsi
; 
; WampControl.nsi
;

Unicode true
RequestExecutionLevel user
ManifestDPIAware true

!define VERSION     1.0.0.0
!define SIGNDIR		`C:\Program Files (x86)\Windows Kits\10\bin\10.0.19041.0\x64`
!define SIGNTOOL	`${SIGNDIR}\signtool.exe`

!include LogicLib.nsh
!include FileFunc.nsh
!include TextFunc.nsh
!include WordFunc.nsh
!include nsDialogs.nsh
!include WinMessages.nsh
!include Processes.nsh

Name "WAMP Portable"
Caption "WAMP Portable"
OutFile "..\..\App\WAMP\WampControl.exe"
Icon "..\..\App\AppInfo\AppIcon.ico"
BrandingText " "
XPStyle on

VIProductVersion ${VERSION}
VIAddVersionKey ProductName "Wamp Control"
VIAddVersionKey Comments "WampControl.exe is a small control panel \
							for WAMP Portable"
VIAddVersionKey CompanyName "How Dumb, LLC"
VIAddVersionKey LegalCopyright "daemon.devin"
VIAddVersionKey FileDescription "PortableApps Compiler"
VIAddVersionKey FileVersion ${VERSION}
VIAddVersionKey ProductVersion ${VERSION}
VIAddVersionKey InternalName "Wamp Control"
VIAddVersionKey OriginalFilename WampControl.exe

Page custom PanelShow PanelLeave
LoadLanguageFile "${NSISDIR}\Contrib\Language files\English.nlf"

Var Root
Var AppRoot
Var Data
Var HttpPort
Var DbPort
Var AutoStart
Var OpenBrowser
Var ApacheProc
Var DbProc
Var LblApache
Var LblDb
Var BtnStart
Var BtnStop
Var Ticks
Var DbChecked

!macro SetEnv _NAME _VALUE
	System::Call `kernel32::SetEnvironmentVariableW(w "${_NAME}", w "${_VALUE}")`
!macroend

; The servers want forward slashes in their configuration files.
!macro SetPathEnv _NAME _PATH
	${WordReplace} `${_PATH}` "\" "/" "+" $R0
	!insertmacro SetEnv `${_NAME}` $R0
!macroend

!macro Seed _FILE
	${IfNot} ${FileExists} "$Data\${_FILE}"
		CopyFiles /SILENT "$AppRoot\DefaultData\${_FILE}" "$Data\${_FILE}"
	${EndIf}
!macroend

!macro ReadOption _KEY _VAR _DEFAULT
	ClearErrors
	${ConfigRead} "$Root\WAMPPortable.ini" "${_KEY}=" ${_VAR}
	${IfThen} ${_VAR} == "" ${|} StrCpy ${_VAR} "${_DEFAULT}" ${|}
!macroend

Function .onInit
	; One panel per package copy; a second start brings the first forward.
	System::Call 'kernel32::CreateMutexW(p 0, i 0, w "WAMPPortableControl") p .r1 ?e'
	Pop $0
	${If} $0 = 183
		FindWindow $1 "#32770" "WAMP Portable"
		${If} $1 P<> 0
			ShowWindow $1 9
			System::Call 'user32::SetForegroundWindow(p r1)'
		${EndIf}
		Quit
	${EndIf}

	; This program lives in <package>\App\WAMP.
	${GetParent} $EXEDIR $AppRoot
	${GetParent} $AppRoot $Root
	StrCpy $Data "$Root\Data"
	!insertmacro ReadOption HttpPort $HttpPort 80
	!insertmacro ReadOption DbPort $DbPort 3306
	!insertmacro ReadOption AutoStart $AutoStart true
	!insertmacro ReadOption OpenBrowser $OpenBrowser false

	CreateDirectory "$Data\conf"
	CreateDirectory "$Data\logs"
	CreateDirectory "$Data\tmp"
	CreateDirectory "$Data\sessions"
	CreateDirectory "$Data\www"
	!insertmacro Seed "conf\httpd.conf"
	!insertmacro Seed "conf\php.ini"
	!insertmacro Seed "conf\my.ini"
	!insertmacro Seed "conf\phpmyadmin.inc.php"
	${IfNot} ${FileExists} "$Data\www\*.*"
	${OrIfNot} ${FileExists} "$Data\www\index.*"
		!insertmacro Seed "www\index.php"
	${EndIf}

	!insertmacro SetPathEnv WAMP_APACHE "$AppRoot\Apache"
	!insertmacro SetPathEnv WAMP_PHP "$AppRoot\PHP"
	!insertmacro SetPathEnv WAMP_PMA "$AppRoot\phpMyAdmin"
	!insertmacro SetPathEnv WAMP_DATA "$Data"
	!insertmacro SetPathEnv WAMP_CONF "$Data\conf"
	!insertmacro SetPathEnv WAMP_WWW "$Data\www"
	!insertmacro SetEnv WAMP_HTTP_PORT $HttpPort
	!insertmacro SetEnv WAMP_DB_PORT $DbPort
	ReadEnvStr $0 PATH
	!insertmacro SetEnv PATH "$AppRoot\PHP;$AppRoot\MariaDB\bin;$AppRoot\Apache\bin;$0"
FunctionEnd

; Starts a hidden program. _HANDLE receives its process handle, or 0.
!macro Spawn _CMD _DIR _HANDLE
	StrCpy $1 `${_CMD}`
	StrCpy $4 `${_DIR}`
	Call SpawnHidden
	StrCpy ${_HANDLE} $0
!macroend

Function SpawnHidden
	System::Call '*(i 68, &i64) p .r2'
	System::Call '*(&i16) p .r3'
	StrCpy $0 0
	; CREATE_NO_WINDOW
	System::Call 'kernel32::CreateProcessW(p 0, w r1, p 0, p 0, i 0, i 0x08000000, p 0, w r4, p r2, p r3) i .r5'
	${If} $5 <> 0
		System::Call '*$3(p .r0, p .r6)'
		System::Call 'kernel32::CloseHandle(p r6)'
	${EndIf}
	System::Free $2
	System::Free $3
FunctionEnd

; $R9 is 1 while the process behind handle $R8 is still running.
Function IsRunning
	StrCpy $R9 0
	${If} $R8 != ""
	${AndIf} $R8 P<> 0
		System::Call 'kernel32::WaitForSingleObject(p R8, i 0) i .r0'
		; WAIT_TIMEOUT
		${IfThen} $0 = 258 ${|} StrCpy $R9 1 ${|}
	${EndIf}
FunctionEnd

Function InitDatabase
	${If} ${FileExists} "$Data\mysql\mysql\*.*"
		Return
	${EndIf}
	${NSD_SetText} $LblDb "MariaDB: creating the database, please wait..."
	nsExec::ExecToStack `"$AppRoot\MariaDB\bin\mariadb-install-db.exe" "--datadir=$Data\mysql"`
	Pop $0
	Pop $1
	${If} $0 != 0
		MessageBox MB_ICONSTOP "The database could not be created.$\r$\n$\r$\n$1"
	${EndIf}
FunctionEnd

Function StartServers
	${IfNot} ${FileExists} "$AppRoot\Apache\bin\httpd.exe"
	${OrIfNot} ${FileExists} "$AppRoot\PHP\php8apache2_4.dll"
	${OrIfNot} ${FileExists} "$AppRoot\MariaDB\bin\mariadbd.exe"
		MessageBox MB_ICONEXCLAMATION "Some components are missing. Close WAMP Portable and start it again with an Internet connection to download them."
		Return
	${EndIf}

	Push $R8
	StrCpy $R8 $DbProc
	Call IsRunning
	${If} $R9 = 0
		Call InitDatabase
		${If} ${FileExists} "$Data\mysql\mysql\*.*"
			!insertmacro Spawn `"$AppRoot\MariaDB\bin\mariadbd.exe" "--defaults-file=$Data\conf\my.ini" "--datadir=$Data\mysql" --port=$DbPort "--log-error=$Data\logs\mariadb.log" --standalone` "$AppRoot\MariaDB" $DbProc
			StrCpy $DbChecked ""
		${EndIf}
	${EndIf}

	StrCpy $R8 $ApacheProc
	Call IsRunning
	${If} $R9 = 0
		; phpMyAdmin is replaced by updates, so its loader is rewritten.
		${If} ${FileExists} "$AppRoot\phpMyAdmin\index.php"
			FileOpen $0 "$AppRoot\phpMyAdmin\config.inc.php" w
			FileWrite $0 "<?php require getenv('WAMP_CONF') . '/phpmyadmin.inc.php';$\n"
			FileClose $0
		${EndIf}
		nsExec::ExecToStack `"$AppRoot\Apache\bin\httpd.exe" -d "$AppRoot\Apache" -f "$Data\conf\httpd.conf" -t`
		Pop $0
		Pop $1
		${If} $0 != 0
			MessageBox MB_ICONSTOP "Apache's configuration has an error:$\r$\n$\r$\n$1"
		${Else}
			!insertmacro Spawn `"$AppRoot\Apache\bin\httpd.exe" -d "$AppRoot\Apache" -f "$Data\conf\httpd.conf"` "$AppRoot\Apache" $ApacheProc
		${EndIf}
	${EndIf}
	Pop $R8

	; A port that is already taken ends the server almost at once.
	Sleep 1500
	Call Refresh
	StrCpy $R8 $ApacheProc
	Call IsRunning
	${If} $R9 = 0
		MessageBox MB_ICONEXCLAMATION "Apache did not stay running. Port $HttpPort may be in use.$\r$\nSee Data\logs\apache-error.log."
	${ElseIf} $OpenBrowser == true
		ExecShell open "http://localhost:$HttpPort/"
	${EndIf}
	StrCpy $R8 $DbProc
	Call IsRunning
	${If} $R9 = 0
		MessageBox MB_ICONEXCLAMATION "MariaDB did not stay running. Port $DbPort may be in use.$\r$\nSee Data\logs\mariadb.log."
	${EndIf}
FunctionEnd

; After a MariaDB update the system tables need one run of mariadb-upgrade.
Function UpgradeTables
	StrCpy $1 ""
	StrCpy $2 ""
	ClearErrors
	FileOpen $0 "$AppRoot\MariaDB\wamp-version.txt" r
	${IfNot} ${Errors}
		FileRead $0 $1
		FileClose $0
	${EndIf}
	ClearErrors
	FileOpen $0 "$Data\mysql\wamp-server-version.txt" r
	${IfNot} ${Errors}
		FileRead $0 $2
		FileClose $0
	${EndIf}
	${If} $1 == ""
	${OrIf} $1 == $2
		StrCpy $DbChecked 1
		Return
	${EndIf}
	nsExec::Exec `"$AppRoot\MariaDB\bin\mariadb-admin.exe" --protocol=tcp --port=$DbPort -u root --password= ping`
	Pop $0
	${If} $0 != 0
		; Not ready yet; tried again on the next tick.
		Return
	${EndIf}
	StrCpy $DbChecked 1
	; A database that was just created is already current.
	${If} $2 != ""
		nsExec::Exec `"$AppRoot\MariaDB\bin\mariadb-upgrade.exe" --protocol=tcp --port=$DbPort -u root --password=`
		Pop $0
		${If} $0 != 0
			MessageBox MB_ICONEXCLAMATION "MariaDB was updated. Run this once with your root password:$\r$\n$\r$\nmariadb-upgrade --port=$DbPort -u root -p"
		${EndIf}
	${EndIf}
	FileOpen $0 "$Data\mysql\wamp-server-version.txt" w
	FileWrite $0 $1
	FileClose $0
FunctionEnd

Function Refresh
	Push $R8
	StrCpy $3 0
	StrCpy $R8 $ApacheProc
	Call IsRunning
	${If} $R9 = 1
		${NSD_SetText} $LblApache "Apache: running on localhost:$HttpPort"
		StrCpy $3 1
	${Else}
		${NSD_SetText} $LblApache "Apache: stopped"
	${EndIf}
	StrCpy $R8 $DbProc
	Call IsRunning
	${If} $R9 = 1
		${NSD_SetText} $LblDb "MariaDB: running on 127.0.0.1:$DbPort"
		StrCpy $3 1
	${Else}
		${NSD_SetText} $LblDb "MariaDB: stopped"
	${EndIf}
	EnableWindow $BtnStop $3
	Pop $R8
FunctionEnd

Function OnTick
	Call Refresh
	Push $R8
	StrCpy $R8 $DbProc
	Call IsRunning
	Pop $R8
	${If} $R9 = 1
	${AndIf} $DbChecked != 1
		IntOp $Ticks $Ticks + 1
		IntOp $0 $Ticks % 3
		${IfThen} $0 = 0 ${|} Call UpgradeTables ${|}
	${EndIf}
FunctionEnd

Function OnFirstTick
	${NSD_KillTimer} OnFirstTick
	${If} $AutoStart == true
		Call StartServers
	${EndIf}
FunctionEnd

Function OnStart
	Pop $0
	Call StartServers
FunctionEnd

Function StopServers
	${NSD_SetText} $LblApache "Stopping..."
	${NSD_SetText} $LblDb ""
	${WAMPStopServers} "$AppRoot"
	StrCpy $ApacheProc 0
	StrCpy $DbProc 0
FunctionEnd

Function OnStop
	Pop $0
	Call StopServers
	Call Refresh
FunctionEnd

Function OnSite
	Pop $0
	ExecShell open "http://localhost:$HttpPort/"
FunctionEnd
Function OnPma
	Pop $0
	ExecShell open "http://localhost:$HttpPort/phpmyadmin/"
FunctionEnd
Function OnWww
	Pop $0
	ExecShell open "$Data\www"
FunctionEnd
Function OnConf
	Pop $0
	ExecShell open "$Data\conf"
FunctionEnd
Function OnLogs
	Pop $0
	ExecShell open "$Data\logs"
FunctionEnd

!macro Button _X _Y _W _TEXT _FUNC _VAR
	${NSD_CreateButton} ${_X} ${_Y} ${_W} 15u "${_TEXT}"
	Pop ${_VAR}
	${NSD_OnClick} ${_VAR} ${_FUNC}
!macroend

Function PanelShow
	nsDialogs::Create 1018
	Pop $0
	${NSD_CreateLabel} 0 4u 100% 10u ""
	Pop $LblApache
	${NSD_CreateLabel} 0 18u 100% 10u ""
	Pop $LblDb
	!insertmacro Button 0 36u 32% "Start" OnStart $BtnStart
	!insertmacro Button 34% 36u 32% "Stop" OnStop $BtnStop
	!insertmacro Button 0 62u 49% "Open localhost" OnSite $0
	!insertmacro Button 51% 62u 49% "phpMyAdmin" OnPma $0
	!insertmacro Button 0 82u 32% "www folder" OnWww $0
	!insertmacro Button 34% 82u 32% "Configuration" OnConf $0
	!insertmacro Button 68% 82u 32% "Logs" OnLogs $0
	${NSD_CreateLabel} 0 112u 100% 20u "Closing this window stops Apache and MariaDB."
	Pop $0
	; The wizard buttons become a single Exit button.
	GetDlgItem $0 $HWNDPARENT 3
	ShowWindow $0 0
	GetDlgItem $0 $HWNDPARENT 2
	ShowWindow $0 0
	GetDlgItem $0 $HWNDPARENT 1
	SendMessage $0 ${WM_SETTEXT} 0 "STR:Exit"
	Call Refresh
	${NSD_CreateTimer} OnTick 1000
	${NSD_CreateTimer} OnFirstTick 200
	nsDialogs::Show
FunctionEnd

Function PanelLeave
	${NSD_KillTimer} OnTick
FunctionEnd

; Runs however the window is closed.
Function .onGUIEnd
	${WAMPStopServers} "$AppRoot"
FunctionEnd

Section
SectionEnd

; Sign ourselves. The certificate password is never stored in source: set
; PACMAN_CERT_PASS in the environment before compiling (the same variable
; PortableAppsCompiler.nsi uses). PACMAN_CERT can point at another .pfx.
!define LC_CERT_RAW	`$%PACMAN_CERT%`
!searchparse /noerrors "${LC_CERT_RAW}" "%PACMAN_CERT" _LC_CERT_UNSET
!ifdef _LC_CERT_UNSET
	!define LC_CERT	`$PROFILE\.keys\daemon.devin.pfx`
!else
	!define LC_CERT	`${LC_CERT_RAW}`
!endif
!define LC_PASS_RAW	`$%PACMAN_CERT_PASS%`
!searchparse /noerrors "${LC_PASS_RAW}" "%PACMAN_CERT_PASS" _LC_PASS_UNSET
!if /FileExists "${LC_CERT}"
	!ifdef _LC_PASS_UNSET
		!finalize `"${SIGNTOOL}" sign /f "${LC_CERT}" /fd sha512 /t "http://timestamp.sectigo.com/" /v "%1"`
	!else
		!finalize `"${SIGNTOOL}" sign /f "${LC_CERT}" /p "${LC_PASS_RAW}" /fd sha512 /t "http://timestamp.sectigo.com/" /v "%1"`
	!endif
!else
	!warning "Cannot find the certificate ${LC_CERT}; WampControl.exe will not be signed."
!endif