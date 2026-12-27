@echo off
echo.
echo ============================================
echo   ARMGDDN Autocracker - GBE FORK
echo ============================================
echo.

REM ============================================
REM   Update check (runs at most once per day)
REM ============================================
REM Bump CURRENT_VERSION whenever you cut a new release so users get
REM notified. It is compared against the latest GitHub release tag.
set "CURRENT_VERSION=v1.0.5"
set "UPDATE_REPO=DeliciousMeatPop/AAC"
set "updateStamp=%~dp0Resources\.update_check"
set "today=%DATE%"

set "lastCheck="
if exist "%updateStamp%" set /p lastCheck=<"%updateStamp%"

REM Only hit the network if we have not already checked today
if "%lastCheck%"=="%today%" goto skip_update_check

REM Record today's date first so a failed/offline check still waits a day
> "%updateStamp%" echo %today%

echo Checking for updates...
set "updateResult="
for /f "usebackq delims=" %%V in (`powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; try { $t = [string](Invoke-RestMethod -Uri 'https://api.github.com/repos/%UPDATE_REPO%/releases/latest' -Headers @{'User-Agent'='ARMGDDN-Autocracker'} -TimeoutSec 10).tag_name; $a = $t.Trim().TrimStart('vV'); $b = '%CURRENT_VERSION%'.Trim().TrimStart('vV'); try { $newer = [version]$a -gt [version]$b } catch { $newer = $a -ne $b }; if ($newer) { 'NEW ' + $t } else { 'OK ' + $t } } catch { 'ERR ' + $_.Exception.Message }"`) do set "updateResult=%%V"

REM Distinguish a failed check from an up-to-date result so it never silently no-ops
REM PowerShell strips any leading "v" and compares as real version numbers, so
REM tag "1.0.1" vs installed "v1.0.1" counts as the same, and only a NEWER
REM release is reported (NEW), never an equal or older one (OK).
if not defined updateResult ( echo Update check skipped ^(no response from GitHub^). & echo. & goto skip_update_check )
if /i "%updateResult:~0,4%"=="ERR " ( echo Update check failed: %updateResult:~4% & echo. & goto skip_update_check )
if /i not "%updateResult:~0,4%"=="NEW " (
    echo You are on the latest version ^(%CURRENT_VERSION%^).
    echo.
    goto skip_update_check
)
set "latestVersion=%updateResult:~4%"

echo.
echo ============================================
echo   UPDATE AVAILABLE!
echo   Installed: %CURRENT_VERSION%    Latest: %latestVersion%
echo   Download: https://github.com/%UPDATE_REPO%/releases/latest
echo ============================================
echo.

REM ============================================
REM   Ask whether to update automatically
REM ============================================

set "AAC_UPDATER=%~dp0AAC-Update.bat"

if not exist "%AAC_UPDATER%" (
    echo WARNING: AAC-Update.bat was not found!
    echo.
    echo Please download the latest version manually:
    echo https://github.com/%UPDATE_REPO%/releases/latest
    echo.
    pause
    goto skip_update_check
)

echo Would you like to download and install the update now?
echo.
echo   [Y] Yes, close Autocracker and update now
echo   [N] No, continue using the current version
echo.

choice /C YN /N /M "Enter your choice [Y/N]: "

if errorlevel 2 goto postpone_update
if not errorlevel 1 goto postpone_update

echo.
echo Closing ARMGDDN Autocracker...
echo The automatic updater will launch shortly.
echo.

ver >nul
call "%AAC_UPDATER%"
exit /b 0

:postpone_update
echo.
echo ============================================
echo   UPDATE POSTPONED
echo ============================================
echo.
echo You can update whenever you're ready by
echo double-clicking AAC-Update.bat in your
echo ARMGDDN Autocracker folder.
echo.
echo Continuing with %CURRENT_VERSION%...
echo.
timeout /t 4 /nobreak >nul

:skip_update_check

echo Processing file: "%~1"
echo.

