@echo off
setlocal EnableExtensions EnableDelayedExpansion

set "ENV_BUILD_ENTRY=%BUILD_ENTRY%"
set "ENV_BUILD_NAME=%BUILD_NAME%"
set "ENV_BUILD_SOURCE_DIR=%BUILD_SOURCE_DIR%"
set "ENV_BUILD_OUTPUT_DIR=%BUILD_OUTPUT_DIR%"
set "ENV_BUILD_BUN_EXE=%BUILD_BUN_EXE%"
set "ENV_BUILD_SIGN=%BUILD_SIGN%"
set "ENV_BUILD_SKIP_TESTS=%BUILD_SKIP_TESTS%"
set "ENV_BUILD_BACKUP=%BUILD_BACKUP%"
set "ENV_BUILD_CLEAN=%BUILD_CLEAN%"
set "ENV_BUILD_TIMESTAMP_SERVER=%BUILD_TIMESTAMP_SERVER%"
set "ENV_CODE_SIGN_SUBJECT=%CODE_SIGN_SUBJECT%"
set "ENV_BUILD_CLEANUP=%BUILD_CLEANUP%"
set "ENV_BUILD_RETENTION_DAYS=%BUILD_RETENTION_DAYS%"
set "ENV_BUILD_NOTIFICATIONS=%BUILD_NOTIFICATIONS%"
set "ENV_BUILD_TELEMETRY=%BUILD_TELEMETRY%"
set "ENV_BUILD_RELEASE_ARCHIVE=%BUILD_RELEASE_ARCHIVE%"

rem Offline TypeScript/JavaScript console EXE builder.
rem The only compiler/runtime is a portable Bun executable already present in
rem tools\portable. No Node.js, npm, Electron, package installation, or network
rem download is performed by this script. Project dependencies must already
rem be resolvable locally; this script never attempts an online install.
rem
rem Usage:
rem   build-sign.bat [--entry=FILE] [--name=NAME] [--sign] [--unsigned]
rem                   [--clean] [--skip-tests] [--verify-only] [--help]
rem
rem Optional local configuration:
rem   build-sign.config.bat
rem
rem Supported environment overrides:
rem   BUILD_ENTRY, BUILD_NAME, BUILD_SOURCE_DIR, BUILD_OUTPUT_DIR,
rem   BUILD_BUN_EXE, BUILD_SIGN, BUILD_SKIP_TESTS, BUILD_BACKUP,
rem   CODE_SIGN_CERT_SHA1, CODE_SIGN_SUBJECT, BUILD_TIMESTAMP_SERVER

set "SCRIPT_PATH=%~f0"
set "SCRIPT_DIR=%~dp0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
set "PROJECT_DIR=%SCRIPT_DIR%"
set "SOURCE_DIR=%PROJECT_DIR%"
set "OUTPUT_DIR=%PROJECT_DIR%\dist"
set "LOG_DIR=%PROJECT_DIR%\logs"
set "TOOLS_DIR=%PROJECT_DIR%\tools\portable"
set "BUN_EXE=%TOOLS_DIR%\bun.exe"
set "BUILD_ENTRY="
set "BUILD_NAME="
set "BUILD_SIGN=0"
set "BUILD_SKIP_TESTS=0"
set "BUILD_BACKUP=1"
set "BUILD_CLEAN=0"
set "BUILD_VERIFY_ONLY=0"
set "BUILD_DRY_RUN=0"
set "BUILD_TESTS_RAN=0"
set "BUILD_SIGNED=0"
set "BUILD_WARNINGS=0"
set "BUILD_ERRORS=0"
set "BUILD_EXIT_CODE=0"
set "BACKUP_FILE="
set "BUILD_CLEANUP=1"
set "BUILD_RETENTION_DAYS=30"
set "BUILD_NOTIFICATIONS=1"
set "BUILD_TELEMETRY=1"
set "BUILD_RELEASE_ARCHIVE=1"
set "TIMESTAMP_SERVER="
set "CERT_SUBJECT=CN=Local Test Code Signing"

set "EXIT_SUCCESS=0"
set "EXIT_USAGE=2"
set "EXIT_PREREQUISITE=10"
set "EXIT_ENTRY=11"
set "EXIT_TEST=12"
set "EXIT_BUILD=13"
set "EXIT_SIGN=14"
set "EXIT_VERIFY=15"
set "EXIT_REPORT=16"

for %%I in ("%PROJECT_DIR%") do set "PROJECT_NAME=%%~nxI"
if not defined PROJECT_NAME set "PROJECT_NAME=Application"
set "BUILD_NAME=%PROJECT_NAME%"

if defined ENV_BUILD_NAME set "BUILD_NAME=%ENV_BUILD_NAME%"
if defined ENV_BUILD_SOURCE_DIR set "SOURCE_DIR=%ENV_BUILD_SOURCE_DIR%"
if defined ENV_BUILD_OUTPUT_DIR set "OUTPUT_DIR=%ENV_BUILD_OUTPUT_DIR%"
if defined ENV_BUILD_BUN_EXE set "BUN_EXE=%ENV_BUILD_BUN_EXE%"
if defined ENV_BUILD_ENTRY set "BUILD_ENTRY=%ENV_BUILD_ENTRY%"
if /i "%ENV_BUILD_SIGN%"=="1" set "BUILD_SIGN=1"
if /i "%ENV_BUILD_SKIP_TESTS%"=="1" set "BUILD_SKIP_TESTS=1"
if /i "%ENV_BUILD_BACKUP%"=="0" set "BUILD_BACKUP=0"
if /i "%ENV_BUILD_CLEAN%"=="1" set "BUILD_CLEAN=1"
if /i "%ENV_BUILD_CLEANUP%"=="0" set "BUILD_CLEANUP=0"
if defined ENV_BUILD_RETENTION_DAYS set "BUILD_RETENTION_DAYS=%ENV_BUILD_RETENTION_DAYS%"
if /i "%ENV_BUILD_NOTIFICATIONS%"=="0" set "BUILD_NOTIFICATIONS=0"
if /i "%ENV_BUILD_TELEMETRY%"=="0" set "BUILD_TELEMETRY=0"
if /i "%ENV_BUILD_RELEASE_ARCHIVE%"=="0" set "BUILD_RELEASE_ARCHIVE=0"
if defined ENV_BUILD_TIMESTAMP_SERVER set "TIMESTAMP_SERVER=%ENV_BUILD_TIMESTAMP_SERVER%"
if defined ENV_CODE_SIGN_SUBJECT set "CERT_SUBJECT=%ENV_CODE_SIGN_SUBJECT%"

if exist "%PROJECT_DIR%\build-sign.config.bat" call "%PROJECT_DIR%\build-sign.config.bat"
if defined BUILD_SOURCE_DIR set "SOURCE_DIR=%BUILD_SOURCE_DIR%"
if defined BUILD_OUTPUT_DIR set "OUTPUT_DIR=%BUILD_OUTPUT_DIR%"
if defined BUILD_BUN_EXE set "BUN_EXE=%BUILD_BUN_EXE%"
if defined BUILD_ENTRY set "ENTRY_PATH=%BUILD_ENTRY%"

