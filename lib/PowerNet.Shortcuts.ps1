$global:powerNetShortcuts = [ordered]@{
    'g'        = 'https://google.com'
    'google'   = 'https://google.com'
    'gh'       = 'https://github.com'
    'github'   = 'https://github.com'
    'y'        = 'https://youtube.com'
    'yt'       = 'https://youtube.com'
    'youtube'  = 'https://youtube.com'
    'w'        = 'https://wikipedia.org'
    'wiki'     = 'https://wikipedia.org'
    'wikipedia'= 'https://wikipedia.org'
    'so'       = 'https://stackoverflow.com'
    'mail'     = 'https://outlook.com'
    'yandex'   = 'https://yandex.ru'
    'ddg'      = 'https://duckduckgo.com'
    'habr'     = 'https://habr.com'
    'npm'      = 'https://npmjs.com'
    'mg'       = 'https://mstoregames.online'
    'chat'     = 'https://chat.mstoregames.online'
    'chess'    = 'https://chess.mstoregames.online'
    'disport'  = 'https://disport.mstoregames.online'
    'support'  = 'https://boosty.to/themgp_gosha244'
    'donate'   = 'https://boosty.to/themgp_gosha244'
    'boosty'   = 'https://boosty.to/themgp_gosha244'
    'coffee'   = 'https://boosty.to/themgp_gosha244'
}

function Resolve-Shortcut {
    param([string]$InputText)

    if ([string]::IsNullOrWhiteSpace($InputText)) { return $null }

    $key = $InputText.Trim().ToLower()

    # User shortcuts from APPDATA
    $userFile = "$env:APPDATA\POWERNET\shortcuts.ps1"
    if (Test-Path $userFile) {
        $userShortcuts = & $userFile
        if ($userShortcuts -and $userShortcuts.Contains($key)) {
            return $userShortcuts[$key]
        }
    }

    # Built-in shortcuts
    if ($global:powerNetShortcuts.Contains($key)) {
        return $global:powerNetShortcuts[$key]
    }

    # Port number -> localhost
    if ($key -match '^\d+$') {
        return "http://localhost:$key"
    }

    return $null
}

function Show-Shortcuts {
    $builtIn = $global:powerNetShortcuts.Keys | Sort-Object | Select-Object -Unique | ForEach-Object { "    $_ -> $($global:powerNetShortcuts[$_])" }
    Write-Color -Text '  Built-in shortcuts:' -Color Yellow
    $builtIn | ForEach-Object { Write-Color -Text $_ -Color Gray }
}
