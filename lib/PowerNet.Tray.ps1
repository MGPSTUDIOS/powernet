# PowerNet Tray — только повернет, без открытия браузера (headless)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:TrayIcon = $null
$script:TrayMenu = $null

function Start-PowerNetTray {
  param([int]$Port = 9280)
  if ($script:TrayIcon) { return $script:TrayIcon }

  $icon = [System.Drawing.SystemIcons]::Shield
  # или грузим иконку проекта если есть
  $icoPath = Join-Path $PSScriptRoot "..\assets\powernet.ico"
  if (Test-Path $icoPath) { try { $icon = New-Object System.Drawing.Icon($icoPath) } catch {} }

  $menu = New-Object System.Windows.Forms.ContextMenuStrip
  $openViewer = $menu.Items.Add("Открыть смотрелку")
  $openViewer.Add_Click({ Start-Process "http://127.0.0.1:$Port/viewer" | Out-Null })
  $quit = $menu.Items.Add("Завершить повернет")
  $quit.Add_Click({
    if ($script:TrayIcon) { $script:TrayIcon.Visible = $false; $script:TrayIcon.Dispose() }
    Get-Process msedge -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like "*powernet_sess_*" } | Stop-Process -Force -ErrorAction SilentlyContinue
    [System.Windows.Forms.Application]::Exit()
  })

  $tray = New-Object System.Windows.Forms.NotifyIcon
  $tray.Icon = $icon
  $tray.Text = "POWERNET $Port - невидимый"
  $tray.ContextMenuStrip = $menu
  $tray.Visible = $true
  $tray.Add_DoubleClick({ Start-Process "http://127.0.0.1:$Port/viewer" | Out-Null })

  $script:TrayIcon = $tray
  $script:TrayMenu = $menu
  return $tray
}

function Stop-PowerNetTray {
  if ($script:TrayIcon) { $script:TrayIcon.Visible = $false; $script:TrayIcon.Dispose(); $script:TrayIcon = $null }
}
