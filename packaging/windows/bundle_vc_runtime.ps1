# Copy the Visual C++ runtime next to actdeck.exe so a clean Windows machine can
# start the app without installing the VC++ redistributable first.
#
# The DLLs are the redistributable runtime files Microsoft allows app-local
# deployment of. Run this after `flutter build windows --release`, before zipping
# or compiling the Inno Setup installer.
param(
  [string]$ReleaseDir = "build\windows\x64\runner\Release"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $ReleaseDir)) {
  throw "Không tìm thấy thư mục build: $ReleaseDir. Chạy flutter build windows --release trước."
}

$required = @("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll")
$optional = @("msvcp140_1.dll", "msvcp140_2.dll", "concrt140.dll")

function Find-Runtime([string]$name) {
  if ($env:VCToolsRedistDir) {
    $crt = Join-Path $env:VCToolsRedistDir "x64\Microsoft.VC143.CRT"
    $candidate = Join-Path $crt $name
    if (Test-Path $candidate) { return $candidate }
  }
  $system = Join-Path $env:WINDIR "System32\$name"
  if (Test-Path $system) { return $system }
  return $null
}

foreach ($name in $required) {
  $source = Find-Runtime $name
  if (-not $source) {
    throw "Thiếu $name trên máy build. Cài Visual Studio Build Tools kèm C++ runtime."
  }
  Copy-Item $source (Join-Path $ReleaseDir $name) -Force
  Write-Host "Đã thêm $name"
}

foreach ($name in $optional) {
  $source = Find-Runtime $name
  if ($source) {
    Copy-Item $source (Join-Path $ReleaseDir $name) -Force
    Write-Host "Đã thêm $name"
  }
}
