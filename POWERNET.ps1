#requires -Version 5.1
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Arguments
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$script:powerNetVersion = '3.0.0'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. "$scriptDir\lib\PowerNet.UI.ps1"
. "$scriptDir\lib\PowerNet.Html.ps1"
. "$scriptDir\lib\PowerNet.Browser.ps1"
. "$scriptDir\lib\PowerNet.Cdp.ps1"
. "$scriptDir\lib\PowerNet.Shortcuts.ps1"
. "$scriptDir\lib\PowerNet.Vision.ps1"
. "$scriptDir\lib\PowerNet.Screenshots.ps1"
. "$scriptDir\lib\PowerNet.Sessions.ps1"

# ─── argument parser ─────────────────────────────────────────────────────────
$Action = $null
$ActionParams = @{}
$Headless = $false
$Port = 9223
$PortExplicit = $false
$SessionId = 'default'
$AllowNative = $false
$HeadedSession = $false
$Timeout = 30
$WaitMs = 2000
$NoStart = $false
$Clean = $false
$BrowserArg = 'auto'
$LangArg = $null
$UrlFromArgs = $null
$Screenshot = $null
$WantText = $false
$WantHtml = $false
$WantJson = $false
$WantStatus = $false
$WantStop = $false
$WantScreen = $false
$WantHelp = $false
$WantVersion = $false
$WantSupport = $false
$VisualUrl = $null

$i = 0
while ($i -lt $Arguments.Count) {
    $a = $Arguments[$i]
    switch -Regex ($a) {
        '^--action$' {
            $i++; $Action = $Arguments[$i]; $i++
            while ($i -lt $Arguments.Count -and $Arguments[$i] -match '^--') {
                $key = $Arguments[$i] -replace '^--', ''; $i++
                $val = $true
                if ($i -lt $Arguments.Count -and $Arguments[$i] -notmatch '^--') { $val = $Arguments[$i]; $i++ }
                $ActionParams[$key] = $val
            }
            continue
        }
        '^--headless$' { $Headless = $true; $i++; continue }
        '^--help$' { $WantHelp = $true; $i++; continue }
        '^--version$' { $WantVersion = $true; $i++; continue }
        '^--(support|donate|boosty|coffee)$' { $WantSupport = $true; $i++; continue }
        '^--status$' { $WantStatus = $true; $i++; continue }
        '^--stop$' { $WantStop = $true; $i++; continue }
        '^--screen$' { $WantScreen = $true; $i++; continue }
        '^--port$' { $Port = [int]$Arguments[++$i]; $PortExplicit = $true; $i++; continue }
        '^--session$' { $SessionId = $Arguments[++$i]; $i++; continue }
        '^--headed$' { $HeadedSession = $true; $i++; continue }
        '^--allow-native$' { $AllowNative = $true; $i++; continue }
        '^--timeout$' { $Timeout = [int]$Arguments[++$i]; $i++; continue }
        '^--wait$' { $WaitMs = [int]$Arguments[++$i]; $i++; continue }
        '^--visual$' { $VisualUrl = $Arguments[++$i]; $i++; continue }
        '^--no-start$' { $NoStart = $true; $i++; continue }
        '^--browser$' { $BrowserArg = $Arguments[++$i]; $i++; continue }
        '^--lang$' { $LangArg = $Arguments[++$i]; $i++; continue }
        '^--clean$' { $Clean = $true; $i++; continue }
        '^--screenshot$' { $Screenshot = $Arguments[++$i]; $i++; continue }
        '^--text$' { $Headless = $true; $WantText = $true; $i++; continue }
        '^--html$' { $Headless = $true; $WantHtml = $true; $i++; continue }
        '^--json$' { $Headless = $true; $WantJson = $true; $i++; continue }
        default {
            if ($a -match '^https?://' -or $a -match '^[\w.-]+\.[a-z]{2,}') { $UrlFromArgs = $a; $i++ }
            elseif ($a -match '^\d+$') { $UrlFromArgs = $a; $i++ }
            elseif ($a -match '^[\w-]+$') { $UrlFromArgs = $a; $i++ }  # shortcut (mg, g, gh, etc.)
            else { $i++ }
        }
    }
}

# ─── Apply browser and language preferences ──────────────────────────────────
if ($BrowserArg -in @('edge', 'chrome', 'auto')) {
    $script:PreferredBrowser = $BrowserArg
}
if ($LangArg -in @('ru', 'en')) {
    $script:Language = $LangArg
}

# ─── Resolve session -> port (parallel isolated browsers) ────────────────────
if ($SessionId -ne 'default' -and -not $PortExplicit) {
    $sessPort = Get-PowerNetSessionPort -SessionId $SessionId
    if ($sessPort) { $Port = $sessPort }
}

# ─── top-level commands ──────────────────────────────────────────────────────
if ($WantHelp) { Show-Help; exit 0 }

if ($WantVersion) {
    Write-Color "POWERNET v$script:powerNetVersion" -Color Cyan
    Write-Color "  Headless & GUI browser for AI agents" -Color DarkGray
    Write-Color "  System: Windows $([Environment]::OSVersion.Version.ToString(3)) + PowerShell $($PSVersionTable.PSVersion)" -Color DarkGray
    exit 0
}

if ($WantSupport) {
    Write-Color '  Opening support page...' -Color Magenta
    Start-Process 'https://boosty.to/themgp_gosha244'
    Write-Color "  ✓  Thank you for your support!" -Color Green
    Write-Color "  " -NoNewline
    Write-Color "https://boosty.to/themgp_gosha244" -Color Cyan
    exit 0
}

if ($WantStop) {
    $actionResult = [pscustomobject]@{ ok = $false }
    try { Disconnect-PowerNetCdp } catch {}
    $null = Stop-PowerNetEdge -Kill 2>&1
    Write-Color '  ✓ Browser stopped' -Color Green
    exit 0
}

if ($WantScreen) {
    try {
        if (-not (Test-PowerNetEdgeRunning -Port $Port)) { Start-PowerNetEdge -Port $Port -Clean:$Clean | Out-Null }
        $null = Connect-PowerNetCdp -Port $Port
        Start-Sleep -Milliseconds 500
        $shot = Save-PowerNetScreenshot -Action 'screen' -ReturnBase64
        if ($shot) { Write-Output ($shot | ConvertTo-Json -Depth 5 -Compress) }
        else { Write-Color '  ✗ Screenshot failed' -Color Red }
        Disconnect-PowerNetCdp
    } catch {
        Write-Color "  ✗ $_" -Color Red
        try { Disconnect-PowerNetCdp } catch {}
    }
    exit 0
}

if ($WantStatus) {
    $running = Test-PowerNetEdgeRunning -Port $Port
    if (-not $running) {
        Write-BoxTop -Title 'POWERNET Status' -Width 60
        Write-BoxLine -Text '  Browser:   not running' -Color Red -Width 60
        Write-BoxBottom -Width 60
        exit 0
    }
    try {
        $null = Connect-PowerNetCdp -Port $Port
        $url = Invoke-PowerNetJs -Script 'document.URL' -TimeoutSec 5
        $title = Invoke-PowerNetJs -Script 'document.title' -TimeoutSec 5
        $ck = Send-CdpCommand -Method 'Network.getAllCookies' -TimeoutSec 5
        $cookies = $ck.result.cookies.Count
        Disconnect-PowerNetCdp
    } catch {
        $url = 'Unknown'; $title = 'Unknown'; $cookies = '?'
    }
    Write-BoxTop -Title ' POWERNET Status' -Width 60
    Write-BoxLine -Text ('  Browser:   running on port ' + $Port) -Color Green -Width 60
    Write-BoxLine -Text ('  URL:       ' + $url) -Color White -Width 60
    if ($title) { Write-BoxLine -Text ('  Title:     ' + $title) -Color Gray -Width 60 }
    Write-BoxLine -Text ('  Profile:   ' + $script:PowerNetProfileDir) -Color DarkGray -Width 60
    Write-BoxLine -Text ('  Cookies:   ' + $cookies) -Color White -Width 60
    Write-BoxBottom -Width 60
    exit 0
}

if ($VisualUrl) {
    $result = Invoke-PowerNetAnalyze -Url $VisualUrl
    Write-Output ($result | ConvertTo-Json -Depth 10 -Compress)
    exit 0
}

if ($WantStop) { $Action = 'stop' }

# ─── Headless Mode (v1 compat) ───────────────────────────────────────────────
if ($Headless -and $UrlFromArgs) {
    $Url = ConvertTo-AbsoluteUrl -InputUrl $UrlFromArgs
    if (-not $Url) { Write-Error "No URL"; exit 1 }

    $mode = 'text'
    if ($WantHtml) { $mode = 'html' }
    if ($WantJson) { $mode = 'json' }
    if ($Screenshot) { $mode = 'screenshot'; $ScreenshotPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Screenshot) }

    $edge = Find-BrowserExecutable
    $profileDir = Join-Path $env:TEMP ("powernet_profile_" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $profileDir -Force | Out-Null

    $argsList = New-Object System.Collections.Generic.List[string]
    $argsList.Add('--headless=new')
    $edgeArgs = @(
        '--disable-gpu','--disable-dev-shm-usage','--no-sandbox',
        '--disable-background-networking','--disable-renderer-backgrounding',
        "--user-data-dir=$profileDir",'--window-size=1280,800',
        '--no-first-run','--no-default-browser-check','--disable-sync',
        '--disable-breakpad','--password-store=basic','--use-mock-keychain'
    )
    foreach ($e in $edgeArgs) { $argsList.Add([string]$e) }

    if ($mode -eq 'screenshot') {
        $argsList.Add('--hide-scrollbars'); $argsList.Add("--screenshot=$ScreenshotPath"); $argsList.Add("--virtual-time-budget=$WaitMs"); $argsList.Add($Url)
    } else {
        $argsList.Add('--dump-dom'); $argsList.Add($Url)
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $edge
    $psi.Arguments = ($argsList | ForEach-Object { if ($_ -match '\s') { '"{0}"' -f $_ } else { $_ } }) -join ' '
    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8; $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
        $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
        $stderrTask = $proc.StandardError.ReadToEndAsync()
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $stdoutTask.IsCompleted -and $sw.ElapsedMilliseconds -lt ($Timeout * 1000)) { Start-Sleep -Milliseconds 100 }
        if (-not $stdoutTask.IsCompleted) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 500 }
        $stdout = ''; $stderr = ''
        try { $stdout = $stdoutTask.Result } catch {}
        try { $stderr = $stderrTask.Result } catch {}

        if ($mode -eq 'screenshot') {
            if (Test-Path $ScreenshotPath) { Write-Output "Screenshot saved: $ScreenshotPath"; exit 0 }
            else { Write-Error "Screenshot failed"; exit 1 }
        }
        if ([string]::IsNullOrWhiteSpace($stdout)) { Write-Error "Empty response"; exit 1 }

        if ($mode -eq 'html') { Write-Output $stdout; exit 0 }

        $parsed = ConvertFrom-HtmlToText -HtmlContent $stdout
        if ($mode -eq 'json') {
            $status = Get-HttpStatus -TargetUrl $Url
            $linksArray = @($parsed.Links | ForEach-Object { @{ href = $_.href; text = $_.text } })
            $obj = [ordered]@{ url = $Url; title = $parsed.Title; status = $status; text = $parsed.Text; links = $linksArray }
            Write-Output ($obj | ConvertTo-Json -Depth 5 -Compress)
        } else {
            if ($parsed.Title) { Write-Output "Title: $($parsed.Title)"; Write-Output "URL:   $Url"; Write-Output '----------------------------------------' }
            Write-Output $parsed.Text
        }
    } finally {
        try { Remove-Item $profileDir -Recurse -Force -ErrorAction SilentlyContinue } catch {}
    }
    exit 0
}

