[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$script:ScreenshotsDir = $null
$script:ScreenshotsTTLHours = 1
$script:VisionMode = 3

function Initialize-Screenshots {
    if (-not $script:ScreenshotsDir) {
        $base = if ($PSScriptRoot) { Split-Path -Parent $PSScriptRoot } else { 'C:\Users\GeGubarenkov\Desktop\POWERSHELL NET' }
        $script:ScreenshotsDir = Join-Path $base 'screenshots'
    }
    if (-not (Test-Path $script:ScreenshotsDir)) {
        New-Item -ItemType Directory -Path $script:ScreenshotsDir -Force | Out-Null
    }
    Remove-OldScreenshots
}

function Save-PowerNetScreenshot {
    param(
        [string]$Action = 'auto',
        [switch]$ReturnBase64
    )
    Initialize-Screenshots

    $ts = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
    $filename = "vision_${Action}_${ts}.jpg"
    $path = Join-Path $script:ScreenshotsDir $filename

    try {
        $r = Send-CdpCommand -Method 'Page.captureScreenshot' -Params @{format='jpeg';quality=40;clip=@{x=0;y=0;width=800;height=600;scale=1}} -TimeoutSec 15
        if ($r -and $r.result -and $r.result.data) {
            $bytes = [System.Convert]::FromBase64String($r.result.data)
            [System.IO.File]::WriteAllBytes($path, $bytes)
        } else { return $null }
    } catch {
        Write-Debug "Screenshot failed: $_"
        return $null
    }
    # This is slower but avoids CDP message fragmentation issues
    $edge = Find-BrowserExecutable
    $profileDir = Join-Path $env:TEMP ("pnet_ss_" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $profileDir -Force -ErrorAction SilentlyContinue | Out-Null

    $argsList = @(
        '--headless=new', '--disable-gpu', '--no-sandbox', '--hide-scrollbars',
        "--user-data-dir=$profileDir", "--window-size=1280,800",
        "--screenshot=$path", "--virtual-time-budget=2000", $url
    )

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $edge
    $psi.Arguments = ($argsList | ForEach-Object { if ($_ -match '\s') { '"{0}"' -f $_ } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
        if (-not $proc.WaitForExit(15000)) {
            Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        }
    } catch { return $null }
    finally {
        Start-Sleep -Milliseconds 200
        try { Remove-Item $profileDir -Recurse -Force -ErrorAction SilentlyContinue } catch {}
    }

    if (-not (Test-Path $path)) { return $null }
    $bytes = [System.IO.File]::ReadAllBytes($path)

    $result = [pscustomobject]@{
        path = $path
        size = $bytes.Length
        action = $Action
        timestamp = $ts
    }

    if ($ReturnBase64) {
        $b64 = [System.Convert]::ToBase64String($bytes)
        $result | Add-Member -MemberType NoteProperty -Name 'base64' -Value "data:image/png;base64,$b64" -Force
    }

    return $result
}

function Add-PowerNetScreenshotToResult {
    param([object]$Result, [string]$Action = 'auto')
    if ($script:VisionMode -ne 3) { return $Result }
    $screenshot = Save-PowerNetScreenshot -Action $Action -ReturnBase64
    if ($screenshot) {
        $Result | Add-Member -MemberType NoteProperty -Name 'screenshot' -Value $screenshot.base64 -Force
        $Result | Add-Member -MemberType NoteProperty -Name 'screenshotPath' -Value $screenshot.path -Force
    }
    return $Result
}

function Remove-OldScreenshots {
    if (-not $script:ScreenshotsDir -or -not (Test-Path $script:ScreenshotsDir)) { return }
    $cutoff = (Get-Date).AddHours(-$script:ScreenshotsTTLHours)
    try {
        Get-ChildItem $script:ScreenshotsDir -Filter 'vision_*.png' -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $cutoff } |
            Remove-Item -Force -ErrorAction SilentlyContinue
    } catch {}
}

function Show-VisionSetup {
    Write-Host ''
    Write-Color -Text ('  ' + (L -Ru 'POWERNET — Режим визуализации' -En 'POWERNET — Vision Mode')) -Color Yellow
    Write-Host ''
    Write-Color -Text ('  [1] ' + (L -Ru 'только текст' -En 'text-only')) -Color Gray
    Write-Color -Text ('      ' + (L -Ru 'ИИ без скриншотов' -En 'AI works with text only')) -Color DarkGray
    Write-Color -Text ('  [2] ' + (L -Ru 'по запросу' -En 'on-demand')) -Color White
    Write-Color -Text ('      ' + (L -Ru 'скриншот по --screen' -En 'screenshot via --screen')) -Color DarkGray
    Write-Color -Text ('  [3] ' + (L -Ru 'постоянно' -En 'always-on')) -Color Magenta
    Write-Color -Text ('      ' + (L -Ru 'скриншот после каждого действия' -En 'screenshot after every action')) -Color DarkGray
    Write-Host ''
    $choice = Read-Host ('  ' + (L -Ru 'Выбери режим (1/2/3)' -En 'Choose mode (1/2/3)'))
    if ($choice -eq '1') { $script:VisionMode = 1 }
    elseif ($choice -eq '2') { $script:VisionMode = 2 }
    elseif ($choice -eq '3') { $script:VisionMode = 3 }
    else { $script:VisionMode = 2 }
    Write-Color -Text ("  " + (L -Ru "Режим" -En "Mode") + " $($script:VisionMode) " + (L -Ru "установлен" -En "set")) -Color Green
    Write-Host ''
}
