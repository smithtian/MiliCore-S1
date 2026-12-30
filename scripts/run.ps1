param([switch]$Implement,[switch]$BareMetal,[switch]$LegacyRam)
$ErrorActionPreference='Stop'
Push-Location "$PSScriptRoot/.."
try {
  if (!(Test-Path build/tools/ziglang/zig.exe)) {
    python -m pip install --target build/tools ziglang==0.13.0 --no-deps
    if ($LASTEXITCODE) {throw 'Zig install failed'}
  }
  python scripts/firmware.py
  if ($LASTEXITCODE) {throw 'C build failed'}
  python scripts/firmware.py test
  if ($LASTEXITCODE) {throw 'assembly build failed'}
  python verification/random_alu.py
  if ($LASTEXITCODE) {throw 'ALU vectors failed'}
  & ./scripts/io_sim.ps1
  & ./scripts/debug_sim.ps1
  & ./scripts/sim.ps1
  if ($BareMetal) {
    foreach ($ext in 'elf','hex','bin') { Copy-Item "build/classic.$ext" "build/demo.$ext" -Force }
  } else {
    python scripts/rtos.py
    if ($LASTEXITCODE) {throw 'RTOS build failed'}
    python scripts/boot.py
    if ($LASTEXITCODE) {throw 'Bootloader build failed'}
    & ./scripts/rtos_sim.ps1
    & ./scripts/smp_sim.ps1
    & ./scripts/bench_sim.ps1
    & ./scripts/sdk_sim.ps1
    & ./scripts/compact_sim.ps1
    & ./scripts/smp_sim.ps1 -BareDemo
    & ./scripts/smp_sim.ps1 -DdrBoot
  }
  if ($Implement) {
    Set-Location build
    & C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source ../scripts/mig.tcl
    if ($LASTEXITCODE) {throw 'MIG generation failed'}
    $opts=@()
    if ($BareMetal -or $LegacyRam) { $opts=@('-tclargs','-legacy') }
    & C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source ../scripts/build.tcl @opts
    if ($LASTEXITCODE) {throw 'implementation failed'}
  }
} finally {Pop-Location}
