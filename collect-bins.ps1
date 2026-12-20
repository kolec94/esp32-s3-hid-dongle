# Builds the firmware profiles and collects the flashable
# binaries into web\<board>\ for the ESP Web Tools installer.
#
# Requires arduino-cli at the version pinned in firmware\toolchain.env. The pinned
# esp32 core and Adafruit libraries are installed (or re-pinned) automatically.
# Pass -SkipInstall to build with whatever is already installed (versions still checked).

param([switch]$SkipInstall)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

# --- pinned toolchain (same file CI uses) ---
$tc = @{}
Get-Content (Join-Path $root 'firmware\toolchain.env') | ForEach-Object {
  if ($_ -match '^\s*([A-Z0-9_]+)="(.*)"\s*$') { $tc[$Matches[1]] = $Matches[2] }
}
$cliVer = (arduino-cli version --json | ConvertFrom-Json).VersionString
if ($cliVer -ne $tc.ARDUINO_CLI_VERSION) {
  throw "arduino-cli $cliVer found, but firmware\toolchain.env pins $($tc.ARDUINO_CLI_VERSION)"
}
if (-not $SkipInstall) {
  arduino-cli core update-index --additional-urls $tc.ESP32_INDEX_URL
  arduino-cli core install "esp32:esp32@$($tc.ESP32_CORE_VERSION)" --additional-urls $tc.ESP32_INDEX_URL
  arduino-cli lib update-index
  arduino-cli lib install --no-deps $tc.LIB_ADAFRUIT_GFX $tc.LIB_ADAFRUIT_ST77XX $tc.LIB_ADAFRUIT_BUSIO $tc.LIB_ADAFRUIT_SEESAW
}
$coreVer = ((arduino-cli core list --json | ConvertFrom-Json).platforms | Where-Object id -eq 'esp32:esp32').installed_version
if ($coreVer -ne $tc.ESP32_CORE_VERSION) {
  throw "esp32:esp32 $coreVer installed, but firmware\toolchain.env pins $($tc.ESP32_CORE_VERSION)"
}
$sketch = Join-Path $root 'firmware\keyboard-dongle'
# 16MB-flash boards (LilyGo, Geek) vs the 8MB AtomS3U
$fqbn16 = "esp32:esp32:esp32s3:USBMode=default,CDCOnBoot=cdc,PartitionScheme=app3M_fat9M_16MB,FlashSize=16M"
$fqbn8  = "esp32:esp32:esp32s3:USBMode=default,CDCOnBoot=cdc,PartitionScheme=default_8MB,FlashSize=8M"

# GCC uses this for __DATE__/__TIME__: same commit + same toolchain -> same bytes
# (last commit touching a build input, same as CI)
$env:SOURCE_DATE_EPOCH = (git -C $root log -1 --format=%ct -- firmware scripts/setup-toolchain.sh .github/workflows/build-firmware.yml)

# boot_app0 ships with the (pinned) esp32 core (same for every build)
$bootApp0 = Get-Item (Join-Path $env:LOCALAPPDATA "Arduino15\packages\esp32\hardware\esp32\$($tc.ESP32_CORE_VERSION)\tools\partitions\boot_app0.bin")

$boards = @{ '1' = 'lilygo'; '2' = 'geek'; '3' = 'atoms3u'; '4' = 'atoms3u-gamepad' }
foreach ($id in $boards.Keys) {
  $name = $boards[$id]
  $build = Join-Path $sketch "build-$name"
  $web   = Join-Path $root "web\$name"
  $fqbn  = if ($name -in @('atoms3u','atoms3u-gamepad')) { $fqbn8 } else { $fqbn16 }
  Write-Host "=== Building $name (BOARD=$id) ==="
  arduino-cli compile --fqbn $fqbn --build-property "compiler.cpp.extra_flags=-DBOARD=$id" --output-dir $build $sketch
  New-Item -ItemType Directory -Force $web | Out-Null
  Copy-Item (Join-Path $build '*.ino.bin')            (Join-Path $web 'firmware.bin')   -Force
  Copy-Item (Join-Path $build '*.ino.bootloader.bin') (Join-Path $web 'bootloader.bin') -Force
  Copy-Item (Join-Path $build '*.ino.partitions.bin') (Join-Path $web 'partitions.bin') -Force
  Copy-Item $bootApp0.FullName                        (Join-Path $web 'boot_app0.bin') -Force
}
Write-Host "Done. Each web firmware profile contains the 4 flashable binaries."
