# Cross-compile the Rust desktop backend (libmornye_desktop.so) for Tizen
# using Tizen Studio's GCC toolchains and device/emulator rootstraps.
#
# The output lands in rust_backend\target\<triple>\release\libmornye_desktop.so
# and is staged into tizen\native\lib by scripts\build_tizen_tv.ps1.
#
# Usage, from the repository root:
#   pwsh scripts\build_rust_backend_tizen.ps1 -TargetArch arm
#   pwsh scripts\build_rust_backend_tizen.ps1 -TargetArch x64
#
# Requirements: rustup (toolchain pinned by rust_backend\rust-toolchain.toml),
# Tizen Studio 10.0 with the matching GCC toolchain + rootstrap installed.

[CmdletBinding()]
param(
  [ValidateSet('x64', 'arm', 'arm64')]
  [string]$TargetArch = 'x64',
  [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot),
  [string]$TizenStudioPath = $env:TIZEN_STUDIO_PATH
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $TizenStudioPath) { $TizenStudioPath = 'C:\tizen-studio' }

$configs = @{
  'x64' = @{
    Triple       = 'x86_64-unknown-linux-gnu'
    ToolPrefix   = 'x86_64-linux-gnu'
    Rootstrap    = 'tizen-10.0-emulator64.core'
    ClangTarget  = 'x86_64-linux-gnu'
    EnvTriple    = 'x86_64_unknown_linux_gnu'
    CargoTriple  = 'X86_64_UNKNOWN_LINUX_GNU'
  }
  'arm' = @{
    Triple       = 'armv7-unknown-linux-gnueabi'
    ToolPrefix   = 'arm-linux-gnueabi'
    Rootstrap    = 'tizen-10.0-device.core'
    ClangTarget  = 'arm-linux-gnueabi'
    EnvTriple    = 'armv7_unknown_linux_gnueabi'
    CargoTriple  = 'ARMV7_UNKNOWN_LINUX_GNUEABI'
  }
  'arm64' = @{
    Triple       = 'aarch64-unknown-linux-gnu'
    ToolPrefix   = 'aarch64-linux-gnu'
    Rootstrap    = 'tizen-10.0-device64.core'
    ClangTarget  = 'aarch64-linux-gnu'
    EnvTriple    = 'aarch64_unknown_linux_gnu'
    CargoTriple  = 'AARCH64_UNKNOWN_LINUX_GNU'
  }
}
$cfg = $configs[$TargetArch]

$gccTool = Get-ChildItem (Join-Path $TizenStudioPath 'tools') -Directory -Filter ($cfg.ToolPrefix + '-gcc-*') -ErrorAction SilentlyContinue |
  Sort-Object { [version](($_.Name -replace '^.*-gcc-', '')) } -Descending | Select-Object -First 1
if (-not $gccTool) {
  throw "Tizen GCC toolchain for $($cfg.ToolPrefix) not found under $TizenStudioPath\tools"
}
$gccBin = Join-Path $gccTool.FullName 'bin'
$gcc = Join-Path $gccBin ($cfg.ToolPrefix + '-gcc.exe')
$ar = Join-Path $gccBin ($cfg.ToolPrefix + '-ar.exe')
if (-not (Test-Path $gcc)) { throw "Tizen GCC not found at $gcc" }

