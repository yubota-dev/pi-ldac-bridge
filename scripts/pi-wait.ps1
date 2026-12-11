# Wait until the Pi answers on SSH (max $Max seconds).
# Looks at USB link-local, $PiHost (e.g. yourpi.local) and, if -Subnet is given, LAN hosts with a Raspberry Pi MAC prefix.
# NOTE: keep this file ASCII only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
param([int]$Max = 360, [string]$Subnet = '', [string]$PiHost = $env:PI_HOST)
$ErrorActionPreference = 'SilentlyContinue'
function Test-Port($h) {
  $c = New-Object Net.Sockets.TcpClient
  $r = $c.BeginConnect($h, 22, $null, $null)
  $ok = $r.AsyncWaitHandle.WaitOne(1000) -and $c.Connected
  $c.Close(); return $ok
}
$t0 = Get-Date
while (((Get-Date) - $t0).TotalSeconds -lt $Max) {
  $sec = [int]((Get-Date) - $t0).TotalSeconds
  if ($Subnet) { 1..254 | ForEach-Object { $p = New-Object Net.NetworkInformation.Ping; [void]$p.SendPingAsync("$Subnet.$_", 300) } }
  Start-Sleep 2
  $arp = @(arp -a | Select-String -Pattern 'b8-27-eb|d8-3a-dd|dc-a6-32|e4-5f-01|2c-cf-67' | ForEach-Object { ($_.Line.Trim() -split '\s+')[0] })
  $cands = @('169.254.77.2', $PiHost) + $arp | Where-Object { $_ }
  $usbdev = Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -match 'VID_1D6B|VID_0525|VID_0000&PID_0002' } | ForEach-Object { "$($_.Status):$($_.FriendlyName)" }
  foreach ($h in $cands) {
    if ($h -and (Test-Port $h)) { "[$sec s] GREEN: SSH open at $h  (arp pi: $($arp -join ','))"; exit 0 }
  }
  "[$sec s] waiting  arp-pi=[$($arp -join ',')]  usb=[$($usbdev -join ';')]"
  Start-Sleep 10
}
"RED: not reachable within $Max s"; exit 1
