param([switch]$DdrBoot,[switch]$BareDemo,[string]$Instance="")
$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
Push-Location "$PSScriptRoot/.."
try {
  $pass='PASS SMP single timer'
  if ($DdrBoot -or $BareDemo) {
    if ($BareDemo) {
      $top='bare_ddr_tb'
      $dir='build/bare_ddr_sim'
      $image='ddr_hello.mci'
      $pass='PASS DDR bare-metal startup'
      python scripts/boot.py --ddr-hello
    } else {
      $top='ddr_smp_tb'
      $dir='build/ddr_smp_sim'
      $image='ddr_app.mci'
      python scripts/rtos.py --ddr
    }
    if ($LASTEXITCODE) {throw 'DDR application build failed'}
    python scripts/boot.py --stage2
    if ($LASTEXITCODE) {throw 'MC12 build failed'}
    python scripts/boot.py --compact
    if ($LASTEXITCODE) {throw 'Compact build failed'}
  } else {
    $top='smp_tb'
    $dir='build/smp_sim'
    python scripts/rtos.py --smp
    if ($LASTEXITCODE) {throw 'SMP build failed'}
    python scripts/boot.py --smp
    if ($LASTEXITCODE) {throw 'SMP loader build failed'}
  }
  if ($Instance) {
    if ($Instance -notmatch '^[a-zA-Z0-9_]+$') {throw 'Bad simulation suffix'}
    $dir+="_$Instance"
  }
  New-Item -ItemType Directory -Force $dir | Out-Null
  Set-Location $dir
  if ($DdrBoot -or $BareDemo) {
    Copy-Item ../compact.hex . -Force
    python -c "from pathlib import Path; data=Path('../$image').read_bytes(); assert len(data)<=65536; Path('packet.hex').write_text(''.join('%02x\n'%b for b in data.ljust(65536,bytes(1))))"
    if ($LASTEXITCODE) {throw 'MC12 packet generation failed'}
  } else {Copy-Item ../smp.hex demo.hex -Force}
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../rtl/ddr_bridge.sv ../../verification/mig_memory.sv ../../verification/rtos_tb.sv
  if ($LASTEXITCODE) {throw 'SMP compile failed'}
  & "$bin/xelab.bat" $top -timescale 1ns/1ps -s smp_test
  if ($LASTEXITCODE) {throw 'SMP elaboration failed'}
  & "$bin/xsim.bat" smp_test -runall -log smp.log
  if ($LASTEXITCODE -or !(Select-String $pass smp.log -Quiet)) {throw 'SMP regression failed'}
} finally {Pop-Location}