call :parse_arguments %*
if errorlevel 1 exit /b %EXIT_USAGE%
if defined ARG_HELP (
    call :print_help
    exit /b 0
)

call :normalize_configured_paths
if errorlevel 1 exit /b %EXIT_USAGE%
call :validate_build_name
if errorlevel 1 exit /b %EXIT_USAGE%

if not defined LOG_TIMESTAMP (
    for /f %%T in ('powershell.exe -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss" 2^>nul') do set "LOG_TIMESTAMP=%%T"
)
if not defined LOG_TIMESTAMP set "LOG_TIMESTAMP=build-%RANDOM%-%RANDOM%"

set "LOG_FILE=%LOG_DIR%\build-%LOG_TIMESTAMP%.log"
set "SUMMARY_FILE=%LOG_DIR%\build-%LOG_TIMESTAMP%-summary.txt"
set "MANIFEST_FILE=%LOG_DIR%\build-%LOG_TIMESTAMP%-manifest.json"
set "TELEMETRY_FILE=%LOG_DIR%\build-history.jsonl"
set "NOTIFICATION_LOG=%LOG_DIR%\notifications.log"
set "FINAL_OUTPUT=%OUTPUT_DIR%\%BUILD_NAME%.exe"
set "CANDIDATE_OUTPUT=%OUTPUT_DIR%\%BUILD_NAME%.%LOG_TIMESTAMP%.candidate.exe"
set "RELEASE_ARCHIVE=%OUTPUT_DIR%\%BUILD_NAME%.release.zip"
set "RELEASE_ARCHIVE_TEMP=%OUTPUT_DIR%\%BUILD_NAME%.%LOG_TIMESTAMP%.release.partial.zip"
set "APP_OUTPUT=%CANDIDATE_OUTPUT%"

if not exist "%LOG_DIR%" mkdir "%LOG_DIR%" 1>nul 2>nul
if not exist "%LOG_DIR%" (
    echo ERROR: Cannot create log directory "%LOG_DIR%".
    exit /b %EXIT_PREREQUISITE%
)

call :initialize_log
call :log "Build started."
call :log "Script: %SCRIPT_PATH%"
call :log "Project: %PROJECT_DIR%"
call :log "Source directory: %SOURCE_DIR%"
call :log "Output directory: %OUTPUT_DIR%"
call :log "Portable compiler: %BUN_EXE%"
call :log "Network downloads: disabled."
call :log "Node.js dependency: disabled."
call :log "Electron dependency: disabled."
call :notify_event "start" "Build started"
if "%BUILD_CLEANUP%"=="1" call :cleanup_old_files
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_PREREQUISITE%"
    goto :fatal_exit
)

if "%BUILD_VERIFY_ONLY%"=="1" goto :verify_only_mode
if "%ARG_SELF_TEST%"=="1" goto :self_test_mode
if "%BUILD_DRY_RUN%"=="1" goto :dry_run_mode

call :validate_prerequisites
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_PREREQUISITE%"
    goto :fatal_exit
)

call :validate_offline_dependencies
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_PREREQUISITE%"
    goto :fatal_exit
)

call :resolve_entry
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_ENTRY%"
    goto :fatal_exit
)

if "%BUILD_BACKUP%"=="1" call :backup_existing_output
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_BUILD%"
    goto :fatal_exit
)

if "%BUILD_CLEAN%"=="1" call :clean_output
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_BUILD%"
    goto :fatal_exit
)

call :run_tests
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_TEST%"
    goto :fatal_exit
)

call :compile_application
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_BUILD%"
    goto :fatal_exit
)

call :copy_runtime_assets
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_BUILD%"
    goto :fatal_exit
)

call :validate_compiled_executable
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_BUILD%"
    goto :fatal_exit
)

if "%BUILD_SIGN%"=="1" call :sign_executable
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_SIGN%"
    goto :fatal_exit
)

call :verify_executable
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_VERIFY%"
    goto :fatal_exit
)

call :publish_executable
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_BUILD%"
    goto :fatal_exit
)

call :create_release_reports
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_REPORT%"
    goto :fatal_exit
)

if "%BUILD_RELEASE_ARCHIVE%"=="1" call :create_release_archive
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_REPORT%"
    goto :fatal_exit
)

call :print_summary
call :log "Build completed successfully."
exit /b 0

:verify_only_mode
call :log "Verification-only mode."
set "APP_OUTPUT=%FINAL_OUTPUT%"
call :validate_windows_tools
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_PREREQUISITE%"
    goto :fatal_exit
)
if not exist "%APP_OUTPUT%" (
    call :log_error "EXE not found: %APP_OUTPUT%"
    set "BUILD_EXIT_CODE=%EXIT_ENTRY%"
    goto :fatal_exit
)
call :verify_executable
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_VERIFY%"
    goto :fatal_exit
)
call :write_hash_file
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_REPORT%"
    goto :fatal_exit
)
call :log_ok "Verification-only run completed."
exit /b 0

:self_test_mode
call :run_self_tests
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_PREREQUISITE%"
    goto :fatal_exit
)
call :log_ok "Self-tests passed."
exit /b 0

:dry_run_mode
call :log "Dry-run mode: no files will be compiled, signed, or removed."
call :validate_windows_tools
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_PREREQUISITE%"
    goto :fatal_exit
)
if not exist "%BUN_EXE%" (
    call :log_error "Portable Bun executable is missing: %BUN_EXE%"
    set "BUILD_EXIT_CODE=%EXIT_PREREQUISITE%"
    goto :fatal_exit
)
call :resolve_entry
if errorlevel 1 (
    set "BUILD_EXIT_CODE=%EXIT_ENTRY%"
    goto :fatal_exit
)
call :log_ok "Dry-run validation passed."
exit /b 0

:fatal_exit
call :restore_previous_output
if exist "%CANDIDATE_OUTPUT%" del /q "%CANDIDATE_OUTPUT%" 1>nul 2>nul
call :finish_failure %BUILD_EXIT_CODE%
exit /b %BUILD_EXIT_CODE%


rem ===========================================================================
rem Arguments and help
rem ===========================================================================
:parse_arguments
set "ARG_HELP="
set "ARG_SELF_TEST="
set "ARG_ENTRY="
set "ARG_NAME="
set "ARG_SIGN="
set "ARG_UNSIGNED="
set "ARG_CLEAN="
set "ARG_SKIP_TESTS="
set "ARG_VERIFY_ONLY="
set "ARG_DRY_RUN="
set "ARG_NO_ARCHIVE="
set "ARG_NO_CLEANUP="
set "ARG_NO_TELEMETRY="
set "ARG_NO_NOTIFY="

:parse_argument_loop
if "%~1"=="" goto :parse_arguments_done
set "ARG_VALUE=%~1"
set "ARG_KNOWN="

