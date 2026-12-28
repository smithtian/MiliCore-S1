$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
Push-Location "$PSScriptRoot/.."
try {
  python scripts/rtos.py --smp
  if ($LASTEXITCODE) {throw 'SMP build failed'}
  python scripts/boot.py --smp
  if ($LASTEXITCODE) {throw 'SMP loader build failed'}
  New-Item -ItemType Directory -Force build/smp_sim | Out-Null
  Set-Location build/smp_sim
  Copy-Item ../smp.hex demo.hex -Force
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../rtl/ddr_bridge.sv ../../verification/mig_memory.sv ../../verification/rtos_tb.sv
  if ($LASTEXITCODE) {throw 'SMP compile failed'}
  & "$bin/xelab.bat" smp_tb -timescale 1ns/1ps -s smp_test
  if ($LASTEXITCODE) {throw 'SMP elaboration failed'}
  & "$bin/xsim.bat" smp_test -runall -log smp.log
  if ($LASTEXITCODE -or !(Select-String 'PASS SMP single timer' smp.log -Quiet)) {throw 'SMP regression failed'}
} finally {Pop-Location}
