; CodeLite Portable custom code for PortableApps Compiler.
; For support, visit the GitHub project:
; https://github.com/daemondevin/pac-man
;
; CodeLite keeps its settings, workspaces list, code completion databases and
; logs in the folder its --datadir option names, which the launcher INI points
; at Data\CodeLite. What this file adds:
;
;   Updates    Before CodeLite starts, at most every UpdateInterval days,
;              codelite.org/packages.json (the file CodeLite's own update check
;              reads) is asked for the newest stable Windows release. A newer
;              one is downloaded as the official installer from
;              downloads.codelite.org, checked against the checksum that page
;              lists, run silently into a staging folder (it is an Inno Setup
;              installer, so nothing is installed on the computer), and its
;              files are swapped in. The swap is journaled, so a crash halfway
;              puts the old CodeLite back. A package without CodeLite offers to
;              download it the same way.
;   Leftovers  An empty %APPDATA%\CodeLite or %LOCALAPPDATA%\CodeLite that
;              CodeLite creates anyway is journaled and removed again.
;   Version    The version that ran is written to appinfo.ini.

; Defines
!define CL_APP       `$EXEDIR\App\CodeLite`
!define CL_EXE       `${CL_APP}\bin\codelite.exe`
!define CL_STAGE     `$EXEDIR\App\CodeLiteUpdate`
!define CL_PACKAGES  `https://codelite.org/packages.json`
!define CL_DOWNLOADS `https://downloads.codelite.org/`
!define CL_INSTALLER `https://downloads.codelite.org/downloads.php?windows_64`

; Variables
Var CLVersion       ; the stable release on offer (18.5.0)
Var CLURL           ; where its installer comes from
Var CLSum           ; the installer's SHA-256, or ""

; Shared update helpers (from the browser packages)

; $R0 = days since 1601, from the system clock.
Function BR_Today
	Push $0
	System::Call `kernel32::GetSystemTimeAsFileTime(*l .r0)`
	System::Int64Op $0 / 864000000000
	Pop $R0
	Pop $0
FunctionEnd

; Downloads $R0 to the file $R1. $R2 = ok, or the error code.
Function BR_Download
	Push $0
	Delete $R1
	System::Call `ole32::CoInitialize(p 0)`
	System::Call `wininet::DeleteUrlCacheEntryW(w R0) i .r0`
	System::Call `urlmon::URLDownloadToFileW(p 0, w R0, w R1, i 0, p 0) i .r0`
	${If} $0 = 0
	${AndIf} ${FileExists} $R1
		StrCpy $R2 ok
	${Else}
		IntFmt $R2 "error 0x%08X" $0
	${EndIf}
	Pop $0
FunctionEnd

; $R3 = the hash of the file $R0 in lower case hexadecimal, or "". $R1 is
; the CryptoAPI algorithm (0x800C SHA-256, 0x800E SHA-512), $R2 its size in
; bytes.
Function BR_HashFile
	Push $0
	Push $1
	Push $2
	Push $3
	Push $4
	Push $5
	Push $6
	Push $8
	Push $9
	StrCpy $R3 ""
	; PROV_RSA_AES, CRYPT_VERIFYCONTEXT
	System::Call `advapi32::CryptAcquireContextW(*p .r0, p 0, p 0, i 24, i 0xF0000000) i .r9`
	${If} $9 <> 0
		System::Call `advapi32::CryptCreateHash(p r0, i R1, p 0, i 0, *p .r1) i .r9`
		${If} $9 <> 0
			; GENERIC_READ, FILE_SHARE_READ, OPEN_EXISTING
			System::Call `kernel32::CreateFileW(w R0, i 0x80000000, i 1, p 0, i 3, i 0, p 0) p .r2`
			${If} $2 <> -1
				System::Alloc 1048576
				Pop $3
				StrCpy $8 ok
				${Do}
					System::Call `kernel32::ReadFile(p r2, p r3, i 1048576, *i .r4, p 0) i .r9`
					${If} $9 = 0
						StrCpy $8 fail
						${Break}
					${EndIf}
					${IfThen} $4 = 0 ${|} ${Break} ${|}
					System::Call `advapi32::CryptHashData(p r1, p r3, i r4, i 0) i .r9`
					${If} $9 = 0
						StrCpy $8 fail
						${Break}
					${EndIf}
				${Loop}
				System::Call `kernel32::CloseHandle(p r2)`
				${If} $8 == ok
					; HP_HASHVAL
					System::Call `advapi32::CryptGetHashParam(p r1, i 2, p r3, *i R2 r4, i 0) i .r9`
					${If} $9 <> 0
					${AndIf} $4 = $R2
						StrCpy $5 0
						${Do}
							IntOp $6 $3 + $5
							System::Call `*$6(&i1 .r2)`
							IntOp $2 $2 & 0xFF
							IntFmt $2 "%02x" $2
							StrCpy $R3 `$R3$2`
							IntOp $5 $5 + 1
						${LoopUntil} $5 = $R2
					${EndIf}
				${EndIf}
				System::Free $3
			${EndIf}
			System::Call `advapi32::CryptDestroyHash(p r1)`
		${EndIf}
		System::Call `advapi32::CryptReleaseContext(p r0, i 0)`
	${EndIf}
	Pop $9
	Pop $8
	Pop $6
	Pop $5
	Pop $4
	Pop $3
	Pop $2
	Pop $1
	Pop $0
