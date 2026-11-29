$script:PowerNetEdgeProcess = $null
$script:PowerNetEdgePort = 9223
$script:PowerNetProfileDir = "$env:APPDATA\POWERNET\BrowserProfile"
$script:PreferredBrowser = 'auto'  # auto, edge, chrome

function Find-BrowserExecutable {
    param([string]$Preferred = $script:PreferredBrowser)

    $candidates = @()

    if ($Preferred -eq 'auto' -or $Preferred -eq 'edge') {
        try {
            $regPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe'
            $reg = Get-ItemProperty -Path $regPath -ErrorAction Stop
            if ($reg.Path) {
                $p = Join-Path $reg.Path 'msedge.exe'
                if (Test-Path $p) { return (Resolve-Path $p).Path }
            }
        } catch {}
        $candidates += @(
            "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
            "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
            "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe"
        )
    }

    if ($Preferred -eq 'auto' -or $Preferred -eq 'chrome') {
        try {
            $regPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe'
            $reg = Get-ItemProperty -Path $regPath -ErrorAction Stop
            if ($reg.Path) {
                $p = Join-Path $reg.Path 'chrome.exe'
                if (Test-Path $p) { return (Resolve-Path $p).Path }
            }
        } catch {}
        $candidates += @(
            "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe"
            "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
            "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
        )
    }

    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) { return (Resolve-Path -LiteralPath $c).Path }
    }

    if ($Preferred -eq 'auto' -or $Preferred -eq 'edge') {
        $fromPath = Get-Command 'msedge.exe' -ErrorAction SilentlyContinue
        if ($fromPath) { return $fromPath.Source }
    }
    if ($Preferred -eq 'auto' -or $Preferred -eq 'chrome') {
        $fromPath = Get-Command 'chrome.exe' -ErrorAction SilentlyContinue
        if ($fromPath) { return $fromPath.Source }
    }

    throw "Browser not found. Install Edge from https://www.microsoft.com/edge or Chrome from https://www.google.com/chrome"
}

function Test-PowerNetEdgeRunning {
    param([int]$Port = $script:PowerNetEdgePort)
    try {
        $r = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/json/version" -UseBasicParsing -TimeoutSec 2 -ErrorAction Stop
        return $true
    } catch {
        return $false
    }
}

function Start-PowerNetEdge {
    param(
        [string]$Url,
        [int]$Port = $script:PowerNetEdgePort,
        [switch]$Clean,
        [switch]$Visible,
        [string]$ProfileDir = '',
        [switch]$Headless
    )

    $browser = Find-BrowserExecutable
    $browserName = if ($browser -match 'chrome') { 'Chrome' } else { 'Edge' }

    if ($ProfileDir -ne '') {
        # Isolated agent session: own temp profile, never the user's real one.
        $profileDir = $ProfileDir
        $profileSubDir = 'Default'
        $useExtensions = $false
        if (-not (Test-Path "$profileDir\$profileSubDir")) {
            New-Item -ItemType Directory -Path "$profileDir\$profileSubDir" -Force | Out-Null
        }
    }
    elseif ($browserName -eq 'Chrome') {
        $profileDir = "$env:LOCALAPPDATA\Google\Chrome\User Data"
        $profileSubDir = 'Default'
        $useExtensions = $true
    } else {
        $profileDir = $script:PowerNetProfileDir
        $profileSubDir = 'Default'
        $useExtensions = $false
        if ($Clean -and (Test-Path $profileDir)) {
            try { Remove-Item $profileDir -Recurse -Force -ErrorAction SilentlyContinue } catch {}
            Start-Sleep -Milliseconds 500
        }
        if (-not (Test-Path "$profileDir\$profileSubDir")) {
            New-Item -ItemType Directory -Path "$profileDir\$profileSubDir" -Force | Out-Null
        }
    }

    if ([string]::IsNullOrWhiteSpace($Url)) { $Url = 'about:blank' }

    $chromeArgs = @(
        "--remote-debugging-port=$Port"
        "--user-data-dir=`"$profileDir`""
        "--profile-directory=$profileSubDir"
        "--no-first-run"
        "--no-default-browser-check"
        "--disable-background-networking"
        "--disable-sync"
        "--window-size=1280,800"
        "--new-window"
        "`"$Url`""
    )

    if (-not $useExtensions) {
        $chromeArgs += "--disable-extensions"
        $chromeArgs += "--disable-component-extensions-with-background-pages"
        $chromeArgs += "--disable-default-apps"
    }

    $chromeArgs += "--disable-breakpad"
    $chromeArgs += "--disable-features=TranslateUI"
    if ($Headless) {
        # Headless agent browser: invisible, focus/mouse untouched.
        $chromeArgs += "--headless=new"
        $chromeArgs += "--hide-scrollbars"
        $chromeArgs += "--mute-audio"
        # Anti-bot-detection: hide automation flag.
        $chromeArgs += "--disable-blink-features=AutomationControlled"
    }

    $args = $chromeArgs

    try {
        $proc = Start-Process -FilePath $browser -ArgumentList $args -PassThru
    } catch {
        throw "Failed to start $browserName`: $_"
    }

    $script:PowerNetEdgeProcess = $proc

    $ready = $false
    for ($i = 0; $i -lt 60; $i++) {
        if (Test-PowerNetEdgeRunning -Port $Port) { $ready = $true; break }
        Start-Sleep -Milliseconds 500
    }

    if (-not $ready) {
        Stop-PowerNetEdge -Kill
        throw "$browserName did not start within 30 seconds"
    }

    if (-not $Visible) {
        $profileTempDir = "$profileDir\Default"
    }

    return [pscustomobject]@{
        Process  = $proc
        Port     = $Port
        Profile  = $profileDir
        Url      = $Url
    }
}

