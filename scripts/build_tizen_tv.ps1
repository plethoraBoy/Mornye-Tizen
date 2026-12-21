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
#   TIZEN_TARGET_ARCH      Required target architecture (arm, arm64, x64, or x86)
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
if (-not $TargetArch) {
  Write-Error 'Set -TargetArch explicitly. Use arm or arm64 for a physical Samsung TV; x64 is for the 64-bit emulator.'
  exit 1
}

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
Write-Host '[1/10] Checking Flutter SDK...' -ForegroundColor Yellow
if (-not (Test-Path $FlutterExe)) {
  Write-Error "Flutter SDK not found at $FlutterExe"
  exit 1
}
$ErrorActionPreference = 'Continue'
& $FlutterExe --version | Select-Object -First 1
$ErrorActionPreference = 'Stop'

# ---- Step 3: Check Flutter-Tizen installation ------------------------------
Write-Host ''
Write-Host '[2/10] Checking Flutter-Tizen installation...' -ForegroundColor Yellow
if (-not (Test-Path $FlutterTizenExe)) {
  Write-Error "flutter-tizen not found at $FlutterTizenExe"
  exit 1
}
$ErrorActionPreference = 'Continue'
& $FlutterTizenExe --version | Select-Object -First 3
$ErrorActionPreference = 'Stop'

# ---- Step 4: Check Tizen Studio --------------------------------------------
Write-Host ''
Write-Host '[3/10] Checking Tizen Studio...' -ForegroundColor Yellow
if (-not (Test-Path $TizenStudioPath)) {
  Write-Error "Tizen Studio not found at $TizenStudioPath"
  exit 1
}
$SdkInfo = Join-Path $TizenStudioPath 'sdk.info'
if (Test-Path $SdkInfo) { Get-Content $SdkInfo -TotalCount 3 }

# ---- Step 5: Check dependencies -------------------------------------------
Write-Host ''
Write-Host '[4/10] Checking Flutter dependencies...' -ForegroundColor Yellow
$env:PATH = (Join-Path $FlutterTizenPath 'bin') + ';' + $env:PATH
# flutter-tizen writes advisory lines to stderr; with Stop they would abort.
$ErrorActionPreference = 'Continue'
& $FlutterTizenExe pub get 2>&1 | Out-Null
$pubExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($pubExit -ne 0) {
  Write-Error 'flutter pub get failed'
  exit 1
}
Write-Host 'Dependencies resolved.'

# ---- Step 6: Check Rust backend prerequisites ------------------------------
Write-Host ''
Write-Host '[5/10] Checking Rust backend...' -ForegroundColor Yellow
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
Write-Host '[6/10] Checking signing configuration...' -ForegroundColor Yellow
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

# ---- Step 7: Stage native libraries for the target architecture ------------
Write-Host ''
Write-Host '[7/10] Staging native libraries...' -ForegroundColor Yellow

$NativeLibDir = Join-Path $ProjectRoot 'tizen\native\lib'
New-Item -ItemType Directory -Force $NativeLibDir | Out-Null
# Drop libraries staged for a previous target so the TPK never mixes ABIs.
Get-ChildItem $NativeLibDir -Filter '*.so' -ErrorAction SilentlyContinue | Remove-Item -Force

$RustTriple = switch ($TargetArch) {
  'x64'   { 'x86_64-unknown-linux-gnu' }
  'arm'   { 'armv7-unknown-linux-gnueabi' }
  'arm64' { 'aarch64-unknown-linux-gnu' }
  default { '' }
}
if (-not $RustTriple) {
  Write-Error "Unsupported Tizen target architecture '$TargetArch' (expected x64, arm, or arm64)."
  exit 1
}

$BackendSource = Join-Path $BackendDir "target\$RustTriple\release\libmornye_desktop.so"
if (-not (Test-Path $BackendSource)) {
  Write-Error ("Rust backend for $TargetArch not found at $BackendSource. Build it first with scripts\build_rust_backend_tizen.ps1 -TargetArch $TargetArch")
  exit 1
}
Copy-Item -Force $BackendSource (Join-Path $NativeLibDir 'libmornye_desktop.so')
Write-Host "Rust backend  : $BackendSource"

