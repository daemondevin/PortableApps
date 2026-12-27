; WAMP Portable custom code for PortableApps Compiler.
;
; For support, visit the GitHub project:
; https://github.com/daemondevin/pac-man
;
; What lives here and why:
;   Update   Self update of Apache, PHP, MariaDB and phpMyAdmin. Each 
;            component is downloaded, checked against the publisher's 
;            SHA-256 and unpacked beside the old one. Only then is it
;            swapped in, as a journaled change: a failure or a crash
;            puts the previous version back. A missing component is
;            downloaded the same way, so the first run installs 
;            everything.
;   Servers  The control panel stops its own servers. The launcher
;            stops any that survive it, before an update and on exit.

!include "${PACKAGE}\Other\Source\Processes.nsh"

!define /ifndef CURL        `$SYSDIR\curl.exe`
!define /ifndef CERTUTIL    `$SYSDIR\certutil.exe`
!define jq                  `$PLUGINSDIR\jq.exe`
!define 7za                 `$PLUGINSDIR\7za.exe`
!define APPROOT             `$EXEDIR\App`

!define APACHE_PAGE    `https://www.apachelounge.com/download/`
!define PHP_SUMS       `https://downloads.php.net/~windows/releases/sha256sum.txt`
!define MARIADB_API    `https://downloads.mariadb.org/rest-api/mariadb`
!define PMA_VERSION    `https://www.phpmyadmin.net/home_page/version.json`

Var Comp
Var CompProbe
Var RemoteVersion
Var RemoteUrl
Var RemoteHash
Var LocalVersion
Var Branch
Var Series
Var ErrorReason
Var UpdateList
Var UpdateFails
Var DlUrl
Var DlFile
Var DlWindow
Var DlLabel
Var DlBar
Var DlTotalKB
Var DlProcess
Var DlMsg
Var DlShown

; Sets $Comp and the file that proves the component is complete.
!macro _WAMP_Select _NAME _PROBE
	StrCpy $Comp `${_NAME}`
	StrCpy $CompProbe `${_PROBE}`
!macroend
!define WAMP_Select `!insertmacro _WAMP_Select`

!macro _WAMP_ForEach _FUNC
	${WAMP_Select} Apache bin\httpd.exe
	Call ${_FUNC}
	${WAMP_Select} PHP php8apache2_4.dll
	Call ${_FUNC}
	${WAMP_Select} MariaDB bin\mariadbd.exe
	Call ${_FUNC}
	${WAMP_Select} phpMyAdmin index.php
	Call ${_FUNC}
!macroend
!define WAMP_ForEach `!insertmacro _WAMP_ForEach`

!define WAMP_Banner `!insertmacro _WAMP_Banner`
!macro _WAMP_Banner _TEXT
	Banner::show ""
	Banner::getWindow
	Pop $0
	GetDlgItem $0 $0 1030
	SendMessage $0 ${WM_SETTEXT} 0 `STR:${_TEXT}`
!macroend

; $R9 is true when $R8 is digits and dots and starts with a digit.
Function WAMP_IsVersion
	Push $0
	Push $1
	StrCpy $R9 false
	StrCpy $0 $R8 1
	${If} $0 != ""
		StrCpy $R9 true
		StrCpy $1 0
		${Do}
			StrCpy $0 $R8 1 $1
			${IfThen} $0 == "" ${|} ${ExitDo} ${|}
			${If} $0 != .
				; A character that is no digit changes when read as a number.
				IntOp $R7 $0 + 0
				${If} $R7 S!= $0
					StrCpy $R9 false
					${ExitDo}
				${EndIf}
			${EndIf}
			IntOp $1 $1 + 1
		${Loop}
	${EndIf}
	Pop $1
	Pop $0
FunctionEnd

; Cleans up after an update of $Comp that was interrupted outside the
; journaled part. Only called when the journal holds no update entry.
Function WAMP_Recover
	${If} ${FileExists} `${APPROOT}\$Comp-backup\*.*`
		${If} ${FileExists} `${APPROOT}\$Comp\$CompProbe`
			RMDir /r `${APPROOT}\$Comp-backup`
		${Else}
			RMDir /r `${APPROOT}\$Comp`
			Rename `${APPROOT}\$Comp-backup` `${APPROOT}\$Comp`
		${EndIf}
	${EndIf}
	RMDir /r `${APPROOT}\_new-$Comp`
	Delete `${APPROOT}\_download-$Comp.zip`