function Stop-PowerNetEdge {
    [CmdletBinding()]
    param([switch]$Kill)

    if ($script:PowerNetEdgeProcess -and -not $script:PowerNetEdgeProcess.HasExited) {
        try {
            Stop-Process -Id $script:PowerNetEdgeProcess.Id -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 500
        } catch {}
    }

    if ($Kill) {
        foreach ($name in @('msedge.exe', 'chrome.exe')) {
            try {
                $null = Get-CimInstance Win32_Process -Filter "Name='$name' AND CommandLine LIKE '%-9223%'" -ErrorAction SilentlyContinue | ForEach-Object {
                    $null = Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
                }
            } catch {}
        }
    }

    $script:PowerNetEdgeProcess = $null
}

function Get-PowerNetPageWebSocketUrl {
    param(
        [int]$Port = $script:PowerNetEdgePort,
        [int]$Retries = 10,
        [int]$RetryDelayMs = 1000,
        [string]$Match = ''
    )

    for ($r = 0; $r -lt $Retries; $r++) {
        try {
            $targets = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/json" -UseBasicParsing -TimeoutSec 5 -ErrorAction Stop

            $pages = @($targets | Where-Object { $_.type -eq 'page' })
            if ($Match -ne '') {
                $pages = @($pages | Where-Object { $_.url -like "*$Match*" })
            }

            # newest (last) page wins — popup test tabs open after the diary tab
            $page = $pages | Select-Object -Last 1

            if ($page) {
                return $page.webSocketDebuggerUrl
            }

            Write-Debug "CDP: no page target yet (attempt $($r+1)/$Retries)..."
        } catch {
            Write-Debug "CDP: target list not ready (attempt $($r+1)/$Retries): $_"
        }

        if ($r -lt $Retries - 1) {
            Start-Sleep -Milliseconds $RetryDelayMs
        }
    }

    throw "No page target found after $Retries attempts (is browser running on port $Port?)"
}

function Get-PowerNetTargets {
    param([int]$Port = $script:PowerNetEdgePort)
    try {
        $targets = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/json" -UseBasicParsing -TimeoutSec 5 -ErrorAction Stop
        return @($targets | Where-Object { $_.type -eq 'page' } | ForEach-Object { @{ url = $_.url; title = $_.title } })
    } catch { return @() }
}