$rootstrap = Join-Path $TizenStudioPath ("platforms\tizen-10.0\tizen\rootstraps\" + $cfg.Rootstrap)
if (-not (Test-Path (Join-Path $rootstrap 'usr\include\stdint.h'))) {
  throw "Tizen rootstrap not found at $rootstrap"
}

$llvmDir = Join-Path $TizenStudioPath 'tools\llvm-10\bin'
if (-not $env:LIBCLANG_PATH -and (Test-Path (Join-Path $llvmDir 'libclang.dll'))) {
  $env:LIBCLANG_PATH = $llvmDir
}
$clangResourceDir = ''
$clangLibDir = Join-Path $TizenStudioPath 'tools\llvm-10\lib\clang'
if (Test-Path $clangLibDir) {
  $resource = Get-ChildItem $clangLibDir -Directory | Sort-Object Name -Descending | Select-Object -First 1
  if ($resource) { $clangResourceDir = $resource.FullName.Replace('\', '/') }
}

# libclang treats backslashes in arguments as escapes, so pass forward-slash
# paths to every cross-compilation environment variable.
$gccEnv = $gcc.Replace('\', '/')
$arEnv = $ar.Replace('\', '/')
$rootstrapEnv = $rootstrap.Replace('\', '/')

$rustBackendDir = Join-Path $ProjectRoot 'rust_backend'
Push-Location $rustBackendDir
try {
  $env:CARGO_TARGET_DIR = Join-Path $rustBackendDir 'target'

  $ErrorActionPreference = 'Continue'
  rustup target add $cfg.Triple
  if ($LASTEXITCODE -ne 0) { $ErrorActionPreference = 'Stop'; throw "rustup target add $($cfg.Triple) failed." }

  # cc-rs picks these up for C dependencies (ring, bundled SQLite, ...).
  Set-Item -Path ("Env:CC_" + $cfg.EnvTriple) -Value $gccEnv
  Set-Item -Path ("Env:AR_" + $cfg.EnvTriple) -Value $arEnv
  $cflags = "--sysroot=$rootstrapEnv"
  if ($env:CFLAGS) { $cflags = "$cflags $($env:CFLAGS)" }
  Set-Item -Path ("Env:CFLAGS_" + $cfg.EnvTriple) -Value $cflags
  Set-Item -Path ("Env:CARGO_TARGET_" + $cfg.CargoTriple + "_LINKER") -Value $gccEnv

  $bindgenArgs = "--sysroot=$rootstrapEnv --target=$($cfg.ClangTarget)"
  if ($clangResourceDir) { $bindgenArgs = "$bindgenArgs -resource-dir=$clangResourceDir" }
  if ($env:BINDGEN_EXTRA_CLANG_ARGS) { $bindgenArgs = "$bindgenArgs $($env:BINDGEN_EXTRA_CLANG_ARGS)" }
  $env:BINDGEN_EXTRA_CLANG_ARGS = $bindgenArgs

  $rustflags = "-C link-arg=--sysroot=$rootstrapEnv"
  if ($env:RUSTFLAGS) { $rustflags = "$($env:RUSTFLAGS) $rustflags" }
  $env:RUSTFLAGS = $rustflags

  # Match scripts/build_rust_backend.sh so every platform's bundled SQLite has
  # the same feature set (FTS5/trigram, JSON1, WAL, triggers).
  $sqliteFlags = @(
    '-USQLITE_ENABLE_FTS3',
    '-USQLITE_ENABLE_FTS3_PARENTHESIS',
    '-USQLITE_ENABLE_RTREE',
    '-USQLITE_ENABLE_MATH_FUNCTIONS',
    '-DSQLITE_OMIT_LOAD_EXTENSION',
    '-DSQLITE_OMIT_DEPRECATED',
    '-DSQLITE_OMIT_UTF16',
    '-DSQLITE_OMIT_GET_TABLE',
    '-DSQLITE_OMIT_SHARED_CACHE',
    '-DSQLITE_OMIT_COMPLETE',
    '-DSQLITE_OMIT_TCL_VARIABLE'
  ) -join ' '
  $env:LIBSQLITE3_FLAGS = (($env:LIBSQLITE3_FLAGS, $sqliteFlags) | Where-Object { $_ }) -join ' '

  cargo build --locked --release -p mornye-desktop --lib --target $cfg.Triple
  $buildExit = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  if ($buildExit -ne 0) { throw "Building mornye-desktop for $($cfg.Triple) failed." }

  $artifact = Join-Path $env:CARGO_TARGET_DIR ($cfg.Triple + '\release\libmornye_desktop.so')
  if (-not (Test-Path $artifact)) { throw "Expected artifact not found: $artifact" }
  Write-Host "Tizen $TargetArch Rust backend built: $artifact"
}
finally {
  Pop-Location
}
