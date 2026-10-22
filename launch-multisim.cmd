@echo off
rem ======================================================================
rem  Multisim multi-instance launcher (v1.1)
rem
rem  Double-click this file to open 10 Multisim windows at once. Instances
rem  that show a "cannot access database" error window are closed, and more
rem  instances are launched until at least one healthy instance is running
rem  (close-failed-multisims.ps1 does the detection).
rem
rem  Usage:
rem    launch-multisim.cmd                    open 10, clean failures, refill
rem    launch-multisim.cmd 5                  open 5
rem    launch-multisim.cmd 10 5               open 10, 5 seconds apart
rem    launch-multisim.cmd --target 3         keep refilling until 3 healthy
rem    launch-multisim.cmd --rounds 2         at most 2 refill rounds (default 3)
rem    launch-multisim.cmd --wait 90          watch up to 90 seconds per round
rem    launch-multisim.cmd --no-refill        never launch replacements
rem    launch-multisim.cmd --no-clean         do not check for database errors
rem    launch-multisim.cmd --clean-only       close failing instances, no launch
rem    launch-multisim.cmd --debug-windows    dump Multisim window texts
rem    launch-multisim.cmd --detect           print detected multisim.exe path
rem    launch-multisim.cmd --no-min           run in this console
rem
rem  Environment:
rem    MULTISIM_EXE          full path to multisim.exe
rem    MULTISIM_CLEAN_WAIT   seconds to watch per round (default 60)
rem
rem  Exit codes: 0 = at least one healthy instance, 3 = none, 1 = error.
rem
rem  This file uses CRLF line endings and ASCII only: cmd.exe needs CRLF
rem  for labels and goto, and ASCII keeps the output readable in every
rem  console code page.
rem ======================================================================
setlocal EnableExtensions EnableDelayedExpansion

rem ---- Directory of this script. Must be captured before any shift:
rem      shift also moves %0, so %~dp0 points to the current directory later.
set "HERE=%~dp0"

if /i "%~1"=="--detect" goto :detect
if /i "%~1"=="--debug-windows" goto :debug_windows
if /i "%~1"=="--clean-only" goto :clean_only
if /i "%~1"=="--no-min" goto :arg_no_min
if /i "%~1"=="--min" goto :arg_min

rem ---- Double-click path: re-run minimized, so no console stays open ----
start "" /min "%~f0" --min %*
exit /b 0

:arg_min
shift
goto :parse

:arg_no_min
shift
goto :parse

rem ======================================================================
:parse
set "COUNT=10"
set "DELAY=3"
set "TARGET=1"
set "ROUNDS=3"
set "CLEAN_WAIT="
set "CLEAN=1"
set "POS=0"

:parse_loop
if "%~1"=="" goto :parse_done
set "ARG=%~1"
if /i "!ARG!"=="--target" goto :opt_target
if /i "!ARG!"=="--rounds" goto :opt_rounds
if /i "!ARG!"=="--wait" goto :opt_wait
if /i "!ARG!"=="--no-clean" goto :opt_no_clean
if /i "!ARG!"=="--no-refill" goto :opt_no_refill
if /i "!ARG!"=="--no-min" goto :opt_skip
if /i "!ARG!"=="--clean-only" goto :opt_skip
if /i "!ARG!"=="--debug-windows" goto :opt_skip
if /i "!ARG!"=="--detect" goto :opt_skip
if "!POS!"=="0" goto :pos_first
if "!POS!"=="1" goto :pos_second
goto :opt_skip

:pos_first
set "COUNT=%~1"
set /a POS=1
shift
goto :parse_loop

:pos_second
set "DELAY=%~1"
set /a POS=2
shift
goto :parse_loop

:opt_target
if "%~2"=="" goto :opt_skip
set "TARGET=%~2"
shift
shift
goto :parse_loop

:opt_rounds
if "%~2"=="" goto :opt_skip
set "ROUNDS=%~2"
shift
shift
goto :parse_loop

:opt_wait
if "%~2"=="" goto :opt_skip
set "CLEAN_WAIT=%~2"
shift
shift
goto :parse_loop

:opt_no_clean
set "CLEAN="
shift
goto :parse_loop

:opt_no_refill
set "ROUNDS=0"
shift
goto :parse_loop

