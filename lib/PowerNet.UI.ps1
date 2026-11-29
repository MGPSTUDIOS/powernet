$script:uiVersion = '3.0.0'

function Write-Color {
    param([string]$Text, [ConsoleColor]$Color = 'White', [switch]$NoNewline)
    Write-Host -Object $Text -ForegroundColor $Color -NoNewline:$NoNewline
}

function Write-BoxTop {
    param([string]$Title = '', [int]$Width = 60)
    $line = '+' + '-' * ($Width - 2) + '+'
    Write-Color -Text $line -Color DarkGray
    if ($Title) {
        Write-Color -Text ('| ' + $Title.PadRight($Width - 3) + '|') -Color White
        Write-Color -Text $line -Color DarkGray
    }
}

function Write-BoxLine {
    param([string]$Text = '', [ConsoleColor]$Color = 'Gray', [int]$Width = 60)
    $content = $Text
    if ($content.Length -gt ($Width - 5)) { $content = $content.Substring(0, $Width - 8) + '...' }
    $padded = '|  ' + $content.PadRight($Width - 5) + '|'
    Write-Color -Text $padded -Color $Color
}

function Write-BoxBottom {
    param([int]$Width = 60)
    Write-Color -Text ('+' + '-' * ($Width - 2) + '+') -Color DarkGray
}

function Write-Spinner {
    param([int]$DurationMs = 2000, [string]$Message = 'Processing')
    $frames = '|', '/', '-', '\'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $i = 0
    while ($sw.ElapsedMilliseconds -lt $DurationMs) {
        Write-Progress -Activity $Message -Status ($frames[$i % $frames.Length]) -PercentComplete (($sw.ElapsedMilliseconds / $DurationMs) * 100)
        $i++; Start-Sleep -Milliseconds 150
    }
    Write-Progress -Activity $Message -Completed
    Write-Color '  Complete' -Color Green
}

$script:Language = 'ru'

function Set-PowerNetLanguage {
    Write-Host ''
    Write-Color -Text '  Select language / Выберите язык:' -Color Yellow
    Write-Host ''
    Write-Color -Text '  [1] English    — English interface' -Color White
    Write-Color -Text '  [2] Русский    — интерфейс на русском' -Color Cyan
    Write-Host ''
    $choice = Read-Host '  > '
    if ($choice -eq '1') { $script:Language = 'en' }
    else { $script:Language = 'ru' }
    Write-Color -Text ("  Language set to: " + $script:Language) -Color Green
    Write-Host ''
}

function L {
    param([string]$Ru, [string]$En)
    if ($script:Language -eq 'en') { return $En }
    return $Ru
}

function Show-Banner {
    $banner = @'
                     ██████╗  ██████╗ ██╗    ██╗███████╗██████╗ ███╗   ██╗███████╗████████╗
                     ██╔══██╗██╔══██╗██║    ██║██╔════╝██╔══██╗████╗  ██║██╔════╝╚══██╔══╝
                     ██████╔╝██████╔╝██║ █╗ ██║█████╗  ██████╔╝██╔██╗ ██║█████╗     ██║   
                     ██╔═══╝ ██╔══██╗██║███╗██║██╔══╝  ██╔══██╗██║╚██╗██║██╔══╝     ██║   
                     ██║     ██║  ██║╚███╔███╔╝███████╗██║  ██║██║ ╚████║███████╗   ██║   
                     ╚═╝     ╚═╝  ╚═╝ ╚══╝╚══╝ ╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝╚══════╝   ╚═╝   
                                  ██████╗ ██╗   ██╗    ███╗   ███╗ ██████╗ ██████╗ 
                                  ██╔══██╗╚██╗ ██╔╝    ████╗ ████║██╔════╝ ██╔══██╗
                                  ██████╔╝ ╚████╔╝     ██╔████╔██║██║  ███╗██████╔╝
                                  ██╔══██╗  ╚██╔╝      ██║╚██╔╝██║██║   ██║██╔═══╝ 
                                  ██████╔╝   ██║       ██║ ╚═╝ ██║╚██████╔╝██║     
                                  ╚═════╝    ╚═╝       ╚═╝     ╚═╝ ╚═════╝ ╚═╝     
'@
    Write-Color "$banner" -Color Cyan
    $verLine = "  v$script:uiVersion - by MGP"
    Write-Color $verLine -Color DarkGray
    Write-Color "  Headless and GUI browser for AI agents" -Color DarkGray
    Write-Host ''
}

