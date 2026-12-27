$ErrorActionPreference='Stop'
Push-Location "$PSScriptRoot/../build"
try {
  $bin='C:/Xilinx/Vivado/2021.1/bin'
  & "$bin/xvlog.bat" -sv -i ../rtl ../rtl/rv32_core.sv ../rtl/soc.sv ../verification/tb.sv
  if ($LASTEXITCODE) {throw 'xvlog failed'}
  & "$bin/xelab.bat" tb -timescale 1ns/1ps -s testbench
  if ($LASTEXITCODE) {throw 'xelab failed'}
  & "$bin/xsim.bat" testbench -runall -log regression.log
  if ($LASTEXITCODE -or !(Select-String 'PASS 1024 four-hart' regression.log -Quiet)) {throw 'simulation failed'}
} finally {Pop-Location}