# Build SQLite with the matching Tizen toolchain for BOTH ARM targets.
# The sqlite3 Dart package's prebuilt Linux ARM assets may not match Tizen's
# ABI; in particular, 32-bit Tizen ARM uses the soft-float ABI.
switch ($TargetArch) {
  'arm' {
    $ToolPrefix = 'arm-linux-gnueabi'
    $RootstrapPattern = '*device.core'
    $ArchLabel = '32-bit ARM soft-float'
  }
  'arm64' {
    $ToolPrefix = 'aarch64-linux-gnu'
    $RootstrapPattern = '*device64.core'
    $ArchLabel = '64-bit AArch64'
  }
  default {
    Write-Error "Internal SQLite staging error for target '$TargetArch'."
    exit 1
  }
}

$GccToolDir = Get-ChildItem (Join-Path $TizenStudioPath 'tools') -Directory -Filter "$ToolPrefix-gcc-*" -ErrorAction SilentlyContinue |
  Sort-Object { [version](($_.Name -replace '^.*-gcc-', '')) } -Descending |
  Select-Object -First 1
if (-not $GccToolDir) {
  Write-Error "Tizen $ArchLabel GCC toolchain ($ToolPrefix) not found under $TizenStudioPath\tools"
  exit 1
}

$SqliteGcc = Join-Path $GccToolDir.FullName "bin\$ToolPrefix-gcc.exe"
$SqliteReadelf = Join-Path $GccToolDir.FullName "bin\$ToolPrefix-readelf.exe"
$SqliteNm = Join-Path $GccToolDir.FullName "bin\$ToolPrefix-nm.exe"
foreach ($tool in @($SqliteGcc, $SqliteReadelf, $SqliteNm)) {
  if (-not (Test-Path $tool)) {
    Write-Error "Required Tizen SQLite build/validation tool not found: $tool"
    exit 1
  }
}

$Rootstrap = $null
$PlatformDirs = Get-ChildItem (Join-Path $TizenStudioPath 'platforms') -Directory -Filter 'tizen-*' -ErrorAction SilentlyContinue |
  Where-Object { $_.Name -match '^tizen-\d+(\.\d+)*$' } |
  Sort-Object { [version](($_.Name -replace '^tizen-', '')) } -Descending
foreach ($PlatformDir in $PlatformDirs) {
  $RootstrapDir = Join-Path $PlatformDir.FullName 'tizen\rootstraps'
  $candidate = Get-ChildItem $RootstrapDir -Directory -Filter $RootstrapPattern -ErrorAction SilentlyContinue |
    Select-Object -First 1
  if ($candidate) { $Rootstrap = $candidate; break }
}
if (-not $Rootstrap) {
  Write-Error "Tizen $ArchLabel device rootstrap ($RootstrapPattern) not found under $TizenStudioPath\platforms"
  exit 1
}

# Resolve the libsqlite3-sys version used by the Rust backend and find its
# bundled SQLite amalgamation in the Cargo registry.
$CargoLock = Get-Content (Join-Path $BackendDir 'Cargo.lock') -Raw
$SqliteVersion = ''
if ($CargoLock -match 'name = "libsqlite3-sys"\r?\nversion = "([^"]+)"') {
  $SqliteVersion = $Matches[1]
}
$CargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
$SqliteCandidates = Get-ChildItem (Join-Path $CargoHome 'registry\src') -Directory -ErrorAction SilentlyContinue |
  ForEach-Object { Get-ChildItem $_.FullName -Directory -Filter 'libsqlite3-sys-*' -ErrorAction SilentlyContinue } |
  Where-Object { $SqliteVersion -eq '' -or $_.Name -eq "libsqlite3-sys-$SqliteVersion" } |
  ForEach-Object { Join-Path $_.FullName 'sqlite3\sqlite3.c' } |
  Where-Object { Test-Path $_ } |
  Sort-Object -Descending
