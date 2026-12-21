# Mornye Tizen TV Build Guide

Building Mornye for Samsung Tizen TV produces a genuine, signed `.tpk` package
that runs on Tizen 6.0+ televisions (2021 and later, including 2026 models).

## Prerequisites

| Tool | Version | Notes |
|------|---------|-------|
| Flutter SDK | 3.50.3 | Pinned in `.fvmrc` |
| flutter-tizen CLI | latest | `https://github.com/flutter-tizen/flutter-tizen` |
| Tizen Studio | 10.0 | Provides `sdb`, certificate tools, emulator |
| .NET SDK | 8.0+ | Required by flutter-tizen on Windows |
| Git | 2.x | With "Use Git from the Windows Command Prompt" |

## Installation

### 1. Flutter SDK

Install Flutter 3.50.3 (the version pinned in `.fvmrc`):

```powershell
# If you don't have Flutter yet
git clone https://github.com/flutter/flutter.git -b stable C:\flutter
cd C:\flutter
git checkout 3.50.3
```

Add `C:\flutter\bin` to your PATH.

### 2. flutter-tizen CLI

```powershell
git clone https://github.com/flutter-tizen/flutter-tizen.git C:\flutter-tizen
```

Add `C:\flutter-tizen\bin` to your PATH. Verify:

```powershell
flutter-tizen doctor
```

### 3. Tizen Studio 10.0

Download and install Tizen Studio 10.0 from Samsung. Install at minimum:

- Tizen SDK 10.0
- Certificate Manager
- Emulator

The emulator image `t-1220-1` (Tizen 10.0 TV) is used for testing.

### 4. .NET SDK 8.0

flutter-tizen on Windows requires .NET SDK 6.0 or later:

```powershell
winget install Microsoft.DotNet.SDK.8
```

### 5. Native libraries

The build script stages the target-specific native libraries into
`tizen/native/lib/` before packaging:

- `libmornye_desktop.so` — the Rust backend, taken from
  `rust_backend/target/<triple>/release/`. Build it first with
  `scripts/build_rust_backend_tizen.ps1` (Windows) or
  `scripts/build_rust_backend_tizen.sh` (POSIX). The mapping is
  `x64` → `x86_64-unknown-linux-gnu`, `arm` → `armv7-unknown-linux-gnueabi`.
- `libsqlite3.so` (ARM only) — the sqlite3 Dart package's prebuilt linux-arm
  asset is hard-float (`ld-linux-armhf.so.3`), while the Tizen ARM Flutter
  engine and Rust backend are soft-float (`ld-linux.so.3`). For `arm` targets
  the script compiles SQLite from the amalgamation bundled in the Cargo
  registry's `libsqlite3-sys` crate with Tizen's soft-float GCC 14.2 toolchain
  and device rootstrap, and refuses to package a hard-float or incomplete
  library.

Stale `.so` files from a previous architecture are removed automatically, so
switching between `x64` and `arm` never mixes ABIs.

## Building

### PowerShell (Windows)

```powershell
.\scripts\build_tizen_tv.ps1
```

### POSIX shell (Linux/macOS/WSL)

```bash
./scripts/build_tizen_tv.sh
```

### Build options

Control the build with environment variables:

| Variable | Default | Description |
|----------|---------|-------------|
| `TIZEN_STUDIO_PATH` | `C:\tizen-studio` | Path to Tizen Studio |
| `FLUTTER_TIZEN_PATH` | `C:\flutter-tizen` | Path to flutter-tizen checkout |
| `TIZEN_TARGET_ARCH` | `x64` | Target architecture (`x64`, `arm64`, `arm`, `x86`) |
| `TIZEN_SECURITY_PROFILE` | `animestream` | Security profile for signing |
| `MORNYE_TIZEN_DEBUG` | `0` | Set to `1` for a debug build |

Example:

```powershell
$env:TIZEN_TARGET_ARCH = 'arm64'
$env:MORNYE_TIZEN_DEBUG = '1'
.\scripts\build_tizen_tv.ps1
```

## Output

A successful build produces:

```
build/tizen/tpk/com.zarz.mornye-5.5.5.tpk
```

The script prints:

- The exact TPK output path
- Package size
- SHA-256 checksum
- Signing status (author signature present/missing)

## Installing on a Tizen TV or emulator

Connect the device via `sdb`, then install:

```powershell
sdb install build/tizen/tpk/com.zarz.mornye-5.5.5.tpk
```

### Certificate registration

The TPK must be signed with a certificate registered on the target device.
On an emulator, register the author certificate through Tizen Studio's
Certificate Manager before installing. Without a registered certificate,
installation fails with "Check certificate error".

## Signing

The build uses the active security profile from Tizen Studio's certificate
configuration. Three package types exist:

1. **Debug/emulator package** — signed with the development author certificate,
   installable on emulators and developer-mode TVs.
2. **Development-signed package** — signed with a registered author certificate,
   installable on registered development devices.
3. **Production-ready signed package** — signed with author + distributor
   certificates, suitable for Samsung Galaxy Store submission.

Never commit private signing keys, certificate passwords, or credential files
to the repository. Use environment variables or Tizen Studio's protected
certificate store.

## Verification

After installation, verify on the device:

1. Application launches from the TV launcher
2. Online search returns results
3. Audio plays through the TV speakers
4. Remote control navigation works
5. Playback continues while navigating between screens

See `docs/TIZEN_TROUBLESHOOTING.md` for common issues.