set "droppedFile=%~1"
set "droppedDir=%~dp1"
set "fileName=%~n1"
set "fileExt=%~x1"
set "userChoice=%~2"
if "%droppedFile%"=="" (
    echo No file was dropped onto the script.    
	echo.
    echo Please drag and drop an EXE or DLL file onto the script to process it
    echo OR use the context menu options.
	echo.
    pause
    exit /b
)
echo Searching for steam_appid.txt...
set "appIdFile="
for /r "%droppedDir%" %%f in (steam_appid.txt) do (
    if exist "%%f" (
        set "appIdFile=%%f"
        for /f "usebackq delims=" %%i in ("%%f") do set "appId=%%i"
        set "appId=%appId: =%"
		echo Found: %%f
        echo Moving steam_appid.txt to "%droppedDir%"...
        move "%%f" "%droppedDir%" >nul 2>&1
    )
)

if /i "%fileExt%"==".exe" (
    echo Entering EXE processing block...
    goto exe_menu
) else if /i "%fileExt%"==".dll" (
    if /i not "%fileName%%fileExt%"=="steam_api64.dll" if /i not "%fileName%%fileExt%"=="steam_api.dll" (
        CLS
        echo WARNING: The DLL file must be either steam_api64 or steam_api.
		echo.
        echo Dropped file: %fileName%%fileExt%
        echo.
        echo NOW EXITING...
        echo.
        pause
        exit /b 1
    )
    echo File type: Steam API DLL
    echo.
    echo Running ARMGDDN.Autocracker.exe...
    call "%~dp0Resources\ARMGDDN.Autocracker.exe" "%droppedFile%"
) else (
    echo Unsupported file type. Please drop an EXE or DLL file. 
    echo.
    pause
    exit /b
)
goto end
:exe_menu
PAUSE
CLS

REM Use separate goto instead of if-else blocks
if "%userChoice%"=="1" goto do_stub
if "%userChoice%"=="2" goto do_vdbat  
if "%userChoice%"=="3" goto do_coldclient
goto show_menu

:do_stub
echo Running ARMGDDN.Stub.Remover.exe...
call "%~dp0Resources\ARMGDDN.Stub.Remover.exe" "%droppedFile%"
goto end

:do_vdbat
echo Running ARMGDDN.VD.Batmaker.exe...
REM VD.Batmaker writes VD.bat directly into the game folder now.
call "%~dp0Resources\ARMGDDN.VD.Batmaker.exe" "%droppedFile%"
goto end

:do_coldclient
echo Running ARMGDDN.Cold.Client.exe (GBE FORK)...
call "%~dp0Resources\ARMGDDN.Cold.Client.exe" "%droppedFile%"
goto end

:show_menu
CLS
echo.
echo ============================================
echo   ARMGDDN Autocracker - GBE FORK
echo ============================================
echo.
echo Executable: %fileName%%fileExt%
echo Directory: %droppedDir%
echo.
echo ============================================
echo   Select an option:
echo ============================================
echo.
echo 1. Check for and remove Steam Stub
echo.
echo 2. VD bat for Virtual Desktop owners - VR ONLY
echo.
echo 3. Cold Client Loader Setup (GBE FORK)
echo.
echo 4. Quit
echo.
set /p choice="Enter your choice (1-4): "
CLS
if "%choice%"=="1" goto do_stub_menu
if "%choice%"=="2" goto do_vdbat_menu
if "%choice%"=="3" goto do_coldclient_menu
if "%choice%"=="4" goto end
echo Invalid choice. Please try again.
pause
goto show_menu

:do_stub_menu
echo Running ARMGDDN.Stub.Remover.exe...
call "%~dp0Resources\ARMGDDN.Stub.Remover.exe" "%droppedFile%"
pause
goto show_menu

:do_vdbat_menu
echo Running ARMGDDN.VD.Batmaker.exe...
REM VD.Batmaker writes VD.bat directly into the game folder now.
call "%~dp0Resources\ARMGDDN.VD.Batmaker.exe" "%droppedFile%"
goto show_menu

:do_coldclient_menu
echo Running ARMGDDN.Cold.Client.exe (GBE FORK)...
call "%~dp0Resources\ARMGDDN.Cold.Client.exe" "%droppedFile%" "%appId%"
pause
goto show_menu

pause
:end
