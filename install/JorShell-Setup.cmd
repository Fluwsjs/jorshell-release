@echo off
rem Installs JorShell for the current user: double-click this file.
rem Finds PowerShell 7 (offers to install it with winget), then downloads Install-JorShell.ps1
rem of the newest release and runs it; that script checks the signature of the release.
rem Without arguments JorShell starts in its own window afterwards. Extra arguments go to
rem Install-JorShell.ps1 instead, for example: JorShell-Setup.cmd -InstallPath D:\JorShell
setlocal
title JorShell installeren
set "REPO=__JORSHELL_REPOSITORY__"
set "ARGS=%*"

set "PWSH="
for %%P in (pwsh.exe) do set "PWSH=%%~$PATH:P"
if not defined PWSH if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
if defined PWSH goto install

echo.
echo   JorShell heeft PowerShell 7 nodig en dat staat nog niet op deze computer.
where winget >nul 2>nul
if errorlevel 1 goto nowinget
choice /c JN /m "  PowerShell 7 nu installeren met winget"
if errorlevel 2 goto cancelled
winget install --id Microsoft.PowerShell --exact --source winget
if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
if defined PWSH goto install
echo   PowerShell 7 is niet gevonden na de installatie. Start dit bestand opnieuw.
goto failed

:nowinget
echo   Installeer PowerShell 7 via https://aka.ms/powershell en start dit bestand daarna opnieuw.
goto failed

:install
"%PWSH%" -NoProfile -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; $file = Join-Path ([IO.Path]::GetTempPath()) ('Install-JorShell-' + [guid]::NewGuid().ToString('n') + '.ps1'); Invoke-WebRequest -Uri 'https://github.com/%REPO%/releases/latest/download/Install-JorShell.ps1' -OutFile $file; try { & $file %ARGS% } finally { Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue }"
if errorlevel 1 goto failed
if defined ARGS goto done
rem Started like the Start menu shortcut: no console window, only the JorShell window.
if exist "%LOCALAPPDATA%\JorShell\JorShell.ps1" start "" /min "%SystemRoot%\System32\conhost.exe" "%PWSH%" -NoProfile -NonInteractive -WindowStyle Hidden -File "%LOCALAPPDATA%\JorShell\JorShell.ps1" -Hidden
:done
endlocal
exit /b 0

:cancelled
echo   Geannuleerd.
:failed
echo.
echo   De installatie is niet gelukt. Zie de melding hierboven.
pause
endlocal
exit /b 1
