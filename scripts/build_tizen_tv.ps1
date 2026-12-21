#!/usr/bin/env pwsh
# =============================================================================
# build_tizen_tv.ps1 - Build Mornye for Samsung Tizen TV (PowerShell 5.1+)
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
#   TIZEN_STUDIO_PATH      Path to Tizen Studio (default: C:\tizen-studio)
#   FLUTTER_TIZEN_PATH     Path to flutter-tizen checkout (default: C:\flutter-tizen)
#   TIZEN_SECURITY_PROFILE Security profile name for signing
#   TIZEN_TARGET_ARCH      Target architecture (x64, arm64, arm, x86; default: x64)
#   MORNYE_TIZEN_DEBUG     Set to 1 for a debug build (default: release)
# =============================================================================
[CmdletBinding()]
param(
  [string]$ProjectRoot = (Get-Location).Path,
  [string]$TizenStudioPath = $env:TIZEN_STUDIO_PATH,
  [string]$FlutterTizenPath = $env:FLUTTER_TIZEN_PATH,
  [string]$TargetArch = $env:TIZEN_TARGET_ARCH,
  [string]$SecurityProfile = $env:TIZEN_SECURITY_PROFILE,
  [switch]$DebugBuild
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ($env:MORNYE_TIZEN_DEBUG -eq '1') { $DebugBuild = $true }

# ---- Resolve paths ---------------------------------------------------------
if (-not $TizenStudioPath) { $TizenStudioPath = 'C:\tizen-studio' }
if (-not $FlutterTizenPath) { $FlutterTizenPath = 'C:\flutter-tizen' }
if (-not $TargetArch) { $TargetArch = 'x64' }

$FlutterExe = 'C:\flutter\bin\flutter.bat'
if ($env:FLUTTER_ROOT) { $FlutterExe = Join-Path $env:FLUTTER_ROOT 'bin\flutter.bat' }
$FlutterTizenExe = Join-Path $FlutterTizenPath 'bin\flutter-tizen.bat'

$PackageId = 'com.zarz.mornye'
$BuildModeLabel = 'release'
if ($DebugBuild) { $BuildModeLabel = 'debug' }

Write-Host '============================================================' -ForegroundColor Cyan
Write-Host ' Mornye Tizen TV Build' -ForegroundColor Cyan
Write-Host '============================================================' -ForegroundColor Cyan
Write-Host "Project root : $ProjectRoot"
Write-Host "Flutter-Tizen: $FlutterTizenExe"
Write-Host "Tizen Studio : $TizenStudioPath"
Write-Host "Target arch  : $TargetArch"
Write-Host "Build mode   : $BuildModeLabel"
Write-Host '============================================================'

# ---- Step 1: Detect project directory --------------------------------------
if (-not (Test-Path $ProjectRoot)) {
  Write-Error "Project directory not found: $ProjectRoot"
  exit 1
}
Set-Location $ProjectRoot

# ---- Step 2: Check Flutter SDK ---------------------------------------------
Write-Host ''
Write-Host '[1/9] Checking Flutter SDK...' -ForegroundColor Yellow
if (-not (Test-Path $FlutterExe)) {
  Write-Error "Flutter SDK not found at $FlutterExe"
  exit 1
}
& $FlutterExe --version | Select-Object -First 1

# ---- Step 3: Check Flutter-Tizen installation ------------------------------
Write-Host ''
Write-Host '[2/9] Checking Flutter-Tizen installation...' -ForegroundColor Yellow
if (-not (Test-Path $FlutterTizenExe)) {
  Write-Error "flutter-tizen not found at $FlutterTizenExe"
  exit 1
}
& $FlutterTizenExe --version | Select-Object -First 3

# ---- Step 4: Check Tizen Studio --------------------------------------------
Write-Host ''
Write-Host '[3/9] Checking Tizen Studio...' -ForegroundColor Yellow
if (-not (Test-Path $TizenStudioPath)) {
  Write-Error "Tizen Studio not found at $TizenStudioPath"
  exit 1
}
$SdkInfo = Join-Path $TizenStudioPath 'sdk.info'
if (Test-Path $SdkInfo) { Get-Content $SdkInfo -TotalCount 3 }

# ---- Step 5: Check dependencies -------------------------------------------
Write-Host ''
Write-Host '[4/9] Checking Flutter dependencies...' -ForegroundColor Yellow
$env:PATH = (Join-Path $FlutterTizenPath 'bin') + ';' + $env:PATH
& $FlutterTizenExe pub get | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Error 'flutter pub get failed'
  exit 1
}
Write-Host 'Dependencies resolved.'

# ---- Step 6: Check Rust backend prerequisites ------------------------------
Write-Host ''
Write-Host '[5/9] Checking Rust backend...' -ForegroundColor Yellow
$BackendDir = Join-Path $ProjectRoot 'rust_backend'
if (Test-Path (Join-Path $BackendDir 'Cargo.toml')) {
  Write-Host "Rust backend found at $BackendDir"
  if (-not (Get-Command rustc -ErrorAction SilentlyContinue)) {
    Write-Warning 'rustc not found on PATH - Rust backend integration may be limited'
  }
} else {
  Write-Warning 'Rust backend not found - skipping Rust integration'
}

