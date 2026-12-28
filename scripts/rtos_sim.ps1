$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
New-Item -ItemType Directory -Force "$PSScriptRoot/../build/rtos_sim" | Out-Null
Push-Location "$PSScriptRoot/../build/rtos_sim"
try {
  Copy-Item ../demo.hex . -Force
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../rtl/ddr_bridge.sv ../../verification/mig_memory.sv ../../verification/ddr_tb.sv ../../verification/rtos_tb.sv ../../verification/boot_tb.sv ../../verification/flash_tb.sv
  if ($LASTEXITCODE) {throw 'RTOS compile failed'}
  & "$bin/xelab.bat" boot_tb -timescale 1ns/1ps -s boot_test
  if ($LASTEXITCODE) {throw 'Boot elaboration failed'}
  & "$bin/xsim.bat" boot_test -runall -log boot.log
  if ($LASTEXITCODE -or !(Select-String 'PASS boot size' boot.log -Quiet)) {throw 'Boot regression failed'}
  & "$bin/xelab.bat" flash_tb -timescale 1ns/1ps -s flash_test
  if ($LASTEXITCODE) {throw 'Flash elaboration failed'}
  & "$bin/xsim.bat" flash_test -runall -log flash.log
  if ($LASTEXITCODE -or !(Select-String 'PASS QSPI A/B' flash.log -Quiet)) {throw 'Flash regression failed'}
  & "$bin/xelab.bat" ddr_tb -timescale 1ns/1ps -s ddr_test
  if ($LASTEXITCODE) {throw 'DDR bridge elaboration failed'}
  & "$bin/xsim.bat" ddr_test -runall -log ddr.log
  if ($LASTEXITCODE -or !(Select-String 'PASS DDR calibration' ddr.log -Quiet)) {throw 'DDR bridge regression failed'}
  & "$bin/xelab.bat" rtos_tb -timescale 1ns/1ps -s rtos_test
  if ($LASTEXITCODE) {throw 'RTOS elaboration failed'}
  & "$bin/xsim.bat" rtos_test -runall -log rtos.log
  if ($LASTEXITCODE -or !(Select-String 'PASS FreeRTOS four schedulers' rtos.log -Quiet)) {throw 'RTOS regression failed'}
} finally {Pop-Location}
