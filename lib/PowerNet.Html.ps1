function ConvertTo-AbsoluteUrl {
    param([string]$InputUrl)
    if ([string]::IsNullOrWhiteSpace($InputUrl)) { return $null }
    $u = $InputUrl.Trim()
    if ($u -match '^\d+$') { $u = "http://localhost:$u" }
    if (-not ($u -match '^https?://')) { $u = "https://$u" }
    return $u
}

function Get-HttpStatus {
    param([string]$TargetUrl)
    try {
        $response = Invoke-WebRequest -Uri $TargetUrl -Method HEAD -UseBasicParsing -MaximumRedirection 10 -TimeoutSec 15 -ErrorAction Stop
        return [int]$response.StatusCode
    } catch {
        $statusFromError = 0
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
            $statusFromError = [int]$_.Exception.Response.StatusCode
        }
        if ($statusFromError -ne 0) { return $statusFromError }
        try {
            $response = Invoke-WebRequest -Uri $TargetUrl -Method GET -UseBasicParsing -MaximumRedirection 10 -TimeoutSec 15 -ErrorAction Stop
            return [int]$response.StatusCode
        } catch {
            if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
                return [int]$_.Exception.Response.StatusCode
            }
            return 0
        }
    }
}

function ConvertFrom-HtmlToText {
    param([string]$HtmlContent)

    if ([string]::IsNullOrWhiteSpace($HtmlContent)) { return '' }

    $html = $HtmlContent

    $removeTags = @('script','style','noscript','svg','canvas','template','pre','code')
    foreach ($tag in $removeTags) {
        $html = $html -replace "<$tag[^>]*>[\s\S]*?</$tag>", ' '
    }

    $title = ''
    if ($html -match '<title[^>]*>(.*?)</title>') { $title = ($Matches[1] -replace '\s+',' ').Trim() }

    $links = @()
    $linkMatches = [regex]::Matches($html, '<a[^>]+href\s*=\s*["'']([^"'']+)["''][^>]*>(.*?)</a>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Singleline)
    foreach ($m in $linkMatches) {
        $href = [System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value.Trim())
        $text = [regex]::Replace($m.Groups[2].Value, '<[^>]+>', ' ').Trim()
        $text = [System.Net.WebUtility]::HtmlDecode($text) -replace '\s+',' '
        if (-not [string]::IsNullOrWhiteSpace($href) -and -not $href.StartsWith('#') -and -not $href.StartsWith('javascript:')) {
            $links += [pscustomobject]@{ href = $href; text = $text }
        }
    }

    $html = $html -replace '</(p|div|h[1-6]|li|tr|blockquote|section|article|header|footer|aside|nav|br\s*/?)>', "`n"
    $html = $html -replace '<(p|div|h[1-6]|li|tr|blockquote|section|article|header|footer|aside|nav)[^>]*>', "`n"
    $html = [regex]::Replace($html, '<[^>]+>', ' ')
    $html = [System.Net.WebUtility]::HtmlDecode($html)

    $lines = $html -split "`n" | ForEach-Object {
        ($_ -replace '\s+',' ').Trim()
    } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    $text = ($lines -join "`n`n")

    return [pscustomobject]@{
        Title = $title
        Text  = $text
        Links = $links
    }
}
