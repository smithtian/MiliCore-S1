# Read periodic reports, exercise '?', and optionally request a warm reset.
param([string]$Port='COM4',[switch]$Watchdog,[ValidateRange(2,3600)][int]$Samples=4)
$ErrorActionPreference='Stop'
$uart=[System.IO.Ports.SerialPort]::new($Port,115200,'None',8,'One')
$uart.ReadTimeout=2200
$uart.WriteTimeout=500
function Read-RtosReport {
  $line=$uart.ReadLine().Trim()
  if ($line -notmatch '^jobs=(\d+) ticks=(\d+),(\d+),(\d+),(\d+) stack=(\d+)$') {
    throw "Invalid report: $line"
  }
  Write-Host $line
  if ([long]$Matches[6] -lt 32) {throw 'Consumer stack margin below 32 words'}
  1..5 | ForEach-Object {[long]$Matches[$_]}
}
function Test-RtosProgress($count) {
  $prev=Read-RtosReport
  for ($i=1;$i -lt $count;$i++) {
    $now=Read-RtosReport
    if ($now[0]-$prev[0] -ne 100) {throw 'Expected 100 queue jobs per report'}
    foreach ($h in 1..4) {
      if ([math]::Abs($now[$h]-$prev[$h]-1000) -gt 5) {throw "Tick drift, hart $($h-1)"}
    }
    $prev=$now
  }
  $uart.Write('?')
  $reply=Read-RtosReport
  if ($reply[0] -le $prev[0] -or $reply[0]-$prev[0] -ge 100) {throw 'No distinct command reply'}
  "PASS $count periodic reports, 4 tick counters, queue, UART RX/TX"
}
try {
  $uart.Open()
  # Ignore a partial frame when attaching to an already running board.
  $null=$uart.ReadLine()
  Test-RtosProgress $Samples
  if ($Watchdog) {
    $uart.Write('w')
    if ($uart.ReadLine().Trim() -ne 'MC08 READY') {throw 'Bootloader not ready'}
    $line=$uart.ReadLine().Trim()
    if ($line -match '^MC09 [AB]$') { $line; $line=$uart.ReadLine().Trim() }
    if ($line -ne 'MC08 OK') {
      throw 'Bootloader restart failed'
    }
    $boot=$uart.ReadLine().Trim()
    $ddr=$uart.ReadLine().Trim()
    if ($ddr -ne 'DDR3 READY 256MiB history=1MiB') {throw "DDR not active: $ddr"}
    $ddr
    $ok=$uart.ReadLine().Trim()
    if ($boot -ne 'MiliCore-S1 v1.0 FreeRTOS V11.1.0 WDT=1' -or
        $ok -ne 'PASS FreeRTOS AMP=4 preempt=4 queue=OK') {throw "Reset failed: $boot / $ok"}
    $boot
    $ok
    Test-RtosProgress 3
    'PASS watchdog and FreeRTOS restart'
  }
} finally {$uart.Dispose()}