# ---- Step 7: Check signing configuration -----------------------------------
Write-Host ''
Write-Host '[6/9] Checking signing configuration...' -ForegroundColor Yellow
$KeystoreDir = Join-Path $env:USERPROFILE 'tizen-studio-data\keystore'
$AuthorCert = Join-Path $KeystoreDir 'author\author.p12'
if (Test-Path $AuthorCert) {
  Write-Host "Author certificate found: $AuthorCert"
} else {
  Write-Warning 'No author certificate found - TPK may not install on device'
}
if (-not $SecurityProfile) {
  $SecurityProfile = 'animestream'
  Write-Host "Using default security profile: $SecurityProfile"
} else {
  Write-Host "Using security profile: $SecurityProfile"
}

# ---- Step 8: Build the TPK -------------------------------------------------
Write-Host ''
Write-Host '[7/9] Building Tizen TV TPK...' -ForegroundColor Yellow
# The incremental .NET build keeps a previously packaged native library in
# tizen/bin when the architecture switches (e.g. x64 after ARM), which would
# install a backend of the wrong ELF class. Clean the intermediates first.
Remove-Item -Recurse -Force (Join-Path $ProjectRoot 'tizen\bin'), (Join-Path $ProjectRoot 'tizen\obj') -ErrorAction SilentlyContinue
$BuildArgs = @('build', 'tpk', ('--target-arch=' + $TargetArch))
if ($DebugBuild) { $BuildArgs += '--debug' } else { $BuildArgs += '--release' }
if ($SecurityProfile) { $BuildArgs += @('-s', $SecurityProfile) }

# flutter-tizen writes advisory lines to stderr; with Stop they would abort.
$ErrorActionPreference = 'Continue'
& $FlutterTizenExe @BuildArgs 2>&1 | Write-Host
$buildExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($buildExit -ne 0) {
  Write-Error 'TPK build failed'
  exit 1
}

# ---- Step 9: Validate the output -------------------------------------------
Write-Host ''
Write-Host '[8/9] Validating TPK output...' -ForegroundColor Yellow
$TpkDir = Join-Path $ProjectRoot 'build\tizen\tpk'
$TpkFiles = Get-ChildItem $TpkDir -Filter '*.tpk' -ErrorAction SilentlyContinue
if (-not $TpkFiles) {
  Write-Error "No TPK file found in $TpkDir"
  exit 1
}
$Tpk = $TpkFiles[0]
Write-Host "TPK package : $($Tpk.FullName)"
Write-Host "TPK size    : $([math]::Round($Tpk.Length / 1MB, 2)) MB"

$TpkRoot = Join-Path $TpkDir 'tpkroot'
if (Test-Path (Join-Path $TpkRoot 'author-signature.xml')) {
  Write-Host 'Signing     : Author signature present' -ForegroundColor Green
} else {
  Write-Warning 'No author signature found - package may not install on device'
}

# flutter-tizen rewrites NativeAssetsManifest.json to
# /opt/usr/globalapps/<packageId>/lib, but Tizen 10 installs apps under
# /opt/usr/apps/<packageId>/, so bundled native assets (libsqlite3.so) fail
# to dlopen at runtime. That manifest is not covered by the TPK signatures,
# so it can be corrected after signing without invalidating them.
Write-Host ''
Write-Host '[9/9] Patching native-assets manifest paths...' -ForegroundColor Yellow
$TarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
$Work = Join-Path $env:TEMP ("mornye_tpk_patch_" + $PID)
New-Item -ItemType Directory -Force $Work | Out-Null
& $TarExe -xf $Tpk.FullName -C $Work 'res/flutter_assets/NativeAssetsManifest.json'
$ManifestRel = 'res/flutter_assets/NativeAssetsManifest.json'
$Manifest = Join-Path $Work 'res\flutter_assets\NativeAssetsManifest.json'
if (Test-Path $Manifest) {
  $content = Get-Content $Manifest -Raw
  $oldPath = '/opt/usr/globalapps/' + $PackageId + '/lib'
  $newPath = '/opt/usr/apps/' + $PackageId + '/lib'
  $patched = $content.Replace($oldPath, $newPath)
  if ($patched -ne $content) {
    Set-Content -Path $Manifest -Value $patched -NoNewline
    & $TarExe -uf $Tpk.FullName -C $Work $ManifestRel
    if ($LASTEXITCODE -ne 0) {
      Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue
      Write-Error 'Failed to update TPK with patched manifest'
      exit 1
    }
    Write-Host "Native-assets paths corrected to $newPath"
  } else {
    Write-Host 'No globalapps path found; nothing to patch.'
  }
} else {
  Write-Warning 'NativeAssetsManifest.json not found in TPK; skipping.'
}
Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue

# ---- Summary --------------------------------------------------------------
$sha = [System.Security.Cryptography.SHA256]::Create()
$stream = [System.IO.File]::OpenRead($Tpk.FullName)
$hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', ':').ToLower()
$stream.Close()

Write-Host ''
Write-Host '============================================================' -ForegroundColor Cyan
Write-Host ' BUILD COMPLETE' -ForegroundColor Cyan
Write-Host '============================================================' -ForegroundColor Cyan
Write-Host "Output: $($Tpk.FullName)"
Write-Host "SHA-256: $hash"
Write-Host 'To install on a Tizen TV/emulator:'
Write-Host ('  sdb install "' + $Tpk.FullName + '"')
Write-Host ''

exit 0
