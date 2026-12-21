#!/usr/bin/env pwsh
# =============================================================================
# build_tizen_tv.ps1 — Build Mornye for Samsung Tizen TV (PowerShell)
# =============================================================================
# Builds a genuine, signed Tizen TV TPK package for Mornye.
#
# Prerequisites:
#   - Flutter SDK (3.50.3, pinned in .fvmrc)
#   - flutter-tizen CLI (https://github.com/flutter-tizen/flutter-tizen)
#   - Tizen Studio 10.0 (sdb, certificate tools)
#   - .NET SDK 8.0+
#
# Environment variables (optional):
#   TIZEN_STUDIO_PATH   Path to Tizen Studio (default: C:\tizen-studio)
#   FLUTTER_TIZEN_PATH  Path to flutter-tizen checkout (default: C:\flutter-tizen)
#   TIZEN_SECURITY_PROFILE  Security profile name for signing
#   TIZEN_TARGET_ARCH   Target architecture (x64, arm64, arm, x86; default: x64)
#   MORNYE_TIZEN_DEBUG  Set to "1" for debug build (default: release)
# =============================================================================
[CmdletBinding()]
param(
  [string]$ProjectRoot = (Get-Location).Path,
  [string]$TizenStudioPath = $env:TIZEN_STUDIO_PATH,
  [string]$FlutterTizenPath = $env:FLUTTER_TIZEN_PATH,
  [string]$TargetArch = $env:TIZEN_TARGET_ARCH,
  [string]$SecurityProfile = $env:TIZEN_SECURITY_PROFILE,
  [switch]$Debug = [bool]::Parse($env:MORNYE_TIZEN_DEBUG)
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# ---- Resolve paths -----------------------------------------------------------
if (-not $TizenStudioPath) { $TizenStudioPath = 'C:\tizen-studio' }
if (-not $FlutterTizenPath) { $FlutterTizenPath = 'C:\flutter-tizen' }
if (-not $TargetArch) { $TargetArch = 'x64' }

$FlutterExe = Join-Path $env:FLUTTER_ROOT 'bin\flutter.bat'
if (-not $env:FLUTTER_ROOT) {
  $FlutterExe = 'C:\flutter\bin\flutter.bat'
}
$FlutterTizenExe = Join-Path $FlutterTizenPath 'bin\flutter-tizen.bat'
$SdbExe = Join-Path $TizenStudioPath 'tools\sdb.exe'

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host " Mornye Tizen TV Build" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "Project root : $ProjectRoot"
Write-Host "Flutter-Tizen: $FlutterTizenExe"
Write-Host "Tizen Studio : $TizenStudioPath"
Write-Host "Target arch  : $TargetArch"
Write-Host "Build mode   : $($Debug ? 'debug' : 'release')"
Write-Host "============================================================"

# ---- Step 1: Detect project directory ----------------------------------------
if (-not (Test-Path $ProjectRoot)) {
  Write-Error "Project directory not found: $ProjectRoot"
  exit 1
}
Set-Location $ProjectRoot

# ---- Step 2: Check Flutter SDK -----------------------------------------------
Write-Host "`n[1/9] Checking Flutter SDK..." -ForegroundColor Yellow
if (-not (Test-Path $FlutterExe)) {
  Write-Error "Flutter SDK not found at $FlutterExe"
  exit 1
}
& $FlutterExe --version | Select-Object -First 1

# ---- Step 3: Check Flutter-Tizen installation --------------------------------
Write-Host "`n[2/9] Checking Flutter-Tizen installation..." -ForegroundColor Yellow
if (-not (Test-Path $FlutterTizenExe)) {
  Write-Error "flutter-tizen not found at $FlutterTizenExe"
  exit 1
}
& $FlutterTizenExe --version | Select-Object -First 3

# ---- Step 4: Check Tizen Studio ----------------------------------------------
Write-Host "`n[3/9] Checking Tizen Studio..." -ForegroundColor Yellow
if (-not (Test-Path $TizenStudioPath)) {
  Write-Error "Tizen Studio not found at $TizenStudioPath"
  exit 1
}
$SdkInfo = Join-Path $TizenStudioPath 'sdk.info'
if (Test-Path $SdkInfo) {
  Get-Content $SdkInfo -TotalCount 3
}

# ---- Step 5: Check dependencies -----------------------------------------------
Write-Host "`n[4/9] Checking Flutter dependencies..." -ForegroundColor Yellow
$env:PATH = "$($FlutterTizenPath)\bin;$env:PATH"
& $FlutterTizenExe pub get | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Error "flutter pub get failed"
  exit 1
}
Write-Host "Dependencies resolved."