function Show-Help {
    Show-Banner

    $u = $script:Language
    Write-Color -Text ('  ' + (L -Ru 'ИСПОЛЬЗОВАНИЕ' -En 'USAGE')) -Color Yellow
    Write-Host ''
    if ($u -eq 'ru') {
        Write-Color -Text "    powernet [url|shortcut]            Открыть в браузере" -Color White
        Write-Color -Text "    powernet --headless [url]         Текст / JSON" -Color White
        Write-Color -Text "    powernet --action [name]          Управление браузером" -Color White
        Write-Color -Text "    powernet --screen                 Сделать скриншот" -Color White
        Write-Color -Text "    powernet --visual [url]           Скачать картинку" -Color White
        Write-Color -Text "    powernet --status                 Статус браузера" -Color White
        Write-Color -Text "    powernet --stop                   Закрыть браузер" -Color White
        Write-Color -Text "    powernet --support                Поддержать проект" -Color White
        Write-Color -Text "    powernet --version                Версия" -Color White
        Write-Color -Text "    powernet --help                   Справка" -Color White
        Write-Host ''
        Write-Color -Text '  ШОРТКАТЫ' -Color Yellow
        Write-Color -Text '    g / google     -> google.com' -Color DarkGray
        Write-Color -Text '    gh / github    -> github.com' -Color DarkGray
        Write-Color -Text '    y / yt         -> youtube.com' -Color DarkGray
        Write-Color -Text '    mg             -> mstoregames.online' -Color Cyan
        Write-Color -Text '    chat           -> chat.mstoregames.online' -Color Cyan
        Write-Color -Text '    chess          -> chess.mstoregames.online' -Color Cyan
        Write-Color -Text '    disport        -> disport.mstoregames.online' -Color Cyan
        Write-Color -Text '    [port]         -> localhost:port' -Color DarkGray
        Write-Host ''
        Write-Color -Text '  ОПЦИИ' -Color Yellow
        Write-Color -Text '    --browser edge|chrome   Выбор браузера' -Color White
        Write-Color -Text '    --lang ru|en            Язык интерфейса' -Color White
        Write-Color -Text '    --port N      Порт CDP (по умолч: 9223)' -Color White
        Write-Color -Text '    --timeout N   Таймаут (по умолч: 30)' -Color White
        Write-Color -Text '    --clean       Чистый профиль' -Color White
    } else {
        Write-Color -Text "    powernet [url|shortcut]            Open in browser" -Color White
        Write-Color -Text "    powernet --headless [url]        Extract text / JSON" -Color White
        Write-Color -Text "    powernet --action [name]         Control browser" -Color White
        Write-Color -Text "    powernet --screen                Screenshot page" -Color White
        Write-Color -Text "    powernet --visual [url]          Download / analyze image" -Color White
        Write-Color -Text "    powernet --status                Browser status" -Color White
        Write-Color -Text "    powernet --stop                  Close browser" -Color White
        Write-Color -Text "    powernet --support               Support this project" -Color White
        Write-Color -Text "    powernet --version               Show version" -Color White
        Write-Color -Text "    powernet --help                  This help" -Color White
        Write-Host ''
        Write-Color -Text '  SHORTCUTS' -Color Yellow
        Write-Color -Text '    g / google     -> google.com' -Color DarkGray
        Write-Color -Text '    gh / github    -> github.com' -Color DarkGray
        Write-Color -Text '    y / yt         -> youtube.com' -Color DarkGray
        Write-Color -Text '    mg             -> mstoregames.online' -Color Cyan
        Write-Color -Text '    chat           -> chat.mstoregames.online' -Color Cyan
        Write-Color -Text '    chess          -> chess.mstoregames.online' -Color Cyan
        Write-Color -Text '    disport        -> disport.mstoregames.online' -Color Cyan
        Write-Color -Text '    [port]         -> localhost:port' -Color DarkGray
        Write-Host ''
        Write-Color -Text '  OPTIONS' -Color Yellow
        Write-Color -Text '    --browser edge|chrome   Choose browser' -Color White
        Write-Color -Text '    --lang ru|en            Interface language' -Color White
        Write-Color -Text '    --port N      CDP port (default: 9223)' -Color White
        Write-Color -Text '    --timeout N   Action timeout (default: 30)' -Color White
        Write-Color -Text '    --clean       Clean browser profile' -Color White
    }
    Write-Host ''

    Write-Color -Text ('  ' + ('-' * 58)) -Color DarkGray
    Write-Color -Text '    powernet --support  ->  https://boosty.to/themgp_gosha244' -Color Magenta
    if ($u -eq 'ru') {
        Write-Color -Text '    Поддержи проект, отправь донат' -Color White
    } else {
        Write-Color -Text '    Support this project, send a donation' -Color White
    }
    Write-Color -Text ('  ' + ('-' * 58)) -Color DarkGray
    Write-Host ''
}
