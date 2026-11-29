$script:cdpWebSocket = $null
$script:cdpNextId = [long]1
$script:cdpEvents = New-Object System.Collections.ArrayList
$script:cdpEventsLock = New-Object object
$script:cdpConnected = $false
$script:cdpPort = 9223
$script:cdpTarget = ''

function Connect-PowerNetCdp {
    param([int]$Port = 9223, [string]$Target = '')

    Disconnect-PowerNetCdp

    $wsUrl = Get-PowerNetPageWebSocketUrl -Port $Port -Match $Target
    $script:cdpPort = $Port
    $script:cdpTarget = $Target

    $ws = [System.Net.WebSockets.ClientWebSocket]::new()
    $uri = [System.Uri]::new($wsUrl)

    $connectTask = $ws.ConnectAsync($uri, [System.Threading.CancellationToken]::None)
    if (-not $connectTask.Wait(10000)) {
        throw "WebSocket connection timeout to $wsUrl"
    }

    if ($ws.State -ne [System.Net.WebSockets.WebSocketState]::Open) {
        throw "WebSocket state is $($ws.State), expected Open"
    }

    $script:cdpWebSocket = $ws
    $script:cdpNextId = [long]1
    $script:cdpEvents.Clear()
    $script:cdpConnected = $true
    $script:cdpCts = New-Object System.Threading.CancellationTokenSource

    # Enable domains for monitoring (no retry inside Connect to avoid loops)
    Send-CdpCommand -Method 'Runtime.enable' -NoRetry | Out-Null
    Send-CdpCommand -Method 'Console.enable' -NoRetry | Out-Null
    Send-CdpCommand -Method 'Log.enable' -NoRetry | Out-Null
    Send-CdpCommand -Method 'Page.enable' -NoRetry | Out-Null
    try { Send-CdpCommand -Method 'Network.enable' -NoRetry | Out-Null } catch {}

    return [pscustomobject]@{
        Port    = $Port
        WsState = $ws.State
    }
}

