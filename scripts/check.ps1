# One-command static check shared by Antigravity and Claude Code:
#   stylua (format src/), selene (lint), luau-lsp types (new errors vs baseline), rojo build,
#   Lune unit tests (tests/*.spec.luau).
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File scripts/check.ps1 [-CheckOnly]
#   -CheckOnly : stylua --check instead of rewriting files.
# Exit code 0 = all green. (ASCII only: Windows PowerShell 5.1 reads BOM-less files as ANSI.)
param([switch]$CheckOnly)

$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$env:PATH = "$env:USERPROFILE\.rokit\bin;" + $env:PATH
$failed = @()

# 1. StyLua
if ($CheckOnly) { $out = & stylua --check src/ 2>&1 } else { $out = & stylua src/ 2>&1 }
if ($LASTEXITCODE -eq 0) {
    Write-Host "[STYLUA] OK"
} else {
    $failed += "stylua"
    Write-Host "[STYLUA] FAIL"
    $out | Select-Object -First 20 | ForEach-Object { Write-Host "  $_" }
}

# 2. Selene (quiet output: one line per diagnostic)
$out = & selene --display-style quiet src/ 2>&1
$code = $LASTEXITCODE
$diag = @($out | Where-Object { $_ -match '\.luau:\d+' })
if ($code -eq 0 -and $diag.Count -eq 0) {
    Write-Host "[SELENE] 0 errors, 0 warnings"
} else {
    if ($code -ne 0) { $failed += "selene" }
    Write-Host ("[SELENE] {0} diagnostics" -f $diag.Count)
    $diag | Select-Object -First 30 | ForEach-Object { Write-Host "  $_" }
    if ($diag.Count -eq 0) { $out | Select-Object -Last 10 | ForEach-Object { Write-Host "  $_" } }
}

# 3. Luau types (luau-lsp, fails only on errors not in types/baseline.json)
$out = & python scripts/type_check.py 2>&1
if ($LASTEXITCODE -ne 0) { $failed += "types" }
$out | Select-Object -First 32 | ForEach-Object { Write-Host "$_" }

# 4. Rojo build into a temp file
$tmp = Join-Path $env:TEMP "MyRobloxGame_check.rbxl"
$out = & rojo build default.project.json -o $tmp 2>&1
if ($LASTEXITCODE -eq 0) {
    Write-Host "[ROJO] OK"
    Remove-Item $tmp -ErrorAction SilentlyContinue
} else {
    $failed += "rojo"
    Write-Host "[ROJO] FAIL"
    $out | Select-Object -Last 15 | ForEach-Object { Write-Host "  $_" }
}

# 5. Unit tests of pure logic (Lune, tests/*.spec.luau)
$out = & lune run tests/run.luau 2>&1
$code = $LASTEXITCODE
$summary = @($out | Where-Object { "$_" -match '^\[TESTS\]' })
if ($code -eq 0 -and $summary.Count -gt 0) {
    Write-Host $summary[-1]
} else {
    $failed += "tests"
    if ($summary.Count -gt 0) { Write-Host $summary[-1] } else { Write-Host "[TESTS] FAIL (runner error)" }
    $out | Where-Object { "$_" -notmatch '^\[TESTS\]' -and "$_" -notmatch '^\s+\S+\s+\d+ cases$' } | Select-Object -First 25 | ForEach-Object { Write-Host "  $_" }
}

if ($failed.Count -gt 0) {
    Write-Host ("[RESULT] FAIL: " + ($failed -join ", "))
    exit 1
}
Write-Host "[RESULT] OK"
exit 0