FunctionEnd

; Sets $LocalVersion for $Comp: "" when it isn't installed. The marker file is
; written by the updater and travels with the folder; without one (files that
; were copied in by hand) the program's own version resource is used.
Function WAMP_LocalVersion
	StrCpy $LocalVersion ""
	${IfNot} ${FileExists} `${APPROOT}\$Comp\$CompProbe`
		Return
	${EndIf}
	ClearErrors
	FileOpen $0 `${APPROOT}\$Comp\wamp-version.txt` r
	${IfNot} ${Errors}
		FileRead $0 $1
		FileClose $0
		${Trim} $LocalVersion $1
		Return
	${EndIf}
	StrCpy $LocalVersion 0
	${If} $Comp != phpMyAdmin
		StrCpy $0 `${APPROOT}\$Comp\$CompProbe`
		${IfThen} $Comp == PHP ${|} StrCpy $0 `${APPROOT}\PHP\php.exe` ${|}
		ClearErrors
		GetDllVersion $0 $R0 $R1
		${IfNot} ${Errors}
			IntOp $2 $R0 / 0x00010000
			IntOp $3 $R0 & 0x0000FFFF
			IntOp $4 $R1 / 0x00010000
			StrCpy $LocalVersion `$2.$3.$4`
		${EndIf}
	${EndIf}
FunctionEnd

; Downloads a small text file to $PLUGINSDIR\$DlFile. $0 is curl's exit code.
Function WAMP_Fetch
	Delete `$PLUGINSDIR\$DlFile`
	nsExec::Exec `"${CURL}" -fsSL --connect-timeout 10 --max-time 60 -o "$PLUGINSDIR\$DlFile" "$DlUrl"`
	Pop $0
FunctionEnd

; Asks the publisher for the newest $Comp. Sets $RemoteVersion, $RemoteUrl and
; $RemoteHash (a SHA-256, or the address of a file that contains it), or
; leaves $RemoteVersion empty.
Function WAMP_Remote
	StrCpy $RemoteVersion ""
	StrCpy $DlFile feed.txt
	${If} $Comp == Apache
		StrCpy $DlUrl `${APACHE_PAGE}`
		StrCpy $2 `-R -r -n -f "$PLUGINSDIR\apache.jq"`
	${ElseIf} $Comp == PHP
		StrCpy $DlUrl `${PHP_SUMS}`
		StrCpy $2 `-R -r -n --arg b $Branch -f "$PLUGINSDIR\php.jq"`
	${ElseIf} $Comp == MariaDB
		StrCpy $DlUrl `${MARIADB_API}/$Series/latest/`
		StrCpy $2 `-r -f "$PLUGINSDIR\mariadb.jq"`
	${Else}
		StrCpy $DlUrl `${PMA_VERSION}`
		StrCpy $2 `-r -f "$PLUGINSDIR\phpmyadmin.jq"`
	${EndIf}
	Call WAMP_Fetch
	${If} $0 != 0
		Return
	${EndIf}
	nsExec::ExecToStack `"${jq}" $2 "$PLUGINSDIR\feed.txt"`
	Pop $0
	Pop $1
	${If} $0 != 0
		Return
	${EndIf}
	${Trim} $1 $1
	; No match prints nothing.
	${If} $1 == ""
		Return
	${EndIf}
	${WordFind} $1 "|" "E+1" $R8
	${WordFind} $1 "|" "E+2" $RemoteUrl
	${WordFind} $1 "|" "E+3" $RemoteHash
	Call WAMP_IsVersion
	${If} $R9 == true
		StrCpy $RemoteVersion $R8
	${EndIf}
FunctionEnd

