# PowerNet sessions: parallel isolated browser profiles on different CDP ports.
# Default single-browser port stays 9223 (session 'default').

$script:PowerNetSessionsFile = "$env:APPDATA\POWERNET\sessions.json"
$script:PowerNetSessionBasePort = 9224
$script:PowerNetSessionMaxPort = 9323

function Get-PowerNetSessions {
    if (-not (Test-Path $script:PowerNetSessionsFile)) { return @() }
    try {
        $raw = Get-Content -LiteralPath $script:PowerNetSessionsFile -Raw -Encoding UTF8
        if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
        $data = $raw | ConvertFrom-Json
        if ($data -is [array]) { return $data }
        return @($data)
    } catch { return @() }
}

function Save-PowerNetSessions {
    param([array]$Sessions)
    $dir = Split-Path -Parent $script:PowerNetSessionsFile
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $json = ConvertTo-Json -InputObject @($Sessions) -Depth 5 -Compress
    # atomic write, unique tmp + retry (viewer/MCP may write concurrently)
    $tmp = "$script:PowerNetSessionsFile.$PID.$( [Guid]::NewGuid().ToString('N').Substring(0,8) ).tmp"
    [System.IO.File]::WriteAllText($tmp, $json, [System.Text.Encoding]::UTF8)
    $ok = $false
    for ($r = 0; $r -lt 5 -and -not $ok; $r++) {
        try {
            Move-Item -LiteralPath $tmp -Destination $script:PowerNetSessionsFile -Force -ErrorAction Stop
            $ok = $true
        } catch {
            Start-Sleep -Milliseconds 150
        }
    }
    if (-not $ok) {
        try { Move-Item -LiteralPath $tmp -Destination $script:PowerNetSessionsFile -Force -ErrorAction SilentlyContinue } catch {}
    }
}

function Get-PowerNetSessionPort {
    param([string]$SessionId)
    if ([string]::IsNullOrWhiteSpace($SessionId) -or $SessionId -eq 'default') {
        return 9223
    }
    $sessions = @(Get-PowerNetSessions)
    $found = $sessions | Where-Object { $_.id -eq $SessionId } | Select-Object -First 1
    if ($found) { return [int]$found.port }
    return $null
}

function New-PowerNetSession {
    param(
        [string]$SessionId,
        [string]$Url = 'about:blank',
        [switch]$Headless
    )
    if ([string]::IsNullOrWhiteSpace($SessionId)) {
        $SessionId = ('agent-' + (Get-Date -Format 'HHmmss'))
    }
    $SessionId = $SessionId.Trim()
    if ($SessionId -eq 'default') { throw "Session id 'default' is reserved." }

    $sessions = @(Get-PowerNetSessions)
    $existing = $sessions | Where-Object { $_.id -eq $SessionId } | Select-Object -First 1
    if ($existing) {
        return $existing
    }

    $usedPorts = @($sessions | ForEach-Object { [int]$_.port })
    $port = $script:PowerNetSessionBasePort
    while (($usedPorts -contains $port) -and ($port -le $script:PowerNetSessionMaxPort)) { $port++ }
    if ($port -gt $script:PowerNetSessionMaxPort) { throw "No free session ports." }

    $profileDir = Join-Path $env:TEMP ("powernet_sess_" + $SessionId)
    if (-not (Test-Path $profileDir)) { New-Item -ItemType Directory -Path $profileDir -Force | Out-Null }

    $entry = [pscustomobject]@{
        id = $SessionId
        port = $port
        profile = $profileDir
        url = $Url
        created = (Get-Date -Format 'o')
        touched = (Get-Date -Format 'o')
        headless = [bool]$Headless
    }
    $sessions += $entry
    Save-PowerNetSessions -Sessions $sessions
    return $entry
}

function Touch-PowerNetSession {
    param([string]$SessionId)
    if ([string]::IsNullOrWhiteSpace($SessionId) -or $SessionId -eq 'default') { return }
    try {
        $sessions = @(Get-PowerNetSessions)
        $dirty = $false
        foreach ($s in $sessions) {
            if ($s.id -eq $SessionId) { $s.touched = (Get-Date -Format 'o'); $dirty = $true }
        }
        if ($dirty) { Save-PowerNetSessions -Sessions $sessions }
    } catch {}
}

function Remove-PowerNetSession {    param([string]$SessionId)
    $sessions = @(Get-PowerNetSessions)
    $target = $sessions | Where-Object { $_.id -eq $SessionId } | Select-Object -First 1
    if (-not $target) { return $false }
    try {
        # kill browser on that port
        $port = [int]$target.port
        try {
            $null = Get-CimInstance Win32_Process -Filter "Name='chrome.exe' AND CommandLine LIKE '%$port%'" -ErrorAction SilentlyContinue | ForEach-Object {
                Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
            }
            $null = Get-CimInstance Win32_Process -Filter "Name='msedge.exe' AND CommandLine LIKE '%$port%'" -ErrorAction SilentlyContinue | ForEach-Object {
                Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
            }
        } catch {}
        if ($target.profile -and (Test-Path $target.profile)) {
            Remove-Item $target.profile -Recurse -Force -ErrorAction SilentlyContinue
        }
    } finally {
        $rest = @($sessions | Where-Object { $_.id -ne $SessionId })
        Save-PowerNetSessions -Sessions $rest
    }
    return $true
}
