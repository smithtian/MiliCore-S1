# Explicit destructive-to-runtime test: requests a warm SoC reset, never writes Flash.
param([Parameter(Mandatory=$true)][string]$Port)
$ErrorActionPreference='Stop'
$uart=[System.IO.Ports.SerialPort]::new($Port,115200,'None',8,'One')
$uart.ReadTimeout=500
$uart.WriteTimeout=500
try {
  $uart.Open()
  $uart.Write('?')
  $line=$uart.ReadLine().Trim()
  if ($line -notmatch '^round=\d+ timer=1$') {throw "Unexpected board reply: $line"}
  $uart.Write('w')
  $end=[DateTime]::UtcNow.AddSeconds(15)
  $boot=$false
  $state=$false
  $pass=$false
  while ([DateTime]::UtcNow -lt $end) {
    try {$line=$uart.ReadLine().Trim()} catch [System.TimeoutException] {continue}
    Write-Output $line
    if ($line -eq 'MiliCore-S1 v0.6 4x75MHz') {$boot=$true}
    if ($line -eq 'IO PASS IRQ=4 WDT=1') {$state=$true}
    if ($line -like '*FAIL*') {throw 'Boot failure'}
    if ($line -eq 'IPC 1000000 PASS') {$pass=$true; break}
  }
  if (!$boot -or !$state -or !$pass) {throw 'Watchdog recovery was not confirmed'}
  'PASS watchdog reset and four-hart restart'
} finally {$uart.Dispose()}