function Disconnect-PowerNetCdp {
    try { if ($script:cdpCts) { $script:cdpCts.Cancel() } } catch {}
    $script:cdpCts = $null
    if ($script:cdpWebSocket -and $script:cdpWebSocket.State -eq [System.Net.WebSockets.WebSocketState]::Open) {
        try {
            $closeTask = $script:cdpWebSocket.CloseAsync(
                [System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure,
                'bye',
                [System.Threading.CancellationToken]::None
            )
            $closeTask.Wait(2000)
        } catch {}
    }
    $script:cdpWebSocket = $null
    $script:cdpConnected = $false
}

function Send-CdpCommand {
    param(
        [Parameter(Mandatory)]
        [string]$Method,

        $Params = @{},

        [int]$TimeoutSec = 30,

        [switch]$NoRetry
    )

    if (-not $script:cdpWebSocket -or $script:cdpWebSocket.State -ne [System.Net.WebSockets.WebSocketState]::Open) {
        if (-not $NoRetry -and $script:cdpPort) {
            try { Disconnect-PowerNetCdp } catch {}
            Connect-PowerNetCdp -Port $script:cdpPort -Target $script:cdpTarget | Out-Null
        } else {
            throw "CDP not connected. Call Connect-PowerNetCdp first."
        }
    }

    $id = [System.Threading.Interlocked]::Increment([ref]$script:cdpNextId)

    $msg = @{ id = $id; method = $Method; params = $Params }
    $json = $msg | ConvertTo-Json -Depth 10 -Compress

    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $segment = [System.ArraySegment[byte]]::new($bytes)

    if (-not $script:cdpCts) { $script:cdpCts = New-Object System.Threading.CancellationTokenSource }
    $token = $script:cdpCts.Token
    $sendTask = $script:cdpWebSocket.SendAsync($segment, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $token)
    if (-not $sendTask.Wait($TimeoutSec * 1000)) {
        throw "CDP send timeout for $Method"
    }

    $buffer = New-Object byte[] 1048576
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $currentReceiveTask = $null
    # Accumulate WS fragments until EndOfMessage (screencast frames are fragmented).
    $frag = New-Object System.Collections.Generic.List[byte]

    try {
    while ($sw.ElapsedMilliseconds -lt ($TimeoutSec * 1000)) {
        if (-not $script:cdpWebSocket -or $script:cdpWebSocket.State -ne [System.Net.WebSockets.WebSocketState]::Open) {
            throw "CDP WebSocket closed."
        }

        # Start a fresh ReceiveAsync only when the previous one completed or was null.
        if (-not $currentReceiveTask) {
            if ($currentReceiveTask -is [System.Threading.Tasks.Task] -and -not $currentReceiveTask.IsCompleted) {
                throw "CDP WebSocket error: previous receive still pending (reconnecting)"
            }
            $seg = [System.ArraySegment[byte]]::new($buffer)
            $currentReceiveTask = $script:cdpWebSocket.ReceiveAsync($seg, $token)
        }

        $completed = $false
        try {
            $completed = $currentReceiveTask.Wait(100)
        } catch {
            if ($currentReceiveTask.IsFaulted) {
                $inner = $currentReceiveTask.Exception.InnerException
                throw "CDP WebSocket error: $($inner.Message)"
            }
            if ($currentReceiveTask.IsCanceled) { throw "CDP WebSocket error: receive canceled" }
            $currentReceiveTask = $null
            continue
        }

        if (-not $completed) { continue }

        # ReceiveAsync completed — capture the result and reset for next call.
        $res = $currentReceiveTask.Result
        $count = $res.Count
        $currentReceiveTask = $null

        if ($count -eq 0) { continue }

        for ($b = 0; $b -lt $count; $b++) { $frag.Add($buffer[$b]) }
        if (-not $res.EndOfMessage) { continue }

        $bytes = $frag.ToArray()
        $frag.Clear()
        $text = [System.Text.Encoding]::UTF8.GetString($bytes)

        try {
            $obj = $text | ConvertFrom-Json
        } catch {
            Write-Warning "CDP: failed to parse message: $_"
            continue
        }

        if ($null -ne $obj.id -and $obj.id -eq $id) {
            return $obj
        }

        [System.Threading.Monitor]::Enter($script:cdpEventsLock)
        try {
            [void]$script:cdpEvents.Add($obj)
            while ($script:cdpEvents.Count -gt 200) { $script:cdpEvents.RemoveAt(0) }
        } finally {
            [System.Threading.Monitor]::Exit($script:cdpEventsLock)
        }
    }

    throw "CDP timeout for $Method (no response in ${TimeoutSec}s)"
    } catch {
        # Never leave a pending ReceiveAsync behind: cancel it so the next
        # Send-CdpCommand on this socket starts clean. Then self-heal once:
        # abandon the (possibly aborted) socket, reconnect, retry the command.
        $firstErr = $_
        try {
            if ($currentReceiveTask -and -not $currentReceiveTask.IsCompleted) {
                $script:cdpCts.Cancel()
                try { $currentReceiveTask.Wait(2000) } catch {}
            }
        } catch {}
        try { Disconnect-PowerNetCdp } catch {}
        if (-not $NoRetry -and $script:cdpPort) {
            try {
                Connect-PowerNetCdp -Port $script:cdpPort -Target $script:cdpTarget | Out-Null
                return Send-CdpCommand -Method $Method -Params $Params -TimeoutSec $TimeoutSec -NoRetry
            } catch {}
        }
        $script:cdpCts = New-Object System.Threading.CancellationTokenSource
        throw $firstErr
    }
}

function Get-CdpEvents {
    param(
        [string]$MethodFilter,
        [switch]$Clear
    )

    [System.Threading.Monitor]::Enter($script:cdpEventsLock)
    try {
        if ($MethodFilter) {
            $result = $script:cdpEvents | Where-Object { $_.method -eq $MethodFilter -or $_.method -like $MethodFilter }
        } else {
            $result = $script:cdpEvents.ToArray()
        }
        if ($Clear) {
            $script:cdpEvents.Clear()
        }
        return $result
    } finally {
        [System.Threading.Monitor]::Exit($script:cdpEventsLock)
    }
}

function Invoke-PowerNetJs {
    param(
        [Parameter(Mandatory)]
        [string]$Script,

        [int]$TimeoutSec = 15
    )

    $r = Send-CdpCommand -Method 'Runtime.evaluate' -Params @{
        expression        = $Script
        returnByValue     = $true
        awaitPromise      = $true
    } -TimeoutSec $TimeoutSec

    if ($r.result.exceptionDetails) {
        $exceptionText = $r.result.exceptionDetails.text
        $lineNumber = $r.result.exceptionDetails.lineNumber
        throw "JS error at line $lineNumber`: $exceptionText"
    }

    return $r.result.result.value
}
