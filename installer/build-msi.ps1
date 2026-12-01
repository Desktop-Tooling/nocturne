param(
  [string]$Version = "",
  [ValidateSet("x64", "arm64")]
  [string]$Arch = "x64",
  [string]$BinDir = "bin",
  [string]$OutDir = "dist"
)

$ErrorActionPreference = "Stop"

if (-not $Version) {
  $Version = (Get-Content -Raw "views/version.txt").Trim()
}

# MSI ProductVersion must be numeric Major.Minor.Patch (no prerelease suffix).
$msiVersion = ($Version -replace '^v', '' -replace '-.*$', '')
if ($msiVersion -notmatch '^\d+\.\d+\.\d+(\.\d+)?$') {
  throw "Invalid MSI version '$msiVersion' derived from '$Version'"
}

$exePath = Join-Path $BinDir "nocturne.exe"
if (-not (Test-Path $exePath)) {
  throw "Expected binary at '$exePath'. Run 'dub build --build=release' first."
}

$hasFreetype = if (Test-Path (Join-Path $BinDir "libfreetype-6.dll")) { "1" } else { "0" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$fileVersion = $Version -replace '^v', ''
$outMsi = Join-Path $OutDir "nocturne-$fileVersion-windows-$Arch.msi"

$wixArgs = @(
  "build",
  "installer/nocturne.wxs",
  "-arch", $Arch,
  "-d", "Version=$msiVersion",
  "-d", "BinDir=$BinDir",
  "-d", "HasFreetype=$hasFreetype",
  "-o", $outMsi
)

Write-Host "Running: wix $($wixArgs -join ' ')"
& wix @wixArgs
if ($LASTEXITCODE -ne 0) {
  exit $LASTEXITCODE
}

Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $OutDir "*.wixpdb")
Write-Host "Built MSI: $outMsi"