# ---- Step 6: Check Rust backend prerequisites --------------------------------
Write-Host "`n[5/9] Checking Rust backend..." -ForegroundColor Yellow
$RustBackend = Join-Path $ProjectRoot 'rust_backend'
if (Test-Path (Join-Path $RustBackend 'Cargo.toml')) {
  Write-Host "Rust backend found at $RustBackend"
  if (-not (Get-Command rustc -ErrorAction SilentlyContinue)) {
    Write-Warning "rustc not found on PATH — Rust backend integration may be limited"
  }
} else {
  Write-Warning "Rust backend not found — skipping Rust integration"
}

# ---- Step 7: Check signing configuration --------------------------------------
Write-Host "`n[6/9] Checking signing configuration..." -ForegroundColor Yellow
$KeystoreDir = Join-Path $env:USERPROFILE 'tizen-studio-data\keystore'
$AuthorCert = Join-Path $KeystoreDir 'author\author.p12'
if (Test-Path $AuthorCert) {
  Write-Host "Author certificate found: $AuthorCert"
} else {
  Write-Warning "No author certificate found — TPK may not install on device"
  Write-Host "  Generate one with: $($TizenStudioPath)\tools\certificate-generator"
}

if (-not $SecurityProfile) {
  $SecurityProfile = 'animestream'
  Write-Host "Using default security profile: $SecurityProfile"
} else {
  Write-Host "Using security profile: $SecurityProfile"
}

# ---- Step 8: Build the TPK ----------------------------------------------------
Write-Host "`n[7/9] Building Tizen TV TPK..." -ForegroundColor Yellow
$BuildArgs = @('build', 'tpk', "--target-arch=$TargetArch")
if ($Debug) {
  $BuildArgs += '--debug'
} else {
  $BuildArgs += '--release'
}
if ($SecurityProfile) {
  $BuildArgs += @('-s', $SecurityProfile)
}

$buildOutput = & $FlutterTizenExe @BuildArgs 2>&1
$buildOutput | Write-Host

if ($LASTEXITCODE -ne 0) {
  Write-Error "TPK build failed"
  exit 1
}

# ---- Step 9: Validate the output ----------------------------------------------
Write-Host "`n[8/9] Validating TPK output..." -ForegroundColor Yellow
$TpkDir = Join-Path $ProjectRoot 'build\tizen\tpk'
$TpkFiles = Get-ChildItem $TpkDir -Filter '*.tpk' -ErrorAction SilentlyContinue
if (-not $TpkFiles) {
  Write-Error "No TPK file found in $TpkDir"
  exit 1
}
$Tpk = $TpkFiles[0]
Write-Host "TPK package : $($Tpk.FullName)"
Write-Host "TPK size    : $([math]::Round($Tpk.Length / 1MB, 2)) MB"

# Compute SHA-256
$sha = [System.Security.Cryptography.SHA256]::Create()
$stream = [System.IO.File]::OpenRead($Tpk.FullName)
$hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', ':').ToLower()
$stream.Close()
Write-Host "SHA-256     : $hash"

# Check for signing metadata
$TpkRoot = Join-Path $TpkDir 'tpkroot'
if (Test-Path (Join-Path $TpkRoot 'author-signature.xml')) {
  Write-Host "Signing     : Author signature present" -ForegroundColor Green
} else {
  Write-Warning "No author signature found — package may not install on device"
}

# ---- Summary ------------------------------------------------------------------
Write-Host "`n============================================================" -ForegroundColor Cyan
Write-Host " BUILD COMPLETE" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "Output: $($Tpk.FullName)"
Write-Host "SHA-256: $hash"
Write-Host "To install on a Tizen TV/emulator:"
Write-Host "  sdb install `"$($Tpk.FullName)`""
Write-Host ""

exit 0