:opt_skip
shift
goto :parse_loop

rem ======================================================================
:parse_done
for /f "delims=0123456789" %%x in ("%COUNT%") do set "COUNT=10"
if %COUNT% LSS 1 set "COUNT=10"
if %COUNT% GTR 50 set "COUNT=50"

for /f "delims=0123456789" %%x in ("%DELAY%") do set "DELAY=3"
if %DELAY% LSS 1 set "DELAY=1"
if %DELAY% GTR 60 set "DELAY=60"

for /f "delims=0123456789" %%x in ("%TARGET%") do set "TARGET=1"
if %TARGET% LSS 1 set "TARGET=1"
if %TARGET% GTR 50 set "TARGET=50"

for /f "delims=0123456789" %%x in ("%ROUNDS%") do set "ROUNDS=3"
if %ROUNDS% LSS 0 set "ROUNDS=0"
if %ROUNDS% GTR 10 set "ROUNDS=10"

if not defined CLEAN_WAIT if defined MULTISIM_CLEAN_WAIT set "CLEAN_WAIT=%MULTISIM_CLEAN_WAIT%"
if not defined CLEAN_WAIT set "CLEAN_WAIT=60"
for /f "delims=0123456789" %%x in ("%CLEAN_WAIT%") do set "CLEAN_WAIT=60"
if %CLEAN_WAIT% LSS 10 set "CLEAN_WAIT=10"
if %CLEAN_WAIT% GTR 600 set "CLEAN_WAIT=600"

call :find_multisim
if not defined EXE goto :not_found

if exist "%HERE%close-failed-multisims.ps1" goto :helper_ok
if defined CLEAN (
    echo Cleanup helper "close-failed-multisims.ps1" not found, launching without cleanup.
    set "CLEAN="
)
:helper_ok

for %%X in ("%EXE%") do set "EXEDIR=%%~dpX"
if not defined TEMP set "TEMP=%LOCALAPPDATA%"
if not defined LOCALAPPDATA set "LOCALAPPDATA=%USERPROFILE%"
set "RESULT=%TEMP%\multisim-launcher-result.txt"
set "MARKER=%TEMP%\multisim-launcher-start.marker"
set "LOG=%LOCALAPPDATA%\MultisimLauncher\launcher.log"

set /a TOTAL_LAUNCHED=0
set /a TOTAL_CLOSED=0
set /a ROUND=0
set "BATCH=%COUNT%"
if not defined CLEAN goto :launch_rounds
if exist "%MARKER%" del "%MARKER%" >nul 2>&1
>"%MARKER%" echo.

:launch_rounds
echo.
echo Round %ROUND%: launching %BATCH% instance^(s^) of Multisim...
for /l %%i in (1,1,%BATCH%) do (
    start "" /d "%EXEDIR%" "%EXE%"
    if %%i LSS %BATCH% call :wait %DELAY%
)
set /a TOTAL_LAUNCHED += %BATCH%

if not defined CLEAN goto :finish
call :run_cleanup
echo Round %ROUND%: healthy=%HEALTHY% alive=%ALIVE% closed=%CLOSED%
set /a TOTAL_CLOSED += %CLOSED%
if %HEALTHY% GEQ %TARGET% goto :finish
set /a ROUND += 1
if %ROUND% GTR %ROUNDS% goto :finish
set /a NEED=%TARGET% - %HEALTHY%
if %NEED% LSS 1 set "NEED=1"
set /a BATCH=%NEED% * 3
if %BATCH% LSS 2 set "BATCH=2"
if %BATCH% GTR %COUNT% set "BATCH=%COUNT%"
echo Not enough healthy instances yet - launching %BATCH% more...
goto :launch_rounds

:finish
if defined MARKER if exist "%MARKER%" del "%MARKER%" >nul 2>&1
echo.
if defined CLEAN (
    echo Done: healthy=%HEALTHY%, launched=%TOTAL_LAUNCHED%, closed=%TOTAL_CLOSED%
    echo Log: %LOG%
) else (
    echo Done: launched %TOTAL_LAUNCHED% instance^(s^), cleanup disabled.
)
call :wait 3
if not defined CLEAN exit /b 0
if %HEALTHY% GEQ 1 exit /b 0
echo No healthy Multisim instance remained after %TOTAL_LAUNCHED% launch^(es^).
exit /b 3

