$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
New-Item -ItemType Directory -Force "$PSScriptRoot/../build/video_sim" | Out-Null
Push-Location "$PSScriptRoot/../build/video_sim"
try {
  & "$bin/xvlog.bat" -sv ../../rtl/milicore_video.sv ../../verification/video_tb.sv
  if ($LASTEXITCODE) {throw 'Video compile failed'}
  & "$bin/xelab.bat" video_tb -timescale 1ns/1ps -s video_test
  if ($LASTEXITCODE) {throw 'Video elaboration failed'}
  & "$bin/xsim.bat" video_test -runall -log video.log
  if ($LASTEXITCODE -or !(Select-String 'PASS video RGB565' video.log -Quiet)) {throw 'Video regression failed'}
} finally {Pop-Location}
