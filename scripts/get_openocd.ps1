# Optional host DMI experiment. ESP-IDF v5.4.1 official Windows archive.
$ErrorActionPreference='Stop'
Push-Location "$PSScriptRoot/.."
try {
  New-Item -ItemType Directory -Force build/tools | Out-Null
  $hash='5e7b2fd1947d3a8625f6a11db7a2340cf2f41ff4c61284c022c7d7c32b18780a'
  $url='https://github.com/espressif/openocd-esp32/releases/download/v0.12.0-esp32-20241016/openocd-esp32-win64-0.12.0-esp32-20241016.zip'
  if (!(Test-Path build/openocd.zip) -or (Get-FileHash build/openocd.zip).Hash -ne $hash) {
    curl.exe -fLS --retry 2 $url -o build/openocd.zip
    if ($LASTEXITCODE) {throw 'Download failed'}
  }
  if ((Get-FileHash build/openocd.zip).Hash -ne $hash) {throw 'OpenOCD checksum mismatch'}
  tar.exe -xf build/openocd.zip -C build/tools
  if ($LASTEXITCODE) {throw 'Extraction failed'}
} finally {Pop-Location}
