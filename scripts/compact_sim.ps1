$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
Push-Location "$PSScriptRoot/.."
try {
  python scripts/boot.py --stage2
  if ($LASTEXITCODE) {throw 'Stage 2 build failed'}
  python scripts/boot.py --compact
  if ($LASTEXITCODE) {throw 'Compact image failed'}
  New-Item -ItemType Directory -Force build/compact_sim | Out-Null
  python verification/compact.py
  if ($LASTEXITCODE) {throw 'Test packet build failed'}
  Set-Location build/compact_sim
  Copy-Item ../compact.hex . -Force
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../rtl/ddr_bridge.sv ../../verification/mig_memory.sv ../../verification/compact_tb.sv
  if ($LASTEXITCODE) {throw 'Compact compile failed'}
  & "$bin/xelab.bat" compact_tb -timescale 1ns/1ps -s compact_test
  if ($LASTEXITCODE) {throw 'Compact elaboration failed'}
  & "$bin/xsim.bat" compact_test -runall -log compact.log
  if ($LASTEXITCODE -or !(Select-String 'PASS compact 24 KiB' compact.log -Quiet)) {throw 'Compact regression failed'}
} finally {Pop-Location}