if (-not ([System.Management.Automation.PSTypeName]'PowerNetNative').Type) {
    Add-Type -ReferencedAssemblies @('System.Drawing', 'System.Windows.Forms') -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

public struct PowerNetWindowRect {
    public int X;
    public int Y;
    public int Width;
    public int Height;
}

public static class PowerNetNative {
    private const uint LEFTDOWN = 0x0002;
    private const uint LEFTUP = 0x0004;
    private const uint WHEEL = 0x0800;
    private const uint KEYUP = 0x0002;
    private const int SHOW_NORMAL = 9;

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    private static extern bool SetCursorPos(int X, int Y);

    [DllImport("user32.dll")]
    private static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint dwData, UIntPtr dwExtraInfo);

    [DllImport("user32.dll")]
    private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    [DllImport("user32.dll")]
    private static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool BringWindowToTop(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern IntPtr SetActiveWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool AllowSetForegroundWindow(int dwProcessId);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    private static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

    [DllImport("kernel32.dll")]
    private static extern uint GetCurrentThreadId();

    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(IntPtr hWnd, out PowerNetWindowRect lpRect);

    private static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
    private static readonly IntPtr HWND_NOTOPMOST = new IntPtr(-2);
    private const uint SWP_NOMOVE = 0x0001;
    private const uint SWP_NOSIZE = 0x0002;
    private const uint SWP_SHOWWINDOW = 0x0040;

    public static void Activate(IntPtr window) {
        if (IsIconic(window)) {
            ShowWindowAsync(window, SHOW_NORMAL);
            Thread.Sleep(400);
        }
        ShowWindow(window, SHOW_NORMAL);
        BringWindowToTop(window);
        SetActiveWindow(window);
        SetWindowPos(window, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
        SetWindowPos(window, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
        AllowSetForegroundWindow(-1);
        SetForegroundWindow(window);
        uint dummy = 0;
        uint foregroundThread = GetWindowThreadProcessId(GetForegroundWindow(), out dummy);
        uint currentThread = GetCurrentThreadId();
        if (foregroundThread != 0 && foregroundThread != currentThread) {
            AttachThreadInput(currentThread, foregroundThread, true);
            SetForegroundWindow(window);
            AttachThreadInput(currentThread, foregroundThread, false);
        }
        Thread.Sleep(500);
    }

    public static PowerNetWindowRect WindowRect(IntPtr window) {
        PowerNetWindowRect rect;
        if (!GetWindowRect(window, out rect)) {
            throw new InvalidOperationException("Unable to read browser window bounds.");
        }
        return rect;
    }

    public static void Click(int x, int y) {
        SetCursorPos(x, y);
        Thread.Sleep(90);
        mouse_event(LEFTDOWN, 0, 0, 0, UIntPtr.Zero);
        Thread.Sleep(90);
        mouse_event(LEFTUP, 0, 0, 0, UIntPtr.Zero);
        Thread.Sleep(120);
    }

    public static void Press(byte code) {
        keybd_event(code, 0, 0, UIntPtr.Zero);
        Thread.Sleep(90);
        keybd_event(code, 0, KEYUP, UIntPtr.Zero);
        Thread.Sleep(120);
    }

    public static void ControlPress(byte code) {
        keybd_event(0x11, 0, 0, UIntPtr.Zero);
        Thread.Sleep(80);
        keybd_event(code, 0, 0, UIntPtr.Zero);
        Thread.Sleep(80);
        keybd_event(code, 0, KEYUP, UIntPtr.Zero);
        Thread.Sleep(80);
        keybd_event(0x11, 0, KEYUP, UIntPtr.Zero);
        Thread.Sleep(120);
    }

    public static void SetClipboard(string text) {
        Exception failure = null;
        Thread worker = new Thread(() => {
            try { Clipboard.SetText(text); }
            catch (Exception e) { failure = e; }
        });
        worker.SetApartmentState(ApartmentState.STA);
        worker.Start();
        worker.Join();
        if (failure != null) {
            throw new InvalidOperationException("Clipboard unavailable: " + failure.Message);
        }
    }

    public static void Wheel(int delta) {
        mouse_event(WHEEL, 0, 0, (uint)delta, UIntPtr.Zero);
        Thread.Sleep(120);
    }

    public static void CaptureWindow(string path, int x, int y, int width, int height, int quality) {
        if (width <= 0 || height <= 0) {
            throw new ArgumentException("Invalid capture bounds.");
        }
        if (quality < 15) { quality = 15; }
        if (quality > 95) { quality = 95; }
        using (Bitmap bitmap = new Bitmap(width, height, PixelFormat.Format24bppRgb)) {
            using (Graphics graphics = Graphics.FromImage(bitmap)) {
                graphics.CopyFromScreen(x, y, 0, 0, new Size(width, height), CopyPixelOperation.SourceCopy);
            }
            ImageCodecInfo codec = null;
            foreach (ImageCodecInfo item in ImageCodecInfo.GetImageEncoders()) {
                if (item.FormatID == ImageFormat.Jpeg.Guid) {
                    codec = item;
                    break;
                }
            }
            using (EncoderParameters parameters = new EncoderParameters(1)) {
                parameters.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, (long)quality);
                bitmap.Save(path, codec, parameters);
            }
        }
    }
}
'@
}

function Get-PowerNetNativeWindow {
    $processes = Get-Process -Name @('chrome', 'msedge') -ErrorAction SilentlyContinue |
        Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero -and $_.MainWindowTitle } |
        Sort-Object StartTime -Descending
    if (-not $processes) { throw "No visible Chrome or Edge window found." }
    $process = $processes | Select-Object -First 1
    return [pscustomobject]@{
        ProcessId = $process.Id
        Handle = $process.MainWindowHandle
        Title = $process.MainWindowTitle
    }
}

