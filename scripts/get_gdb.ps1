# Windows x64 package and SHA256 from esp-idf v5.4.1 tools/tools.json.
$ErrorActionPreference='Stop'
Push-Location "$PSScriptRoot/.."
try {
  New-Item -ItemType Directory -Force build/tools | Out-Null
  $hash='5c9f211dc46daf6b96fad09d709284a0f0186fef8947d9f6edd6bca5b5ad4317'
  $url='https://github.com/espressif/binutils-gdb/releases/download/esp-gdb-v14.2_20240403/riscv32-esp-elf-gdb-14.2_20240403-x86_64-w64-mingw32.zip'
  if (!(Test-Path build/gdb.zip) -or (Get-FileHash build/gdb.zip).Hash -ne $hash) {
    curl.exe -fLS --retry 2 $url -o build/gdb.zip
    if ($LASTEXITCODE) {throw 'Download failed'}
  }
  if ((Get-FileHash build/gdb.zip).Hash -ne $hash) {throw 'GDB checksum mismatch'}
  tar.exe -xf build/gdb.zip -C build/tools
  if ($LASTEXITCODE) {throw 'Extraction failed'}
  & ./build/tools/riscv32-esp-elf-gdb/bin/riscv32-esp-elf-gdb.exe -nx -batch -ex 'show version'
  if ($LASTEXITCODE) {throw 'GDB startup failed'}
} finally {Pop-Location}
