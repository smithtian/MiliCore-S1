$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
New-Item -ItemType Directory -Force "$PSScriptRoot/../build/debug_sim" | Out-Null
Push-Location "$PSScriptRoot/../build/debug_sim"
try {
  Copy-Item ../../verification/debug.hex . -Force
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../rtl/debug_scan.sv ../../rtl/ddr_bridge.sv ../../verification/mig_memory.sv ../../verification/debug_tb.sv
  if ($LASTEXITCODE) {throw 'Debug compile failed'}
  & "$bin/xelab.bat" debug_tb -timescale 1ns/1ps -s debug_test
  if ($LASTEXITCODE) {throw 'Debug elaboration failed'}
  & "$bin/xsim.bat" debug_test -runall -log debug.log
  if ($LASTEXITCODE -or !(Select-String 'PASS debug USER1' debug.log -Quiet)) {throw 'Debug regression failed'}
} finally {Pop-Location}
