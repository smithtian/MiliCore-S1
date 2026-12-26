param([string]$Port,[int]$TimeoutSeconds=15)
$ErrorActionPreference='Stop'
if (!$Port) {
  $ports=@(Get-PnpDevice -Class Ports -PresentOnly | Where-Object {
    $_.InstanceId -like 'USB\VID_10C4*' -and $_.FriendlyName -match 'CP210'
  })
  if ($ports.Count -ne 1 -or $ports[0].FriendlyName -notmatch '\((COM[0-9]+)\)') {
    throw 'Connect J3 USB-UART or specify the verified board port with -Port COMx'
  }
  $Port=$Matches[1]
}
$uart=[System.IO.Ports.SerialPort]::new($Port,115200,'None',8,'One')
$uart.ReadTimeout=400
$uart.WriteTimeout=500
$uart.NewLine="`n"
try {
  $uart.Open()
  $end=[DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
  $first=$null
  while ([DateTime]::UtcNow -lt $end) {
    $uart.Write('?')
    try { $line=$uart.ReadLine().Trim() } catch [System.TimeoutException] {continue}
    Write-Output $line
    if ($line -like 'FAIL*') {throw 'Firmware error'}
    if ($line -match '^round=(\d+) timer=1$') {
      $n=[long]$Matches[1]
      if ($null -ne $first -and $n -gt $first) {
        Write-Output "PASS $Port RX/TX, timer and increasing IPC count"
        return
      }
      $first=$n
    }
  }
  throw 'No pair of increasing IPC replies'
} finally { $uart.Dispose() }
