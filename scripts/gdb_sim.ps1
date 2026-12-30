param([switch]$BuildOnly)
$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
Push-Location "$PSScriptRoot/.."
try {
  python scripts/boot.py --ddr-hello
  if ($LASTEXITCODE) {throw 'ELF build failed'}
  New-Item -ItemType Directory -Force build/gdb_sim | Out-Null
  Set-Location build/gdb_sim
  Copy-Item ../../verification/debug.hex . -Force
  python -c "from pathlib import Path; d=Path('../ddr_hello.bin').read_bytes(); Path('app.hex').write_text(''.join(d[i:i+16].ljust(16,bytes(1))[::-1].hex()+'\n' for i in range(0,len(d),16)))"
  if ($LASTEXITCODE) {throw 'Image conversion failed'}
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../rtl/ddr_bridge.sv ../../verification/mig_memory.sv ../../verification/gdb_tb.sv
  if ($LASTEXITCODE) {throw 'Compile failed'}
  & "$bin/xelab.bat" gdb_tb -debug typical -timescale 1ns/1ps -s gdb_target
  if ($LASTEXITCODE) {throw 'Elaboration failed'}
  if (!$BuildOnly) {
    & "$bin/xsim.bat" gdb_target -tclbatch ../../verification/gdb_sim.tcl
    if ($LASTEXITCODE) {throw 'Simulation failed'}
  }
} finally {Pop-Location}