FunctionEnd

; $R2 = 1 when version $R0 is newer than $R1, else 0.
Function BR_IsNewer
	${If} $R1 == ""
		StrCpy $R2 1
	${Else}
		${VersionCompare} $R0 $R1 $R2
		${IfThen} $R2 != 1 ${|} StrCpy $R2 0 ${|}
	${EndIf}
FunctionEnd

; Swaps the program folder App\$R0 for $R1. The old one is kept as
; $R0.previous until the new one is in place; the journal puts it back if
; the launcher stops halfway. $R2 = ok, or why not. Call BR_Preserve
; (defined by the package) to carry files over.
Function BR_Swap
	Push $0
	Push $1
	Push $R1
	StrCpy $0 `$EXEDIR\App\$R0`
	StrCpy $1 `$EXEDIR\App\$R0.previous`
	RMDir /r $1
	${Journal::Record} BrowserSwap CMD `"$SYSDIR\cmd.exe" /c if exist "$1\*" (rd /s /q "$0" 2>nul & move /y "$1" "$0")` "0" "" ""
	ClearErrors
	Rename $0 $1
	${If} ${Errors}
		${Journal::Discard} BrowserSwap
		StrCpy $R2 "the program folder is in use"
	${Else}
		Rename $R1 $0
		${If} ${Errors}
			${Journal::Rollback} BrowserSwap
			StrCpy $R2 "the new version couldn't be moved into place"
		${Else}
			Push $R0
			StrCpy $R0 $1
			StrCpy $R1 $0
			Call BR_Preserve
			Pop $R0
			${Journal::Discard} BrowserSwap
			RMDir /r $1
			StrCpy $R2 ok
		${EndIf}
	${EndIf}
	ClearErrors
	Pop $R1
	Pop $1
	Pop $0
FunctionEnd

; A launch that stopped between the two renames of a swap leaves an empty
; App\$R0 and a $R0.previous folder; that's put back. $R1 is a file that a
; complete program folder has.
Function BR_Repair
	${If} ${FileExists} `$EXEDIR\App\$R0.previous\$R1`
	${AndIfNot} ${FileExists} `$EXEDIR\App\$R0\$R1`
		RMDir /r `$EXEDIR\App\$R0`
		Rename `$EXEDIR\App\$R0.previous` `$EXEDIR\App\$R0`
	${EndIf}
	ClearErrors
FunctionEnd

; Whether to check for an update now: $R2 = 1 or 0. UpdateCheck=off never
; does, and the others at most every UpdateInterval days.
Function BR_UpdateDue
	Push $R0
	Push $0
	Push $1
	StrCpy $R2 0
	ClearErrors
	${ReadUserConfig} $0 UpdateCheck
	${If} $0 != off
		${ReadUserConfig} $0 UpdateInterval
		${IfThen} $0 == "" ${|} StrCpy $0 1 ${|}
		${ReadSettings} $1 LastUpdateCheck
		Call BR_Today
		StrCpy $R2 1
		${If} $1 != ""
			IntOp $1 $R0 - $1
			${If} $1 < $0
			${AndIf} $1 >= 0
				StrCpy $R2 0
			${EndIf}
		${EndIf}
	${EndIf}
	ClearErrors
	Pop $1
	Pop $0
	Pop $R0
FunctionEnd

