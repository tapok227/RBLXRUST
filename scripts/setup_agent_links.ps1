# Creates a directory junction .claude\skills -> .agent\skills so Claude Code sees
# the same skills as Antigravity. No admin rights needed. Safe to re-run.
# (ASCII only: Windows PowerShell 5.1 reads BOM-less files as ANSI.)
$root = Split-Path -Parent $PSScriptRoot
$target = Join-Path $root ".agent\skills"
$link = Join-Path $root ".claude\skills"

New-Item -ItemType Directory -Force (Join-Path $root ".claude") | Out-Null

if (Test-Path $link) {
    $item = Get-Item $link -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        Write-Host "OK: $link is already a link."
        exit 0
    }
    Write-Error "$link is a regular folder. Move its contents into .agent\skills and delete it manually."
    exit 1
}

cmd /c mklink /J "$link" "$target" | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Error "mklink /J failed"; exit 1 }
Write-Host "Created: $link -> $target"