rem ======================================================================
:run_cleanup
set "HEALTHY=0"
set "ALIVE=0"
set "CLOSED=0"
set "SETTLED=0"
del "%RESULT%" >nul 2>&1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%HERE%close-failed-multisims.ps1" -ExePath "%EXE%" -MarkerPath "%MARKER%" -WatchSeconds %CLEAN_WAIT% -ResultPath "%RESULT%" -LogPath "%LOG%" -Round %ROUND% -Target %TARGET%
if not exist "%RESULT%" (
    echo Warning: cleanup helper produced no result file, assuming 0 healthy.
    exit /b 0
)
for /f "usebackq tokens=1,2 delims==" %%A in ("%RESULT%") do set "%%A=%%B"
if not defined HEALTHY set "HEALTHY=0"
if not defined ALIVE set "ALIVE=0"
if not defined CLOSED set "CLOSED=0"
exit /b 0

rem ======================================================================
:clean_only
call :find_multisim
if not defined EXE goto :not_found
if not exist "%HERE%close-failed-multisims.ps1" (
    echo Cleanup helper "close-failed-multisims.ps1" not found.
    exit /b 1
)
if not defined LOCALAPPDATA set "LOCALAPPDATA=%USERPROFILE%"
echo Closing Multisim instances that report database errors...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%HERE%close-failed-multisims.ps1" -ExePath "%EXE%" -All -WatchSeconds 8 -MinWatchSeconds 3 -SettleSeconds 2 -LogPath "%LOCALAPPDATA%\MultisimLauncher\launcher.log"
exit /b 0

rem ======================================================================
:debug_windows
call :find_multisim
if not defined EXE goto :not_found
if not exist "%HERE%close-failed-multisims.ps1" (
    echo Cleanup helper "close-failed-multisims.ps1" not found.
    exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%HERE%close-failed-multisims.ps1" -ExePath "%EXE%" -All -DebugWindows
exit /b 0

rem ======================================================================
:detect
call :find_multisim
if not defined EXE (
    echo Multisim was not found.
    exit /b 2
)
echo %EXE%
exit /b 0

rem ======================================================================
:find_multisim
set "EXE="
if defined MULTISIM_EXE if exist "%MULTISIM_EXE%" set "EXE=%MULTISIM_EXE%"
if defined EXE exit /b 0

rem 1) Registry: ...\Circuit Design Suite\<version>\MSI Parts\Core\Path
for /f "tokens=1,2,*" %%A in ('reg query "HKLM\SOFTWARE\WOW6432Node\National Instruments\Circuit Design Suite" /s /v Path 2^>nul') do (
    if /i "%%A"=="Path" (
        set "MAYBE=%%C"
        if "!MAYBE:~-1!"=="\" set "MAYBE=!MAYBE:~0,-1!"
        if exist "!MAYBE!\multisim.exe" set "EXE=!MAYBE!\multisim.exe"
    )
)
if defined EXE exit /b 0

rem 2) Standard installation folders, any Circuit Design Suite version
call :scan_tree "%ProgramFiles(x86)%"
if defined EXE exit /b 0
call :scan_tree "%ProgramFiles%"
if defined EXE exit /b 0

rem 3) Last resort: PATH
for /f "delims=" %%D in ('where multisim.exe 2^>nul') do set "EXE=%%D"
exit /b 0

:scan_tree
if "%~1"=="" exit /b 0
for /d %%D in ("%~1\National Instruments\Circuit Design Suite*") do (
    if exist "%%~fD\multisim.exe" set "EXE=%%~fD\multisim.exe"
)
exit /b 0

rem ======================================================================
:wait
rem %1 = seconds
timeout /t %~1 /nobreak >nul 2>&1
if errorlevel 1 ping -n %~1 127.0.0.1 >nul 2>&1
exit /b 0

rem ======================================================================
:not_found
echo.
echo Multisim was not found on this computer.
echo Install "NI Circuit Design Suite", or set the MULTISIM_EXE
echo environment variable to the full path of multisim.exe.
echo.
call :wait 8
exit /b 1