; Remembers that an update check was made today.
Function BR_UpdateChecked
	Push $R0
	CreateDirectory `${SET}`
	Call BR_Today
	${WriteSettings} $R0 LastUpdateCheck
	Pop $R0
FunctionEnd

; CodeLite's side

; $R1 = the version of the program file $R0, as 18.5.0.0, or "".
Function CL_FileVersion
	Push $0
	Push $1
	Push $2
	Push $3
	StrCpy $R1 ""
	ClearErrors
	GetDllVersion $R0 $0 $1
	${IfNot} ${Errors}
		IntOp $2 $0 >> 16
		IntOp $2 $2 & 0xFFFF
		IntOp $3 $0 & 0xFFFF
		StrCpy $R1 `$2.$3`
		IntOp $2 $1 >> 16
		IntOp $2 $2 & 0xFFFF
		IntOp $3 $1 & 0xFFFF
		StrCpy $R1 `$R1.$2.$3`
	${EndIf}
	ClearErrors
	Pop $3
	Pop $2
	Pop $1
	Pop $0
FunctionEnd

; Asks codelite.org for the newest stable Windows release. packages.json is
; the file CodeLite's own update check reads: a "platforms" list whose Windows
; entry ("os":"msw", "arch":"x86_64") has "isRelease" and a "version" that
; is a number, 18500 for 18.5.0 (major * 1000 + minor * 100 + patch). Sets
; $CLVersion. $R2 = ok, or why not.
;
; The answer is read in pieces, with the end of each kept for the next, and
; white space taken out, so one long line is fine.
Function CL_LatestVersion
	Push $R0
	Push $R1
	Push $0
	Push $1
	Push $2
	Push $3
	Push $4
	Push $5
	ClearErrors
	StrCpy $CLVersion ""
	CreateDirectory `${CL_STAGE}`
	StrCpy $R0 `${CL_PACKAGES}`
	StrCpy $R1 `${CL_STAGE}\packages.json`
	Call BR_Download
	${If} $R2 == ok
		StrCpy $2 ""
		StrCpy $5 notfound
		FileOpen $0 $R1 r
		${Do}
			ClearErrors
			FileRead $0 $1 650
			${IfThen} ${Errors} ${|} ${Break} ${|}
			${WordReplace} $1 " " "" "+" $1
			${WordReplace} $1 "$\t" "" "+" $1
			${WordReplace} $1 "$\r" "" "+" $1
			${WordReplace} $1 "$\n" "" "+" $1
			StrCpy $2 `$2$1`
			ClearErrors
			; The fields after "os":"msw" up to the closing brace.
			${WordFind} `x$2` `"os":"msw"` "E+1}" $3
			${IfNot} ${Errors}
				${WordFind} `x$3` `}` "E+1{" $3
				${IfNot} ${Errors}
					StrCpy $3 $3 "" 1
					; The fields before it, back to the opening brace.
					${WordFind} `x$2` `"os":"msw"` "E+1{" $4
					StrCpy $4 $4 "" 1
					${WordFind} `x$4` `{` "E-1}" $4
					${If} ${Errors}
						StrCpy $4 ""
					${EndIf}
					StrCpy $4 `$4$3`
					; Stable releases only, as CodeLite's own check.
					ClearErrors
					${WordFind} `x$4` `"isRelease":true` "E+1" $1
					${If} ${Errors}
						StrCpy $5 "the Windows entry isn't a stable release"
					${Else}
						ClearErrors
						${WordFind} `x$4` `"version":` "E+1}" $1
						${IfNot} ${Errors}
							; The number ends at a comma or the end.
							ClearErrors
							${WordFind} `x$1` `,` "E+1{" $3
							${IfNot} ${Errors}
								StrCpy $1 $3 "" 1
							${EndIf}
							${StrFilter} $1 "1" "0123456789" "" $3
							StrLen $4 $1
							${If} $3 S== $1
							${AndIf} $4 >= 5
							${AndIf} $4 <= 6
								IntOp $3 $1 / 1000
								IntOp $4 $1 % 1000
								IntOp $5 $4 / 100
								IntOp $4 $4 % 100
								StrCpy $CLVersion `$3.$5.$4`
								StrCpy $5 ok
							${EndIf}
						${EndIf}
					${EndIf}
					${Break}
				${EndIf}
			${EndIf}
			StrCpy $2 $2 "" -350
		${Loop}
		FileClose $0
		${If} $CLVersion == ""
			${If} $5 == notfound
				StrCpy $R2 "codelite.org didn't name a Windows release"
			${Else}
				StrCpy $R2 $5
			${EndIf}
		${Else}
			StrCpy $R2 ok
		${EndIf}
	${Else}
		StrCpy $R2 "codelite.org couldn't be reached ($R2)"
	${EndIf}
	Delete `${CL_STAGE}\packages.json`
	ClearErrors
	Pop $5
	Pop $4
	Pop $3
	Pop $2
	Pop $1
	Pop $0
	Pop $R1
	Pop $R0