function Save-PowerNetNativeScreenshot {
    param(
        [string]$Path,
        [int]$Quality = 70
    )
    if ([string]::IsNullOrWhiteSpace($Path)) { throw "Missing screenshot path." }
    $window = Get-PowerNetNativeWindow
    [PowerNetNative]::Activate($window.Handle)
    $bounds = [PowerNetNative]::WindowRect($window.Handle)
    if ($bounds.Width -le 0 -or $bounds.Height -le 0) { throw "Browser window bounds are invalid." }
    $absolute = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    [PowerNetNative]::CaptureWindow($absolute, $bounds.X, $bounds.Y, $bounds.Width, $bounds.Height, $Quality)
    $file = Get-Item -LiteralPath $absolute
    return [pscustomobject]@{
        ok = $true
        path = $file.FullName
        size = $file.Length
        originX = $bounds.X
        originY = $bounds.Y
        width = $bounds.Width
        height = $bounds.Height
    }
}

function Invoke-PowerNetNativeClick {
    param([int]$X, [int]$Y)
    $window = Get-PowerNetNativeWindow
    [PowerNetNative]::Activate($window.Handle)
    [PowerNetNative]::Click($X, $Y)
    return [pscustomobject]@{ ok = $true; x = $X; y = $Y }
}

function Send-PowerNetNativeKey {
    param([string]$Key)
    if ([string]::IsNullOrWhiteSpace($Key)) { throw "Missing key." }
    $window = Get-PowerNetNativeWindow
    [PowerNetNative]::Activate($window.Handle)
    $code = $null
    switch -Regex ($Key) {
        '^(?i)ctrl\+([a-z])$' {
            $letter = $Matches[1].ToUpper()
            [PowerNetNative]::ControlPress([byte][char]$letter)
            return [pscustomobject]@{ ok = $true; key = "Ctrl+$letter" }
        }
        '^(?i)(enter|return)$' { $code = 0x0D; break }
        '^(?i)tab$' { $code = 0x09; break }
        '^(?i)escape|esc$' { $code = 0x1B; break }
        '^(?i)space$' { $code = 0x20; break }
        '^(?i)backspace$' { $code = 0x08; break }
        '^(?i)delete$' { $code = 0x2E; break }
        '^(?i)left$' { $code = 0x25; break }
        '^(?i)up$' { $code = 0x26; break }
        '^(?i)right$' { $code = 0x27; break }
        '^(?i)down$' { $code = 0x28; break }
        '^(?i)home$' { $code = 0x24; break }
        '^(?i)end$' { $code = 0x23; break }
        '^(?i)pageup$' { $code = 0x21; break }
        '^(?i)pagedown$' { $code = 0x22; break }
        '^(?i)f5$' { $code = 0x74; break }
        default { throw "Unsupported native key: $Key" }
    }
    [PowerNetNative]::Press([byte]$code)
    return [pscustomobject]@{ ok = $true; key = $Key }
}