; Decides whether $Comp has to be installed or updated, and notes it in
; updates.ini.
Function WAMP_Check
	Call WAMP_LocalVersion
	${If} $LocalVersion != ""
	${AndIf} $UpdateList != check
		Return
	${EndIf}
	${WAMP_Banner} `Checking $Comp...`
	Call WAMP_Remote
	Banner::destroy
	${If} $RemoteVersion == ""
		IntOp $UpdateFails $UpdateFails + 1
		StrCpy $ErrorReason `$ErrorReason$\r$\n$Comp: couldn't read the latest version.`
		Return
	${EndIf}
	StrCpy $0 2
	${If} $LocalVersion != ""
		StrCpy $1 $RemoteVersion
		; Without a marker an Apache build date is unknown, so only compare
		; the release number.
		${If} $Comp == Apache
			${WordFind} $LocalVersion "." "#" $2
			${If} $2 = 3
				${WordFind} $RemoteVersion "." "+1" $3
				${WordFind} $RemoteVersion "." "+2" $4
				${WordFind} $RemoteVersion "." "+3" $5
				StrCpy $1 `$3.$4.$5`
			${EndIf}
		${EndIf}
		${VersionCompare} $LocalVersion $1 $0
		; A new PHPBranch is followed even when it is an older one. MariaDB
		; is never taken back: its data files don't support that.
		${If} $Comp == PHP
		${AndIf} $0 = 1
			StrLen $2 `$Branch.`
			StrCpy $3 $LocalVersion $2
			${IfThen} $3 != `$Branch.` ${|} StrCpy $0 2 ${|}
		${EndIf}
	${EndIf}
	${If} $0 = 2
		WriteINIStr `$PLUGINSDIR\updates.ini` $Comp Version $RemoteVersion
		WriteINIStr `$PLUGINSDIR\updates.ini` $Comp Url $RemoteUrl
		WriteINIStr `$PLUGINSDIR\updates.ini` $Comp Hash $RemoteHash
	${EndIf}
FunctionEnd

; Opens the download window: the banner, made wider, with a progress bar under
; its text. The bar belongs to this thread, so WAMP_Pump has to run while the
; download is waiting, or it would never be drawn.
Function WAMP_ProgressOpen
	Push $0
	Push $1
	Push $2
	Push $3
	Push $4
	Push $5
	Push $6
	Push $7
	Push $8
	Push $9
	Banner::show "Downloading $Comp $RemoteVersion.."
	Banner::getWindow
	Pop $DlWindow
	GetDlgItem $DlLabel $DlWindow 1030
	StrCpy $DlShown ""
	System::Call 'comctl32::InitCommonControls()'
	System::Call '*(i,i,i,i) p .r0'
	System::Call 'user32::GetWindowRect(p $DlWindow, p r0)'
	System::Call '*$0(i .r1, i .r2, i .r3, i .r4)'
	System::Call 'user32::GetWindowRect(p $DlLabel, p r0)'
	System::Call 'user32::MapWindowPoints(p 0, p $DlWindow, p r0, i 2)'
	System::Call '*$0(i .r5, i .r6, i .r7, i .r8)'
	System::Free $0
	; Sizes come from the label, so they follow the DPI the banner uses.
	Push $R8
	Push $R9
	IntOp $9 $7 - $5
	IntOp $0 $8 - $6
	IntOp $R9 $0 / 2
	IntOp $R8 $9 / 2
	IntOp $9 $9 + $R8
	IntOp $3 $3 - $1
	IntOp $3 $3 + $R8
	IntOp $4 $4 - $2
	IntOp $4 $4 + $0
	IntOp $4 $4 + $R9
	IntOp $7 $R8 / 2
	IntOp $1 $1 - $7
	IntOp $7 $0 + $R9
	IntOp $7 $7 / 2
	IntOp $2 $2 - $7
	; SWP_NOZORDER|SWP_NOACTIVATE
	System::Call 'user32::SetWindowPos(p $DlWindow, p 0, i r1, i r2, i r3, i r4, i 0x14)'
	; SWP_NOMOVE|SWP_NOZORDER|SWP_NOACTIVATE
	System::Call 'user32::SetWindowPos(p $DlLabel, p 0, i 0, i 0, i r9, i r0, i 0x16)'
	IntOp $8 $8 + $R9
	Pop $R9
	Pop $R8
	; WS_CHILD|WS_VISIBLE, PBS_SMOOTH
	System::Call 'user32::CreateWindowExW(i 0, w "msctls_progress32", w "", i 0x50000001, i r5, i r8, i r9, i r0, p $DlWindow, p 0, p 0, p 0) p .s'
	Pop $DlBar
	${If} $DlTotalKB > 0
		; PBM_SETRANGE32 0 to 100
		SendMessage $DlBar 0x406 0 100
	${Else}
		; Size unknown: a marquee (PBS_MARQUEE, PBM_SETMARQUEE).
		System::Call 'user32::GetWindowLongW(p $DlBar, i -16) i .r1'
		IntOp $1 $1 | 0x08
		System::Call 'user32::SetWindowLongW(p $DlBar, i -16, i r1)'
		SendMessage $DlBar 0x40A 1 30
	${EndIf}
	System::Call '*(&i32) p .s'
	Pop $DlMsg
	Call WAMP_Pump
	Pop $9
	Pop $8
	Pop $7
	Pop $6
	Pop $5
	Pop $4
	Pop $3
	Pop $2
	Pop $1
	Pop $0