FunctionEnd

; Sets $CLURL, and $CLSum when a checksum is known. InstallerURL and
; InstallerSHA256 in the settings file name the installer and its checksum
; by hand. Otherwise the installer is the one the downloads page links
; (windows_64), and its checksum is the 64 hex digits the page lists after
; that link; if the page has none, or it can't be read, $CLSum stays "".
Function CL_FindInstaller
	Push $R0
	Push $R1
	Push $R2
	Push $0
	Push $1
	Push $2
	Push $3
	Push $4
	Push $5
	StrCpy $CLURL ""
	StrCpy $CLSum ""
	${ReadUserConfig} $0 InstallerURL
	${IfThen} $0 == "" ${|} StrCpy $0 `${CL_INSTALLER}` ${|}
	StrCpy $CLURL $0
	${ReadUserConfig} $0 InstallerSHA256
	${If} $0 != ""
		StrLen $1 $0
		${StrFilter} $0 "-" "" "" $2
		${If} $1 = 64
			StrCpy $CLSum $2
		${EndIf}
	${Else}
		CreateDirectory `${CL_STAGE}`
		StrCpy $R0 `${CL_DOWNLOADS}`
		StrCpy $R1 `${CL_STAGE}\downloads.html`
		Call BR_Download
		${If} $R2 == ok
			StrCpy $2 ""
			StrCpy $4 0
			FileOpen $0 $R1 r
			${Do}
				ClearErrors
				FileRead $0 $1 650
				${IfThen} ${Errors} ${|} ${Break} ${|}
				StrCpy $2 `$2$1`
				${If} $4 = 0
					ClearErrors
					${WordFind} `x$2` `windows_64` "E+1}" $3
					${IfNot} ${Errors}
						StrCpy $2 $3
						StrCpy $4 1
					${Else}
						StrCpy $2 $2 "" -350
					${EndIf}
				${EndIf}
				${If} $4 > 0
					; The first run of 64 hex digits after the link.
					StrLen $3 $2
					StrCpy $5 0
					${DoWhile} $5 <= $3
						StrCpy $1 $2 64 $5
						StrLen $R2 $1
						${If} $R2 = 64
							${StrFilter} $1 "1" "abcdefABCDEF" "" $R0
							${If} $R0 S== $1
								; Not part of a longer run of letters and digits.
								StrCpy $R0 ""
								${If} $5 > 0
									IntOp $R2 $5 - 1
									StrCpy $R0 $2 1 $R2
								${EndIf}
								StrCpy $R2 $2 1 $5
								ClearErrors
								${StrFilter} $R0 "1" "0123456789abcdefABCDEF" "" $R1
								${If} $R0 == ""
								${OrIf} $R1 == ""
									${StrFilter} $1 "-" "" "" $CLSum
									StrCpy $4 2
									${Break}
								${EndIf}
							${EndIf}
						${EndIf}
						IntOp $5 $5 + 1
					${Loop}
					${If} $4 = 2
						${Break}
					${EndIf}
					; Look no further than a few pieces past the link.
					IntOp $4 $4 + 1
					${If} $4 > 6
						${Break}
					${EndIf}
					StrCpy $2 $2 "" -100
				${EndIf}
			${Loop}
			FileClose $0
		${EndIf}
		Delete `${CL_STAGE}\downloads.html`
	${EndIf}
	ClearErrors
	Pop $5
	Pop $4
	Pop $3
	Pop $2
	Pop $1
	Pop $0
	Pop $R2
	Pop $R1
	Pop $R0
FunctionEnd

