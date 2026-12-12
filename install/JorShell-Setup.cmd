@echo off
rem Installs JorShell for the current user: double-click this file.
rem Finds PowerShell 7.4 or newer (offers to install or update it with winget), then downloads
rem Install-JorShell.ps1 of the newest release and runs it; that script checks the signature of
rem the release. Without arguments JorShell starts in its own window afterwards. Extra arguments
rem go to Install-JorShell.ps1 instead, for example: JorShell-Setup.cmd -InstallPath D:\JorShell
rem Keep this file ASCII: the release writes it as ASCII.
setlocal
title JorShell installeren
set "REPO=__JORSHELL_REPOSITORY__"
set "ARGS=%*"

call :findpwsh
if defined PWSH goto install

echo.
echo   JorShell installeren
echo   --------------------------------------------------------
if defined OLDPWSH goto oldpwsh
echo   JorShell heeft PowerShell 7 nodig en dat staat nog niet op deze computer.
goto offerwinget
:oldpwsh
echo   JorShell heeft PowerShell 7.4 of nieuwer nodig. Op deze computer staat een oudere versie.

:offerwinget
where winget >nul 2>nul
if errorlevel 1 goto nowinget
echo.
choice /c JN /m "PowerShell 7 nu installeren of bijwerken met winget (Windows vraagt mogelijk om toestemming)"
if errorlevel 2 goto cancelled
winget install --id Microsoft.PowerShell --exact --source winget
call :findpwsh
if defined PWSH goto install
echo.
echo   PowerShell 7.4 is niet gevonden na de installatie. Start dit bestand opnieuw.
goto failed

:nowinget
echo   Installeer PowerShell 7 via https://aka.ms/powershell en start dit bestand daarna opnieuw.
goto failed

:install
"%PWSH%" -NoProfile -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; $file = Join-Path ([IO.Path]::GetTempPath()) ('Install-JorShell-' + [guid]::NewGuid().ToString('n') + '.ps1'); try { Invoke-WebRequest -Uri 'https://github.com/%REPO%/releases/latest/download/Install-JorShell.ps1' -OutFile $file } catch { Write-Host ''; Write-Host '  Het installatiescript kon niet worden gedownload. Controleer de internetverbinding.' -ForegroundColor Red; Write-Host ('  ' + $_.Exception.Message); exit 1 }; try { & $file %ARGS% } finally { Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue }"
if errorlevel 1 goto failed
if defined ARGS goto done
if not exist "%LOCALAPPDATA%\JorShell\JorShell.ps1" goto done
rem Started like the Start menu shortcut: no console window, only the JorShell window.
start "" /min "%SystemRoot%\System32\conhost.exe" "%PWSH%" -NoProfile -NonInteractive -WindowStyle Hidden -File "%LOCALAPPDATA%\JorShell\JorShell.ps1" -Hidden
echo   JorShell wordt gestart. Dit venster sluit vanzelf.
timeout /t 5 /nobreak >nul 2>nul
:done
endlocal
exit /b 0

:cancelled
echo   Geannuleerd. Er is niets geinstalleerd.
:failed
echo.
pause
endlocal
exit /b 1

rem Sets PWSH to PowerShell 7.4 or newer, or OLDPWSH when only an older PowerShell 7 is found.
:findpwsh
set "PWSH="
set "OLDPWSH="
set "CANDIDATE="
for %%P in (pwsh.exe) do set "CANDIDATE=%%~$PATH:P"
if not defined CANDIDATE if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "CANDIDATE=%ProgramFiles%\PowerShell\7\pwsh.exe"
if not defined CANDIDATE exit /b 0
"%CANDIDATE%" -NoProfile -NonInteractive -Command "exit [int]($PSVersionTable.PSVersion -lt [version]'7.4')"
if errorlevel 1 (set "OLDPWSH=%CANDIDATE%") else (set "PWSH=%CANDIDATE%")
exit /b 0
