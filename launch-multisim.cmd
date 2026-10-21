@echo off
rem ======================================================================
rem  Multisim multi-instance launcher
rem
rem  Double-click this file to open 10 Multisim windows at once. After
rem  launching, instances that show a "cannot access database" error
rem  window are closed automatically (close-failed-multisims.ps1).
rem
rem  Optional command line:
rem    launch-multisim.cmd             open 10 instances, 3 seconds apart
rem    launch-multisim.cmd 4           open 4 instances
rem    launch-multisim.cmd 10 5        open 10 instances, 5 seconds apart
rem    launch-multisim.cmd --detect    print the detected multisim.exe path
rem    launch-multisim.cmd --no-clean  do not check for database errors
rem    launch-multisim.cmd --clean-only    close failing instances now (no launch)
rem    launch-multisim.cmd --debug-windows dump Multisim window texts
rem    launch-multisim.cmd --no-min    run in this console (debugging)
rem
rem  Optional environment variables:
rem    MULTISIM_EXE        full path to multisim.exe, skips auto-detection
rem    MULTISIM_CLEAN_WAIT seconds to watch for database errors (default 60)
rem
rem  This file uses CRLF line endings and ASCII only: cmd.exe needs CRLF
rem  for labels and goto, and ASCII keeps the output readable in every
rem  console code page.
rem ======================================================================
setlocal EnableExtensions EnableDelayedExpansion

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
set "COUNT=%~1"
if not defined COUNT set "COUNT=10"
for /f "delims=0123456789" %%x in ("%COUNT%") do set "COUNT=10"
if %COUNT% LSS 1 set "COUNT=10"
if %COUNT% GTR 50 set "COUNT=50"

set "DELAY=%~2"
if not defined DELAY set "DELAY=3"
for /f "delims=0123456789" %%x in ("%DELAY%") do set "DELAY=3"
if %DELAY% LSS 1 set "DELAY=1"
if %DELAY% GTR 60 set "DELAY=60"

rem ---- Flags may appear anywhere on the command line ----
set "CLEAN=1"
for %%A in (%*) do (
    if /i "%%A"=="--no-clean" set "CLEAN="
)

rem ---- Launch time marker: the cleanup helper only treats processes
rem      started after this moment as instances of this run ----
set "MARKER=%TEMP%\multisim-launcher-start.marker"
if not defined TEMP set "MARKER=%LOCALAPPDATA%\multisim-launcher-start.marker"
>"%MARKER%" echo.

call :find_multisim
if not defined EXE goto :not_found

for %%X in ("%EXE%") do set "EXEDIR=%%~dpX"
echo Launching %COUNT% instance(s) of Multisim, %DELAY% second(s) apart...
echo exe = %EXE%
for /l %%i in (1,1,%COUNT%) do (
    start "" /d "%EXEDIR%" "%EXE%"
    if %%i LSS %COUNT% call :wait %DELAY%
)

set "RUNNING=0"
for /f "tokens=1" %%C in ('tasklist /fi "imagename eq multisim.exe" /nh 2^>nul ^| findstr /i "multisim.exe"') do set /a RUNNING+=1
echo Done. Requested %COUNT%, %RUNNING% multisim.exe process(es) are running now.
if defined CLEAN call :cleanup
if defined MARKER if exist "%MARKER%" del "%MARKER%" >nul 2>&1
call :wait 2
exit /b 0

rem ======================================================================
:cleanup
if not exist "%~dp0close-failed-multisims.ps1" (
    echo Cleanup helper "close-failed-multisims.ps1" not found, skipping error check.
    exit /b 0
)
set "CLEAN_WAIT=60"
if defined MULTISIM_CLEAN_WAIT set "CLEAN_WAIT=%MULTISIM_CLEAN_WAIT%"
for /f "delims=0123456789" %%x in ("%CLEAN_WAIT%") do set "CLEAN_WAIT=60"
if %CLEAN_WAIT% LSS 5 set "CLEAN_WAIT=5"
if %CLEAN_WAIT% GTR 600 set "CLEAN_WAIT=600"
echo Checking the new instances for "cannot access database" windows (%CLEAN_WAIT%s)...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0close-failed-multisims.ps1" -ExePath "%EXE%" -MarkerPath "%MARKER%" -WatchSeconds %CLEAN_WAIT%
exit /b 0

rem ======================================================================
:clean_only
call :find_multisim
if not defined EXE goto :not_found
if not exist "%~dp0close-failed-multisims.ps1" (
    echo Cleanup helper "close-failed-multisims.ps1" not found.
    exit /b 2
)
echo Closing Multisim instances that report database errors...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0close-failed-multisims.ps1" -ExePath "%EXE%" -All -WatchSeconds 8
exit /b 0

rem ======================================================================
:debug_windows
call :find_multisim
if not defined EXE goto :not_found
if not exist "%~dp0close-failed-multisims.ps1" (
    echo Cleanup helper "close-failed-multisims.ps1" not found.
    exit /b 2
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0close-failed-multisims.ps1" -ExePath "%EXE%" -All -DebugWindows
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