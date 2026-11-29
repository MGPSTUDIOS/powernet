$script:VisionShareDir = "$env:APPDATA\POWERNET\share"
$script:VisionDownloadsDir = [Environment]::GetFolderPath('UserProfile') + '\Downloads'

if (-not (Test-Path $script:VisionShareDir)) {
    New-Item -ItemType Directory -Path $script:VisionShareDir -Force | Out-Null
}

function Invoke-PowerNetAnalyze {
    param(
        [string]$Url,
        [string]$File,
        [string]$Prompt = 'Describe what you see in this image in detail. What is it, what colors, what mood, what objects are present? Answer in Russian.'
    )

    $tempFile = $null

    # Download from URL
    if ($Url) {
        $ext = 'jpg'
        if ($Url -match '\.png') { $ext = 'png' }
        elseif ($Url -match '\.webp') { $ext = 'webp' }
        elseif ($Url -match '\.gif') { $ext = 'gif' }
        $tempFile = Join-Path $script:VisionDownloadsDir ("download_" + [Guid]::NewGuid().ToString("N").Substring(0,8) + ".$ext")
        try {
            Invoke-WebRequest -Uri $Url -OutFile $tempFile -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
        } catch {
            return [pscustomobject]@{ ok = $false; error = "Download failed: $($_.Exception.Message)" }
        }
        $File = $tempFile
    }

    # Validate file
    if (-not $File -or -not (Test-Path $File)) {
        return [pscustomobject]@{ ok = $false; error = "No file. Provide --url or --file" }
    }

    $fileInfo = Get-Item $File
    if ($fileInfo.Length -gt 20971520) {
        return [pscustomobject]@{ ok = $false; error = "File too large (>20MB): $($fileInfo.Length) bytes" }
    }

    # Try to find API key
    $apiKey = $null
    $provider = $null

    if ($env:VISION_API_KEY) {
        $apiKey = $env:VISION_API_KEY
        if ($env:VISION_PROVIDER -eq 'openai') { $provider = 'openai' }
        elseif ($env:VISION_PROVIDER -eq 'openrouter') { $provider = 'openrouter' }
        else { $provider = 'anthropic' }
    }
    elseif ($env:ANTHROPIC_API_KEY) { $apiKey = $env:ANTHROPIC_API_KEY; $provider = 'anthropic' }
    elseif ($env:OPENAI_API_KEY) { $apiKey = $env:OPENAI_API_KEY; $provider = 'openai' }
    elseif ($env:OPENROUTER_API_KEY) { $apiKey = $env:OPENROUTER_API_KEY; $provider = 'openrouter' }

    # No API key — just return file info
    if (-not $apiKey) {
        return [pscustomobject]@{
            ok = $true
            path = (Resolve-Path $File).Path
            size = $fileInfo.Length
            warning = "No VISION_API_KEY/ANTHROPIC_API_KEY/OPENAI_API_KEY set. Image saved, set key for auto-analysis."
            analysis = $null
        }
    }

    # Read and encode image
    $bytes = [System.IO.File]::ReadAllBytes($File)
    $base64 = [System.Convert]::ToBase64String($bytes)
    $mediaType = 'image/jpeg'
    if ($File -match '\.png$') { $mediaType = 'image/png' }
    elseif ($File -match '\.webp$') { $mediaType = 'image/webp' }
    elseif ($File -match '\.gif$') { $mediaType = 'image/gif' }

    try {
        if ($provider -eq 'anthropic') {
            # Claude Vision API
            $body = @{
                model = 'claude-3-5-sonnet-20241022'
                max_tokens = 1024
                messages = @(@{
                    role = 'user'
                    content = @(
                        @{ type = 'text'; text = $Prompt }
                        @{ type = 'image'; source = @{ type = 'base64'; media_type = $mediaType; data = $base64 } }
                    )
                })
            } | ConvertTo-Json -Depth 10

            $headers = @{
                'x-api-key' = $apiKey
                'anthropic-version' = '2023-06-01'
                'Content-Type' = 'application/json'
            }

            $resp = Invoke-RestMethod -Uri 'https://api.anthropic.com/v1/messages' -Method Post -Headers $headers -Body $body -UseBasicParsing -TimeoutSec 120
            $analysis = $resp.content[0].text
        }
        elseif ($provider -eq 'openai') {
            # GPT-4 Vision API
            $body = @{
                model = 'gpt-4o'
                max_tokens = 1024
                messages = @(@{
                    role = 'user'
                    content = @(
                        @{ type = 'text'; text = $Prompt }
                        @{ type = 'image_url'; image_url = @{ url = "data:$mediaType;base64,$base64"; detail = 'high' } }
                    )
                })
            } | ConvertTo-Json -Depth 10

            $headers = @{
                'Authorization' = "Bearer $apiKey"
                'Content-Type' = 'application/json'
            }

            $resp = Invoke-RestMethod -Uri 'https://api.openai.com/v1/chat/completions' -Method Post -Headers $headers -Body $body -UseBasicParsing -TimeoutSec 120
            $analysis = $resp.choices[0].message.content
        }
        elseif ($provider -eq 'openrouter') {
            # OpenRouter (supports many models)
            $body = @{
                model = 'anthropic/claude-3.5-sonnet'
                max_tokens = 1024
                messages = @(@{
                    role = 'user'
                    content = @(
                        @{ type = 'text'; text = $Prompt }
                        @{ type = 'image_url'; image_url = @{ url = "data:$mediaType;base64,$base64"; detail = 'high' } }
                    )
                })
            } | ConvertTo-Json -Depth 10

            $headers = @{
                'Authorization' = "Bearer $apiKey"
                'Content-Type' = 'application/json'
            }

            $resp = Invoke-RestMethod -Uri 'https://openrouter.ai/api/v1/chat/completions' -Method Post -Headers $headers -Body $body -UseBasicParsing -TimeoutSec 120
            $analysis = $resp.choices[0].message.content
        }
    }
    catch {
        return [pscustomobject]@{
            ok = $false
            error = "API error: $($_.Exception.Message)"
            path = (Resolve-Path $File).Path
        }
    }

    return [pscustomobject]@{
        ok = $true
        path = (Resolve-Path $File).Path
        size = $fileInfo.Length
        provider = $provider
        model = $body.model
        analysis = $analysis
        prompt = $Prompt
    }
}
