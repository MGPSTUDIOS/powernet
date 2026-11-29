# PATCH.md — shim POWERNET.ps1 → powernetd

## Где менять
Файл: `POWERNET.ps1` (с версии 3.0.0, 1091 строк). Два врезки, без удаления существующей логики.

## Врезка 1 — хелперы демона (перед `function Ensure-EdgeRunning`, ~line 258)

**Было:**
```powershell
# ─── helper functions ────────────────────────────────────────────────────────
function Ensure-EdgeRunning {
```

**Стало:**
```powershell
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
        try {
            $resp = $_.Exception.Response
            if ($resp) {
                $sr = New-Object System.IO.StreamReader($resp.GetResponseStream())
                $txt = $sr.ReadToEnd(); $sr.Close()
                if ($txt) { return ($txt | ConvertFrom-Json) }
            }
        } catch {}
        return [pscustomobject]@{ ok = $false; error = $_.Exception.Message }
    }
}

# ─── helper functions ────────────────────────────────────────────────────────
function Ensure-EdgeRunning {
```

Зачем: проверка `/status` за 1с — быстрый путь; прокси — один `Invoke-RestMethod` на action, JSON без изменения контракта.

## Врезка 2 — early proxy в Action Mode (~line 275)

**Было:**
```powershell
if ($Action) {
    $script:pnaResult = $null
    $WarningPreference = 'SilentlyContinue'
    try {
        $script:isNativeAction = ($Action -like 'native-*')
```

**Стало:**
```powershell
if ($Action) {
    # Task 2 shim: if powernetd answers /status, proxy open/screenshot/js to it (fast path, no shell/CDP)
    if ($Action -in @('open','screenshot','js') -and (Test-PowerNetDaemonAvailable)) {
        $proxied = Invoke-PowerNetDaemonProxy -ActionName $Action -Params $ActionParams -Session $SessionId
        if ($null -ne $proxied) {
            [Console]::WriteLine(($proxied | ConvertTo-Json -Depth 10 -Compress))
            exit 0
        }
    }
    $script:pnaResult = $null
    $WarningPreference = 'SilentlyContinue'
    try {
        $script:isNativeAction = ($Action -like 'native-*')
```

Зачем: если демон ответил (даже `ok:false`) — выходим сразу, не трогаем Edge/CDP. Если прокси вернул `$null` (напр. `open` без --url) — падаем в существующий `switch` который вернет `Missing --url`.

## Что НЕ меняли
- `lib/PowerNet.Browser.ps1`, `lib/PowerNet.Cdp.ps1` — fallback остается прежним; изменения не нужны для parity.
- Парсер аргументов `--browser`/`--session`/`--port` уже был (lines 69,76,101-104) — shim использует готовый `$SessionId`.
- PS 5.1: нет `??`, `Invoke-WebRequest -UseBasicParsing` обязателен, `ConvertTo-Json -Compress` везде.

## Как откатить
Удалить блок shim + early-proxy — fallback вернется к v2 без изменений.
