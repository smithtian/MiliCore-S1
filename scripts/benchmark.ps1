param([string]$Port,[int]$TimeoutSeconds=56)
$ErrorActionPreference='Stop'
if (!$Port) {
  $ports=@(Get-PnpDevice -Class Ports -PresentOnly | Where-Object {
    $_.InstanceId -like 'USB\VID_10C4*' -and $_.FriendlyName -match 'CP210'
  })
  if ($ports.Count -ne 1 -or $ports[0].FriendlyName -notmatch '\((COM[0-9]+)\)') {
    throw 'Specify the verified board port with -Port COMx'
  }
  $Port=$Matches[1]
}
$uart=[System.IO.Ports.SerialPort]::new($Port,115200,'None',8,'One')
$uart.ReadTimeout=1000
$uart.WriteTimeout=500
try {
  $uart.Open()
  foreach ($cmd in 'b','v') {
    $uart.Write($cmd)
    $end=[DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    $valid=$false
    $finished=$false
    $iterations=0
    while ([DateTime]::UtcNow -lt $end) {
      try { $line=$uart.ReadLine().Trim() } catch [System.TimeoutException] {continue}
      Write-Output $line
      if ($line -match '^Compiler flags' -and $line -notmatch 'RV32IMA') {
        throw 'This test expects v0.4 firmware at 75 MHz'
      }
      if ($line -match 'ERROR|FAIL|Errors detected') { throw "Benchmark failed: $line" }
      if ($line -match '^Iterations\s+: (\d+)$') { $iterations=[int]$Matches[1] }
      if ($line -match 'Correct operation validated') { $valid=$true }
      if ($line -match '^cycles=(\d+) instret=(\d+)') {
        $ticks=[double]$Matches[1]
        $inst=[double]$Matches[2]
        if (!$valid -or !$iterations -or $ticks -lt 750000000 -or !$inst) { throw 'Invalid result' }
        'Measured {0:F6} s, {1:F3} iterations/s, {2:F3} iterations/s/MHz, CPI {3:F3}' -f ($ticks/7.5e7),($iterations*7.5e7/$ticks),($iterations*1e6/$ticks),($ticks/$inst)
        $finished=$true
        break
      }
    }
    if (!$finished) {throw "No complete report for $cmd"}
  }
} finally { $uart.Dispose() }
& "$PSScriptRoot/serial_test.ps1" -Port $Port
