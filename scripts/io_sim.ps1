$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
New-Item -ItemType Directory -Force "$PSScriptRoot/../build/io_sim" | Out-Null
Push-Location "$PSScriptRoot/../build/io_sim"
try {
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/soc.sv ../../verification/io_tb.sv
  if ($LASTEXITCODE) {throw 'I/O compile failed'}
  & "$bin/xelab.bat" io_tb -timescale 1ns/1ps -s io_test
  if ($LASTEXITCODE) {throw 'I/O elaboration failed'}
  & "$bin/xsim.bat" io_test -runall -log io.log
  if ($LASTEXITCODE -or !(Select-String 'PASS GPIO' io.log -Quiet)) {throw 'I/O regression failed'}
} finally {Pop-Location}