; Removes the uninstall entry the installer leaves for the staging folder
; (Windows' list of programs), so nothing of the staged copy stays on the
; computer. Both registry views of HKLM, and HKCU.
Function CL_ForgetInstall
	Push $0
	Push $1
	Push $2
	Push $3
	Push $4
	StrCpy $4 0
	${Do}
		${If} $4 = 0
			SetRegView 32
		${ElseIf} $4 = 1
			SetRegView 64
		${Else}
			${Break}
		${EndIf}
		; HKLM first, then HKCU.
		StrCpy $3 0
		${Do}
			StrCpy $0 0
			${Do}
				${If} $3 = 0
					EnumRegKey $1 HKLM `Software\Microsoft\Windows\CurrentVersion\Uninstall` $0
				${Else}
					EnumRegKey $1 HKCU `Software\Microsoft\Windows\CurrentVersion\Uninstall` $0
				${EndIf}
				${IfThen} $1 == "" ${|} ${ExitDo} ${|}
				IntOp $0 $0 + 1
				${If} $3 = 0
					ReadRegStr $2 HKLM `Software\Microsoft\Windows\CurrentVersion\Uninstall\$1` `Inno Setup: App Path`
				${Else}
					ReadRegStr $2 HKCU `Software\Microsoft\Windows\CurrentVersion\Uninstall\$1` `Inno Setup: App Path`
				${EndIf}
				${If} $2 == `${CL_STAGE}\files\CodeLite`
				${OrIf} $2 == `${CL_STAGE}\files\CodeLite\`
					${If} $3 = 0
						DeleteRegKey HKLM `Software\Microsoft\Windows\CurrentVersion\Uninstall\$1`
					${Else}
						DeleteRegKey HKCU `Software\Microsoft\Windows\CurrentVersion\Uninstall\$1`
					${EndIf}
					; Start again: the list has shifted.
					StrCpy $0 0
				${EndIf}
			${Loop}
			IntOp $3 $3 + 1
		${LoopUntil} $3 = 2
		IntOp $4 $4 + 1
	${Loop}
	SetRegView lastused
	ClearErrors
	Pop $4
	Pop $3
	Pop $2
	Pop $1
	Pop $0
FunctionEnd

; Downloads, checks and unpacks CodeLite $CLVersion into the staging folder.
; The installer is run silently into App\CodeLiteUpdate\files\CodeLite, and
; the uninstall entry it adds is removed again. $R2 = ok, or why not; $R3 =
; the new CodeLite folder.
Function CL_Fetch
	Push $R0
	Push $R1
	Push $0
	Push $1
	Push $2
	StrCpy $2 `${CL_STAGE}\CodeLite-setup.exe`
	RMDir /r `${CL_STAGE}\files`
	Call CL_FindInstaller
	${If} $CLSum == ""
		${ReadUserConfig} $0 AllowUnverified
		${If} $0 != true
			MessageBox MB_YESNO|MB_ICONEXCLAMATION `codelite.org lists no checksum for the CodeLite $CLVersion installer, so it can't be checked.$\r$\n$\r$\nDownload and use it anyway? It comes from codelite.org over HTTPS.` IDYES CL_Fetch_Unverified
			StrCpy $R2 "there is no checksum to check the installer against"
			Goto CL_Fetch_End
		${EndIf}
		CL_Fetch_Unverified:
	${EndIf}
	Banner::show `Downloading CodeLite $CLVersion from codelite.org...`
	StrCpy $R0 $CLURL
	StrCpy $R1 $2
	Call BR_Download
	Banner::destroy
	${If} $R2 != ok
		StrCpy $R2 "CodeLite couldn't be downloaded ($R2)"
		Goto CL_Fetch_End
	${EndIf}
	; An installer is a program: it starts with "MZ", and is far bigger than
	; a web page.
	FileOpen $0 $2 r
	FileRead $0 $1 2
	FileClose $0
	${If} $1 != "MZ"
		StrCpy $R2 "the download isn't an installer"
		Goto CL_Fetch_End
	${EndIf}
	${If} $CLSum != ""
		StrCpy $R0 $2
		StrCpy $R1 0x800C
		StrCpy $R2 32
		Push $R3
		Call BR_HashFile
		StrCpy $0 $R3
		Pop $R3
		${If} $0 != $CLSum
			StrCpy $R2 "the download doesn't match its checksum"
			Goto CL_Fetch_End
		${EndIf}
	${EndIf}
	; It's an Inno Setup installer. Run silently, with no start menu entries,
	; no optional tasks, and a folder of the staging area as its target.
	Banner::show `Unpacking CodeLite $CLVersion...`
	ExecShellWait "open" `$2` `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /NOICONS /SP- /CURRENTUSER /TASKS="" /DIR="${CL_STAGE}\files\CodeLite"` SW_HIDE
	Banner::destroy
	Call CL_ForgetInstall
	StrCpy $R3 `${CL_STAGE}\files\CodeLite`
	; The installer's uninstaller isn't part of a portable CodeLite.
	Delete `$R3\unins000.exe`
	Delete `$R3\unins000.dat`
	${IfNot} ${FileExists} `$R3\bin\codelite.exe`
		StrCpy $R2 "the installer didn't unpack CodeLite"
		Goto CL_Fetch_End
	${EndIf}
	StrCpy $R0 `$R3\bin\codelite.exe`
	Call CL_FileVersion
	StrCpy $0 $R1
	StrCpy $R0 $CLVersion
	StrCpy $R1 `$CLVersion.0`
	${If} $0 != $R1
		StrCpy $R2 "the download holds CodeLite $0, not $CLVersion"
	${Else}
		StrCpy $R2 ok
	${EndIf}
	CL_Fetch_End:
	Delete $2
	ClearErrors
	Pop $2
	Pop $1
	Pop $0
	Pop $R1
	Pop $R0
FunctionEnd

; Nothing in the program folder needs carrying over: everything CodeLite
; writes is in Data\CodeLite.
Function BR_Preserve
FunctionEnd

; Shows why an install or update failed. $R2 is the reason; $R4 is
; downloaded or updated.
Function CL_Failed
	${If} $R4 == updated
		MessageBox MB_OK|MB_ICONEXCLAMATION `CodeLite couldn't be updated: $R2.$\r$\n$\r$\nThe CodeLite you have starts as it is. The update is offered again at the next check.`
	${Else}
		MessageBox MB_OK|MB_ICONEXCLAMATION `CodeLite couldn't be $R4: $R2.`
	${EndIf}
FunctionEnd

; $R0 = true on 64-bit Windows, which CodeLite needs.
Function CL_Is64
	Push $0
	ReadEnvStr $0 PROCESSOR_ARCHITEW6432
	${IfThen} $0 == "" ${|} ReadEnvStr $0 PROCESSOR_ARCHITECTURE ${|}
	${If} $0 == x86
		StrCpy $R0 false
	${Else}
		StrCpy $R0 true
	${EndIf}
	Pop $0
FunctionEnd

; Records the version now in the package in appinfo.ini.
Function CL_RecordVersion
	Push $R0
	Push $R1
	StrCpy $R0 `${CL_EXE}`
	Call CL_FileVersion
	${If} $R1 != ""
		WriteINIStr `$EXEDIR\App\AppInfo\appinfo.ini` Version PackageVersion $R1
		StrCpy $R0 $R1 -2
		WriteINIStr `$EXEDIR\App\AppInfo\appinfo.ini` Version DisplayVersion $R0
	${EndIf}
	ClearErrors
	Pop $R1
	Pop $R0
FunctionEnd

; A package without codelite.exe: offers to download it.
Function CL_FirstInstall
	Push $R0
	Push $R2
	Push $R3
	Push $R4
	StrCpy $R4 downloaded
	MessageBox MB_YESNO|MB_ICONQUESTION `CodeLite isn't in this package.$\r$\n$\r$\nDownload the newest stable release from codelite.org now? It's about 70 MB, and it's checked against the checksum on the downloads page before it's used.` IDYES CL_FirstInstall_Go
	Call Unload
	Quit
	CL_FirstInstall_Go:
	Call CL_Is64
	${If} $R0 != true
		StrCpy $R2 "CodeLite needs 64-bit Windows"
	${Else}
		Call CL_LatestVersion
		${If} $R2 == ok
			Call CL_Fetch
		${EndIf}
	${EndIf}
	${If} $R2 == ok
		CreateDirectory `${CL_APP}`
		CopyFiles /SILENT `$R3\*.*` `${CL_APP}`
		${IfNot} ${FileExists} `${CL_EXE}`
			StrCpy $R2 "the new CodeLite couldn't be copied into place"
		${EndIf}
	${EndIf}
	RMDir /r `${CL_STAGE}`
	${If} $R2 == ok
		Call CL_RecordVersion
		Call BR_UpdateChecked
	${Else}
		Call CL_Failed
		Call Unload
		Quit
	${EndIf}
	Pop $R4
	Pop $R3
	Pop $R2
	Pop $R0
FunctionEnd

; Updates CodeLite when codelite.org names a newer stable release.
Function CL_UpdateCheck
	Push $R0
	Push $R1
	Push $R2
	Push $R3
	Push $R4
	Push $0
	StrCpy $R4 updated
	Call BR_UpdateDue
	Call CL_Is64
	${If} $R2 = 1
	${AndIf} $R0 == true
		Call CL_LatestVersion
		${If} $R2 == ok
			Call BR_UpdateChecked
			StrCpy $R0 `${CL_EXE}`
			Call CL_FileVersion
			; 18.5.0.0 is 18.5.0
			StrCpy $0 $R1 -2
			StrCpy $R0 $CLVersion
			StrCpy $R1 $0
			Call BR_IsNewer
			${If} $R2 = 1
				${ReadUserConfig} $R2 UpdateCheck
				StrCpy $R1 yes
				${If} $R2 != auto
					MessageBox MB_YESNO|MB_ICONQUESTION `CodeLite $CLVersion is available. This package has CodeLite $0.$\r$\n$\r$\nUpdate now? It's downloaded from codelite.org (about 70 MB) and checked before CodeLite starts.$\r$\n$\r$\nNo starts CodeLite $0 as it is.` IDYES +2
					StrCpy $R1 no
				${EndIf}
				${If} $R1 == yes
					; The staging folder goes if the launcher stops halfway.
					${Journal::Record} BrowserStage DIR `${CL_STAGE}` "" recursive ""
					Call CL_Fetch
					${If} $R2 == ok
						StrCpy $R0 CodeLite
						StrCpy $R1 $R3
						Call BR_Swap
					${EndIf}
					${If} $R2 == ok
						Call CL_RecordVersion
					${Else}
						Call CL_Failed
					${EndIf}
					${Journal::Rollback} BrowserStage
				${EndIf}
			${EndIf}
		${EndIf}
	${EndIf}
	RMDir /r `${CL_STAGE}`
	ClearErrors
	Pop $0
	Pop $R4
	Pop $R3
	Pop $R2
	Pop $R1
	Pop $R0
FunctionEnd

; After each session: when codelite.exe's version isn't the one appinfo.ini
; shows (a build you copied in), appinfo.ini is brought up to date.
Function CL_WriteVersion
	Push $R0
	Push $R1
	Push $0
	StrCpy $R0 `${CL_EXE}`
	Call CL_FileVersion
	ReadINIStr $0 `$EXEDIR\App\AppInfo\appinfo.ini` Version PackageVersion
	${If} $R1 != ""
	${AndIf} $R1 != $0
	${AndIf} $R1 != "0.0.0.0"
		WriteINIStr `$EXEDIR\App\AppInfo\appinfo.ini` Version PackageVersion $R1
		StrCpy $R0 $R1 -2
		WriteINIStr `$EXEDIR\App\AppInfo\appinfo.ini` Version DisplayVersion $R0
	${EndIf}
	ClearErrors
	Pop $0
	Pop $R1
	Pop $R0
FunctionEnd

${SegmentFile}

; Init runs before the launcher looks for codelite.exe, so a package without
; CodeLite can get one first.
${SegmentInit}
	StrCpy $R0 CodeLite
	StrCpy $R1 bin\codelite.exe
	Call BR_Repair
	RMDir /r `${CL_STAGE}`
	${IfNot} ${FileExists} `${CL_EXE}`
		Call CL_FirstInstall
	${EndIf}
!macroend

${SegmentPrePrimary}
	Call CL_UpdateCheck
	CreateDirectory `$DataDirectory\CodeLite`
	; CodeLite is pointed at Data\CodeLite, but if it creates an empty folder
	; of its own in AppData anyway, it's removed again (only while empty, and
	; only if it wasn't there before).
	${IfNot} ${FileExists} `$APPDATA\CodeLite\*.*`
		${Journal::Record} CodeLite DIR `$APPDATA\CodeLite` "" "" ""
	${EndIf}
	${IfNot} ${FileExists} `$LOCALAPPDATA\CodeLite\*.*`
		${Journal::Record} CodeLite DIR `$LOCALAPPDATA\CodeLite` "" "" ""
	${EndIf}
!macroend

${SegmentPostPrimary}
	${Journal::Rollback} CodeLite
	Call CL_WriteVersion
!macroend