function Invoke-PowerNetNativeType {
    param([string]$Text)
    if ($null -eq $Text -or $Text -eq '') { throw "Missing text." }
    $window = Get-PowerNetNativeWindow
    [PowerNetNative]::Activate($window.Handle)
    [PowerNetNative]::SetClipboard($Text)
    Start-Sleep -Milliseconds 150
    [PowerNetNative]::ControlPress(0x56)
    return [pscustomobject]@{ ok = $true; typedLength = $Text.Length }
}

function Invoke-PowerNetNativeScroll {
    param([int]$Clicks = 5)
    $window = Get-PowerNetNativeWindow
    [PowerNetNative]::Activate($window.Handle)
    [PowerNetNative]::Wheel($Clicks * 120)
    return [pscustomobject]@{ ok = $true; clicks = $Clicks }
}

function Invoke-PowerNetNativeFocus {
    param([string]$Text, [string]$SetText = '')
    if ([string]::IsNullOrWhiteSpace($Text)) { throw "Missing text." }
    $window = Get-PowerNetNativeWindow
    [PowerNetNative]::Activate($window.Handle)
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    $root = [System.Windows.Automation.AutomationElement]::FromHandle($window.Handle)
    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $stack = New-Object System.Collections.Generic.Stack[object]
    $stack.Push(@{ Element = $root; Depth = 0 })
    $checked = 0
    while ($stack.Count -gt 0 -and $checked -lt 8000) {
        $item = $stack.Pop()
        $element = $item.Element
        $depth = [int]$item.Depth
        $checked++
        $name = ''; $help = ''; $id = ''; $value = ''; $class = ''
        try { $name = [string]$element.Current.Name } catch {}
        try { $help = [string]$element.Current.HelpText } catch {}
        try { $id = [string]$element.Current.AutomationId } catch {}
        try { $class = [string]$element.Current.ClassName } catch {}
        try {
            $pattern = $element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
            if ($pattern) { $value = [string]$pattern.Current.Value }
        } catch {}
        $haystack = "$name $help $id $value $class"
        if ($haystack -like "*$Text*") {
            try { $element.SetFocus() } catch {}
            Start-Sleep -Milliseconds 250
            $valueSet = $false
            if ($SetText -ne '') {
                try {
                    $setPattern = $element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
                    if ($setPattern -and -not $setPattern.Current.IsReadOnly) {
                        $setPattern.SetValue($SetText)
                        $valueSet = $true
                    }
                } catch {}
                if (-not $valueSet) {
                    Add-Type -AssemblyName System.Windows.Forms
                    [PowerNetNative]::ControlPress(0x41)
                    [PowerNetNative]::Press(0x08)
                    $sendText = $SetText -replace '([+^%~(){}])', '{$1}'
                    [System.Windows.Forms.SendKeys]::SendWait($sendText)
                    Start-Sleep -Milliseconds 300
                    $valueSet = $true
                }
            }
            return [pscustomobject]@{ ok = $true; name = $name; class = $class; checked = $checked; valueSet = $valueSet }
        }
        if ($depth -lt 14) {
            try {
                $child = $walker.GetFirstChild($element)
                while ($child) {
                    $stack.Push(@{ Element = $child; Depth = ($depth + 1) })
                    $child = $walker.GetNextSibling($child)
                }
            } catch {}
        }
    }
    throw "Focusable control not found: $Text"
}