# ─── powernetd daemon shim (Task 2: proxy to Rust daemon if available) ─────────
$script:PowerNetDaemonUrl = 'http://127.0.0.1:9280'
function Test-PowerNetDaemonAvailable {
    try {
        $null = Invoke-WebRequest -Uri "$script:PowerNetDaemonUrl/status" -UseBasicParsing -TimeoutSec 1 -ErrorAction Stop
        return $true
    } catch { return $false }
}
function Invoke-PowerNetDaemonProxy {
    param([string]$ActionName, [hashtable]$Params, [string]$Session)
    try {
        switch ($ActionName) {
            'open' {
                $u = $Params['url']; if (-not $u) { return $null }
                $body = @{ session = $Session; url = [string]$u } | ConvertTo-Json -Compress
                return Invoke-RestMethod -Uri "$script:PowerNetDaemonUrl/open" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 10 -ErrorAction Stop
            }
            'screenshot' {
                $body = @{ session = $Session; path = $Params['path']; quality = $Params['quality']; scale = $Params['scale'] } | ConvertTo-Json -Compress
                return Invoke-RestMethod -Uri "$script:PowerNetDaemonUrl/screenshot" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 30 -ErrorAction Stop
            }
            'js' {
                $js = $Params['script']; if (-not $js) { $js = $Params['e'] }; if (-not $js) { return $null }
                $body = @{ session = $Session; script = [string]$js } | ConvertTo-Json -Compress
                return Invoke-RestMethod -Uri "$script:PowerNetDaemonUrl/js" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 15 -ErrorAction Stop
            }
            default { return $null }
        }
    } catch {
        # daemon returned error JSON (501 stub for /js) or unreachable -> propagate ok:false, do not mask as 404
        # shortcut: WS not yet via websocket for /js will be 501 {ok:false, error:"js not yet via websocket"} — upgrade when chromiumoxide added
        try {
            $resp = $_.Exception.Response
            if ($resp) {
                $sr = New-Object System.IO.StreamReader($resp.GetResponseStream())
                $txt = $sr.ReadToEnd(); $sr.Close()
                if ($txt) { return ($txt | ConvertFrom-Json) }
            }
            if ($_.ErrorDetails -and $_.ErrorDetails.Message) {
                $txt2 = $_.ErrorDetails.Message
                if ($txt2) {
                    try { return ($txt2 | ConvertFrom-Json) } catch {}
                    # if not JSON, return error text as ok:false
                    return [pscustomobject]@{ ok = $false; error = $txt2 }
                }
            }
        } catch {}
        return [pscustomobject]@{ ok = $false; error = $_.Exception.Message }
    }
}

# ─── helper functions ────────────────────────────────────────────────────────
function Ensure-EdgeRunning {
    param([switch]$NoStart)
    $isRunning = Test-PowerNetEdgeRunning -Port $Port
    if (-not $isRunning) {
        if ($NoStart) { throw "Browser is not running on port $Port." }
        Write-Color -Text '  Starting browser...' -Color DarkGray
        if ($SessionId -ne 'default') {
            $sess = @(Get-PowerNetSessions) | Where-Object { $_.id -eq $SessionId } | Select-Object -First 1
            $prof = if ($sess) { $sess.profile } else { (Join-Path $env:TEMP ("powernet_sess_" + $SessionId)) }
            $null = Start-PowerNetEdge -Port $Port -Clean:$Clean -ProfileDir $prof -Headless:(!$HeadedSession)
        } else {
            $null = Start-PowerNetEdge -Port $Port -Clean:$Clean
        }
    }
}

