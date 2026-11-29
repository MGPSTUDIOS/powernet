#requires -Version 5.1
# tests/test_wordwall_realism.ps1 - Wordwall realism invariant
# POST /MyResultsAjax/AddHomeworkSubmission only after 18s+ and time 35-50s
# Run: powershell -File tests/test_wordwall_realism.ps1  (exit 0 = PASS)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# invariant: elapsed wall-time >= 18s, submittedTime in [35000,50000]ms
# shortcut: limit human-time 35-50s, upgrade when canvas-drag count metric appears
function Assert-WordwallRealism {
    param(
        [int]$Elapsed,
        [int]$SubmittedTime
    )
    if ($Elapsed -lt 18) { throw "realism: elapsed $Elapsed < 18s too fast, must Reject-all Start wait 12-15s play" }
    if ($SubmittedTime -lt 35000 -or $SubmittedTime -gt 50000) { throw "realism: submittedTime $SubmittedTime not in 35000-50000ms (human 35-50s)" }
}

Set-Alias -Name Assert-Realism -Value Assert-WordwallRealism -Scope Global -ErrorAction SilentlyContinue
function Assert-Realism { param([int]$elapsed,[int]$submittedTime) Assert-WordwallRealism -Elapsed $elapsed -SubmittedTime $submittedTime }

$fail = 0; $pass = 0
function Should-Throw { param([scriptblock]$Block, [string]$Name)
    try { & $Block; Write-Host "FAIL $Name - expected throw but passed" -ForegroundColor Red; $script:fail++ }
    catch { Write-Host "PASS $Name - threw: $($_.Exception.Message)" -ForegroundColor Green; $script:pass++ }
}
function Should-NotThrow { param([scriptblock]$Block, [string]$Name)
    try { & $Block; Write-Host "PASS $Name" -ForegroundColor Green; $script:pass++ }
    catch { Write-Host "FAIL $Name - unexpected throw: $($_.Exception.Message)" -ForegroundColor Red; $script:fail++ }
}

Should-Throw { Assert-Realism -elapsed 8 -submittedTime 8200 } "spec: elapsed 8s time 8200ms -> throw"
Should-Throw { Assert-WordwallRealism -Elapsed 20 -SubmittedTime 20000 } "elapsed 20s but time 20s -> throw"
Should-Throw { Assert-WordwallRealism -Elapsed 40 -SubmittedTime 60000 } "elapsed 40s but time 60000ms -> throw"
Should-Throw { Assert-WordwallRealism -Elapsed 12 -SubmittedTime 40000 } "elapsed 12s (<18) time 40s -> throw"
Should-NotThrow { Assert-WordwallRealism -Elapsed 25 -SubmittedTime 42000 } "elapsed 25s time 42000ms -> pass"
Should-NotThrow { Assert-WordwallRealism -Elapsed 18 -SubmittedTime 35000 } "elapsed 18s time 35000ms boundary -> pass"
Should-NotThrow { Assert-WordwallRealism -Elapsed 45 -SubmittedTime 50000 } "elapsed 45s time 50000ms boundary -> pass"

Write-Host ""
Write-Host "$pass passed, $fail failed" -ForegroundColor $(if($fail -eq 0){'Green'}else{'Red'})
if ($fail -gt 0) { exit 1 } else { exit 0 }
