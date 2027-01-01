$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
New-Item -ItemType Directory -Force "$PSScriptRoot/../build/mac_sim" | Out-Null
Push-Location "$PSScriptRoot/../build/mac_sim"
try {
  & "$bin/xvlog.bat" -sv ../../rtl/ethernet.sv ../../verification/mac_tb.sv
  if ($LASTEXITCODE) {throw 'MAC compile failed'}
  & "$bin/xelab.bat" mac_tb -timescale 1ns/1ps -s mac_test
  if ($LASTEXITCODE) {throw 'MAC elaboration failed'}
  & "$bin/xsim.bat" mac_test -runall -log mac.log
  if ($LASTEXITCODE -or !(Select-String 'PASS mac CRC' mac.log -Quiet)) {throw 'MAC regression failed'}
} finally {Pop-Location}
