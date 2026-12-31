$ErrorActionPreference='Stop'
$bin='C:/Xilinx/Vivado/2021.1/bin'
Push-Location "$PSScriptRoot/.."
try {
  foreach($name in 'shell','hello','pulse'){
    python sdk/mc.py build "sdk/examples/$name"
    if ($LASTEXITCODE) {throw "Build failed $name"}
  }
  New-Item -ItemType Directory -Force build/shell_sim | Out-Null
  Set-Location build/shell_sim
  Copy-Item ../../verification/debug.hex . -Force
  python -c "from pathlib import Path; d=Path('../../sdk/examples/shell/out/app.bin').read_bytes(); Path('app.hex').write_text(''.join(d[i:i+16].ljust(16,bytes(1))[::-1].hex()+'\n' for i in range(0,len(d),16))); Path('modules.hex').write_text(''.join('%02x\n'%b for p in ['hello','pulse'] for b in Path('../../sdk/examples/'+p+'/out/app.mxe').read_bytes().ljust(1024,bytes(1))))"
  if ($LASTEXITCODE) {throw 'Image conversion failed'}
  & "$bin/xvlog.bat" -sv -i ../../rtl ../../rtl/rv32_core.sv ../../rtl/soc.sv ../../rtl/ddr_bridge.sv ../../verification/mig_memory.sv ../../verification/gdb_tb.sv ../../verification/shell_tb.sv
  if ($LASTEXITCODE) {throw 'Compilation failed'}
  & "$bin/xelab.bat" shell_tb -timescale 1ns/1ps -s shell_test
  if ($LASTEXITCODE) {throw 'Elaboration failed'}
  & "$bin/xsim.bat" shell_test -runall -log shell.log
  if ($LASTEXITCODE -or !(Select-String 'PASS MX01' shell.log -Quiet)) {throw 'Shell regression failed'}
} finally {Pop-Location}
