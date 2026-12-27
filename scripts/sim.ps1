$ErrorActionPreference='Stop'
Push-Location "$PSScriptRoot/../build"
try {
  foreach ($f in 'classic.hex','test.hex','alu.hex','expected.hex') {
    if (!(Test-Path $f)) {throw "Missing $f. Run scripts/run.ps1 to build the test images first."}
  }
  $bin='C:/Xilinx/Vivado/2021.1/bin'
  & "$bin/xvlog.bat" -sv -i ../rtl ../rtl/rv32_core.sv ../rtl/soc.sv ../verification/tb.sv ../verification/ifetch_tb.sv
  if ($LASTEXITCODE) {throw 'xvlog failed'}
  & "$bin/xelab.bat" ifetch_tb -timescale 1ns/1ps -s ifetch
  if ($LASTEXITCODE) {throw 'I-cache elaboration failed'}
  & "$bin/xsim.bat" ifetch -runall -log ifetch.log
  if ($LASTEXITCODE -or !(Select-String 'PASS DDR instruction cache' ifetch.log -Quiet)) {throw 'I-cache test failed'}
  & "$bin/xelab.bat" tb -timescale 1ns/1ps -s testbench
  if ($LASTEXITCODE) {throw 'xelab failed'}
  & "$bin/xsim.bat" testbench -runall -log regression.log
  if ($LASTEXITCODE -or !(Select-String 'PASS 1024 four-hart' regression.log -Quiet)) {throw 'simulation failed'}
} finally {Pop-Location}
