@echo off
setlocal
set "W11_BOOTSTRAP_DIR=%~dp0"

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$bootstrap = Join-Path $env:W11_BOOTSTRAP_DIR 'bootstrap.ps1'; $quotedBootstrap = [char]34 + $bootstrap + [char]34; Start-Process -FilePath 'powershell.exe' -Verb RunAs -WorkingDirectory $env:W11_BOOTSTRAP_DIR -ArgumentList @('-NoExit','-NoLogo','-NoProfile','-ExecutionPolicy','Bypass','-File',$quotedBootstrap)"

if errorlevel 1 (
  echo Nao foi possivel abrir o PowerShell como Administrador.
  echo Confirme o UAC e tente novamente.
  pause
)

endlocal
