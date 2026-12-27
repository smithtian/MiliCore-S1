$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
New-Item -ItemType Directory -Force "$PSScriptRoot/../build/rtos_sim" | Out-Null
Push-Location "$PSScriptRoot/../build/rtos_sim"
try {
  Copy-Item ../demo.hex . -Force
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../verification/rtos_tb.sv ../../verification/boot_tb.sv
  if ($LASTEXITCODE) {throw 'RTOS compile failed'}
  & "$bin/xelab.bat" boot_tb -timescale 1ns/1ps -s boot_test
  if ($LASTEXITCODE) {throw 'Boot elaboration failed'}
  & "$bin/xsim.bat" boot_test -runall -log boot.log
  if ($LASTEXITCODE -or !(Select-String 'PASS boot size' boot.log -Quiet)) {throw 'Boot regression failed'}
  & "$bin/xelab.bat" rtos_tb -timescale 1ns/1ps -s rtos_test
  if ($LASTEXITCODE) {throw 'RTOS elaboration failed'}
  & "$bin/xsim.bat" rtos_test -runall -log rtos.log
  if ($LASTEXITCODE -or !(Select-String 'PASS FreeRTOS four schedulers' rtos.log -Quiet)) {throw 'RTOS regression failed'}
} finally {Pop-Location}