$SqliteSource = $SqliteCandidates | Select-Object -First 1
if (-not $SqliteSource) {
  Write-Error "SQLite amalgamation not found in $CargoHome\registry\src (expected libsqlite3-sys-$SqliteVersion\sqlite3\sqlite3.c). Run a Rust backend build first."
  exit 1
}

# Mirrors the sqlite3 Dart package's default defines plus
# SQLITE_ENABLE_COLUMN_METADATA, which requires dropping SQLITE_OMIT_DECLTYPE.
$SqliteDefines = @(
  'SQLITE_ENABLE_DBSTAT_VTAB',
  'SQLITE_ENABLE_FTS5',
  'SQLITE_ENABLE_RTREE',
  'SQLITE_ENABLE_MATH_FUNCTIONS',
  'SQLITE_DQS=0',
  'SQLITE_DEFAULT_MEMSTATUS=0',
  'SQLITE_TEMP_STORE=2',
  'SQLITE_MAX_EXPR_DEPTH=0',
  'SQLITE_STRICT_SUBTYPE=1',
  'SQLITE_OMIT_AUTHORIZATION',
  'SQLITE_OMIT_DEPRECATED',
  'SQLITE_OMIT_PROGRESS_CALLBACK',
  'SQLITE_OMIT_SHARED_CACHE',
  'SQLITE_OMIT_TCL_VARIABLE',
  'SQLITE_USE_ALLOCA',
  'SQLITE_ENABLE_SESSION',
  'SQLITE_ENABLE_PREUPDATE_HOOK',
  'SQLITE_UNTESTABLE',
  'SQLITE_HAVE_ISNAN',
  'SQLITE_HAVE_LOCALTIME_R',
  'SQLITE_HAVE_LOCALTIME_S',
  'SQLITE_HAVE_MALLOC_USABLE_SIZE',
  'SQLITE_HAVE_STRCHRNUL',
  'SQLITE_ENABLE_COLUMN_METADATA',
  'SQLITE_THREADSAFE=1'
)
$SqliteOut = Join-Path $NativeLibDir 'libsqlite3.so'
$SqliteTmp = Join-Path $env:TEMP ("mornye_libsqlite3_" + $TargetArch + "_" + $PID + ".so")
$SqliteArgs = @('-shared', '-fPIC', '-O2', ("--sysroot=" + $Rootstrap.FullName), '-Wl,-soname,libsqlite3.so')
foreach ($define in $SqliteDefines) { $SqliteArgs += ("-D" + $define) }
$SqliteArgs += @($SqliteSource, '-o', $SqliteTmp, '-lpthread', '-ldl', '-lm')

Write-Host "Building Tizen $ArchLabel libsqlite3.so from $SqliteSource ..."
$ErrorActionPreference = 'Continue'
& $SqliteGcc @SqliteArgs 2>&1 | Write-Host
$sqliteExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($sqliteExit -ne 0 -or -not (Test-Path $SqliteTmp)) {
  Remove-Item -Force $SqliteTmp -ErrorAction SilentlyContinue
  Write-Error "Failed to build libsqlite3.so for Tizen $ArchLabel"
  exit 1
}
Move-Item -Force $SqliteTmp $SqliteOut

# Verify ELF class, machine, ABI and all symbols used by sqlite3 FFI.
$ErrorActionPreference = 'Continue'
$ElfHeader = (& $SqliteReadelf -h $SqliteOut 2>&1) -join "`n"
$readelfExit = $LASTEXITCODE
$ElfDynamic = (& $SqliteReadelf -d $SqliteOut 2>&1) -join "`n"
$dynamicExit = $LASTEXITCODE
$Defined = (& $SqliteNm -D --defined-only $SqliteOut 2>&1) -join "`n"
$nmExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($readelfExit -ne 0 -or $dynamicExit -ne 0 -or $nmExit -ne 0) {
  Write-Error "ELF validation tools failed for Tizen $ArchLabel libsqlite3.so"
  exit 1
}

