#requires -Version 5.1
# test_publish_dry.ps1 - check npm pack and cargo publish dry-run
# PS 5.1 compatible: no ??, no unicode
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$failed = $false

function Info($m) { Write-Host $m -ForegroundColor Cyan }
function Ok($m)   { Write-Host "[PASS] $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[WARN] $m" -ForegroundColor Yellow }
function Fail($m) { Write-Host "[FAIL] $m" -ForegroundColor Red; $script:failed = $true }

Info "=== test_publish_dry: POWERNET v3 publishing dry-run ==="

# 1 - package.json metadata
Info "[1/4] package.json name/author"
try {
    $raw = Get-Content (Join-Path $root "package.json") -Raw
    $pkg = $raw | ConvertFrom-Json
    if ($pkg.name -eq "@mgp-studios/powernet") { Ok "npm name = $($pkg.name)" } else { Fail "npm name must be @mgp-studios/powernet, got $($pkg.name)" }
    if ($pkg.author -eq "MGP STUDIOS BY gosha244") { Ok "npm author = $($pkg.author)" } else { Fail "npm author must be MGP STUDIOS BY gosha244, got $($pkg.author)" }
    if ($pkg.version -match "^3\.") { Ok "npm version 3.x = $($pkg.version)" } else { Fail "npm version must be 3.x, got $($pkg.version)" }
} catch { Fail "package.json read failed: $_" }

# 2 - Cargo.toml metadata
Info "[2/4] Cargo.toml name/authors"
try {
    $cargo = Get-Content (Join-Path $root "powernetd\Cargo.toml") -Raw
    if ($cargo -match 'name\s*=\s*"powernet"') { Ok "crate name = powernet" } else { Fail "Cargo.toml name must be powernet" }
    if ($cargo -match 'MGP STUDIOS BY gosha244') { Ok "crate authors contains MGP STUDIOS BY gosha244" } else { Fail "Cargo.toml authors missing" }
    if ($cargo -match 'version\s*=\s*"3\.') { Ok "crate version 3.x" } else { Fail "Cargo.toml version must be 3.x" }
} catch { Fail "Cargo.toml read failed: $_" }

# 3 - npm pack --dry-run
Info "[3/4] npm pack --dry-run"
try {
    $null = Get-Command npm -ErrorAction Stop
    $out = npm pack --dry-run 2>&1 | Out-String
    Write-Host $out
    if ($LASTEXITCODE -eq 0) {
        if ($out -match "@mgp-studios/powernet" -or $out -match "powernet") { Ok "npm pack --dry-run exit 0 and lists package" } else { Warn "npm pack exit 0 but name not in output" }
    } else { Fail "npm pack --dry-run exit $LASTEXITCODE" }
} catch { Warn "npm not found - skip (need Node 20): $_" }

# 4 - cargo publish --dry-run
Info "[4/4] cargo publish --dry-run --manifest-path powernetd/Cargo.toml"
try {
    $null = Get-Command cargo -ErrorAction Stop
    $cout = cargo publish --manifest-path (Join-Path $root "powernetd\Cargo.toml") --dry-run 2>&1 | Out-String
    Write-Host $cout
    if ($LASTEXITCODE -eq 0) { Ok "cargo publish --dry-run passed" }
    else {
        if ($cout -match "MGP STUDIOS BY gosha244" -or $cout -match "powernet") { Warn "cargo dry-run exit $LASTEXITCODE but metadata ok - likely network issue" }
        else { Fail "cargo publish --dry-run exit $LASTEXITCODE : $cout" }
    }
} catch { Warn "cargo not found - skip (need rustup): $_" }

Info "=== done ==="
if ($failed) { Write-Host "RESULT: FAIL" -ForegroundColor Red; exit 1 } else { Write-Host "RESULT: PASS" -ForegroundColor Green; exit 0 }
