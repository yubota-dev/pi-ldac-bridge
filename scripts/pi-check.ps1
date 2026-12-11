# One-shot check of the Pi from the PC side. Exit 0 = SSH reachable, 1 = not.
# NOTE: keep this file ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
$ErrorActionPreference = 'SilentlyContinue'
$ip = '169.254.77.2'
$PiHost = $env:PI_HOST   # e.g. yourpi.local (optional)
"time: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

"--- [1] SD card in PC (label bootfs)"
$vol = Get-Volume | Where-Object { $_.FileSystemLabel -eq 'bootfs' }
if ($vol) { "YES drive $($vol.DriveLetter): health=$($vol.HealthStatus)" } else { "no" }

"--- [2] USB devices on Pi port / Pi-like IDs (present only)"
$usb = Get-PnpDevice -PresentOnly | Where-Object {
  $_.InstanceId -match 'VID_0A5C|VID_1D6B|VID_0525|VID_0000&PID_0002' }
if ($usb) { $usb | ForEach-Object { "$($_.Status) | $($_.FriendlyName) | $($_.InstanceId)" } } else { "none" }

"--- [3] USB network adapter (NCM / RNDIS / gadget)"
$ad = Get-NetAdapter | Where-Object { $_.InterfaceDescription -match 'NCM|RNDIS|Gadget|UsbNcm' }
if ($ad) { $ad | ForEach-Object { "$($_.Name) | $($_.InterfaceDescription) | $($_.Status)" } } else { "none" }

"--- [4] ping $ip / $PiHost"
$p1 = Test-Connection -ComputerName $ip -Count 1 -Quiet
$p2 = if ($PiHost) { Test-Connection -ComputerName $PiHost -Count 1 -Quiet } else { 'skip' }
"usb: $p1   wifi(mDNS): $p2"

"--- [5] SSH port 22"
$ok = $false
foreach ($h in @($ip, $PiHost) | Where-Object { $_ }) {
  $c = New-Object Net.Sockets.TcpClient
  $r = $c.BeginConnect($h, 22, $null, $null)
  $open = $r.AsyncWaitHandle.WaitOne(1500) -and $c.Connected
  "$h : $open"
  if ($open) { $ok = $true }
  $c.Close()
}

if ($ok) { "RESULT: GREEN (SSH reachable)"; exit 0 } else { "RESULT: RED (SSH not reachable)"; exit 1 }
