$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
New-Item -ItemType Directory -Force "$PSScriptRoot/../build/blit_sim" | Out-Null
Push-Location "$PSScriptRoot/../build/blit_sim"
try {
  & "$bin/xvlog.bat" -sv ../../rtl/ddr_bridge.sv ../../rtl/milicore_video.sv ../../verification/blit_tb.sv
  if ($LASTEXITCODE) {throw 'Blit compile failed'}
  & "$bin/xelab.bat" blit_tb -timescale 1ns/1ps -s blit_test
  if ($LASTEXITCODE) {throw 'Blit elaboration failed'}
  & "$bin/xsim.bat" blit_test -runall -log blit.log
  if ($LASTEXITCODE -or !(Select-String 'PASS blit RGB565' blit.log -Quiet)) {throw 'Blit regression failed'}
} finally {Pop-Location}
