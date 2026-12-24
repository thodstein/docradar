# Builds the DocRadar Portable package for Windows (W1):
#   1. Flutter Web client (release)
#   2. Flutter Windows application (release)
#   3. Copies build\web -> web_client next to docradar.exe
#   4. Adds portable.mode and an empty data\ folder
#   5. Packs dist\DocRadar_Portable_Win64.zip
#
# Portable mode keeps the database, vault, blobs, config, logs and temp files
# strictly inside .\data next to docradar.exe — no %APPDATA%, no registry,
# no installation and no administrator rights required.
param(
    [string]$OutputDir = "dist",
    [switch]$SkipWeb,
    [switch]$SkipWindows,
    [switch]$SkipPubGet
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Invoke-Checked {
    param([scriptblock]$Action, [string]$Label)
    & $Action
    if ($LASTEXITCODE -ne 0) {
        throw "$Label failed with exit code $LASTEXITCODE"
    }
}

if (-not $SkipPubGet) {
    Write-Host "[1/5] flutter pub get"
    Invoke-Checked { flutter pub get } "flutter pub get"
}

if (-not $SkipWeb) {
    Write-Host "[2/5] flutter build web --release --no-web-resources-cdn"
    Invoke-Checked { flutter build web --release --no-web-resources-cdn } "flutter build web"
}

if (-not $SkipWindows) {
    Write-Host "[3/5] flutter build windows --release"
    Invoke-Checked { flutter build windows --release } "flutter build windows"
}

$releaseDir = Join-Path $root "build\windows\x64\runner\Release"
if (-not (Test-Path $releaseDir)) {
    throw "Windows release build not found: $releaseDir"
}

$portableDir = Join-Path $root "build\portable\DocRadar_Portable_Win64"
if (Test-Path $portableDir) {
    Remove-Item $portableDir -Recurse -Force
}
New-Item -ItemType Directory -Path $portableDir -Force | Out-Null
Copy-Item -Path (Join-Path $releaseDir "*") -Destination $portableDir -Recurse -Force

$webDir = Join-Path $root "build\web"
$webClientDir = Join-Path $portableDir "web_client"
if (Test-Path $webDir) {
    Copy-Item -Path $webDir -Destination $webClientDir -Recurse -Force
} else {
    Write-Warning "build\web not found; the embedded server will serve a fallback page until the web client is built."
    New-Item -ItemType Directory -Path $webClientDir -Force | Out-Null
}

New-Item -ItemType File -Path (Join-Path $portableDir "portable.mode") -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $portableDir "data") -Force | Out-Null

$distDir = Join-Path $root $OutputDir
if (-not (Test-Path $distDir)) {
    New-Item -ItemType Directory -Path $distDir -Force | Out-Null
}
$zipPath = Join-Path $distDir "DocRadar_Portable_Win64.zip"
if (Test-Path $zipPath) {
    Remove-Item $zipPath -Force
}
Write-Host "[5/5] packing $zipPath"
Compress-Archive -Path (Join-Path $portableDir "*") -DestinationPath $zipPath -CompressionLevel Optimal

$size = (Get-Item $zipPath).Length
Write-Host "Portable package ready: $zipPath ($size bytes)"