# ─── Action Mode ─────────────────────────────────────────────────────────────
if ($Action) {
    # gosha244: never open headed browser in tests — merge --no-start/--session from ActionParams into globals
    if ($ActionParams.ContainsKey('no-start') -and $ActionParams['no-start']) { $NoStart = $true }
    if ($ActionParams.ContainsKey('session') -and $ActionParams['session'] -and $SessionId -eq 'default') { $SessionId = [string]$ActionParams['session'] }
    if ($ActionParams.ContainsKey('port') -and $ActionParams['port']) { try { $Port = [int]$ActionParams['port']; $PortExplicit = $true } catch {} }
    # Task 2 shim: if powernetd answers /status, proxy open/screenshot/js to it (fast path, no shell/CDP)
    if ($Action -in @('open','screenshot','js') -and (Test-PowerNetDaemonAvailable)) {
        $proxied = Invoke-PowerNetDaemonProxy -ActionName $Action -Params $ActionParams -Session $SessionId
        if ($null -ne $proxied) {
            # daemon responded (even with ok:false) -> emit and exit, don't fallback
            [Console]::WriteLine(($proxied | ConvertTo-Json -Depth 10 -Compress))
            exit 0
        }
        # $null = daemon didn't handle (e.g. missing url) -> fall through to local flow for proper error
    }
    $script:pnaResult = $null
    $WarningPreference = 'SilentlyContinue'
    try {
        $script:isNativeAction = ($Action -like 'native-*')
        if ($script:isNativeAction -and -not $AllowNative) {
            $script:pnaResult = [pscustomobject]@{ ok = $false; error = "native-* actions are disabled by default: they move your real mouse and steal focus. Use CDP actions instead (click-coords, type-cdp, press, cdp-scroll, screenshot). Pass --allow-native to force."; action = $Action }
            [Console]::WriteLine(($script:pnaResult | ConvertTo-Json -Depth 5 -Compress))
            exit 0
        }
        if (-not $script:isNativeAction) {
            $script:noCdpActions = @('session-create', 'session-list', 'session-kill', 'session-cookies-list', 'session-cookies-set', 'session-cookies-sync', 'session-stealth')
            if ($script:noCdpActions -notcontains $Action) {
                $null = Ensure-EdgeRunning -NoStart:$NoStart
                $tgtMatch = $ActionParams['target']
                if (-not $tgtMatch) { $tgtMatch = '' }
                $null = Connect-PowerNetCdp -Port $Port -Target $tgtMatch
                Start-Sleep -Milliseconds 300
            }
        }
        switch ($Action) {
            'open'   {
                $oUrl = $ActionParams['url']
                if ($oUrl -is [array]) { $oUrl = $oUrl -join ' ' }
                $oUrl = ([string]$oUrl).Trim().Trim('"').Trim("'")
                if (-not $oUrl) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --url" } }
                else { Send-CdpCommand -Method 'Page.navigate' -Params @{ url = $oUrl } | Out-Null; Start-Sleep -Milliseconds 2000; try { $oTitle = Invoke-PowerNetJs -Script 'document.title' -TimeoutSec 5 } catch { $oTitle = '' }; $script:pnaResult = [pscustomobject]@{ ok = $true; url = $oUrl; title = $oTitle } }
            }
            'click'  {
                $cSelector = $ActionParams['selector']
                if (-not $cSelector) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --selector" } }
                else { $cJs = "(() => { const el = document.querySelector('$cSelector'); if (!el) return { error: 'NOT_FOUND' }; el.click(); return { ok: true, tag: el.tagName, text: (el.textContent||'').trim().substring(0,100) }; })()"; try { $cResult = Invoke-PowerNetJs -Script $cJs -TimeoutSec 10; if ($cResult.error) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $cResult.error } } else { $script:pnaResult = [pscustomobject]@{ ok = $true; tag = $cResult.tag; text = $cResult.text } } } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'type'   {
                $tSel = $ActionParams['selector']; $tText = $ActionParams['text']
                if (-not $tSel) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --selector" } }
                elseif ($null -eq $tText) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --text" } }
                else { $tEsc = $tText -replace "'", "''"; $tJs = "(() => { const el = document.querySelector('$tSel'); if(!el) return {error:'NOT_FOUND'}; el.focus(); el.value='$tEsc'; el.dispatchEvent(new Event('input',{bubbles:true})); el.dispatchEvent(new Event('change',{bubbles:true})); return {ok:true,value:el.value}; })()"; try { $tResult = Invoke-PowerNetJs -Script $tJs -TimeoutSec 10; if ($tResult.error) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "$($tResult.error): $tSel" } } else { $script:pnaResult = [pscustomobject]@{ ok = $true; typedLength = $tText.Length } } } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'dom'    {
                try { $dHtml = Invoke-PowerNetJs -Script 'document.documentElement.outerHTML' -TimeoutSec 10; $dTitle = Invoke-PowerNetJs -Script 'document.title' -TimeoutSec 5; $dUrl = Invoke-PowerNetJs -Script 'document.URL' -TimeoutSec 5; $script:pnaResult = [pscustomobject]@{ ok = $true; html = $dHtml; title = $dTitle; url = $dUrl } } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'text'   {
                try { $tUrl = Invoke-PowerNetJs -Script 'document.URL' -TimeoutSec 5 } catch { $tUrl = '' }
                try { $tTitle = Invoke-PowerNetJs -Script 'document.title' -TimeoutSec 5 } catch { $tTitle = '' }
                try { $tInner = Invoke-PowerNetJs -Script 'document.body.innerText||document.documentElement.textContent' -TimeoutSec 10 } catch { $tInner = '' }
                $script:pnaResult = [pscustomobject]@{ ok = $true; title = $tTitle; url = $tUrl; text = ($tInner -replace '\s+',' ').Trim(); links = @() }
            }
            'wait'   {
                $wTimeout = if ($ActionParams['timeout']) { [int]$ActionParams['timeout'] } else { 30 }
                try { $wReady = Invoke-PowerNetJs -Script "(() => new Promise(r => { if(document.readyState==='complete') r('complete'); else { let h=()=>{if(document.readyState==='complete'){document.removeEventListener('readystatechange',h);r('complete')}}; document.addEventListener('readystatechange',h); setTimeout(()=>r('timeout'),${wTimeout}000) } })()" -TimeoutSec ($wTimeout + 5); $wTitle = (try { Invoke-PowerNetJs -Script 'document.title' -TimeoutSec 5 } catch { '' }); $script:pnaResult = [pscustomobject]@{ ok = $true; readyState = $wReady; title = $wTitle } }
                catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'errors' {
                $evts = Get-CdpEvents; $ers = @(); $cons = @(); $net = @()
                foreach ($e in $evts) {
                    if ($e.method -eq 'Runtime.exceptionThrown') { $ers += @{ type = 'exception'; text = $e.exceptionDetails.text; line = $e.exceptionDetails.lineNumber } }
                    if ($e.method -eq 'Log.entryAdded') { $lvl = $e.entry.level; $txt = $e.entry.text; if ($lvl -in @('error','warning')) { $ers += @{ type = "console_$lvl"; text = $txt } } else { $cons += @{ level = $lvl; text = $txt } } }
                    if ($e.method -eq 'Network.responseReceived') { $net += @{ url = $e.response.url; status = $e.response.status } }
                }
                $script:pnaResult = [pscustomobject]@{ ok = $true; errors = $ers; console = $cons; network = $net }
            }
            'screenshot' {
                $sPath = $ActionParams['path']
                $sQuality = if ($ActionParams['quality']) { [int]$ActionParams['quality'] } else { 25 }
                $sScale = if ($ActionParams['scale']) { [double]$ActionParams['scale'] } else { 0.5 }
                $sMaxImg = if ($ActionParams['max-img']) { [int]$ActionParams['max-img'] } else { 450 }
                $sNoResize = $ActionParams.ContainsKey('fullsize')
                if (-not $sPath) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --path" } }
                else {
                    $sAbs = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($sPath)
                    try {
                        if (-not $sNoResize) {
                            Invoke-PowerNetJs -Script "(function(){var L=450,M='jpeg',Q=0.5;var a=arguments;if(a.length&&a[0])L=a[0];var imgs=document.querySelectorAll('img');var r=[];for(var i=0;i<imgs.length;i++){var b=imgs[i];var w=b.naturalWidth||b.width||0;if(w<=L||w<=400)continue;try{var c=document.createElement('canvas');var nh=Math.round((b.naturalHeight||b.height)*L/w);c.width=L;c.height=nh;c.getContext('2d').drawImage(b,0,0,L,nh);var d=c.toDataURL(M,Q);b.dataset.srSrc=b.src;b.src=d;r.push(L+'x'+nh)}catch(e){b.dataset.srStyle=b.style.maxWidth||'';b.style.maxWidth='300px';b.dataset.srStyleH=b.style.height||'';b.style.height='auto'}}return JSON.stringify({done:r.length,imgs:imgs.length})})($sMaxImg)" -TimeoutSec 8 | Out-Null
                        }
                        try { $vpSize = Invoke-PowerNetJs -Script "(window.innerWidth+','+window.innerHeight)" -TimeoutSec 3 } catch { $vpSize = '1280,800' }
                        $vpArr = $vpSize -split ','
                        $vpW = [int]$vpArr[0]; $vpH = [int]$vpArr[1]
                        if ($vpW -gt 1400) { $vpW = 1280 }
                        if ($vpH -gt 900) { $vpH = 800 }
                        $sResult = Send-CdpCommand -Method 'Page.captureScreenshot' -Params @{ format = 'jpeg'; quality = $sQuality; clip = @{ x = 0; y = 0; width = $vpW; height = $vpH; scale = $sScale } } -TimeoutSec 20
                        if (-not $sNoResize) {
                            Invoke-PowerNetJs -Script "(function(){var imgs=document.querySelectorAll('img[data-sr-src]');for(var i=0;i<imgs.length;i++){imgs[i].src=imgs[i].dataset.srSrc;delete imgs[i].dataset.srSrc}var imgs2=document.querySelectorAll('img[data-sr-style]');for(var i=0;i<imgs2.length;i++){imgs2[i].style.maxWidth=imgs2[i].dataset.srStyle;delete imgs2[i].dataset.srStyle;delete imgs2[i].dataset.srStyleH}})()" -TimeoutSec 5 | Out-Null
                        }
                        $sBytes = [System.Convert]::FromBase64String($sResult.result.data)
                        [System.IO.File]::WriteAllBytes($sAbs, $sBytes)
                        $script:pnaResult = [pscustomobject]@{ ok = $true; path = $sAbs; size = $sBytes.Length }
                    } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
                }
            }
            'js'     {
                $jParams = $ActionParams; $jScript = $jParams['script']; if (-not $jScript) { $jScript = $jParams['e'] }
                if (-not $jScript) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --script" } }
                else {
                    try { $jResult = Invoke-PowerNetJs -Script $jScript -TimeoutSec 15; $jJson = $jResult | ConvertTo-Json -Depth 10 -Compress; $script:pnaResult = [pscustomobject]@{ ok = $true; result = $jResult; resultJson = $jJson } }
                    catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
                }
            }
            'cookies' {
                try { $ckResult = Send-CdpCommand -Method 'Network.getAllCookies' -TimeoutSec 10; $ckCookies = @($ckResult.result.cookies | ForEach-Object { @{ name = $_.name; value = $_.value; domain = $_.domain; path = $_.path; secure = $_.secure; httpOnly = $_.httpOnly } }); $script:pnaResult = [pscustomobject]@{ ok = $true; count = $ckCookies.Count; cookies = $ckCookies } }
                catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'url'    { $u = Invoke-PowerNetJs -Script "document.URL" -TimeoutSec 5; $script:pnaResult = [pscustomobject]@{ ok = $true; url = $u } }
            'title'  { $t = Invoke-PowerNetJs -Script "document.title" -TimeoutSec 5; $script:pnaResult = [pscustomobject]@{ ok = $true; title = $t } }
            'info'   { $u = Invoke-PowerNetJs -Script "document.URL" -TimeoutSec 5; $t = Invoke-PowerNetJs -Script "document.title" -TimeoutSec 5; $r = Invoke-PowerNetJs -Script "document.readyState" -TimeoutSec 5; $script:pnaResult = [pscustomobject]@{ ok = $true; url = $u; title = $t; readyState = $r } }
            'stop'   { try { Disconnect-PowerNetCdp } catch {}; Stop-PowerNetEdge -Kill 2>&1 | Out-Null; $script:pnaResult = [pscustomobject]@{ ok = $true; message = "Browser stopped" } }
            'click-text' {
                $ctText = $ActionParams['text']
                if (-not $ctText) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --text" } }
                else { $ctEsc = $ctText -replace "'", "''"; $ctJs = "(() => { var all = document.querySelectorAll('a, button, [role=button], [role=link], [role=tab], span, div'); for(var i=0; i<all.length; i++){ var t = all[i].innerText ? all[i].innerText.trim() : ''; if(t === '$ctEsc'){ var r = all[i].getBoundingClientRect(); if(r.width > 0 && r.height > 0){ all[i].click(); return {ok:true, tag:all[i].tagName, text:t, x:Math.round(r.x+r.width/2), y:Math.round(r.y+r.height/2)}; } } } return {error:'NOT_FOUND'}; })()"; try { $ctResult = Invoke-PowerNetJs -Script $ctJs -TimeoutSec 10; if ($ctResult.error) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $ctResult.error } } else { $script:pnaResult = [pscustomobject]@{ ok = $true; tag = $ctResult.tag; text = $ctResult.text; x = $ctResult.x; y = $ctResult.y } } } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'type-cdp' {
                $tcText = $ActionParams['text']
                if ($null -eq $tcText -or $tcText -eq '') { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --text" } }
                else { try { Send-CdpCommand -Method 'Input.insertText' -Params @{ text = $tcText } -TimeoutSec 10 | Out-Null; $script:pnaResult = [pscustomobject]@{ ok = $true; typedLength = $tcText.Length } } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'press' {
                $pkKey = $ActionParams['key']
                if (-not $pkKey) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --key (Enter, Tab, Escape, Ctrl+V, etc.)" } }
                else {
                    try {
                        if ($pkKey -eq 'Ctrl+V' -or $pkKey -eq 'ctrl+v') {
                            Send-CdpCommand -Method 'Input.dispatchKeyEvent' -Params @{ type = 'keyDown'; key = 'v'; code = 'KeyV'; windowsVirtualKeyCode = 86; nativeVirtualKeyCode = 86; modifiers = 2 } -TimeoutSec 5 | Out-Null
                            Send-CdpCommand -Method 'Input.dispatchKeyEvent' -Params @{ type = 'keyUp'; key = 'v'; code = 'KeyV'; windowsVirtualKeyCode = 86; nativeVirtualKeyCode = 86; modifiers = 2 } -TimeoutSec 5 | Out-Null
                            $script:pnaResult = [pscustomobject]@{ ok = $true; key = 'Ctrl+V' }
                        }
                        elseif ($pkKey -eq 'Ctrl+A' -or $pkKey -eq 'ctrl+a') {
                            Send-CdpCommand -Method 'Input.dispatchKeyEvent' -Params @{ type = 'keyDown'; key = 'a'; code = 'KeyA'; windowsVirtualKeyCode = 65; nativeVirtualKeyCode = 65; modifiers = 2 } -TimeoutSec 5 | Out-Null
                            Send-CdpCommand -Method 'Input.dispatchKeyEvent' -Params @{ type = 'keyUp'; key = 'a'; code = 'KeyA'; windowsVirtualKeyCode = 65; nativeVirtualKeyCode = 65; modifiers = 2 } -TimeoutSec 5 | Out-Null
                            $script:pnaResult = [pscustomobject]@{ ok = $true; key = 'Ctrl+A' }
                        }
                        else {
                            # Virtual key via CDP Input.dispatchKeyEvent (does NOT touch real keyboard).
                            $keyMap = @{
                                'Enter' = @{ key = 'Enter'; code = 'Enter'; win = 13 }
                                'Tab' = @{ key = 'Tab'; code = 'Tab'; win = 9 }
                                'Escape' = @{ key = 'Escape'; code = 'Escape'; win = 27 }
                                'Backspace' = @{ key = 'Backspace'; code = 'Backspace'; win = 8 }
                                'Space' = @{ key = ' '; code = 'Space'; win = 32 }
                                'ArrowLeft' = @{ key = 'ArrowLeft'; code = 'ArrowLeft'; win = 37 }
                                'ArrowUp' = @{ key = 'ArrowUp'; code = 'ArrowUp'; win = 38 }
                                'ArrowRight' = @{ key = 'ArrowRight'; code = 'ArrowRight'; win = 39 }
                                'ArrowDown' = @{ key = 'ArrowDown'; code = 'ArrowDown'; win = 40 }
                                'Delete' = @{ key = 'Delete'; code = 'Delete'; win = 46 }
                                'Home' = @{ key = 'Home'; code = 'Home'; win = 36 }
                                'End' = @{ key = 'End'; code = 'End'; win = 35 }
                            }
                            # aliases
                            if ($pkKey -eq 'Left') { $pkKey = 'ArrowLeft' }
                            elseif ($pkKey -eq 'Right') { $pkKey = 'ArrowRight' }
                            elseif ($pkKey -eq 'Up') { $pkKey = 'ArrowUp' }
                            elseif ($pkKey -eq 'Down') { $pkKey = 'ArrowDown' }
                            elseif ($pkKey -eq 'Esc') { $pkKey = 'Escape' }
                            if (-not $keyMap.ContainsKey($pkKey)) {
                                $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Unknown key: $pkKey" }
                            } else {
                                $km = $keyMap[$pkKey]
                                $kd = @{ type = 'keyDown'; key = $km.key; code = $km.code; windowsVirtualKeyCode = $km.win; nativeVirtualKeyCode = $km.win }
                                $ku = @{ type = 'keyUp'; key = $km.key; code = $km.code; windowsVirtualKeyCode = $km.win; nativeVirtualKeyCode = $km.win }
                                Send-CdpCommand -Method 'Input.dispatchKeyEvent' -Params $kd -TimeoutSec 5 | Out-Null
                                Send-CdpCommand -Method 'Input.dispatchKeyEvent' -Params $ku -TimeoutSec 5 | Out-Null
                                $script:pnaResult = [pscustomobject]@{ ok = $true; key = $pkKey; code = $km.win }
                            }
                        }
                    } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
                }
            }
            'click-coords' {
                $ccX = $ActionParams['x']; $ccY = $ActionParams['y']
                if (-not $ccX -or -not $ccY) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --x and --y" } }
                else { try {
                    $ix = [int]$ccX; $iy = [int]$ccY
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $ix; y = $iy } -TimeoutSec 5 | Out-Null
                    Start-Sleep -Milliseconds 300
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mousePressed'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseReleased'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                    $script:pnaResult = [pscustomobject]@{ ok = $true; x = $ix; y = $iy }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'drag' {
                $dX1 = $ActionParams['x1']; if (-not $dX1) { $dX1 = $ActionParams['x'] }
                $dY1 = $ActionParams['y1']; if (-not $dY1) { $dY1 = $ActionParams['y'] }
                $dX2 = $ActionParams['x2']; $dY2 = $ActionParams['y2']
                $dSteps = if ($ActionParams['steps']) { [int]$ActionParams['steps'] } else { 20 }
                $dHold = if ($ActionParams['hold']) { [int]$ActionParams['hold'] } else { 500 }
                $dDelay = if ($ActionParams['delay']) { [int]$ActionParams['delay'] } else { 30 }
                if (-not $dX1 -or -not $dY1 -or -not $dX2 -or -not $dY2) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --x1 --y1 --x2 --y2" } }
                else { try {
                    $ix1 = [int]$dX1; $iy1 = [int]$dY1; $ix2 = [int]$dX2; $iy2 = [int]$dY2
                    if ($dSteps -lt 2) { $dSteps = 2 }
                    if ($dSteps -gt 100) { $dSteps = 100 }
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $ix1; y = $iy1 } -TimeoutSec 5 | Out-Null
                    Start-Sleep -Milliseconds 200
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mousePressed'; x = $ix1; y = $iy1; button = 'left'; buttons = 1; clickCount = 1 } -TimeoutSec 5 | Out-Null
                    Start-Sleep -Milliseconds $dHold
                    for ($di = 1; $di -le $dSteps; $di++) {
                        $mx = [int]($ix1 + ($ix2 - $ix1) * $di / $dSteps)
                        $my = [int]($iy1 + ($iy2 - $iy1) * $di / $dSteps)
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $mx; y = $my; buttons = 1 } -TimeoutSec 5 | Out-Null
                        Start-Sleep -Milliseconds $dDelay
                    }
                    Start-Sleep -Milliseconds 200
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseReleased'; x = $ix2; y = $iy2; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                    $script:pnaResult = [pscustomobject]@{ ok = $true; x1 = $ix1; y1 = $iy1; x2 = $ix2; y2 = $iy2; steps = $dSteps; hold = $dHold }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'hover' {
                $hx = $ActionParams['x']; $hy = $ActionParams['y']
                if (-not $hx -or -not $hy) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --x and --y" } }
                else { try {
                    $ix = [int]$hx; $iy = [int]$hy
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $ix; y = $iy } -TimeoutSec 5 | Out-Null
                    $script:pnaResult = [pscustomobject]@{ ok = $true; x = $ix; y = $iy }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'vmove' {
                # Virtual cursor glide: straight line, fast, no teleport. Visible in viewer screenshots.
                $vx = $ActionParams['x']; $vy = $ActionParams['y']
                $vdur = if ($ActionParams['dur']) { [int]$ActionParams['dur'] } else { 450 }
                if (-not $vx -or -not $vy) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --x and --y" } }
                else { try {
                    $ix = [int]$vx; $iy = [int]$vy
                    $moveJs = '(function(){var X=' + $ix + ',Y=' + $iy + ',D=' + $vdur + ';return new Promise(function(res){var c=document.getElementById("__pnet_cursor");if(!c){c=document.createElement("div");c.id="__pnet_cursor";c.style.cssText="position:fixed;left:0;top:0;width:26px;height:26px;z-index:2147483647;pointer-events:none;";c.innerHTML="<svg width=\"27\" height=\"27\" viewBox=\"0 0 24 24\"><path d=\"M5 3l14 7-6 2-2 6z\" fill=\"#3d7bff\" stroke=\"white\" stroke-width=\"1.5\"/></svg>";if(!document.body){res("NO_BODY");return;}document.body.appendChild(c);}var sx=(window.__pnetCX==null?X:window.__pnetCX);var sy=(window.__pnetCY==null?Y:window.__pnetCY);var t0=performance.now();function fr(t){var k=Math.min(1,(t-t0)/D);var e=k<0.5?2*k*k:1-Math.pow(-2*k+2,2)/2;var cx=sx+(X-sx)*e;var cy=sy+(Y-sy)*e;c.style.transform="translate("+cx+"px,"+cy+"px)";window.__pnetCX=cx;window.__pnetCY=cy;if(k<1){requestAnimationFrame(fr);}else{res("OK");}}requestAnimationFrame(fr);});})()'
                    $moveRes = 'OK'
                    try { $moveRes = Invoke-PowerNetJs -Script $moveJs -TimeoutSec 8 } catch { $moveRes = 'FALLBACK_NO_ANIM' }
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $ix; y = $iy } -TimeoutSec 5 | Out-Null
                    $script:pnaResult = [pscustomobject]@{ ok = $true; x = $ix; y = $iy; moved = $moveRes }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'vclick' {
                # Glide virtual cursor to x,y then CDP click + ripple flash.
                $vcx = $ActionParams['x']; $vcy = $ActionParams['y']
                $vdur = if ($ActionParams['dur']) { [int]$ActionParams['dur'] } else { 450 }
                if (-not $vcx -or -not $vcy) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --x and --y" } }
                else { try {
                    $ix = [int]$vcx; $iy = [int]$vcy
                    $moveJs = '(function(){var X=' + $ix + ',Y=' + $iy + ',D=' + $vdur + ';return new Promise(function(res){var c=document.getElementById("__pnet_cursor");if(!c){c=document.createElement("div");c.id="__pnet_cursor";c.style.cssText="position:fixed;left:0;top:0;width:26px;height:26px;z-index:2147483647;pointer-events:none;";c.innerHTML="<svg width=\"27\" height=\"27\" viewBox=\"0 0 24 24\"><path d=\"M5 3l14 7-6 2-2 6z\" fill=\"#3d7bff\" stroke=\"white\" stroke-width=\"1.5\"/></svg>";if(!document.body){res("NO_BODY");return;}document.body.appendChild(c);}var sx=(window.__pnetCX==null?X:window.__pnetCX);var sy=(window.__pnetCY==null?Y:window.__pnetCY);var t0=performance.now();function fr(t){var k=Math.min(1,(t-t0)/D);var e=k<0.5?2*k*k:1-Math.pow(-2*k+2,2)/2;var cx=sx+(X-sx)*e;var cy=sy+(Y-sy)*e;c.style.transform="translate("+cx+"px,"+cy+"px)";window.__pnetCX=cx;window.__pnetCY=cy;if(k<1){requestAnimationFrame(fr);}else{res("OK");}}requestAnimationFrame(fr);});})()'
                                        try { $null = Invoke-PowerNetJs -Script $moveJs -TimeoutSec 8 } catch { $moveRes = "FALLBACK_NO_ANIM" }
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $ix; y = $iy } -TimeoutSec 5 | Out-Null
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mousePressed'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseReleased'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                    $ripJs = '(function(){var X=' + $ix + ',Y=' + $iy + ';var d=document.createElement("div");d.style.cssText="position:fixed;left:"+(X-14)+"px;top:"+(Y-14)+"px;width:28px;height:28px;border:3px solid #3d7bff;border-radius:50%;z-index:2147483647;pointer-events:none;opacity:0.9;";document.body.appendChild(d);setTimeout(function(){d.remove();},450);return "OK";})()'
                    $null = Invoke-PowerNetJs -Script $ripJs -TimeoutSec 5
                    $script:pnaResult = [pscustomobject]@{ ok = $true; x = $ix; y = $iy; virtual = $true }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'vtype' {
                # Command drives the virtual mouse+keyboard: glide to field, click (focus), type.
                $vsSel = $ActionParams['selector']; $vsText = $ActionParams['text']
                $vdur = if ($ActionParams['dur']) { [int]$ActionParams['dur'] } else { 450 }
                $vsReplace = $ActionParams.ContainsKey('replace')
                if (-not $vsSel -or $null -eq $vsText) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --selector/--text" } }
                else { try {
                    $vsEsc = $vsSel -replace "'", "''"
                    $findJs = "(() => { var el = document.querySelector('$vsEsc'); if(!el) return {error:'NOT_FOUND'}; var r = el.getBoundingClientRect(); return {x: Math.round(r.x+r.width/2), y: Math.round(r.y+r.height/2), tag: el.tagName}; })()"
                    $found = Invoke-PowerNetJs -Script $findJs -TimeoutSec 10
                    if ($found.error) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $found.error } }
                    else {
                        $ix = [int]$found.x; $iy = [int]$found.y
                        $moveJs = '(function(){var X=' + $ix + ',Y=' + $iy + ',D=' + $vdur + ';return new Promise(function(res){var c=document.getElementById("__pnet_cursor");if(!c){c=document.createElement("div");c.id="__pnet_cursor";c.style.cssText="position:fixed;left:0;top:0;width:26px;height:26px;z-index:2147483647;pointer-events:none;";c.innerHTML="<svg width=\"27\" height=\"27\" viewBox=\"0 0 24 24\"><path d=\"M5 3l14 7-6 2-2 6z\" fill=\"#3d7bff\" stroke=\"white\" stroke-width=\"1.5\"/></svg>";if(!document.body){res("NO_BODY");return;}document.body.appendChild(c);}var sx=(window.__pnetCX==null?X:window.__pnetCX);var sy=(window.__pnetCY==null?Y:window.__pnetCY);var t0=performance.now();function fr(t){var k=Math.min(1,(t-t0)/D);var e=k<0.5?2*k*k:1-Math.pow(-2*k+2,2)/2;var cx=sx+(X-sx)*e;var cy=sy+(Y-sy)*e;c.style.transform="translate("+cx+"px,"+cy+"px)";window.__pnetCX=cx;window.__pnetCY=cy;if(k<1){requestAnimationFrame(fr);}else{res("OK");}}requestAnimationFrame(fr);});})()'
                                            try { $null = Invoke-PowerNetJs -Script $moveJs -TimeoutSec 8 } catch { $moveRes = "FALLBACK_NO_ANIM" }
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $ix; y = $iy } -TimeoutSec 5 | Out-Null
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mousePressed'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseReleased'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                        if ($vsReplace) {
                            Send-CdpCommand -Method 'Input.dispatchKeyEvent' -Params @{ type = 'keyDown'; key = 'a'; code = 'KeyA'; windowsVirtualKeyCode = 65; nativeVirtualKeyCode = 65; modifiers = 2 } -TimeoutSec 5 | Out-Null
                            Send-CdpCommand -Method 'Input.dispatchKeyEvent' -Params @{ type = 'keyUp'; key = 'a'; code = 'KeyA'; windowsVirtualKeyCode = 65; nativeVirtualKeyCode = 65; modifiers = 2 } -TimeoutSec 5 | Out-Null
                        }
                        Send-CdpCommand -Method 'Input.insertText' -Params @{ text = $vsText } -TimeoutSec 10 | Out-Null
                        $script:pnaResult = [pscustomobject]@{ ok = $true; selector = $vsSel; x = $ix; y = $iy; typedLength = $vsText.Length; replaced = $vsReplace; virtual = $true }
                    }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'vclick-text' {                # Find element by exact visible text, glide virtual cursor to its live center, click it.
                $vtx = $ActionParams['text']
                $vdur = if ($ActionParams['dur']) { [int]$ActionParams['dur'] } else { 450 }
                if (-not $vtx) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --text" } }
                else { try {
                    $vtEsc = $vtx -replace "'", "''"
                    $findJs = "(() => { var all = document.querySelectorAll('a, button, [role=button], [role=link], [role=tab], span, div'); for(var i=0; i<all.length; i++){ var t = all[i].innerText ? all[i].innerText.trim() : ''; if(t === '$vtEsc'){ var r = all[i].getBoundingClientRect(); if(r.width > 0 && r.height > 0){ return { x: Math.round(r.x+r.width/2), y: Math.round(r.y+r.height/2), tag: all[i].tagName }; } } } return { error: 'NOT_FOUND' }; })()"
                    $found = Invoke-PowerNetJs -Script $findJs -TimeoutSec 10
                    if ($found.error) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $found.error } }
                    else {
                        $ix = [int]$found.x; $iy = [int]$found.y
                        $moveJs = '(function(){var X=' + $ix + ',Y=' + $iy + ',D=' + $vdur + ';return new Promise(function(res){var c=document.getElementById("__pnet_cursor");if(!c){c=document.createElement("div");c.id="__pnet_cursor";c.style.cssText="position:fixed;left:0;top:0;width:26px;height:26px;z-index:2147483647;pointer-events:none;";c.innerHTML="<svg width=\"27\" height=\"27\" viewBox=\"0 0 24 24\"><path d=\"M5 3l14 7-6 2-2 6z\" fill=\"#3d7bff\" stroke=\"white\" stroke-width=\"1.5\"/></svg>";if(!document.body){res("NO_BODY");return;}document.body.appendChild(c);}var sx=(window.__pnetCX==null?X:window.__pnetCX);var sy=(window.__pnetCY==null?Y:window.__pnetCY);var t0=performance.now();function fr(t){var k=Math.min(1,(t-t0)/D);var e=k<0.5?2*k*k:1-Math.pow(-2*k+2,2)/2;var cx=sx+(X-sx)*e;var cy=sy+(Y-sy)*e;c.style.transform="translate("+cx+"px,"+cy+"px)";window.__pnetCX=cx;window.__pnetCY=cy;if(k<1){requestAnimationFrame(fr);}else{res("OK");}}requestAnimationFrame(fr);});})()'
                                            try { $null = Invoke-PowerNetJs -Script $moveJs -TimeoutSec 8 } catch { $moveRes = "FALLBACK_NO_ANIM" }
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $ix; y = $iy } -TimeoutSec 5 | Out-Null
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mousePressed'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseReleased'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                        $ripJs = '(function(){var X=' + $ix + ',Y=' + $iy + ';var d=document.createElement("div");d.style.cssText="position:fixed;left:"+(X-14)+"px;top:"+(Y-14)+"px;width:28px;height:28px;border:3px solid #3d7bff;border-radius:50%;z-index:2147483647;pointer-events:none;opacity:0.9;";document.body.appendChild(d);setTimeout(function(){d.remove();},450);return "OK";})()'
                        $null = Invoke-PowerNetJs -Script $ripJs -TimeoutSec 5
                        $script:pnaResult = [pscustomobject]@{ ok = $true; text = $vtx; tag = $found.tag; x = $ix; y = $iy; virtual = $true }
                    }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'find-btn' {
                $fbLabel = $ActionParams['label']
                if (-not $fbLabel) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --label" } }
                else { $fbEsc = $fbLabel -replace "'", "''"; $fbJs = "(() => { var btns = document.querySelectorAll('button, [role=button], a'); for(var i=0;i<btns.length;i++){var al=btns[i].getAttribute('aria-label')||'';if(al.indexOf('$fbEsc')>=0){var r=btns[i].getBoundingClientRect();return {ok:true,label:al,x:Math.round(r.x+r.width/2),y:Math.round(r.y+r.height/2),w:Math.round(r.width),h:Math.round(r.height)};}} return {error:'NOT_FOUND'}; })()"; try { $fbResult = Invoke-PowerNetJs -Script $fbJs -TimeoutSec 10; if ($fbResult.error) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $fbResult.error } } else { $script:pnaResult = $fbResult } } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'native-shot' {
                $nPath = $ActionParams['path']
                $nQuality = if ($ActionParams['quality']) { [int]$ActionParams['quality'] } else { 70 }
                if (-not $nPath) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --path" } }
                else { try { $script:pnaResult = Save-PowerNetNativeScreenshot -Path $nPath -Quality $nQuality } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'native-click' {
                $nx = $ActionParams['x']; $ny = $ActionParams['y']
                if (-not $nx -or -not $ny) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --x and --y" } }
                else { try { $script:pnaResult = Invoke-PowerNetNativeClick -X ([int]$nx) -Y ([int]$ny) } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'native-type' {
                $ntText = $ActionParams['text']
                if ($null -eq $ntText -or $ntText -eq '') { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --text" } }
                else { try { $script:pnaResult = Invoke-PowerNetNativeType -Text $ntText } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'native-key' {
                $nkKey = $ActionParams['key']
                if (-not $nkKey) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --key" } }
                else { try { $script:pnaResult = Send-PowerNetNativeKey -Key $nkKey } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'native-scroll' {
                $nsClicks = if ($ActionParams['clicks']) { [int]$ActionParams['clicks'] } else { 5 }
                try { $script:pnaResult = Invoke-PowerNetNativeScroll -Clicks $nsClicks } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'native-focus' {
                $nfText = $ActionParams['text']
                $nfSetText = $ActionParams['set']
                if (-not $nfText) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --text" } }
                else { try { $script:pnaResult = Invoke-PowerNetNativeFocus -Text $nfText -SetText $nfSetText } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'cdp-scroll' {
                # Virtual wheel scroll via CDP - never touches the real mouse.
                $sx = if ($ActionParams['x']) { [int]$ActionParams['x'] } else { 640 }
                $sy = if ($ActionParams['y']) { [int]$ActionParams['y'] } else { 400 }
                $dy = if ($ActionParams['deltaY']) { [int]$ActionParams['deltaY'] } else { -600 }
                $dx = if ($ActionParams['deltaX']) { [int]$ActionParams['deltaX'] } else { 0 }
                try {
                    Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseWheel'; x = $sx; y = $sy; deltaX = $dx; deltaY = $dy } -TimeoutSec 15 | Out-Null
                    $script:pnaResult = [pscustomobject]@{ ok = $true; x = $sx; y = $sy; deltaX = $dx; deltaY = $dy }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'cdp-select' {
                $sSel = $ActionParams['selector']; $sVal = $ActionParams['value']
                if (-not $sSel -or $null -eq $sVal) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --selector/--value" } }
                else {
                    $sEsc = ($sVal -replace "'", "\'") -replace '"', '\"'
                    $sJs = "(() => { const el = document.querySelector('$sSel'); if(!el) return {error:'NOT_FOUND'}; el.focus(); el.value='$sEsc'; el.dispatchEvent(new Event('input',{bubbles:true})); el.dispatchEvent(new Event('change',{bubbles:true})); return {ok:true,value:el.value}; })()"
                    try {
                        $sRes = Invoke-PowerNetJs -Script $sJs -TimeoutSec 10
                        if ($sRes.error) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $sRes.error } }
                        else { $script:pnaResult = [pscustomobject]@{ ok = $true; value = $sRes.value } }
                    } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
                }
            }
            'session-create' {
                $sId = $ActionParams['id']; if (-not $sId) { $sId = $ActionParams['session'] }
                $sUrl = $ActionParams['url']; if (-not $sUrl) { $sUrl = 'about:blank' }
                try {
                    $entry = New-PowerNetSession -SessionId $sId -Url $sUrl -Headless:(!$HeadedSession)
                    if (-not (Test-PowerNetEdgeRunning -Port ([int]$entry.port))) {
                        $null = Start-PowerNetEdge -Url $sUrl -Port ([int]$entry.port) -ProfileDir $entry.profile -Headless:(!$HeadedSession)
                    } else {
                        try {
                            $null = Connect-PowerNetCdp -Port ([int]$entry.port)
                            Send-CdpCommand -Method 'Page.navigate' -Params @{ url = $sUrl } | Out-Null
                            Start-Sleep -Milliseconds 1500
                        } catch {} finally { try { Disconnect-PowerNetCdp } catch {} }
                    }
                    $script:pnaResult = [pscustomobject]@{ ok = $true; id = $entry.id; port = $entry.port; profile = $entry.profile; url = $entry.url; headless = $true }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'session-list' {
                try {
                    $list = @(Get-PowerNetSessions)
                    $enriched = @()
                    foreach ($s in $list) {
                        $alive = Test-PowerNetEdgeRunning -Port ([int]$s.port)
                        $enriched += @{ id = $s.id; port = $s.port; url = $s.url; alive = $alive; created = $s.created }
                    }
                    $script:pnaResult = [pscustomobject]@{ ok = $true; count = $enriched.Count; sessions = $enriched }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'session-cookies-list' {
                $sId = $ActionParams['id']; if (-not $sId) { $sId = $ActionParams['session'] }
                if (-not $sId) { $sId = $SessionId }
                try {
                    $port2 = Get-PowerNetSessionPort -SessionId $sId
                    if (-not $port2) { throw "Unknown session '$sId'" }
                    $null = Connect-PowerNetCdp -Port $port2
                    $ck = Send-CdpCommand -Method 'Network.getAllCookies' -TimeoutSec 10
                    $names = @($ck.result.cookies | ForEach-Object { "$($_.name)@$($_.domain)" })
                    $script:pnaResult = [pscustomobject]@{ ok = $true; id = $sId; count = $names.Count; cookies = $names }
                    try { Disconnect-PowerNetCdp } catch {}
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'session-cookies-set' {
                # Import cookies from Netscape cookies.txt (export via browser extension) into a session.
                $sId = $ActionParams['id']; if (-not $sId) { $sId = $ActionParams['session'] }
                if (-not $sId) { $sId = $SessionId }
                $cf = $ActionParams['file']
                if (-not $sId -or -not $cf) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --id/--file (Netscape cookies.txt)" } }
                else {
                    try {
                        if (-not (Test-Path $cf)) { throw "File not found: $cf" }
                        $port2 = Get-PowerNetSessionPort -SessionId $sId
                        if (-not $port2) { throw "Unknown session '$sId'" }
                        $null = Connect-PowerNetCdp -Port $port2
                        $set = 0; $fail = 0
                        foreach ($line in (Get-Content $cf -Encoding UTF8)) {
                            $t = $line.Trim()
                            if (-not $t -or $t.StartsWith('#')) { continue }
                            $p = $t -split "`t"
                            if ($p.Count -lt 7) { $fail++; continue }
                            $dom = $p[0]; if ($dom.StartsWith('.')) { $dom = $dom.Substring(1) }
                            $params = @{ name = $p[5]; value = $p[6]; domain = $dom; path = $p[2]; secure = ($p[3] -eq 'TRUE'); httpOnly = $false }
                            try { $null = Send-CdpCommand -Method 'Network.setCookie' -Params $params -TimeoutSec 5; $set++ } catch { $fail++ }
                        }
                        try { Disconnect-PowerNetCdp } catch {}
                        $script:pnaResult = [pscustomobject]@{ ok = $true; id = $sId; set = $set; failed = $fail }
                    } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
                }
            }
            'session-cookies-sync' {
                # Link two browsers as one identity: copy all cookies from --from to --to.
                $sFrom = $ActionParams['from']; $sTo = $ActionParams['to']
                if (-not $sFrom -or -not $sTo) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --from/--to" } }
                else {
                    try {
                        $pFrom = Get-PowerNetSessionPort -SessionId $sFrom
                        $pTo = Get-PowerNetSessionPort -SessionId $sTo
                        if (-not $pFrom) { throw "Unknown session '$sFrom'" }
                        if (-not $pTo) { throw "Unknown session '$sTo'" }
                        $null = Connect-PowerNetCdp -Port $pFrom
                        $ck = Send-CdpCommand -Method 'Network.getAllCookies' -TimeoutSec 10
                        $all = @($ck.result.cookies)
                        try { Disconnect-PowerNetCdp } catch {}
                        $null = Connect-PowerNetCdp -Port $pTo
                        $set = 0; $fail = 0
                        foreach ($c in $all) {
                            $params = @{ name = $c.name; value = $c.value; domain = $c.domain; path = $c.path; secure = [bool]$c.secure; httpOnly = [bool]$c.httpOnly }
                            if ($c.domain -and $c.domain.StartsWith('.')) { $params.domain = $c.domain.Substring(1) }
                            try { $null = Send-CdpCommand -Method 'Network.setCookie' -Params $params -TimeoutSec 5; $set++ } catch { $fail++ }
                        }
                        try { Disconnect-PowerNetCdp } catch {}
                        $script:pnaResult = [pscustomobject]@{ ok = $true; from = $sFrom; to = $sTo; set = $set; failed = $fail }
                    } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
                }
            }
            'dom-links' {
                # List links via CDP DOM domain (bypasses page JS hooks that break querySelectorAll/innerText).
                try {
                    $doc = Send-CdpCommand -Method 'DOM.getDocument' -Params @{ depth = 2 } -TimeoutSec 15
                    $rootId = $doc.result.root.nodeId
                    $found = Send-CdpCommand -Method 'DOM.querySelectorAll' -Params @{ nodeId = $rootId; selector = 'a' } -TimeoutSec 15
                    $items = @()
                    foreach ($nid in $found.result.nodeIds) {
                        try {
                            $oh = Send-CdpCommand -Method 'DOM.getOuterHTML' -Params @{ nodeId = $nid } -TimeoutSec 8
                            $html = [string]$oh.result.outerHTML
                            $href = ''
                            if ($html -match '(?i)href\s*=\s*"([^"]+)"') { $href = $Matches[1] }
                            elseif ($html -match "(?i)href\s*=\s*'([^']+)'") { $href = $Matches[1] }
                            $txt = ($html -replace '<[^>]+>', ' ' -replace '\s+', ' ').Trim()
                            if ($txt.Length -gt 120) { $txt = $txt.Substring(0, 120) }
                            $items += @{ nodeId = $nid; href = $href; text = $txt }
                        } catch {}
                    }
                    $script:pnaResult = [pscustomobject]@{ ok = $true; count = $items.Count; links = $items }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'dom-check' {
                # Click radio/checkbox by its label text via CDP DOM (MUI input+label etc). Glides cursor, clicks.
                $dcText = $ActionParams['text']
                $dcIdx = if ($ActionParams['index']) { [int]$ActionParams['index'] } else { 0 }
                $vdur = if ($ActionParams['dur']) { [int]$ActionParams['dur'] } else { 450 }
                if (-not $dcText) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --text" } }
                else { try {
                    $doc = Send-CdpCommand -Method 'DOM.getDocument' -Params @{ depth = -1 } -TimeoutSec 20
                    $rootId = $doc.result.root.nodeId
                    $matches = @()
                    foreach ($sel in @('label', '[role=radio]', '[role=checkbox]')) {
                        try {
                            $fq = Send-CdpCommand -Method 'DOM.querySelectorAll' -Params @{ nodeId = $rootId; selector = $sel } -TimeoutSec 15
                            foreach ($nid in $fq.result.nodeIds) {
                                try {
                                    $oh = Send-CdpCommand -Method 'DOM.getOuterHTML' -Params @{ nodeId = $nid } -TimeoutSec 8
                                    $html = [string]$oh.result.outerHTML
                                    $txt = ($html -replace '<[^>]+>', ' ' -replace '\s+', ' ').Trim()
                                    if ($txt -eq $dcText -or $txt -like "*$dcText*") { $matches += @{ nodeId = $nid; text = $txt } }
                                } catch {}
                            }
                        } catch {}
                    }
                    if ($matches.Count -eq 0) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "NOT_FOUND label: $dcText" } }
                    elseif ($dcIdx -ge $matches.Count) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Only $($matches.Count) matches for '$dcText'" } }
                    else {
                        $best = $matches[$dcIdx].nodeId
                        try { $null = Send-CdpCommand -Method 'DOM.scrollIntoViewIfNeeded' -Params @{ nodeId = $best } -TimeoutSec 10 } catch {}
                        $bm = Send-CdpCommand -Method 'DOM.getBoxModel' -Params @{ nodeId = $best } -TimeoutSec 10
                        $q = $bm.result.model.content
                        $ix = [int](($q[0] + $q[2] + $q[4] + $q[6]) / 4)
                        $iy = [int](($q[1] + $q[3] + $q[5] + $q[7]) / 4)
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $ix; y = $iy } -TimeoutSec 5 | Out-Null
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mousePressed'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseReleased'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                        $script:pnaResult = [pscustomobject]@{ ok = $true; label = $matches[$dcIdx].text; x = $ix; y = $iy; virtual = $true }
                    }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'dom-click' {
                # Click link/button by visible text via CDP DOM domain (no page JS). Glides virtual cursor, clicks.
                # --index N picks Nth match (default 0). --context STR filters by ancestor text (e.g. test title).
                $dcText = $ActionParams['text']
                $dcCtx = $ActionParams['context']
                $dcIdx = if ($ActionParams['index']) { [int]$ActionParams['index'] } else { 0 }
                $vdur = if ($ActionParams['dur']) { [int]$ActionParams['dur'] } else { 450 }
                if (-not $dcText) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --text" } }
                else { try {
                    $doc = Send-CdpCommand -Method 'DOM.getDocument' -Params @{ depth = -1 } -TimeoutSec 20
                    $rootId = $doc.result.root.nodeId
                    $matches = @()
                    foreach ($sel in @('a', 'button', '[role=button]')) {
                        try {
                            $fq = Send-CdpCommand -Method 'DOM.querySelectorAll' -Params @{ nodeId = $rootId; selector = $sel } -TimeoutSec 15
                            foreach ($nid in $fq.result.nodeIds) {
                                try {
                                    $oh = Send-CdpCommand -Method 'DOM.getOuterHTML' -Params @{ nodeId = $nid } -TimeoutSec 8
                                    $html = [string]$oh.result.outerHTML
                                    $txt = ($html -replace '<[^>]+>', ' ' -replace '\s+', ' ').Trim()
                                    if ($txt -ne $dcText) { continue }
                                    if ($dcCtx) {
                                        $ctxOk = $false
                                        try {
                                            $dn = Send-CdpCommand -Method 'DOM.describeNode' -Params @{ nodeId = $nid } -TimeoutSec 8
                                            $pid = $dn.result.node.parentId
                                            for ($d = 0; $d -lt 4 -and $pid; $d++) {
                                                try {
                                                    $ph = Send-CdpCommand -Method 'DOM.getOuterHTML' -Params @{ nodeId = $pid } -TimeoutSec 8
                                                    $ptxt = [string]$ph.result.outerHTML
                                                    if ($ptxt -like "*$dcCtx*") { $ctxOk = $true; break }
                                                } catch {}
                                                try {
                                                    $pn = Send-CdpCommand -Method 'DOM.describeNode' -Params @{ nodeId = $pid } -TimeoutSec 8
                                                    $pid = $pn.result.node.parentId
                                                } catch { $pid = $null }
                                            }
                                        } catch {}
                                        if (-not $ctxOk) { continue }
                                    }
                                    $matches += $nid
                                } catch {}
                            }
                        } catch {}
                    }
                    if ($matches.Count -eq 0) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "NOT_FOUND: $dcText" } }
                    elseif ($dcIdx -ge $matches.Count) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Only $($matches.Count) matches for '$dcText', index $dcIdx out of range" } }
                    else {
                        $best = $matches[$dcIdx]
                        try { $null = Send-CdpCommand -Method 'DOM.scrollIntoViewIfNeeded' -Params @{ nodeId = $best } -TimeoutSec 10 } catch {}
                        $bm = Send-CdpCommand -Method 'DOM.getBoxModel' -Params @{ nodeId = $best } -TimeoutSec 10
                        $q = $bm.result.model.content
                        $ix = [int](($q[0] + $q[2] + $q[4] + $q[6]) / 4)
                        $iy = [int](($q[1] + $q[3] + $q[5] + $q[7]) / 4)
                        $moveJs = '(function(){var X=' + $ix + ',Y=' + $iy + ',D=' + $vdur + ';return new Promise(function(res){var c=document.getElementById("__pnet_cursor");if(!c){c=document.createElement("div");c.id="__pnet_cursor";c.style.cssText="position:fixed;left:0;top:0;width:26px;height:26px;z-index:2147483647;pointer-events:none;";c.innerHTML="<svg width=\"27\" height=\"27\" viewBox=\"0 0 24 24\"><path d=\"M5 3l14 7-6 2-2 6z\" fill=\"#3d7bff\" stroke=\"white\" stroke-width=\"1.5\"/></svg>";if(!document.body){res("NO_BODY");return;}document.body.appendChild(c);}var sx=(window.__pnetCX==null?X:window.__pnetCX);var sy=(window.__pnetCY==null?Y:window.__pnetCY);var t0=performance.now();function fr(t){var k=Math.min(1,(t-t0)/D);var e=k<0.5?2*k*k:1-Math.pow(-2*k+2,2)/2;var cx=sx+(X-sx)*e;var cy=sy+(Y-sy)*e;c.style.transform="translate("+cx+"px,"+cy+"px)";window.__pnetCX=cx;window.__pnetCY=cy;if(k<1){requestAnimationFrame(fr);}else{res("OK");}}requestAnimationFrame(fr);});})()'
                        try { $null = Invoke-PowerNetJs -Script $moveJs -TimeoutSec 8 } catch { $moveRes = "FALLBACK_NO_ANIM" }
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseMoved'; x = $ix; y = $iy } -TimeoutSec 5 | Out-Null
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mousePressed'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                        Send-CdpCommand -Method 'Input.dispatchMouseEvent' -Params @{ type = 'mouseReleased'; x = $ix; y = $iy; button = 'left'; clickCount = 1 } -TimeoutSec 5 | Out-Null
                        $script:pnaResult = [pscustomobject]@{ ok = $true; text = $dcText; index = $dcIdx; of = $matches.Count; x = $ix; y = $iy; virtual = $true }
                    }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } } }
            }
            'targets' {
                try {
                    $tlist = Get-PowerNetTargets -Port $Port
                    $script:pnaResult = [pscustomobject]@{ ok = $true; count = $tlist.Count; targets = $tlist }
                } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
            }
            'session-stealth' {
                # Hide automation traces in a session browser (Page.addScriptToEvaluateOnNewDocument + headed-like UA).
                $sId = $ActionParams['id']; if (-not $sId) { $sId = $ActionParams['session'] }
                if (-not $sId) { $sId = $SessionId }
                if (-not $sId -or $sId -eq 'default') { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --id/--session" } }
                else {
                    try {
                        $port2 = Get-PowerNetSessionPort -SessionId $sId
                        if (-not $port2) { throw "Unknown session '$sId'" }
                        $tgt2 = $ActionParams['target']
                        if (-not $tgt2) { $tgt2 = '' }
                        $targets2 = @($tgt2)
                        if ($tgt2 -eq 'all') {
                            $targets2 = @(Get-PowerNetTargets -Port $port2 | ForEach-Object { $_.url })
                            if ($targets2.Count -eq 0) { $targets2 = @('') }
                        }
                        $stealth = '(() => { try { Object.defineProperty(navigator, "webdriver", { get: () => undefined }); Object.defineProperty(navigator, "plugins", { get: () => [{}, {}, {}, {}, {}] }); Object.defineProperty(navigator, "languages", { get: () => ["ru-RU", "ru", "en-US", "en"] }); if (!window.chrome) Object.defineProperty(window, "chrome", { get: () => ({ runtime: {} }) }); } catch (e) {} })()'
                        $ua2 = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'
                        foreach ($tt in $targets2) {
                            $mm = if ($tt -eq '' ) { '' } else { $tt.Substring(0, [Math]::Min(40, $tt.Length)) }
                            $null = Connect-PowerNetCdp -Port $port2 -Target $mm
                            $null = Send-CdpCommand -Method 'Page.addScriptToEvaluateOnNewDocument' -Params @{ source = $stealth } -TimeoutSec 10
                            $null = Send-CdpCommand -Method 'Emulation.setUserAgentOverride' -Params @{ userAgent = $ua2; acceptLanguage = 'ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7'; platform = 'Win32' } -TimeoutSec 10
                            # Page probes of the DevTools port must FAIL fast (refused-like).
                            # A hanging probe is treated as "devtools open".
                            try { $null = Send-CdpCommand -Method 'Fetch.disable' -TimeoutSec 10 } catch {}
                            try { $null = Send-CdpCommand -Method 'Network.setBlockedURLs' -Params @{ urls = @('http://127.0.0.1/*', 'http://localhost/*', 'http://127.0.0.1:*/*') } -TimeoutSec 10 } catch {}
                            try { Disconnect-PowerNetCdp } catch {}
                        }
                        $script:pnaResult = [pscustomobject]@{ ok = $true; id = $sId; stealth = $true; targets = $targets2.Count }
                    } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
                }
            }
            'session-kill' {
                $sId = $ActionParams['id']; if (-not $sId) { $sId = $ActionParams['session'] }
                if (-not $sId) { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Missing --id" } }
                else {
                    try {
                        $okKill = Remove-PowerNetSession -SessionId $sId
                        $script:pnaResult = [pscustomobject]@{ ok = $okKill; id = $sId }
                    } catch { $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
                }
            }
            default  { $script:pnaResult = [pscustomobject]@{ ok = $false; error = "Unknown action: $Action" } }
        }
        Disconnect-PowerNetCdp
    } catch {
        $script:pnaResult = [pscustomobject]@{ ok = $false; error = $_.Exception.Message }
        try { Disconnect-PowerNetCdp } catch {}
    }

    if ($script:pnaResult) {
        if ($SessionId -ne 'default' -and $script:pnaResult.ok) {
            Touch-PowerNetSession -SessionId $SessionId
        }
        if (-not $script:isNativeAction -and ($script:noCdpActions -notcontains $Action)) {
            # Screenshots attach only on demand (--vision): viewer already streams, agents don't need the bloat.
            if ($ActionParams.ContainsKey('vision')) {
                $script:pnaResult = Add-PowerNetScreenshotToResult -Result $script:pnaResult -Action $Action
            }
        }
        $jsonResult = $script:pnaResult | ConvertTo-Json -Depth 10 -Compress
        [Console]::WriteLine($jsonResult)
    }
    exit 0
}

# ─── Action Functions ────────────────────────────────────────────────────────
function Invoke-ActionOpen {
    param([hashtable]$Params)
    $url = $Params['url']; if (-not $url) { return [pscustomobject]@{ ok = $false; error = "Missing --url" } }
    Send-CdpCommand -Method 'Page.navigate' -Params @{ url = $url } | Out-Null; Start-Sleep -Milliseconds 2000
    $title = (try { Invoke-PowerNetJs -Script 'document.title' -TimeoutSec 5 } catch { '' })
    return [pscustomobject]@{ ok = $true; url = $url; title = $title }
}

function Invoke-ActionClick {
    param([hashtable]$Params)
    $selector = $Params['selector']
    if (-not $selector) { return [pscustomobject]@{ ok = $false; error = "Missing --selector" } }
    $js = "(() => { const el = document.querySelector('$selector'); if (!el) return { error: 'NOT_FOUND' }; el.click(); return { ok: true, tag: el.tagName, text: (el.textContent||'').trim().substring(0,100) }; })()"
    try { $result = Invoke-PowerNetJs -Script $js -TimeoutSec 10 } catch { return [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
    if ($result.error) { return [pscustomobject]@{ ok = $false; error = $result.error } }
    return [pscustomobject]@{ ok = $true; tag = $result.tag; text = $result.text }
}

function Invoke-ActionType {
    param([hashtable]$Params)
    $selector = $Params['selector']; $text = $Params['text']
    if (-not $selector) { return [pscustomobject]@{ ok = $false; error = "Missing --selector" } }
    if ($null -eq $text) { return [pscustomobject]@{ ok = $false; error = "Missing --text" } }
    $escaped = $text -replace "'", "\'"
    $js = "(() => { const el = document.querySelector('$selector'); if(!el) return {error:'NOT_FOUND'}; el.focus(); el.value='$escaped'; el.dispatchEvent(new Event('input',{bubbles:true})); el.dispatchEvent(new Event('change',{bubbles:true})); return {ok:true,value:el.value}; })()"
    try { $result = Invoke-PowerNetJs -Script $js -TimeoutSec 10 } catch { return [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
    if ($result.error) { return [pscustomobject]@{ ok = $false; error = "$($result.error): $selector" } }
    return [pscustomobject]@{ ok = $true; typedLength = $text.Length }
}

function Invoke-ActionDom {
    try {
        $html = Invoke-PowerNetJs -Script 'document.documentElement.outerHTML' -TimeoutSec 10
        $title = Invoke-PowerNetJs -Script 'document.title' -TimeoutSec 5
        $url = Invoke-PowerNetJs -Script 'document.URL' -TimeoutSec 5
        return [pscustomobject]@{ ok = $true; html = $html; title = $title; url = $url }
    } catch { return [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
}

function Invoke-ActionText {
    param([hashtable]$Params)
    try {
        $html = ''; try { $html = Invoke-PowerNetJs -Script 'document.documentElement.outerHTML' -TimeoutSec 5 } catch {}
        $url = (try { Invoke-PowerNetJs -Script 'document.URL' -TimeoutSec 5 } catch { '' })
        $title = (try { Invoke-PowerNetJs -Script 'document.title' -TimeoutSec 5 } catch { '' })
        if ($html) {
            $parsed = ConvertFrom-HtmlToText -HtmlContent $html
            $links = @($parsed.Links | ForEach-Object { @{ text = $_.text; href = $_.href } })
            return [pscustomobject]@{ ok = $true; title = $parsed.Title; url = $url; text = $parsed.Text; links = $links }
        }
        $inner = Invoke-PowerNetJs -Script 'document.body.innerText||document.documentElement.textContent' -TimeoutSec 10
        return [pscustomobject]@{ ok = $true; title = $title; url = $url; text = ($inner -replace '\s+',' ').Trim(); links = @() }
    } catch { return [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
}

function Invoke-ActionWait {
    param([hashtable]$Params)
    $timeout = if ($Params['timeout']) { [int]$Params['timeout'] } else { 30 }
    try {
        $ready = Invoke-PowerNetJs -Script "(() => new Promise(r => { if(document.readyState==='complete') r('complete'); else { let h=()=>{if(document.readyState==='complete'){document.removeEventListener('readystatechange',h);r('complete')}}; document.addEventListener('readystatechange',h); setTimeout(()=>r('timeout'),${timeout}000) } })()" -TimeoutSec ($timeout + 5)
        return [pscustomobject]@{ ok = $true; readyState = $ready; title = (try { Invoke-PowerNetJs -Script 'document.title' -TimeoutSec 5 } catch { '' }) }
    } catch { return [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
}

function Invoke-ActionErrors {
    $events = Get-CdpEvents; $errors = @(); $consoleMsgs = @(); $network = @()
    foreach ($e in $events) {
        if ($e.method -eq 'Runtime.exceptionThrown') { $errors += @{ type = 'exception'; text = $e.exceptionDetails.text; line = $e.exceptionDetails.lineNumber } }
        if ($e.method -eq 'Log.entryAdded') { $level = $e.entry.level; $text = $e.entry.text; if ($level -in @('error','warning')) { $errors += @{ type = "console_$level"; text = $text } } else { $consoleMsgs += @{ level = $level; text = $text } } }
        if ($e.method -eq 'Network.responseReceived') { $network += @{ url = $e.response.url; status = $e.response.status } }
    }
    return [pscustomobject]@{ ok = $true; errors = $errors; console = $consoleMsgs; network = $network }
}

function Invoke-ActionScreenshot {
    param([hashtable]$Params)
    $path = $Params['path']; if (-not $path) { return [pscustomobject]@{ ok = $false; error = "Missing --path" } }
    $absPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
    try { $r = Send-CdpCommand -Method 'Page.captureScreenshot' -Params @{ format = 'png' } -TimeoutSec 15; $bytes = [System.Convert]::FromBase64String($r.result.data); [System.IO.File]::WriteAllBytes($absPath, $bytes); return [pscustomobject]@{ ok = $true; path = $absPath; size = $bytes.Length } }
    catch { return [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
}

function Invoke-ActionJs {
    param([hashtable]$Params)
    $script = $Params['script']
    if (-not $script) { return [pscustomobject]@{ ok = $false; error = "Missing --script" } }
    try { $result = Invoke-PowerNetJs -Script $script -TimeoutSec 15; $resultJson = $result | ConvertTo-Json -Depth 10 -Compress; return [pscustomobject]@{ ok = $true; result = $result; resultJson = $resultJson } }
    catch { return [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
}

function Invoke-ActionCookies {
    try { $r = Send-CdpCommand -Method 'Network.getAllCookies' -TimeoutSec 10; $cookies = @($r.result.cookies | ForEach-Object { @{ name = $_.name; value = $_.value; domain = $_.domain; path = $_.path; secure = $_.secure; httpOnly = $_.httpOnly } }); return [pscustomobject]@{ ok = $true; count = $cookies.Count; cookies = $cookies } }
    catch { return [pscustomobject]@{ ok = $false; error = $_.Exception.Message } }
}

# ─── GUI Mode (open URL in Edge) ─────────────────────────────────────────────
if ($UrlFromArgs) {
    Initialize-Screenshots
    if (-not $LangArg) { Set-PowerNetLanguage }

    $resolved = Resolve-Shortcut -InputText $UrlFromArgs
    if ($resolved) { $UrlFromArgs = $resolved }

    # If it's a support-related shortcut, redirect
    if ($resolved -and $resolved -match 'boosty') {
        Write-Color '  Opening support page...' -Color Magenta
        Start-Process $resolved
        Write-Color "  ✓" -Color Green
        exit 0
    }

    $Url = ConvertTo-AbsoluteUrl -InputUrl $UrlFromArgs
    Write-Color ("  Opening " + $Url + " ...") -Color Cyan

    try {
        $null = Start-PowerNetEdge -Port $Port -Url $Url -Clean:$Clean
        Write-Color ("  ✓ Browser is running on port " + $Port) -Color Green
        Write-Color "  Use --action for AI control, or run again." -Color DarkGray
    } catch {
        Write-Color "  ✗ Failed: $_" -Color Red
        exit 1
    }
    exit 0
}

# ─── No arguments: show help + mini interactive ────────────────────────────
Initialize-Screenshots
Set-PowerNetLanguage
Show-VisionSetup
Show-Help

Write-Host ''
Write-Color '  powernet> ' -Color Cyan -NoNewline
Write-Color 'enter a shortcut (g, gh, s, q, ...) or URL' -Color DarkGray
Write-Host ''

while ($true) {
    Write-Color '  > ' -Color DarkGray -NoNewline
    $input = Read-Host

    if ([string]::IsNullOrWhiteSpace($input)) { continue }

    $cmd = $input.Trim().ToLower()
    switch ($cmd) {
        'q' { Write-Color '  Bye!' -Color DarkGray; exit 0 }
        'quit' { Write-Color '  Bye!' -Color DarkGray; exit 0 }
        'exit' { Write-Color '  Bye!' -Color DarkGray; exit 0 }
        's' {
            Write-Color '  Opening support page...' -Color Magenta
            Start-Process 'https://boosty.to/themgp_gosha244'
            Write-Color "  ✓" -Color Green
        }
        '?' { Show-Help }
        default {
            $resolved = Resolve-Shortcut -InputText $cmd
            if ($resolved) {
                Write-Color ("  Opening " + $resolved + " ...") -Color Cyan
                try {
                    $null = Start-PowerNetEdge -Port $Port -Url $resolved -Clean:$Clean
                    Write-Color ("  ✓ Browser is running on port " + $Port) -Color Green
                } catch {
                    Write-Color "  ✗ Failed: $_" -Color Red
                }
            } else {
                Write-Color "  Unknown: $cmd. Type ? for help" -Color Yellow
            }
        }
    }
}
