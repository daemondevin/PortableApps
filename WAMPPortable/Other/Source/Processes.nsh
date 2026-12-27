;=#
; 
; WAMP Portable Processes
; Developed by daemon.devin (daemon.devin@gmail.com)
;
; Stops the servers that run from this package, and only those.
; Shared by the control panel and the launcher.
; 
; Processes.nsi
;

!ifndef WAMP_PROCESSES_NSH
!define WAMP_PROCESSES_NSH

Var ProcRoot
Var ProcMode
Var ProcCount

; Push the folder, then the mode: count, signal or kill. $ProcCount receives
; the number of httpd.exe and mariadbd.exe processes found below the folder.
;
; Both servers listen for a named event that asks for a clean shutdown, so no
; database password is needed: ap<pid>_shutdown and MySQLShutdown<pid>.
Function WAMP_Processes
	Exch $ProcMode
	Exch
	Exch $ProcRoot
	Push $0
	Push $1
	Push $2
	Push $3
	Push $4
	Push $5
	Push $6
	Push $7
	Push $8
	StrCpy $ProcCount 0
	; TH32CS_SNAPPROCESS
	System::Call 'kernel32::CreateToolhelp32Snapshot(i 2, i 0) p .r0'
	; PROCESSENTRY32W is 556 bytes in a 32-bit process.
	System::Call '*(i 556, &i552) p .r1'
	System::Call 'kernel32::Process32FirstW(p r0, p r1) i .r2'
	${DoWhile} $2 <> 0
		System::Call '*$1(i, i, i .r3, p, i, i, i, i, i, &w260 .r4)'
		${If} $4 == httpd.exe
		${OrIf} $4 == mariadbd.exe
			; TERMINATE|QUERY_LIMITED_INFORMATION|SYNCHRONIZE
			System::Call 'kernel32::OpenProcess(i 0x101001, i 0, i r3) p .r5'
			${If} $5 P<> 0
				StrCpy $6 ""
				System::Call 'kernel32::QueryFullProcessImageNameW(p r5, i 0, w .r6, *i ${NSIS_MAX_STRLEN}) i .r7'
				StrLen $7 "$ProcRoot\"
				StrCpy $8 $6 $7
				${If} $8 == "$ProcRoot\"
					IntOp $ProcCount $ProcCount + 1
					${If} $ProcMode == kill
						System::Call 'kernel32::TerminateProcess(p r5, i 1)'
						System::Call 'kernel32::WaitForSingleObject(p r5, i 5000)'
					${ElseIf} $ProcMode == signal
						${If} $4 == httpd.exe
							StrCpy $7 "ap$3_shutdown"
						${Else}
							StrCpy $7 "MySQLShutdown$3"
						${EndIf}
						; EVENT_MODIFY_STATE
						System::Call 'kernel32::OpenEventW(i 2, i 0, w r7) p .r8'
						${If} $8 P<> 0
							System::Call 'kernel32::SetEvent(p r8)'
							System::Call 'kernel32::CloseHandle(p r8)'
						${EndIf}
					${EndIf}
				${EndIf}
				System::Call 'kernel32::CloseHandle(p r5)'
			${EndIf}
		${EndIf}
		System::Call 'kernel32::Process32NextW(p r0, p r1) i .r2'
	${Loop}
	System::Free $1
	System::Call 'kernel32::CloseHandle(p r0)'
	Pop $8
	Pop $7
	Pop $6
	Pop $5
	Pop $4
	Pop $3
	Pop $2
	Pop $1
	Pop $0
	Pop $ProcRoot
	Pop $ProcMode
FunctionEnd

!macro _WAMPProcesses _ROOT _MODE
	Push `${_ROOT}`
	Push `${_MODE}`
	Call WAMP_Processes
!macroend
!define WAMPProcesses `!insertmacro _WAMPProcesses`

; Asks the servers to shut down, waits up to 30 seconds (MariaDB may be
; flushing), then ends whatever is left.
Function WAMP_StopServers
	Exch $0
	Push $1
	${WAMPProcesses} $0 signal
	${If} $ProcCount > 0
		StrCpy $1 0
		${Do}
			Sleep 250
			IntOp $1 $1 + 1
			${WAMPProcesses} $0 count
			${IfThen} $1 >= 120 ${|} ${ExitDo} ${|}
		${LoopUntil} $ProcCount = 0
		${If} $ProcCount > 0
			${WAMPProcesses} $0 kill
		${EndIf}
	${EndIf}
	Pop $1
	Pop $0
FunctionEnd

!macro _WAMPStopServers _ROOT
	Push `${_ROOT}`
	Call WAMP_StopServers
!macroend
!define WAMPStopServers `!insertmacro _WAMPStopServers`

!endif
