#requires -Version 5.1
# publish.ps1 - publish POWERNET v3 to npm and crates.io
# Usage: powershell -ExecutionPolicy Bypass -File scripts/publish.ps1 [-DryRun]
param([switch]$DryRun)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

function Write-Step($msg) { Write-Host "  $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "  $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "  $msg" -ForegroundColor Yellow }

Write-Step "Checks: package.json + Cargo.toml"
$pkg = Get-Content (Join-Path $root "package.json") -Raw | ConvertFrom-Json
if ($pkg.name -ne "@mgp-studios/powernet") { throw "package.json name must be @mgp-studios/powernet, got $($pkg.name)" }
if ($pkg.author -ne "MGP STUDIOS BY gosha244") { throw "package.json author must be MGP STUDIOS BY gosha244" }
$cargo = Get-Content (Join-Path $root "powernetd\Cargo.toml") -Raw
if ($cargo -notmatch 'name\s*=\s*"powernet"') { throw "Cargo.toml package name must be powernet" }
if ($cargo -notmatch 'MGP STUDIOS BY gosha244') { throw "Cargo.toml authors must contain MGP STUDIOS BY gosha244" }
Write-Ok "metadata ok - $($pkg.name) v$($pkg.version) / crates powernet v$($pkg.version)"

Write-Step "npm publish (DryRun=$DryRun)"
$null = Get-Command npm -ErrorAction Stop
if ($DryRun) {
    npm pack --dry-run 2>&1 | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "npm pack --dry-run failed ($LASTEXITCODE)" }
    Write-Ok "npm dry-run passed"
} else {
    npm publish --access public 2>&1 | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "npm publish failed ($LASTEXITCODE)" }
    Write-Ok "npm publish done"
}

Write-Step "cargo publish (DryRun=$DryRun)"
try { $null = Get-Command cargo -ErrorAction Stop } catch { Write-Warn "cargo not found - skip crates.io (install rustup)"; return }
if ($DryRun) {
    cargo publish --manifest-path (Join-Path $root "powernetd\Cargo.toml") --dry-run 2>&1 | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "cargo publish --dry-run failed ($LASTEXITCODE)" }
    Write-Ok "cargo dry-run passed"
} else {
    cargo publish --manifest-path (Join-Path $root "powernetd\Cargo.toml") 2>&1 | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "cargo publish failed ($LASTEXITCODE)" }
    Write-Ok "cargo publish done"
}

Write-Ok "All done."
