#requires -Version 5.1
# Task 2 shim parity test (no Pester, ponytail minimal)
# Run: powershell -File .studio/tasks/1-browser/ui/tests/test_cli_parity.ps1

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$probe = $here
while ($probe -and -not (Test-Path (Join-Path $probe 'POWERNET.ps1'))) {
    $parent = Split-Path -Parent $probe
    if (-not $parent -or $parent -eq $probe) { break }
    $probe = $parent
}
if (-not (Test-Path (Join-Path $probe 'POWERNET.ps1'))) { throw "POWERNET.ps1 not found from $here" }
$repoRoot = $probe
$pwsh = (Resolve-Path (Join-Path $repoRoot 'POWERNET.ps1')).Path

$script:failed = 0
$script:passed = 0

function Assert-Contains {
    param([string]$Output, [string]$Needle, [string]$Name)
    if ($Output -like "*$Needle*") {
        Write-Host "  PASS $Name" -ForegroundColor Green
        $script:passed++
    } else {
        Write-Host "  FAIL $Name - expected '*$Needle*', got: $Output" -ForegroundColor Red
        $script:failed++
    }
}
function Invoke-PowerNet {
    param([string[]]$PArgs)
    $exe = Join-Path $PSHome 'powershell.exe'
    if (-not (Test-Path $exe)) { $exe = 'powershell' }
    # Use ProcessStartInfo to avoid quoting issues with space in path
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $argList = @('-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$pwsh`"") + $PArgs
    $psi.Arguments = ($argList -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $stdout = $p.StandardOutput.ReadToEnd()
    $stderr = $p.StandardError.ReadToEnd()
    $p.WaitForExit(15000) | Out-Null
    if (-not $p.HasExited) { try { $p.Kill() } catch {} }
    $out = ($stdout + "`n" + $stderr).Trim()
    return $out
}

Write-Host '== test_cli_parity (Task 2 shim) ==' -ForegroundColor Cyan

# 1) open without --url must return ok:false (global --no-start before --action)
$o1 = Invoke-PowerNet @('--no-start','--action','open')
Assert-Contains -Output $o1 -Needle 'ok' -Name 'open without url returns json'
Assert-Contains -Output $o1 -Needle 'false' -Name 'open without url ok:false'

# 2) js without --script -> ok:false
$o2 = Invoke-PowerNet @('--no-start','--action','js')
Assert-Contains -Output $o2 -Needle 'ok' -Name 'js without script returns json'
Assert-Contains -Output $o2 -Needle 'false' -Name 'js without script ok:false'

# 3) unknown action -> ok:false (either Unknown action or Browser not running is ok, shim must not crash)
$o3 = Invoke-PowerNet @('--no-start','--action','nope')
if ($o3 -like '*Unknown action*' -or $o3 -like '*Browser is not running*') {
    Write-Host '  PASS unknown action returns ok:false' -ForegroundColor Green; $script:passed++
} else {
    Write-Host "  FAIL unknown action - got: $o3" -ForegroundColor Red; $script:failed++
}

# 4) open with url but --no-start must still return json (daemon off, fallback throws Browser not running)
$o4 = Invoke-PowerNet @('--no-start','--session','wordwall','--action','open','--url','about:blank')
Assert-Contains -Output $o4 -Needle 'ok' -Name 'open about:blank with --no-start returns json'
Assert-Contains -Output $o4 -Needle 'false' -Name 'open about:blank ok:false when browser not running'

# 5) static check shim code present
$src = Get-Content -LiteralPath $pwsh -Raw
if ($src -match 'Test-PowerNetDaemonAvailable' -and $src -match 'Invoke-PowerNetDaemonProxy' -and $src -match '127\.0\.0\.1:9280') {
    Write-Host '  PASS shim code present in POWERNET.ps1' -ForegroundColor Green; $script:passed++
} else {
    Write-Host '  FAIL shim code missing in POWERNET.ps1' -ForegroundColor Red; $script:failed++
}
if ($src -match '\$Action -in @\(''open'',''screenshot'',''js''\)') {
    Write-Host '  PASS shim proxies open/screenshot/js' -ForegroundColor Green; $script:passed++
} else {
    Write-Host '  FAIL shim proxy list wrong' -ForegroundColor Red; $script:failed++
}

# 6) --session parity: session port resolution (Get-PowerNetSessionPort) still works with shim
$o6 = Invoke-PowerNet @('--no-start','--session','wordwall','--action','js','--script','1+1')
Assert-Contains -Output $o6 -Needle 'ok' -Name 'session wordwall js returns json'

Write-Host ''
Write-Host "Results: $script:passed passed, $script:failed failed" -ForegroundColor $(if ($script:failed -eq 0){'Green'}else{'Red'})
if ($script:failed -gt 0) { exit 1 }
exit 0
