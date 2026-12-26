param([string]$Port,[int]$TimeoutSeconds=56,[switch]$Single)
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
  $commands=@('p','t')
  $workers=4
  if ($Single) { $commands=@('b','v'); $workers=1 }
  foreach ($cmd in $commands) {
    $uart.Write($cmd)
    $end=[DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    $valid=$false
    $finished=$false
    $iterations=0
    $reports=0
    $selected=-1
    $longest=0
    $seed=''
    while ([DateTime]::UtcNow -lt $end) {
      try { $line=$uart.ReadLine().Trim() } catch [System.TimeoutException] {continue}
      Write-Output $line
      if ($line -match '^Compiler flags' -and $line -notmatch 'RV32IMA') {
        throw 'This test expects RV32IMA at 75 MHz'
      }
      if ($line -match '^hart=(\d+)$') { $selected=[int]$Matches[1] }
      if ($line -match '^seedcrc\s+: (0x[0-9a-f]+)') { $seed=$Matches[1] }
      if ($line -match 'ERROR|FAIL|Errors detected') { throw "Benchmark failed: $line" }
      if ($line -match '^Iterations\s+: (\d+)$') { $iterations=[int]$Matches[1] }
      if ($line -match 'Correct operation validated') { $valid=$true }
      if ($line -match '^cycles=(\d+) instret=(\d+)') {
        $ticks=[double]$Matches[1]
        $inst=[double]$Matches[2]
        if (!$valid -or $iterations -ne 1800 -or $ticks -lt 750000000 -or !$inst) { throw 'Invalid result' }
        if (!$Single -and $selected -ne $reports) { throw 'Missing or duplicated hart' }
        $expected=if ($cmd -in 'b','p') {'0xe9f5'} else {'0x18f2'}
        if ($seed -ne $expected) {throw 'Unexpected seed CRC'}
        $longest=[math]::Max([double]$longest,$ticks)
        $reports++
        $valid=$false
        $seed=''
        $iterationsDone=$iterations
        'Measured {0:F6} s, {1:F3} iterations/s, {2:F3} iterations/s/MHz, CPI {3:F3}' -f ($ticks/7.5e7),($iterations*7.5e7/$ticks),($iterations*1e6/$ticks),($ticks/$inst)
        $iterations=0
        if ($Single) { $finished=$true; break }
      }
      if ($line -match '^parallel cycles=(\d+)$') {
        $span=[double]$Matches[1]
        if ($reports -ne $workers -or $span -lt $longest -or $span -gt $longest+750000) {
          throw 'Invalid parallel timing or missing report'
        }
        'PASS {0} simultaneous instances, {1:F6} s, aggregate {2:F3} iterations/s' -f $reports,($span/7.5e7),($iterationsDone*$workers*7.5e7/$span)
        $finished=$true
        break
      }
    }
    if (!$finished) {throw "No complete report for $cmd"}
  }
} finally { $uart.Dispose() }
& "$PSScriptRoot/serial_test.ps1" -Port $Port
