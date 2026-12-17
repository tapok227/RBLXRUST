# Starts `rojo serve` only if it is not already listening (safe to re-run).
# Run it in the background (Claude Code: run_in_background; Antigravity: background run_command).
# After it starts, press Connect in the Rojo plugin in Studio once.
# (ASCII only: Windows PowerShell 5.1 reads BOM-less files as ANSI.)
param([int]$Port = 34872)

$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$env:PATH = "$env:USERPROFILE\.rokit\bin;" + $env:PATH

$listening = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
if ($listening) {
    Write-Host "[ROJO] already serving on localhost:$Port (pid $($listening[0].OwningProcess))"
    exit 0
}
Write-Host "[ROJO] starting rojo serve on localhost:$Port"
& rojo serve default.project.json --port $Port
