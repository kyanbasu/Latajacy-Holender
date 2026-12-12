@echo off
rem Export Latajacy Holender with a role-specific profile.
rem
rem Usage:
rem   tools\export.bat <client^|server> [cores] [--zip]
rem
rem The pack name and version are read from pack.toml, so the output is named
rem   <name>-<version>-<role>.mrpack
rem With --zip a plain archive is written instead:
rem   <name>-<version>-<role>.zip
rem containing mods/ and config/ at the root, for servers that do not use
rem packwiz.
rem
rem A client export also refreshes <name>-<version>.mrpack (unless --zip) and
rem restores the previous profile so packwiz-based servers keep pulling
rem server-tuned configs.

setlocal EnableExtensions EnableDelayedExpansion

if "%~1"=="" goto usage
set "ROLE=%~1"
if /I "%ROLE%"=="client" (
    set "ROLE=client"
) else if /I "%ROLE%"=="server" (
    set "ROLE=server"
) else (
    goto usage
)
set "CORES=%~2"
set "MODE=%~3"
if /I "%CORES%"=="--zip" (
    set "MODE=--zip"
    set "CORES="
) else if /I "%CORES%"=="zip" (
    set "MODE=--zip"
    set "CORES="
)
if not "%MODE%"=="" if /I not "%MODE%"=="--zip" if /I not "%MODE%"=="zip" goto usage
if /I "%MODE%"=="zip" set "MODE=--zip"

cd /d "%~dp0.."

rem --- locate Python ---
set "PYTHON="
where /q python3 && set "PYTHON=python3"
if not defined PYTHON (
    where /q python && set "PYTHON=python"
)
if not defined PYTHON (
    where /q py && set "PYTHON=py -3"
)
if not defined PYTHON (
    echo Python not found. Install Python 3 or put it on PATH.
    exit /b 1
)

rem --- read name/version from pack.toml ---
set "PACK_NAME="
set "PACK_VERSION="
for /f "tokens=1,* delims==" %%A in ('findstr /r /b /c:"name *=" pack.toml') do set "PACK_NAME=%%B"
for /f "tokens=1,* delims==" %%A in ('findstr /r /b /c:"version *=" pack.toml') do set "PACK_VERSION=%%B"
set "PACK_NAME=%PACK_NAME:"=%"
set "PACK_VERSION=%PACK_VERSION:"=%"
for /f "tokens=* delims= " %%A in ("%PACK_NAME%") do set "PACK_NAME=%%A"
for /f "tokens=* delims= " %%A in ("%PACK_VERSION%") do set "PACK_VERSION=%%A"

if not defined PACK_NAME (
    echo Could not read name from pack.toml
    exit /b 1
)
if not defined PACK_VERSION (
    echo Could not read version from pack.toml
    exit /b 1
)

if /I "%MODE%"=="--zip" (
    set "OUTPUT=%PACK_NAME%-%PACK_VERSION%-%ROLE%.zip"
) else (
    set "OUTPUT=%PACK_NAME%-%PACK_VERSION%-%ROLE%.mrpack"
)
set "DEFAULT_OUTPUT=%PACK_NAME%-%PACK_VERSION%.mrpack"

set "ARGS=--role %ROLE%"
if not "%CORES%"=="" set "ARGS=%ARGS% --cores %CORES%"

rem Files config_scale.py rewrites. Back them up for a client export so the
rem repository is left in the profile the packwiz server expects.
set "ROLE_FILES=config\c2me.toml config\DistantHorizons.toml config\sodium-options.json config\world_preview\config.json config\sable-server.toml config\servercore\config.yml"
set "BACKUP_DIR="
set "TMP_DIR="

if /I "%ROLE%"=="client" (
    set "BACKUP_DIR=%TEMP%\holender-export-%RANDOM%%RANDOM%"
    mkdir "!BACKUP_DIR!" >nul 2>&1
    for %%F in (%ROLE_FILES%) do (
        if exist "%%F" (
            mkdir "!BACKUP_DIR!\%%~dpF" >nul 2>&1
            copy /y "%%F" "!BACKUP_DIR!\%%F" >nul
        )
    )
)

%PYTHON% tools/config_scale.py %ARGS% || goto fail
packwiz refresh || goto fail

if /I "%MODE%"=="--zip" (
    set "TMP_DIR=%TEMP%\holender-zip-%RANDOM%%RANDOM%"
    mkdir "!TMP_DIR!" >nul 2>&1
    set "TMP_MRPACK=!TMP_DIR!\pack.mrpack"
    packwiz modrinth export -o "!TMP_MRPACK!" || goto fail
    %PYTHON% tools/export_zip.py "!TMP_MRPACK!" -o "%OUTPUT%" --role "%ROLE%" || goto fail
    rmdir /s /q "!TMP_DIR!" >nul 2>&1
    set "TMP_DIR="

    if /I "%ROLE%"=="client" (
        for %%F in (%ROLE_FILES%) do (
            if exist "!BACKUP_DIR!\%%F" copy /y "!BACKUP_DIR!\%%F" "%%F" >nul
        )
        rmdir /s /q "!BACKUP_DIR!" >nul 2>&1
        set "BACKUP_DIR="
        packwiz refresh || goto fail
        echo Exported %OUTPUT% ^(repository restored to the previous profile^)
    ) else (
        echo Exported %OUTPUT% ^(repository left in the server profile^)
    )
) else (
    packwiz modrinth export -o "%OUTPUT%" || goto fail

    if /I "%ROLE%"=="client" (
        for %%F in (%ROLE_FILES%) do (
            if exist "!BACKUP_DIR!\%%F" copy /y "!BACKUP_DIR!\%%F" "%%F" >nul
        )
        rmdir /s /q "!BACKUP_DIR!" >nul 2>&1
        set "BACKUP_DIR="
        packwiz refresh || goto fail
        copy /y "%OUTPUT%" "%DEFAULT_OUTPUT%" >nul || goto fail
        echo Exported %OUTPUT% and %DEFAULT_OUTPUT% ^(repository restored to the previous profile^)
    ) else (
        echo Exported %OUTPUT% ^(repository left in the server profile^)
    )
)

endlocal
exit /b 0

:fail
echo Export failed.
if defined TMP_DIR if exist "!TMP_DIR!" rmdir /s /q "!TMP_DIR!" >nul 2>&1
if defined BACKUP_DIR if exist "!BACKUP_DIR!" (
    if defined ROLE_FILES (
        for %%F in (%ROLE_FILES%) do (
            if exist "!BACKUP_DIR!\%%F" copy /y "!BACKUP_DIR!\%%F" "%%F" >nul
        )
    )
    rmdir /s /q "!BACKUP_DIR!" >nul 2>&1
    packwiz refresh >nul 2>&1
)
endlocal
exit /b 1

:usage
echo Usage: %~nx0 ^<client^|server^> [cores] [--zip]
exit /b 1