FunctionEnd

Function WAMP_ProgressClose
	${If} $DlBar != ""
		System::Call 'user32::DestroyWindow(p $DlBar)'
		StrCpy $DlBar ""
	${EndIf}
	${If} $DlMsg != ""
		System::Free $DlMsg
		StrCpy $DlMsg ""
	${EndIf}
	Banner::destroy
FunctionEnd

; Handles the messages waiting for this thread (the progress bar's).
Function WAMP_Pump
	Push $0
	${Do}
		; PM_REMOVE
		System::Call 'user32::PeekMessageW(p $DlMsg, p 0, i 0, i 0, i 1) i .r0'
		${IfThen} $0 = 0 ${|} ${ExitDo} ${|}
		System::Call 'user32::TranslateMessage(p $DlMsg)'
		System::Call 'user32::DispatchMessageW(p $DlMsg)'
	${Loop}
	Pop $0
FunctionEnd

; Shows $0 bytes downloaded.
Function WAMP_ProgressSet
	Push $1
	Push $2
	Push $3
	Push $4
	IntOp $1 $0 / 1024
	; Tenths of a MB.
	IntOp $2 $1 * 10
	IntOp $2 $2 / 1024
	IntOp $3 $2 % 10
	IntOp $2 $2 / 10
	StrCpy $2 `$2.$3`
	${If} $DlTotalKB > 0
		IntOp $4 $1 * 100
		IntOp $4 $4 / $DlTotalKB
		${IfThen} $4 > 100 ${|} StrCpy $4 100 ${|}
		IntOp $3 $DlTotalKB * 10
		IntOp $3 $3 / 1024
		IntOp $1 $3 % 10
		IntOp $3 $3 / 10
		StrCpy $3 `$4%  ($2 / $3.$1 MB)`
		SendMessage $DlBar 0x402 $4 0
	${Else}
		StrCpy $3 `$2 MB`
	${EndIf}
	${If} $3 != $DlShown
		StrCpy $DlShown $3
		SendMessage $DlLabel ${WM_SETTEXT} 0 `STR:Downloading $Comp  $3`
	${EndIf}
	Pop $4
	Pop $3
	Pop $2
	Pop $1
FunctionEnd

; Sets $DlTotalKB to the size of $DlUrl in KB, or 0 when the server doesn't
; say. The last Content-Length counts, the ones before belong to redirects.
Function WAMP_DownloadSize
	Push $0
	Push $1
	Push $2
	StrCpy $DlTotalKB 0
	Delete `$PLUGINSDIR\headers.txt`
	nsExec::Exec `"${CURL}" -fsSIL --connect-timeout 10 -o "$PLUGINSDIR\headers.txt" "$DlUrl"`
	Pop $0
	ClearErrors
	FileOpen $0 `$PLUGINSDIR\headers.txt` r
	${IfNot} ${Errors}
		${Do}
			ClearErrors
			FileRead $0 $1
			${IfThen} ${Errors} ${|} ${ExitDo} ${|}
			StrCpy $2 $1 15
			${If} $2 == "content-length:"
				StrCpy $1 $1 "" 15
				${Trim} $1 $1
				IntOp $DlTotalKB $1 / 1024
			${EndIf}
		${Loop}
		FileClose $0
	${EndIf}
	${IfThen} $DlTotalKB < 0 ${|} StrCpy $DlTotalKB 0 ${|}
	Pop $2
	Pop $1
	Pop $0
FunctionEnd

; Downloads $DlUrl to the file $DlFile, showing its progress. $0 is curl's
; exit code, or -1 when curl could not be started.
Function WAMP_Download
	Push $1
	Push $2
	Push $3
	Push $4
	Push $5
	Push $6
	Delete $DlFile
	Call WAMP_DownloadSize
	Call WAMP_ProgressOpen
	StrCpy $0 -1
	StrCpy $1 `"${CURL}" -fsSL --connect-timeout 10 -o "$DlFile" "$DlUrl"`
	System::Call '*(i 68, &i64) p .r2'
	System::Call '*(&i16) p .r3'
	; CREATE_NO_WINDOW
	System::Call 'kernel32::CreateProcessW(p 0, w r1, p 0, p 0, i 0, i 0x08000000, p 0, p 0, p r2, p r3) i .r4'
	${If} $4 <> 0
		System::Call '*$3(p .r4, p .r5)'
		System::Call 'kernel32::CloseHandle(p r5)'
		StrCpy $DlProcess $4
		System::Call '*(&i36) p .r6'
		${Do}
			System::Call 'kernel32::WaitForSingleObject(p $DlProcess, i 100) i .r5'
			Call WAMP_Pump
			; nFileSizeLow of WIN32_FILE_ATTRIBUTE_DATA, at offset 32.
			StrCpy $0 0
			System::Call 'kernel32::GetFileAttributesExW(w "$DlFile", i 0, p r6) i .r4'
			${If} $4 <> 0
				System::Call '*$6(&i32, i .r0)'
			${EndIf}
			Call WAMP_ProgressSet
		${LoopWhile} $5 <> 0
		System::Call 'kernel32::GetExitCodeProcess(p $DlProcess, *i .r0)'
		System::Call 'kernel32::CloseHandle(p $DlProcess)'
		System::Free $6
	${EndIf}
	System::Free $2
	System::Free $3
	Call WAMP_ProgressClose
	Pop $6
	Pop $5
	Pop $4
	Pop $3
	Pop $2
	Pop $1
FunctionEnd

; $R9 is true when the file $DlFile has the published SHA-256.
Function WAMP_Verify
	StrCpy $R9 false
	nsExec::ExecToStack `"${CERTUTIL}" -hashfile "$DlFile" SHA256`
	Pop $0
	Pop $1
	${If} $0 != 0
		Return
	${EndIf}
	; The hash is on the second line, on some systems with spaces in it.
	${WordFind} $1 "$\n" "E+2" $2
	${WordReplace} $2 " " "" "+" $2
	${Trim} $2 $2
	StrLen $3 $2
	${If} $3 != 64
		Return
	${EndIf}
	StrCpy $3 $RemoteHash 4
	${If} $3 != http
		${IfThen} $2 == $RemoteHash ${|} StrCpy $R9 true ${|}
		Return
	${EndIf}
	; The publisher's checksum file may be laid out in any way; it only has
	; to contain this exact hash.
	Push $DlUrl
	Push $DlFile
	StrCpy $DlUrl $RemoteHash
	StrCpy $DlFile sum.txt
	Call WAMP_Fetch
	Pop $DlFile
	Pop $DlUrl
	${If} $0 != 0
		Return
	${EndIf}
	ClearErrors
	FileOpen $0 `$PLUGINSDIR\sum.txt` r
	${IfNot} ${Errors}
		${Do}
			ClearErrors
			FileRead $0 $1
			${IfThen} ${Errors} ${|} ${ExitDo} ${|}
			; Removing the hash changes the line only when it is in it.
			${WordReplace} $1 $2 "" "+" $3
			${If} $3 != $1
				StrCpy $R9 true
				${ExitDo}
			${EndIf}
		${Loop}
		FileClose $0
	${EndIf}
FunctionEnd

; $R6 receives the folder inside _new-$Comp that holds the component.
Function WAMP_FindRoot
	StrCpy $R6 `${APPROOT}\_new-$Comp`
	${If} ${FileExists} `$R6\$CompProbe`
		Return
	${EndIf}
	; The other archives wrap everything in one folder.
	FindFirst $0 $1 `${APPROOT}\_new-$Comp\*`
	${DoWhile} $1 != ""
		${If} $1 != .
		${AndIf} $1 != ..
		${AndIf} ${FileExists} `${APPROOT}\_new-$Comp\$1\$CompProbe`
			StrCpy $R6 `${APPROOT}\_new-$Comp\$1`
			${ExitDo}
		${EndIf}
		FindNext $0 $1
	${Loop}
	FindClose $0
FunctionEnd

; Downloads, checks, unpacks and swaps in $Comp, when updates.ini lists it.
Function WAMP_Apply
	ReadINIStr $RemoteVersion `$PLUGINSDIR\updates.ini` $Comp Version
	${If} $RemoteVersion == ""
		Return
	${EndIf}
	ReadINIStr $RemoteUrl `$PLUGINSDIR\updates.ini` $Comp Url
	ReadINIStr $RemoteHash `$PLUGINSDIR\updates.ini` $Comp Hash
	Call WAMP_LocalVersion
	CreateDirectory `${APPROOT}`
	StrCpy $DlUrl $RemoteUrl
	StrCpy $DlFile `${APPROOT}\_download-$Comp.zip`
	Call WAMP_Download
	${If} $0 != 0
	${OrIfNot} ${FileExists} $DlFile
		StrCpy $1 "the download failed."
		Goto failed
	${EndIf}
	${WAMP_Banner} `Updating $Comp. Almost done..`
	Call WAMP_Verify
	${If} $R9 != true
		StrCpy $1 "the download does not match the published SHA-256."
		Goto failed
	${EndIf}

	; Unpack beside the old version, which stays untouched until the new one
	; is complete.
	RMDir /r `${APPROOT}\_new-$Comp`
	nsExec::Exec `"${7za}" x "$DlFile" -o"${APPROOT}\_new-$Comp" -y -bso0 -bsp0`
	Pop $R7
	Call WAMP_FindRoot
	${If} $R7 != 0
	${OrIfNot} ${FileExists} `$R6\$CompProbe`
		StrCpy $1 "the download could not be extracted."
		Goto failed
	${EndIf}
	ClearErrors
	FileOpen $0 `$R6\wamp-version.txt` w
	FileWrite $0 $RemoteVersion
	FileClose $0

	; Keep a copy of the databases from before a MariaDB update.
	${If} $Comp == MariaDB
	${AndIf} $LocalVersion != ""
	${AndIf} ${FileExists} `$EXEDIR\Data\mysql\*.*`
		RMDir /r `$EXEDIR\Data\mysql-backup`
		ClearErrors
		CreateDirectory `$EXEDIR\Data\mysql-backup`
		CopyFiles /SILENT `$EXEDIR\Data\mysql\*.*` `$EXEDIR\Data\mysql-backup`
		${If} ${Errors}
			StrCpy $1 "the databases could not be backed up."
			Goto failed
		${EndIf}
	${EndIf}

	${If} ${FileExists} `${APPROOT}\$Comp\*.*`
		; Moving the current version aside is the backup. It is journaled
		; right away, so from here a failure or a crash puts it back.
		ClearErrors
		Rename `${APPROOT}\$Comp` `${APPROOT}\$Comp-backup`
		${If} ${Errors}
			StrCpy $1 "it is in use and can't be replaced right now."
			Goto failed
		${EndIf}
		${Journal::Record} WAMPUpdate DIR `${APPROOT}\$Comp` `${APPROOT}\$Comp-backup` recursive ""
		ClearErrors
		Rename $R6 `${APPROOT}\$Comp`
		${If} ${Errors}
			${Journal::Rollback} WAMPUpdate
			StrCpy $1 "the new version could not be moved into place."
			Goto failed
		${EndIf}
		; Commit. The entry goes first: if the launcher stops before the old
		; copy is deleted, WAMP_Recover deletes it on the next launch.
		${Journal::Discard} WAMPUpdate
		RMDir /r `${APPROOT}\$Comp-backup`
	${Else}
		ClearErrors
		Rename $R6 `${APPROOT}\$Comp`
		${If} ${Errors}
			StrCpy $1 "the new version could not be moved into place."
			Goto failed
		${EndIf}
	${EndIf}
	Banner::destroy
	Delete $DlFile
	RMDir /r `${APPROOT}\_new-$Comp`
	${If} $Comp == Apache
		${WriteAppInfoConfig} Version DisplayVersion `$RemoteVersion`
	${EndIf}
	Return

	failed:
	Banner::destroy
	Delete $DlFile
	RMDir /r `${APPROOT}\_new-$Comp`
	IntOp $UpdateFails $UpdateFails + 1
	StrCpy $ErrorReason `$ErrorReason$\r$\n$Comp: $1`
FunctionEnd

; Appends "name old -> new" for $Comp to $R5 (updates) or $R4 (first install).
Function WAMP_Describe
	ReadINIStr $RemoteVersion `$PLUGINSDIR\updates.ini` $Comp Version
	${If} $RemoteVersion != ""
		Call WAMP_LocalVersion
		${If} $LocalVersion == ""
			StrCpy $R4 `$R4$\r$\n$Comp $RemoteVersion`
		${Else}
			StrCpy $R5 `$R5$\r$\n$Comp $LocalVersion -> $RemoteVersion`
		${EndIf}
	${EndIf}
FunctionEnd

; Installs what is missing and, with UpdateCheck=true, offers newer versions.
Function WAMP_Update
	; An earlier swap that could not be undone yet (a file in use) is retried
	; on the next launch; don't start another one.
	${Journal::HasEntries} WAMPUpdate $0
	${If} $0 > 0
		Return
	${EndIf}
	${WAMP_ForEach} WAMP_Recover

	ClearErrors
	${ConfigReads} `${CONFIG}` PHPBranch= $Branch
	${Trim} $Branch $Branch
	StrCpy $R8 $Branch
	Call WAMP_IsVersion
	${IfThen} $R9 != true ${|} StrCpy $Branch 8.4 ${|}
	${ConfigReads} `${CONFIG}` MariaDBSeries= $Series
	${Trim} $Series $Series
	StrCpy $R8 $Series
	Call WAMP_IsVersion
	${IfThen} $R9 != true ${|} StrCpy $Series 12.3 ${|}

	; "check" looks at everything; otherwise only missing components.
	${ConfigReads} `${CONFIG}` UpdateCheck= $0
	StrCpy $UpdateList missing
	${IfThen} $0 == true ${|} StrCpy $UpdateList check ${|}

	InitPluginsDir
	File /oname=$PLUGINSDIR\jq.exe Contrib\bin\jq.exe
	File /oname=$PLUGINSDIR\7za.exe Contrib\bin\7za.exe
	File /oname=$PLUGINSDIR\apache.jq "${PACKAGE}\Other\Source\jq\apache.jq"
	File /oname=$PLUGINSDIR\php.jq "${PACKAGE}\Other\Source\jq\php.jq"
	File /oname=$PLUGINSDIR\mariadb.jq "${PACKAGE}\Other\Source\jq\mariadb.jq"
	File /oname=$PLUGINSDIR\phpmyadmin.jq "${PACKAGE}\Other\Source\jq\phpmyadmin.jq"

	StrCpy $UpdateFails 0
	StrCpy $ErrorReason ""
	${WAMP_ForEach} WAMP_Check

	StrCpy $R4 ""
	StrCpy $R5 ""
	${WAMP_ForEach} WAMP_Describe
	${If} $R4 != ""
		MessageBox MB_YESNO|MB_ICONQUESTION|MB_TOPMOST `${PORTABLEAPPNAME} needs to download:$R4$R5$\r$\n$\r$\nDownload now?` IDNO done
	${ElseIf} $R5 != ""
		MessageBox MB_YESNO|MB_ICONQUESTION|MB_TOPMOST `Updates are available:$R5$\r$\n$\r$\nDo you want to update now?` IDNO done
	${Else}
		Goto report
	${EndIf}
	${WAMP_ForEach} WAMP_Apply

	report:
	${If} $UpdateFails > 0
		MessageBox MB_ICONEXCLAMATION|MB_TOPMOST `Update check or update failed:$ErrorReason$\r$\n$\r$\nInstalled versions were kept. It is tried again on the next launch.`
	${EndIf}
	done:
FunctionEnd

${SegmentFile}

${SegmentPrePrimary}
	; Runs after crash recovery and after the journal session is open. Servers
	; left over from a crash would block both the update and their ports.
	${WAMPStopServers} `${APPROOT}`
	Call WAMP_Update
!macroend

${SegmentPostPrimary}
	${WAMPStopServers} `${APPROOT}`
!macroend
