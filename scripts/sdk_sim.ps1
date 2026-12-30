$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
Push-Location "$PSScriptRoot/.."
try {
  New-Item -ItemType Directory -Force build/examples_sim | Out-Null
  Set-Location build/examples_sim
  Copy-Item ../../verification/debug.hex . -Force
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../rtl/ddr_bridge.sv ../../verification/mig_memory.sv ../../verification/gdb_tb.sv ../../verification/sdk_tb.sv
  if ($LASTEXITCODE) {throw 'Compile failed'}
  & "$bin/xelab.bat" sdk_tb -timescale 1ns/1ps -s kit
  if ($LASTEXITCODE) {throw 'Elaboration failed'}
  foreach ($name in 'blink','loopback','cpp','smp') {
    python ../../sdk/mc.py build "../../sdk/examples/$name"
    if ($LASTEXITCODE) {throw 'SDK build failed'}
    python -c "from pathlib import Path; d=Path('../../sdk/examples/$name/out/app.bin').read_bytes(); Path('app.hex').write_text(''.join(d[i:i+16].ljust(16,bytes(1))[::-1].hex()+'\n' for i in range(0,len(d),16)))"
    if ($LASTEXITCODE) {throw 'Image conversion failed'}
    $led=@{blink=0;cpp=1;loopback=3;smp=3}[$name]
    Set-Content led.hex $led -Encoding ascii
    & "$bin/xsim.bat" kit -runall -log "$name.log"
    if ($LASTEXITCODE -or !(Select-String 'PASS SDK LED' "$name.log" -Quiet)) {throw "$name failed"}
  }
} finally {Pop-Location}