if /i "!ARG_VALUE!"=="--help" (
    set "ARG_HELP=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="/?" (
    set "ARG_HELP=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="-h" (
    set "ARG_HELP=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--self-test" (
    set "ARG_SELF_TEST=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--sign" (
    set "ARG_SIGN=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--unsigned" (
    set "ARG_UNSIGNED=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--clean" (
    set "ARG_CLEAN=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--skip-tests" (
    set "ARG_SKIP_TESTS=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--verify-only" (
    set "ARG_VERIFY_ONLY=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--dry-run" (
    set "ARG_DRY_RUN=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--no-archive" (
    set "ARG_NO_ARCHIVE=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--no-cleanup" (
    set "ARG_NO_CLEANUP=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--no-telemetry" (
    set "ARG_NO_TELEMETRY=1"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE!"=="--no-notify" (
    set "ARG_NO_NOTIFY=1"
    set "ARG_KNOWN=1"
)

if /i "!ARG_VALUE:~0,8!"=="--entry=" (
    set "ARG_ENTRY=!ARG_VALUE:~8!"
    set "ARG_KNOWN=1"
)
if /i "!ARG_VALUE:~0,7!"=="--name=" (
    set "ARG_NAME=!ARG_VALUE:~7!"
    set "ARG_KNOWN=1"
)

if not defined ARG_KNOWN (
    echo ERROR: Unknown option "!ARG_VALUE!".
    exit /b 1
)

shift
goto :parse_argument_loop

:parse_arguments_done
if defined ARG_ENTRY set "BUILD_ENTRY=%ARG_ENTRY%"
if defined ARG_NAME set "BUILD_NAME=%ARG_NAME%"
if defined ARG_SIGN set "BUILD_SIGN=1"
if defined ARG_UNSIGNED set "BUILD_SIGN=0"
if defined ARG_CLEAN set "BUILD_CLEAN=1"
if defined ARG_SKIP_TESTS set "BUILD_SKIP_TESTS=1"
if defined ARG_VERIFY_ONLY set "BUILD_VERIFY_ONLY=1"
if defined ARG_DRY_RUN set "BUILD_DRY_RUN=1"
if defined ARG_NO_ARCHIVE set "BUILD_RELEASE_ARCHIVE=0"
if defined ARG_NO_CLEANUP set "BUILD_CLEANUP=0"
if defined ARG_NO_TELEMETRY set "BUILD_TELEMETRY=0"
if defined ARG_NO_NOTIFY set "BUILD_NOTIFICATIONS=0"
exit /b 0

:normalize_configured_paths
for %%I in ("%SOURCE_DIR%") do set "SOURCE_DIR=%%~fI"
for %%I in ("%OUTPUT_DIR%") do set "OUTPUT_DIR=%%~fI"
for %%I in ("%BUN_EXE%") do set "BUN_EXE=%%~fI"
if not exist "%SOURCE_DIR%" (
    echo ERROR: Source directory does not exist: "%SOURCE_DIR%"
    exit /b 1
)
exit /b 0

:validate_build_name
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$n=$env:BUILD_NAME; if($n -ne $n.Trim() -or $n -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._-]{0,79}$' -or $n.EndsWith('.') -or $n -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$'){exit 1}"
if errorlevel 1 (
    echo ERROR: Output name must be a valid Windows filename up to 80 characters.
    exit /b 1
)
exit /b 0

:print_help
echo.
echo Offline TypeScript/JavaScript to standalone Windows EXE
echo.
echo Usage:
echo   %SCRIPT_NAME% [options]
echo.
echo Options:
echo   --entry=FILE   Entry file (.ts, .tsx, .js, .jsx, .mjs, .cjs)
echo   --name=NAME    Output executable name without .exe
echo   --sign         Sign output using a local or generated test certificate
echo   --unsigned     Do not sign the output
echo   --clean        Remove the configured output folder before building
echo   --skip-tests   Skip bun test when a tests folder exists
echo   --verify-only  Verify the existing output EXE and hash
echo   --dry-run      Validate configuration without building
echo   --self-test    Run local script and tool checks
echo   --no-archive   Do not create the release ZIP
echo   --no-cleanup   Do not remove expired logs or stale candidates
echo   --no-telemetry Do not append the local JSONL build history
echo   --no-notify    Disable Windows pop-up notifications
echo   --help         Show this message
echo.
echo Portable tool requirement:
echo   tools\portable\bun.exe
echo.
echo No downloads, Node.js, npm, Electron, or package installation are used.
echo The portable compiler must already exist in the tools\portable folder.
echo.
echo Signing:
echo   --sign creates a self-signed test certificate if no thumbprint is
echo   configured. Self-signed certificates are not trusted by other computers.
echo.
echo Optional environment:
echo   BUILD_ENTRY=src\main.ts
echo   BUILD_NAME=MyApp
echo   BUILD_SOURCE_DIR=source folder
echo   BUILD_OUTPUT_DIR=output folder
echo   BUILD_BUN_EXE=path to local bun.exe
echo   BUILD_SIGN=1
echo   CODE_SIGN_CERT_SHA1=certificate thumbprint in CurrentUser\My
echo   BUILD_TIMESTAMP_SERVER=http://timestamp.digicert.com
echo.
exit /b 0


rem ===========================================================================
rem Logging
rem ===========================================================================
:initialize_log
> "%LOG_FILE%" echo Offline EXE build log
>> "%LOG_FILE%" echo Started: %DATE% %TIME%
>> "%LOG_FILE%" echo Script: %SCRIPT_PATH%
>> "%LOG_FILE%" echo.
exit /b 0

:log
echo [%DATE% %TIME%] %~1
>> "%LOG_FILE%" echo [%DATE% %TIME%] %~1
exit /b 0

:log_ok
echo [OK] %~1
>> "%LOG_FILE%" echo [OK] %~1
exit /b 0

:log_warning
set /a BUILD_WARNINGS+=1
echo [WARNING] %~1
>> "%LOG_FILE%" echo [WARNING] %~1
exit /b 0

:log_error
set /a BUILD_ERRORS+=1
echo [ERROR] %~1
>> "%LOG_FILE%" echo [ERROR] %~1
exit /b 0

:finish_failure
set "FAILURE_CODE=%~1"
call :log_error "Build failed with exit code %FAILURE_CODE%."
call :write_build_telemetry "failed" "%FAILURE_CODE%"
call :notify_event "failure" "Build failed with exit code %FAILURE_CODE%"
> "%SUMMARY_FILE%" echo status=failed
>> "%SUMMARY_FILE%" echo exit_code=%FAILURE_CODE%
>> "%SUMMARY_FILE%" echo time=%DATE% %TIME%
>> "%SUMMARY_FILE%" echo project=%PROJECT_DIR%
>> "%SUMMARY_FILE%" echo entry=%ENTRY_PATH%
>> "%SUMMARY_FILE%" echo output=%APP_OUTPUT%
>> "%SUMMARY_FILE%" echo errors=%BUILD_ERRORS%
>> "%SUMMARY_FILE%" echo warnings=%BUILD_WARNINGS%
exit /b 0

:finish_success
call :write_build_telemetry "success" "0"
call :notify_event "success" "Build completed successfully"
call :log_ok "Build completed."
exit /b 0


rem ===========================================================================
rem Prerequisite validation
rem ===========================================================================
:validate_prerequisites
call :validate_windows_tools
if errorlevel 1 exit /b 1

if not exist "%PROJECT_DIR%" (
    call :log_error "Project directory does not exist: %PROJECT_DIR%"
    exit /b 1
)
if not exist "%SOURCE_DIR%" (
    call :log_error "Source directory does not exist: %SOURCE_DIR%"
    exit /b 1
)
if not exist "%BUN_EXE%" (
    call :log_error "Portable Bun is missing: %BUN_EXE%"
    call :log_error "Place the offline Windows Bun executable at tools\portable\bun.exe."
    exit /b 1
)

"%BUN_EXE%" --version > "%LOG_DIR%\bun-version.tmp" 2>&1
if errorlevel 1 (
    call :log_error "Portable Bun could not be started."
    type "%LOG_DIR%\bun-version.tmp" >> "%LOG_FILE%"
    del /q "%LOG_DIR%\bun-version.tmp" 1>nul 2>nul
    exit /b 1
)
set "BUN_VERSION="
for /f "usebackq delims=" %%V in ("%LOG_DIR%\bun-version.tmp") do set "BUN_VERSION=%%V"
del /q "%LOG_DIR%\bun-version.tmp" 1>nul 2>nul
if not defined BUN_VERSION (
    call :log_error "Could not read the portable Bun version."
    exit /b 1
)
call :log "Portable Bun version: %BUN_VERSION%"

call :log_ok "Prerequisite validation passed."
exit /b 0

:validate_offline_dependencies
call :log "Checking offline dependency availability."
if not exist "%SOURCE_DIR%\package.json" (
    call :log "No package.json found; Bun will bundle local imports and built-ins."
    exit /b 0
)

set "PACKAGE_JSON_PATH=%SOURCE_DIR%\package.json"
set "PACKAGE_JSON_PATH=%PACKAGE_JSON_PATH%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$p=Get-Content -LiteralPath $env:PACKAGE_JSON_PATH -Raw | ConvertFrom-Json; $deps=@(); foreach($n in @('dependencies','devDependencies')){if($p.$n){$deps+=@($p.$n.PSObject.Properties.Name)}}; $missing=@($deps|Where-Object {-not (Test-Path -LiteralPath (Join-Path (Join-Path $env:SOURCE_DIR 'node_modules') $_))}); if($missing.Count){Write-Output ('Missing local packages: '+($missing -join ', ')); exit 3}; if($deps.Count){Write-Output ('Resolved local package count: '+$deps.Count)}"
set "DEPENDENCY_CHECK_RESULT=!errorlevel!"
if not "!DEPENDENCY_CHECK_RESULT!"=="0" (
    if "!DEPENDENCY_CHECK_RESULT!"=="3" (
        call :log_error "Some package.json dependencies are unavailable locally. Network installs are disabled."
    ) else (
        call :log_error "package.json is invalid or could not be checked."
    )
    exit /b 1
)

if not exist "%SOURCE_DIR%\node_modules" (
    call :log "No node_modules directory; project dependencies are empty or Bun will report unresolved imports."
)
if exist "%SOURCE_DIR%\bun.lock" call :log "Offline Bun lockfile found: bun.lock"
if exist "%SOURCE_DIR%\bun.lockb" call :log "Offline Bun lockfile found: bun.lockb"
call :log_ok "Offline dependency preflight passed."
exit /b 0

:validate_windows_tools
where powershell.exe >nul 2>nul
if errorlevel 1 (
    call :log_error "Windows PowerShell is required for reports and Authenticode."
    exit /b 1
)
if not exist "%LOG_DIR%" mkdir "%LOG_DIR%" 1>nul 2>nul
if not exist "%LOG_DIR%" (
    call :log_error "Cannot create log directory: %LOG_DIR%"
    exit /b 1
)
exit /b 0

:resolve_entry
if defined BUILD_ENTRY (
    call :normalize_entry_path
    if not exist "%ENTRY_PATH%" (
        call :log_error "Entry file does not exist: %ENTRY_PATH%"
        exit /b 1
    )
    goto :validate_entry_extension
)

if exist "%SOURCE_DIR%\src\index.ts" (
    set "ENTRY_PATH=%SOURCE_DIR%\src\index.ts"
    goto :validate_entry_extension
)
if exist "%SOURCE_DIR%\src\main.ts" (
    set "ENTRY_PATH=%SOURCE_DIR%\src\main.ts"
    goto :validate_entry_extension
)
if exist "%SOURCE_DIR%\main.ts" (
    set "ENTRY_PATH=%SOURCE_DIR%\main.ts"
    goto :validate_entry_extension
)
if exist "%SOURCE_DIR%\index.ts" (
    set "ENTRY_PATH=%SOURCE_DIR%\index.ts"
    goto :validate_entry_extension
)
if exist "%SOURCE_DIR%\src\index.js" (
    set "ENTRY_PATH=%SOURCE_DIR%\src\index.js"
    goto :validate_entry_extension
)
if exist "%SOURCE_DIR%\src\main.js" (
    set "ENTRY_PATH=%SOURCE_DIR%\src\main.js"
    goto :validate_entry_extension
)
if exist "%SOURCE_DIR%\main.js" (
    set "ENTRY_PATH=%SOURCE_DIR%\main.js"
    goto :validate_entry_extension
)
if exist "%SOURCE_DIR%\index.js" (
    set "ENTRY_PATH=%SOURCE_DIR%\index.js"
    goto :validate_entry_extension
)

call :log_error "No default entry point found. Specify --entry=src\main.ts or BUILD_ENTRY."
exit /b 1

:normalize_entry_path
set "ENTRY_PATH=%BUILD_ENTRY%"
if not "%ENTRY_PATH:~1,1%"==":" if not "%ENTRY_PATH:~0,2%"=="\\" set "ENTRY_PATH=%SOURCE_DIR%\%ENTRY_PATH%"
for %%F in ("%ENTRY_PATH%") do set "ENTRY_PATH=%%~fF"
exit /b 0

:validate_entry_extension
for %%F in ("%ENTRY_PATH%") do set "ENTRY_EXTENSION=%%~xF"
if /i "%ENTRY_EXTENSION%"==".ts" goto :entry_extension_valid
if /i "%ENTRY_EXTENSION%"==".tsx" goto :entry_extension_valid
if /i "%ENTRY_EXTENSION%"==".js" goto :entry_extension_valid
if /i "%ENTRY_EXTENSION%"==".jsx" goto :entry_extension_valid
if /i "%ENTRY_EXTENSION%"==".mjs" goto :entry_extension_valid
if /i "%ENTRY_EXTENSION%"==".cjs" goto :entry_extension_valid
call :log_error "Unsupported entry extension: %ENTRY_EXTENSION%"
exit /b 1

:entry_extension_valid
call :log "Entry file: %ENTRY_PATH%"
exit /b 0


rem ===========================================================================
rem Build and tests
rem ===========================================================================
:clean_output
if /i "%OUTPUT_DIR%"=="%PROJECT_DIR%" (
    call :log_error "Refusing to clean the project root."
    exit /b 1
)
if /i "%OUTPUT_DIR%"=="%SCRIPT_DIR%" (
    call :log_error "Refusing to clean the script directory."
    exit /b 1
)
set "PROJECT_DIR=%PROJECT_DIR%"
set "OUTPUT_DIR=%OUTPUT_DIR%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$root=[IO.Path]::GetFullPath($env:PROJECT_DIR).TrimEnd('\')+'\'; $src=[IO.Path]::GetFullPath($env:SOURCE_DIR).TrimEnd('\')+'\'; $dest=[IO.Path]::GetFullPath($env:OUTPUT_DIR).TrimEnd('\')+'\'; $log=[IO.Path]::GetFullPath($env:LOG_DIR).TrimEnd('\')+'\'; $backup=[IO.Path]::GetFullPath((Join-Path $env:PROJECT_DIR 'signing-backups')).TrimEnd('\')+'\'; if($dest -eq $root -or -not $dest.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -or $src.StartsWith($dest,[StringComparison]::OrdinalIgnoreCase) -or $dest.StartsWith($log,[StringComparison]::OrdinalIgnoreCase) -or $log.StartsWith($dest,[StringComparison]::OrdinalIgnoreCase) -or $dest.StartsWith($backup,[StringComparison]::OrdinalIgnoreCase) -or $backup.StartsWith($dest,[StringComparison]::OrdinalIgnoreCase)){exit 1}"
if errorlevel 1 (
    call :log_error "Refusing to clean an output directory outside the project or containing the source tree."
    exit /b 1
)
if exist "%OUTPUT_DIR%" (
    call :log "Cleaning output directory: %OUTPUT_DIR%"
    rmdir /s /q "%OUTPUT_DIR%"
    if errorlevel 1 (
        call :log_error "Could not clean the output directory."
        exit /b 1
    )
)
exit /b 0

:backup_existing_output
if not exist "%FINAL_OUTPUT%" exit /b 0
set "BACKUP_DIR=%PROJECT_DIR%\signing-backups\%LOG_TIMESTAMP%"
mkdir "%BACKUP_DIR%" 1>nul 2>nul
if not exist "%BACKUP_DIR%" (
    call :log_error "Could not create the backup directory."
    exit /b 1
)
set "BACKUP_FILE=%BACKUP_DIR%\%BUILD_NAME%.exe"
copy /y "%FINAL_OUTPUT%" "%BACKUP_FILE%" >nul
if errorlevel 1 (
    call :log_error "Could not back up previous executable."
    exit /b 1
)
call :log "Previous executable backed up to %BACKUP_DIR%."
exit /b 0

:restore_previous_output
if not defined BACKUP_FILE exit /b 0
if not exist "%BACKUP_FILE%" exit /b 0
call :log_warning "Restoring the previous executable after the release check failed."
if not exist "%OUTPUT_DIR%" mkdir "%OUTPUT_DIR%" 1>nul 2>nul
if not exist "%OUTPUT_DIR%" (
    call :log_error "Could not recreate the output directory for backup restoration."
    exit /b 1
)
copy /y "%BACKUP_FILE%" "%FINAL_OUTPUT%" >nul
if errorlevel 1 (
    call :log_error "Could not restore the previous executable from backup."
    exit /b 1
)
call :log_ok "Previous executable restored."
exit /b 0

:run_tests
if "%BUILD_SKIP_TESTS%"=="1" (
    call :log_warning "Tests skipped by configuration."
    exit /b 0
)
if not exist "%SOURCE_DIR%\tests" (
    call :log "No tests directory found; test step is skipped."
    exit /b 0
)
call :log "Running local Bun tests."
pushd "%SOURCE_DIR%"
call "%BUN_EXE%" test
set "TEST_RESULT=!errorlevel!"
popd
if not "!TEST_RESULT!"=="0" (
    call :log_error "Bun tests failed with exit code !TEST_RESULT!."
    exit /b 1
)
set "BUILD_TESTS_RAN=1"
call :log_ok "Bun tests passed."
exit /b 0

:compile_application
if not exist "%OUTPUT_DIR%" mkdir "%OUTPUT_DIR%" 1>nul 2>nul
if not exist "%OUTPUT_DIR%" (
    call :log_error "Could not create output directory."
    exit /b 1
)

if not defined BUILD_NAME (
    call :log_error "Output name is empty."
    exit /b 1
)
echo(%BUILD_NAME%|findstr /r "[\\/:*?""<>|]" >nul 2>&1
if not errorlevel 1 (
    call :log_error "Output name contains invalid path characters."
    exit /b 1
)

if exist "%CANDIDATE_OUTPUT%" del /q "%CANDIDATE_OUTPUT%" 1>nul 2>nul
call :log "Compiling entry file as a standalone Windows executable."
call :log "Bun embeds its runtime in the output executable."
pushd "%SOURCE_DIR%"
call "%BUN_EXE%" build --compile --target=bun-windows-x64 --outfile "%APP_OUTPUT%" "%ENTRY_PATH%"
set "BUILD_RESULT=!errorlevel!"
popd
if not "!BUILD_RESULT!"=="0" (
    call :log_error "Bun compilation failed with exit code !BUILD_RESULT!."
    exit /b 1
)
if not exist "%CANDIDATE_OUTPUT%" (
    call :log_error "Compiler returned success but the executable is missing."
    exit /b 1
)
call :log_ok "Standalone executable created: %APP_OUTPUT%"
exit /b 0

:publish_executable
if not exist "%CANDIDATE_OUTPUT%" (
    call :log_error "Candidate executable does not exist."
    exit /b 1
)
move /y "%CANDIDATE_OUTPUT%" "%FINAL_OUTPUT%" >nul
if errorlevel 1 (
    call :log_error "Could not atomically publish the validated executable."
    exit /b 1
)
set "APP_OUTPUT=%FINAL_OUTPUT%"
call :log_ok "Validated executable published: %FINAL_OUTPUT%"
exit /b 0

:copy_runtime_assets
if not exist "%SOURCE_DIR%\assets" (
    call :log "No assets directory found."
    exit /b 0
)
call :log "Copying external runtime assets."
if not exist "%OUTPUT_DIR%\assets" mkdir "%OUTPUT_DIR%\assets" 1>nul 2>nul
xcopy "%SOURCE_DIR%\assets\*" "%OUTPUT_DIR%\assets\" /e /i /y /q >nul
if errorlevel 1 (
    call :log_error "Could not copy assets directory."
    exit /b 1
)
call :log "Assets are alongside the executable in dist\assets."
exit /b 0

:validate_compiled_executable
if not exist "%APP_OUTPUT%" (
    call :log_error "Compiled executable does not exist."
    exit /b 1
)
for %%F in ("%APP_OUTPUT%") do set "APP_SIZE=%%~zF"
if not defined APP_SIZE (
    call :log_error "Could not read executable size."
    exit /b 1
)
if %APP_SIZE% LEQ 1024 (
    call :log_error "Compiled executable is unexpectedly small: %APP_SIZE% bytes."
    exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$b=[IO.File]::ReadAllBytes($env:APP_OUTPUT); if($b.Length -lt 64 -or $b[0] -ne 77 -or $b[1] -ne 90){exit 1}; $offset=[BitConverter]::ToInt32($b,60); if($offset -lt 64 -or $offset -gt ($b.Length-4)){exit 1}; $marker=-join ([char[]](80,69,0,0)); if([Text.Encoding]::ASCII.GetString($b,$offset,4) -ne $marker){exit 1}"
if errorlevel 1 (
    call :log_error "Output does not contain a valid Windows MZ executable header."
    exit /b 1
)
call :log "Executable size: %APP_SIZE% bytes."
call :log_ok "Executable validation passed."
exit /b 0


rem ===========================================================================
rem Optional Authenticode signing
rem ===========================================================================
:sign_executable
call :log "Signing output with Authenticode."
call :log_warning "A generated self-signed certificate is for testing only; it is not publicly trusted."

set "APP_OUTPUT=%APP_OUTPUT%"
set "CERT_SUBJECT=%CERT_SUBJECT%"
set "CODE_SIGN_CERT_SHA1=%CODE_SIGN_CERT_SHA1%"
set "BUILD_TIMESTAMP_SERVER=%TIMESTAMP_SERVER%"
set "SIGN_RESULT_FILE=%LOG_DIR%\build-%LOG_TIMESTAMP%-signature.json"

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$ErrorActionPreference='Stop';" ^
 "$cert=$null;" ^
 "if($env:CODE_SIGN_CERT_SHA1){$thumb=$env:CODE_SIGN_CERT_SHA1 -replace '[^0-9A-Fa-f]',''; $cert=Get-ChildItem Cert:\CurrentUser\My | Where-Object {$_.Thumbprint -eq $thumb} | Select-Object -First 1; if($null -eq $cert){throw 'Requested certificate thumbprint was not found in CurrentUser\My.'}};" ^
 "if($null -eq $cert){$cert=New-SelfSignedCertificate -Type CodeSigningCert -Subject $env:CERT_SUBJECT -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddYears(2); if($null -eq $cert){throw 'Could not create a self-signed test certificate.'}};" ^
 "if(-not $cert.HasPrivateKey){throw 'Signing certificate has no private key.'};" ^
 "if($cert.NotAfter -le (Get-Date)){throw 'Signing certificate is expired.'};" ^
 "$eku=@($cert.EnhancedKeyUsageList|ForEach-Object {$_.ObjectId.Value}); if($eku.Count -and $eku -notcontains '1.3.6.1.5.5.7.3.3'){throw 'Certificate is not valid for code signing.'};" ^
 "$params=@{FilePath=$env:APP_OUTPUT;Certificate=$cert;HashAlgorithm='SHA256'};" ^
 "if($env:BUILD_TIMESTAMP_SERVER){$params.TimestampServer=$env:BUILD_TIMESTAMP_SERVER};" ^
 "$sig=Set-AuthenticodeSignature @params;" ^
 "if($null -eq $sig.SignerCertificate -or $sig.SignerCertificate.Thumbprint -ne $cert.Thumbprint){throw 'Signer certificate was not embedded in the executable.'};" ^
 "[ordered]@{status=[string]$sig.Status;thumbprint=$cert.Thumbprint;subject=$cert.Subject;notAfter=$cert.NotAfter.ToString('o');selfSigned=($cert.Subject -eq $cert.Issuer);timestampServer=$env:BUILD_TIMESTAMP_SERVER}|ConvertTo-Json|Set-Content -LiteralPath $env:SIGN_RESULT_FILE -Encoding UTF8"

if errorlevel 1 (
    call :log_error "Authenticode signing failed."
    if exist "%SIGN_RESULT_FILE%" type "%SIGN_RESULT_FILE%" >> "%LOG_FILE%"
    exit /b 1
)

if not exist "%SIGN_RESULT_FILE%" (
    call :log_error "Signing command did not produce its result report."
    exit /b 1
)
type "%SIGN_RESULT_FILE%" >> "%LOG_FILE%"
set "BUILD_SIGNED=1"
call :log_ok "Authenticode signature generated."
call :notify_event "signed" "Executable signed with Authenticode"
exit /b 0

:verify_executable
if not exist "%APP_OUTPUT%" (
    call :log_error "Executable to verify does not exist: %APP_OUTPUT%"
    exit /b 1
)

if "%BUILD_SIGNED%"=="0" if "%BUILD_VERIFY_ONLY%"=="0" (
    call :log "No signature was requested; verifying executable format and SHA-256 only."
    call :write_hash_file
    exit /b %errorlevel%
)

set "VERIFY_RESULT_FILE=%LOG_DIR%\build-%LOG_TIMESTAMP%-verification.json"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$ErrorActionPreference='Stop';" ^
 "$sig=Get-AuthenticodeSignature -FilePath $env:APP_OUTPUT;" ^
 "if($null -eq $sig.SignerCertificate){throw 'No Authenticode signer certificate is present.'};" ^
 "if($sig.SignerCertificate.NotAfter -le (Get-Date)){throw 'Signing certificate is expired.'};" ^
 "$eku=@($sig.SignerCertificate.EnhancedKeyUsageList|ForEach-Object {$_.ObjectId.Value}); if($eku.Count -and $eku -notcontains '1.3.6.1.5.5.7.3.3'){throw 'Signer certificate is not valid for code signing.'};" ^
 "$selfSigned=($sig.SignerCertificate.Subject -eq $sig.SignerCertificate.Issuer);" ^
 "if($sig.Status -ne 'Valid' -and -not($sig.Status -eq 'NotTrusted' -and $selfSigned)){throw ('Authenticode integrity status is '+[string]$sig.Status+': '+$sig.StatusMessage)};" ^
 "$expected=$env:CODE_SIGN_CERT_SHA1 -replace '[^0-9A-Fa-f]','';" ^
 "if($expected -and $sig.SignerCertificate.Thumbprint -ne $expected){throw 'Signature thumbprint does not match the requested certificate.'};" ^
 "[ordered]@{status=[string]$sig.Status;statusMessage=$sig.StatusMessage;thumbprint=$sig.SignerCertificate.Thumbprint;subject=$sig.SignerCertificate.Subject;selfSigned=($sig.SignerCertificate.Subject -eq $sig.SignerCertificate.Issuer)}|ConvertTo-Json|Set-Content -LiteralPath $env:VERIFY_RESULT_FILE -Encoding UTF8"

if errorlevel 1 (
    call :log_error "Authenticode verification failed."
    if exist "%VERIFY_RESULT_FILE%" type "%VERIFY_RESULT_FILE%" >> "%LOG_FILE%"
    exit /b 1
)
if not exist "%VERIFY_RESULT_FILE%" (
    call :log_error "Verification command did not produce a report."
    exit /b 1
)
type "%VERIFY_RESULT_FILE%" >> "%LOG_FILE%"
call :log_ok "Authenticode signature structure verified."
call :write_hash_file
if errorlevel 1 exit /b 1
exit /b 0


rem ===========================================================================
rem Integrity reports
rem ===========================================================================
:write_hash_file
if not exist "%APP_OUTPUT%" exit /b 1
set "APP_OUTPUT=%APP_OUTPUT%"
set "HASH_REPORT=%OUTPUT_DIR%\%BUILD_NAME%.sha256"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$h=Get-FileHash -LiteralPath $env:APP_OUTPUT -Algorithm SHA256;" ^
 "'{0} *{1}' -f $h.Hash.ToLower(),[IO.Path]::GetFileName($h.Path)|Set-Content -LiteralPath $env:HASH_REPORT -Encoding ASCII"
if errorlevel 1 (
    call :log_error "Could not calculate the executable SHA-256 hash."
    exit /b 1
)
call :log "SHA-256 report: %HASH_REPORT%"
exit /b 0

:create_release_reports
call :write_hash_file
if errorlevel 1 exit /b 1

set "APP_OUTPUT=%APP_OUTPUT%"
set "MANIFEST_FILE=%MANIFEST_FILE%"
set "LOG_FILE=%LOG_FILE%"
set "BUILD_NAME=%BUILD_NAME%"
set "BUILD_ENTRY=%ENTRY_PATH%"
set "BUILD_BUN_VERSION=%BUN_VERSION%"
set "BUILD_TESTS_RAN=%BUILD_TESTS_RAN%"
set "BUILD_SIGNED=%BUILD_SIGNED%"
set "BUILD_SOURCE_DIR=%SOURCE_DIR%"
set "BUILD_OUTPUT_DIR=%OUTPUT_DIR%"
set "RELEASE_ARCHIVE=%RELEASE_ARCHIVE%"

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$f=Get-Item -LiteralPath $env:APP_OUTPUT;" ^
 "$h=Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256;" ^
 "$sig=Get-AuthenticodeSignature -FilePath $f.FullName;" ^
 "$data=[ordered]@{status='success';name=$env:BUILD_NAME;entry=$env:BUILD_ENTRY;source=$env:BUILD_SOURCE_DIR;output=$f.FullName;releaseArchive=$env:RELEASE_ARCHIVE;sizeBytes=$f.Length;sha256=$h.Hash.ToLower();bunVersion=$env:BUILD_BUN_VERSION;testsRan=($env:BUILD_TESTS_RAN -eq '1');signed=($env:BUILD_SIGNED -eq '1');signatureStatus=[string]$sig.Status;createdAt=(Get-Date).ToString('o')};" ^
 "$data|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $env:MANIFEST_FILE -Encoding UTF8"

if errorlevel 1 (
    call :log_error "Could not create the release manifest."
    exit /b 1
)

> "%SUMMARY_FILE%" echo status=success
>> "%SUMMARY_FILE%" echo name=%BUILD_NAME%
>> "%SUMMARY_FILE%" echo entry=%ENTRY_PATH%
>> "%SUMMARY_FILE%" echo executable=%APP_OUTPUT%
>> "%SUMMARY_FILE%" echo bun_version=%BUN_VERSION%
>> "%SUMMARY_FILE%" echo tests_ran=%BUILD_TESTS_RAN%
>> "%SUMMARY_FILE%" echo signed=%BUILD_SIGNED%
>> "%SUMMARY_FILE%" echo release_archive=%RELEASE_ARCHIVE%
>> "%SUMMARY_FILE%" echo completed=%DATE% %TIME%
>> "%SUMMARY_FILE%" echo manifest=%MANIFEST_FILE%

call :log "Manifest: %MANIFEST_FILE%"
call :log "Summary: %SUMMARY_FILE%"
exit /b 0

:print_summary
echo.
echo ============================================================
echo Build successful
echo EXE:      %APP_OUTPUT%
echo SHA-256:  %OUTPUT_DIR%\%BUILD_NAME%.sha256
echo Signed:   %BUILD_SIGNED%
echo Manifest: %MANIFEST_FILE%
echo Log:      %LOG_FILE%
if "%BUILD_SIGNED%"=="1" echo Note: a self-signed certificate is not trusted by default.
echo ============================================================
echo.
exit /b 0


rem ===========================================================================
rem Self-tests
rem ===========================================================================
:run_self_tests
call :log "Running script self-tests."
call :test_project_paths
if errorlevel 1 exit /b 1
call :test_log_writable
if errorlevel 1 exit /b 1
call :test_bun_available
if errorlevel 1 exit /b 1
call :test_output_name
if errorlevel 1 exit /b 1
call :test_windows_powershell
if errorlevel 1 exit /b 1
call :log_ok "All local preflight tests passed."
exit /b 0

:test_project_paths
if not exist "%PROJECT_DIR%" (
    call :log_error "Project path test failed."
    exit /b 1
)
if not exist "%SOURCE_DIR%" (
    call :log_error "Source path test failed."
    exit /b 1
)
call :log_ok "Project and source paths exist."
exit /b 0

:test_log_writable
set "SELF_TEST_FILE=%LOG_DIR%\build-sign-self-test.tmp"
> "%SELF_TEST_FILE%" echo writable
if not exist "%SELF_TEST_FILE%" (
    call :log_error "Log directory is not writable."
    exit /b 1
)
del /q "%SELF_TEST_FILE%" 1>nul 2>nul
if exist "%SELF_TEST_FILE%" (
    call :log_error "Could not clean up the self-test file."
    exit /b 1
)
call :log_ok "Log directory is writable."
exit /b 0

:test_bun_available
if not exist "%BUN_EXE%" (
    call :log_error "Portable Bun is not present at %BUN_EXE%."
    exit /b 1
)
"%BUN_EXE%" --version >nul 2>&1
if errorlevel 1 (
    call :log_error "Portable Bun failed to start."
    exit /b 1
)
call :log_ok "Portable Bun executable starts."
exit /b 0

:test_output_name
if not defined BUILD_NAME (
    call :log_error "Output name is empty."
    exit /b 1
)
echo(%BUILD_NAME%|findstr /r "[\\/:*?""<>|]" >nul 2>&1
if not errorlevel 1 (
    call :log_error "Output name contains a reserved character."
    exit /b 1
)
call :log_ok "Output name is valid."
exit /b 0

:test_windows_powershell
powershell.exe -NoProfile -Command "$PSVersionTable.PSVersion.Major" >nul 2>&1
if errorlevel 1 (
    call :log_error "Windows PowerShell is unavailable."
    exit /b 1
)
call :log_ok "Windows PowerShell is available."
exit /b 0

:cleanup_old_files
call :log "Applying local retention policy."
set "PROJECT_DIR=%PROJECT_DIR%"
set "SOURCE_DIR=%SOURCE_DIR%"
set "OUTPUT_DIR=%OUTPUT_DIR%"
set "LOG_DIR=%LOG_DIR%"
set "BUILD_RETENTION_DAYS=%BUILD_RETENTION_DAYS%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$ErrorActionPreference='Stop';" ^
 "$days=0; if(-not [int]::TryParse($env:BUILD_RETENTION_DAYS,[ref]$days) -or $days -lt 1 -or $days -gt 3650){throw 'BUILD_RETENTION_DAYS must be between 1 and 3650.'};" ^
 "$root=[IO.Path]::GetFullPath($env:PROJECT_DIR).TrimEnd('\')+'\';" ^
 "$log=[IO.Path]::GetFullPath($env:LOG_DIR).TrimEnd('\')+'\';" ^
 "$out=[IO.Path]::GetFullPath($env:OUTPUT_DIR).TrimEnd('\')+'\';" ^
 "if(-not $log.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)){throw 'Log directory is outside the project root.'};" ^
 "if(-not $out.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)){throw 'Output directory is outside the project root.'};" ^
 "$cutoff=(Get-Date).AddDays(-$days);" ^
 "$logPatterns=@('build-*.log','build-*-summary.txt','build-*-manifest.json','build-*-signature.json','build-*-verification.json');" ^
 "foreach($pattern in $logPatterns){Get-ChildItem -LiteralPath $log -Filter $pattern -File -ErrorAction SilentlyContinue | Where-Object {$_.LastWriteTime -lt $cutoff -and $_.FullName -ne $env:LOG_FILE} | Remove-Item -Force};" ^
 "foreach($pattern in @('*.candidate.exe','*.partial.zip')){Get-ChildItem -LiteralPath $out -Filter $pattern -File -ErrorAction SilentlyContinue | Where-Object {$_.LastWriteTime -lt $cutoff} | Remove-Item -Force}"
if errorlevel 1 (
    call :log_error "Retention cleanup failed; no build artifacts were intentionally removed."
    exit /b 1
)
call :log_ok "Expired logs and stale staging outputs cleaned."
exit /b 0

:notify_event
if not "%BUILD_NOTIFICATIONS%"=="1" exit /b 0
set "NOTIFY_EVENT=%~1"
set "NOTIFY_MESSAGE=%~2"
set "NOTIFY_TIMESTAMP=%LOG_TIMESTAMP%"
set "NOTIFICATION_LOG=%NOTIFICATION_LOG%"
>> "%NOTIFICATION_LOG%" echo %NOTIFY_TIMESTAMP%^|%NOTIFY_EVENT%^|%NOTIFY_MESSAGE%
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$ErrorActionPreference='Stop';" ^
 "$shell=New-Object -ComObject WScript.Shell;" ^
 "[void]$shell.Popup($env:NOTIFY_MESSAGE,5,'Build notification',64)" >nul 2>&1
if errorlevel 1 call :log_warning "Windows notification could not be displayed."
exit /b 0

:write_build_telemetry
if not "%BUILD_TELEMETRY%"=="1" exit /b 0
set "TELEMETRY_STATUS=%~1"
set "TELEMETRY_EXIT_CODE=%~2"
set "TELEMETRY_FILE=%TELEMETRY_FILE%"
set "APP_OUTPUT=%FINAL_OUTPUT%"
set "BUILD_NAME=%BUILD_NAME%"
set "BUILD_ENTRY=%ENTRY_PATH%"
set "BUILD_BUN_VERSION=%BUN_VERSION%"
set "BUILD_SIGNED=%BUILD_SIGNED%"
set "BUILD_TESTS_RAN=%BUILD_TESTS_RAN%"
set "BUILD_WARNINGS=%BUILD_WARNINGS%"
set "BUILD_ERRORS=%BUILD_ERRORS%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$record=[ordered]@{timestamp=(Get-Date).ToString('o');status=$env:TELEMETRY_STATUS;exitCode=$env:TELEMETRY_EXIT_CODE;name=$env:BUILD_NAME;entry=$env:BUILD_ENTRY;output=$env:APP_OUTPUT;bunVersion=$env:BUILD_BUN_VERSION;signed=($env:BUILD_SIGNED -eq '1');testsRan=($env:BUILD_TESTS_RAN -eq '1');warnings=[int]$env:BUILD_WARNINGS;errors=[int]$env:BUILD_ERRORS};" ^
 "$record|ConvertTo-Json -Compress|Add-Content -LiteralPath $env:TELEMETRY_FILE -Encoding UTF8"
if errorlevel 1 call :log_warning "Could not append the local JSONL build record."
exit /b 0

:create_release_archive
call :log "Creating release ZIP from validated files."
set "APP_OUTPUT=%FINAL_OUTPUT%"
set "HASH_REPORT=%OUTPUT_DIR%\%BUILD_NAME%.sha256"
set "MANIFEST_FILE=%MANIFEST_FILE%"
set "SUMMARY_FILE=%SUMMARY_FILE%"
set "OUTPUT_DIR=%OUTPUT_DIR%"
set "RELEASE_ARCHIVE=%RELEASE_ARCHIVE%"
set "RELEASE_ARCHIVE_TEMP=%RELEASE_ARCHIVE_TEMP%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$ErrorActionPreference='Stop';" ^
 "Add-Type -AssemblyName System.IO.Compression;" ^
 "Add-Type -AssemblyName System.IO.Compression.FileSystem;" ^
 "foreach($p in @($env:RELEASE_ARCHIVE_TEMP)){if(Test-Path -LiteralPath $p){Remove-Item -LiteralPath $p -Force}};" ^
 "$zip=[System.IO.Compression.ZipFile]::Open($env:RELEASE_ARCHIVE_TEMP,[System.IO.Compression.ZipArchiveMode]::Create);" ^
 "try {" ^
 " foreach($p in @($env:APP_OUTPUT,$env:HASH_REPORT,$env:MANIFEST_FILE,$env:SUMMARY_FILE)){if(-not(Test-Path -LiteralPath $p -PathType Leaf)){throw ('Required release file is missing: '+$p)}; [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$p,[IO.Path]::GetFileName($p),[System.IO.Compression.CompressionLevel]::Optimal)|Out-Null};" ^
 " $assets=Join-Path $env:OUTPUT_DIR 'assets'; if(Test-Path -LiteralPath $assets -PathType Container){Get-ChildItem -LiteralPath $assets -File -Recurse | ForEach-Object {$rel=$_.FullName.Substring($assets.TrimEnd('\').Length).TrimStart('\').Replace('\','/'); [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$_.FullName,('assets/'+$rel),[System.IO.Compression.CompressionLevel]::Optimal)|Out-Null}}" ^
 "} finally {$zip.Dispose()};" ^
 "$check=[System.IO.Compression.ZipFile]::OpenRead($env:RELEASE_ARCHIVE_TEMP); try {$names=@($check.Entries|ForEach-Object {$_.FullName}); foreach($required in @([IO.Path]::GetFileName($env:APP_OUTPUT),[IO.Path]::GetFileName($env:HASH_REPORT),[IO.Path]::GetFileName($env:MANIFEST_FILE),[IO.Path]::GetFileName($env:SUMMARY_FILE))){if($names -notcontains $required){throw ('Release archive is missing '+$required)}}; $entry=$check.GetEntry([IO.Path]::GetFileName($env:APP_OUTPUT)); $stream=$entry.Open(); $sha=[Security.Cryptography.SHA256]::Create(); try {$archiveHash=([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-',''); $sourceHash=(Get-FileHash -LiteralPath $env:APP_OUTPUT -Algorithm SHA256).Hash; if($archiveHash -ne $sourceHash){throw 'Executable hash in the release archive does not match the published executable.'}} finally {$sha.Dispose(); $stream.Dispose()}} finally {$check.Dispose()};" ^
 "Move-Item -LiteralPath $env:RELEASE_ARCHIVE_TEMP -Destination $env:RELEASE_ARCHIVE -Force;" ^
 "$hash=(Get-FileHash -LiteralPath $env:RELEASE_ARCHIVE -Algorithm SHA256).Hash.ToLower();" ^
 "('{0} *{1}' -f $hash,[IO.Path]::GetFileName($env:RELEASE_ARCHIVE))|Set-Content -LiteralPath ($env:RELEASE_ARCHIVE+'.sha256') -Encoding ASCII"
if errorlevel 1 (
    call :log_error "Release ZIP creation or verification failed."
    if exist "%RELEASE_ARCHIVE_TEMP%" del /q "%RELEASE_ARCHIVE_TEMP%" 1>nul 2>nul
    exit /b 1
)
call :log_ok "Release ZIP created and verified: %RELEASE_ARCHIVE%"
exit /b 0

exit /b 0
