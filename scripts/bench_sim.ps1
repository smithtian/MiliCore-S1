$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
Push-Location "$PSScriptRoot/.."
try {
  python scripts/boot.py --ddr-bench
  if ($LASTEXITCODE) {throw 'Benchmark build failed'}
  New-Item -ItemType Directory -Force build/bench_sim | Out-Null
  python -c "import sys; sys.path.insert(0,'scripts'); from images import combine; combine('ddr_bench','build/bench_sim/demo.hex')"
  if ($LASTEXITCODE) {throw 'Benchmark image failed'}
  Set-Location build/bench_sim
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../rtl/ddr_bridge.sv ../../verification/mig_memory.sv ../../verification/bench_tb.sv
  if ($LASTEXITCODE) {throw 'Benchmark compile failed'}
  & "$bin/xelab.bat" bench_tb -timescale 1ns/1ps -s bench_test
  if ($LASTEXITCODE) {throw 'Benchmark elaboration failed'}
  & "$bin/xsim.bat" bench_test -runall -log bench.log
  if ($LASTEXITCODE -or !(Select-String 'PASS four-hart native DDR' bench.log -Quiet)) {throw 'Benchmark regression failed'}
} finally {Pop-Location}