if ($TargetArch -eq 'arm') {
  if ($ElfHeader -notmatch 'Machine:\s+ARM') {
    Write-Error 'libsqlite3.so is not an ARM ELF binary'
    exit 1
  }
  if ($ElfHeader -notmatch 'soft-float') {
    Write-Error 'libsqlite3.so was not built with the required soft-float ARM ABI'
    exit 1
  }
  if ($ElfDynamic -match 'armhf') {
    Write-Error 'libsqlite3.so references the incompatible hard-float ARM loader'
    exit 1
  }
} elseif ($TargetArch -eq 'arm64') {
  if ($ElfHeader -notmatch 'Class:\s+ELF64') {
    Write-Error 'libsqlite3.so is not ELF64 for Tizen ARM64'
    exit 1
  }
  if ($ElfHeader -notmatch 'Machine:\s+AArch64') {
    Write-Error 'libsqlite3.so is not an AArch64 ELF binary'
    exit 1
  }
}

foreach ($symbol in @('sqlite3_initialize', 'sqlite3_open_v2', 'sqlite3session_create', 'sqlite3changeset_apply', 'sqlite3_column_table_name')) {
  if ($Defined -notmatch ('\b' + [regex]::Escape($symbol) + '\b')) {
    Write-Error "Tizen $ArchLabel libsqlite3.so is missing required symbol $symbol"
    exit 1
  }
}
Write-Host "SQLite        : Tizen $ArchLabel libsqlite3.so staged and ABI-validated"

# ---- Step 8: Build the TPK -------------------------------------------------
Write-Host ''
Write-Host '[8/10] Building Tizen TV TPK...' -ForegroundColor Yellow
# The incremental .NET build keeps a previously packaged native library in
# tizen/bin when the architecture switches (e.g. x64 after ARM), which would
# install a backend of the wrong ELF class. Clean the intermediates first.
Remove-Item -Recurse -Force (Join-Path $ProjectRoot 'tizen\bin'), (Join-Path $ProjectRoot 'tizen\obj') -ErrorAction SilentlyContinue
$BuildArgs = @('build', 'tpk', '--device-profile=tv', ('--target-arch=' + $TargetArch), ('--dart-define=TIZEN_TARGET_ARCH=' + $TargetArch))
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
Write-Host '[9/10] Validating TPK output...' -ForegroundColor Yellow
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
if ($TargetArch -in @('arm', 'arm64')) {
  $StagedSqlite = Join-Path $NativeLibDir 'libsqlite3.so'
  $PackagedSqlite = Join-Path $TpkRoot 'lib\libsqlite3.so'
  if (-not (Test-Path $PackagedSqlite)) {
    Write-Error "TPK is missing lib/libsqlite3.so for $TargetArch. Expected staged file: $StagedSqlite"
    exit 1
  }
  $StagedSqliteHash = (Get-FileHash -Path $StagedSqlite -Algorithm SHA256).Hash
  $PackagedSqliteHash = (Get-FileHash -Path $PackagedSqlite -Algorithm SHA256).Hash
  if ($StagedSqliteHash -ne $PackagedSqliteHash) {
    Write-Error "SQLite library inside the TPK differs from the Tizen-built library. staged=$StagedSqliteHash packaged=$PackagedSqliteHash"
    exit 1
  }
  Write-Host "TPK SQLite   : $TargetArch library present; SHA-256 matches staged binary" -ForegroundColor Green
}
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
Write-Host '[10/10] Patching native-assets manifest paths...' -ForegroundColor Yellow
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
  # Guard: a globalapps path in the shipped manifest breaks every native
  # asset (SQLite, SMB) at runtime, so never let such a package ship.
  if ($patched -match '/opt/usr/globalapps/') {
    Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue
    Write-Error 'NativeAssetsManifest.json still references /opt/usr/globalapps; native assets would fail to load.'
    exit 1
  }
  Write-Host 'Native-assets manifest verified: no globalapps paths.'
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
