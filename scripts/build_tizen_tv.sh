#!/usr/bin/env bash
# =============================================================================
# build_tizen_tv.sh — Build Mornye for Samsung Tizen TV (POSIX shell)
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
#   TIZEN_STUDIO_PATH   Path to Tizen Studio (default: C:\tizen-studio / ~/tizen-studio)
#   FLUTTER_TIZEN_PATH  Path to flutter-tizen checkout (default: C:\flutter-tizen / ~/flutter-tizen)
#   TIZEN_SECURITY_PROFILE  Security profile name for signing
#   TIZEN_TARGET_ARCH   Required target architecture (arm, arm64, x64, or x86)
#   MORNYE_TIZEN_DEBUG  Set to "1" for debug build (default: release)
# =============================================================================
set -euo pipefail

# ---- Resolve paths -----------------------------------------------------------
PROJECT_ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
TIZEN_STUDIO_PATH="${TIZEN_STUDIO_PATH:-}"
FLUTTER_TIZEN_PATH="${FLUTTER_TIZEN_PATH:-}"
TARGET_ARCH="${TIZEN_TARGET_ARCH:-}"
SECURITY_PROFILE="${TIZEN_SECURITY_PROFILE:-animestream}"
DEBUG_BUILD="${MORNYE_TIZEN_DEBUG:-0}"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) IS_WINDOWS=1 ;;
  *) IS_WINDOWS=0 ;;
esac

if [ "$IS_WINDOWS" -eq 1 ]; then
  FLUTTER_EXE="${FLUTTER_ROOT:-/c/flutter}/bin/flutter.bat"
  [ -z "$TIZEN_STUDIO_PATH" ] && TIZEN_STUDIO_PATH="/c/tizen-studio"
  [ -z "$FLUTTER_TIZEN_PATH" ] && FLUTTER_TIZEN_PATH="/c/flutter-tizen"
  SDB_EXE="$TIZEN_STUDIO_PATH/tools/sdb.exe"
else
  FLUTTER_EXE="${FLUTTER_ROOT:-$HOME/flutter}/bin/flutter"
  [ -z "$TIZEN_STUDIO_PATH" ] && TIZEN_STUDIO_PATH="$HOME/tizen-studio"
  [ -z "$FLUTTER_TIZEN_PATH" ] && FLUTTER_TIZEN_PATH="$HOME/flutter-tizen"
  SDB_EXE="$TIZEN_STUDIO_PATH/tools/sdb"
fi

# ---- Header ------------------------------------------------------------------
echo "============================================================"
echo " Mornye Tizen TV Build"
echo "============================================================"
echo "Project root : $PROJECT_ROOT"
echo "Flutter-Tizen: $FLUTTER_TIZEN_PATH"
echo "Tizen Studio : $TIZEN_STUDIO_PATH"
echo "Target arch  : $TARGET_ARCH"
echo "Build mode   : $([ "$DEBUG_BUILD" = "1" ] && echo debug || echo release)"
echo "============================================================"

cd "$PROJECT_ROOT"

if [ -z "$TARGET_ARCH" ]; then
  echo "ERROR: Set TIZEN_TARGET_ARCH explicitly. Use arm or arm64 for a physical Samsung TV; x64 is for the 64-bit emulator." >&2
  exit 1
fi

# ---- Step 1: Detect project directory ----------------------------------------
echo ""
echo "[1/10] Checking Flutter SDK..."
if [ ! -f "$FLUTTER_EXE" ]; then
  echo "ERROR: Flutter SDK not found at $FLUTTER_EXE" >&2
  exit 1
fi
"$FLUTTER_EXE" --version | head -1

# ---- Step 2: Check Flutter-Tizen installation --------------------------------
echo ""
echo "[2/10] Checking Flutter-Tizen installation..."
if [ ! -f "$FLUTTER_TIZEN_PATH/bin/flutter-tizen" ]; then
  echo "ERROR: flutter-tizen not found at $FLUTTER_TIZEN_PATH" >&2
  exit 1
fi
"$FLUTTER_TIZEN_PATH/bin/flutter-tizen" --version | head -3

# ---- Step 3: Check Tizen Studio ----------------------------------------------
echo ""
echo "[3/10] Checking Tizen Studio..."
if [ ! -d "$TIZEN_STUDIO_PATH" ]; then
  echo "ERROR: Tizen Studio not found at $TIZEN_STUDIO_PATH" >&2
  exit 1
fi
if [ -f "$TIZEN_STUDIO_PATH/sdk.info" ]; then
  head -3 "$TIZEN_STUDIO_PATH/sdk.info"
fi

# ---- Step 4: Check dependencies ----------------------------------------------
echo ""
echo "[4/10] Checking Flutter dependencies..."
export PATH="$FLUTTER_TIZEN_PATH/bin:$PATH"
flutter-tizen pub get >/dev/null 2>&1 || {
  echo "ERROR: flutter pub get failed" >&2
  exit 1
}
echo "Dependencies resolved."

# ---- Step 5: Check Rust backend ----------------------------------------------
echo ""
echo "[5/10] Checking Rust backend..."
RUST_BACKEND="$PROJECT_ROOT/rust_backend"
if [ -f "$RUST_BACKEND/Cargo.toml" ]; then
  echo "Rust backend found at $RUST_BACKEND"
  if ! command -v rustc >/dev/null 2>&1; then
    echo "WARNING: rustc not found on PATH — Rust backend integration may be limited"
  fi
else
  echo "WARNING: Rust backend not found — skipping Rust integration"
fi

# ---- Step 6: Check signing configuration -------------------------------------
echo ""
echo "[6/10] Checking signing configuration..."
KEYSTORE_DIR="$HOME/tizen-studio-data/keystore"
AUTHOR_CERT="$KEYSTORE_DIR/author/author.p12"
if [ -f "$AUTHOR_CERT" ]; then
  echo "Author certificate found: $AUTHOR_CERT"
else
  echo "WARNING: No author certificate found — TPK may not install on device"
  echo "  Generate one with Tizen Studio Certificate Manager"
fi
echo "Using security profile: $SECURITY_PROFILE"

# ---- Step 7: Stage native libraries for the target architecture --------------
echo ""
echo "[7/10] Staging native libraries..."
NATIVE_LIB_DIR="$PROJECT_ROOT/tizen/native/lib"
mkdir -p "$NATIVE_LIB_DIR"
# Drop libraries staged for a previous target so the TPK never mixes ABIs.
rm -f "$NATIVE_LIB_DIR"/*.so

case "$TARGET_ARCH" in
  x64)   RUST_TRIPLE="x86_64-unknown-linux-gnu" ;;
  arm)   RUST_TRIPLE="armv7-unknown-linux-gnueabi" ;;
  arm64) RUST_TRIPLE="aarch64-unknown-linux-gnu" ;;
  *)
    echo "ERROR: Unsupported Tizen target architecture '$TARGET_ARCH' (expected x64, arm, or arm64)." >&2
    exit 1
    ;;
esac

BACKEND_SOURCE="$RUST_BACKEND/target/$RUST_TRIPLE/release/libmornye_desktop.so"
if [ ! -f "$BACKEND_SOURCE" ]; then
  echo "ERROR: Rust backend for $TARGET_ARCH not found at $BACKEND_SOURCE." >&2
  echo "Build it first with scripts/build_rust_backend_tizen.sh $TARGET_ARCH" >&2
  exit 1
fi
cp -f "$BACKEND_SOURCE" "$NATIVE_LIB_DIR/libmornye_desktop.so"
echo "Rust backend  : $BACKEND_SOURCE"

# The sqlite3 Dart package's prebuilt Linux ARM assets do not necessarily
# match Tizen's ABI (notably 32-bit Tizen ARM is soft-float). Build SQLite
# from the locked libsqlite3-sys amalgamation with the matching Tizen toolchain
# for BOTH ARM targets so the packaged library always matches the Flutter
# engine and the Rust backend.
case "$TARGET_ARCH" in
  arm)
    TOOL_PREFIX="arm-linux-gnueabi"
    ROOTSTRAP_PATTERN="*device.core"
    ARCH_LABEL="32-bit ARM soft-float"
    ;;
  arm64)
    TOOL_PREFIX="aarch64-linux-gnu"
    ROOTSTRAP_PATTERN="*device64.core"
    ARCH_LABEL="64-bit AArch64"
    ;;
  *)
    echo "ERROR: Internal SQLite staging error for target '$TARGET_ARCH'." >&2
    exit 1
    ;;
esac

TOOL_DIR=$(ls -d "$TIZEN_STUDIO_PATH"/tools/"$TOOL_PREFIX"-gcc-* 2>/dev/null | sort -V | tail -1 || true)
if [ -z "$TOOL_DIR" ] || [ ! -d "$TOOL_DIR" ]; then
  echo "ERROR: Tizen $ARCH_LABEL GCC toolchain ($TOOL_PREFIX) not found under $TIZEN_STUDIO_PATH/tools" >&2
  exit 1
fi

SQLITE_GCC=""
SQLITE_READELF=""
SQLITE_NM=""
for suffix in "" ".exe"; do
  if [ -f "$TOOL_DIR/bin/$TOOL_PREFIX-gcc$suffix" ]; then
    SQLITE_GCC="$TOOL_DIR/bin/$TOOL_PREFIX-gcc$suffix"
    SQLITE_READELF="$TOOL_DIR/bin/$TOOL_PREFIX-readelf$suffix"
    SQLITE_NM="$TOOL_DIR/bin/$TOOL_PREFIX-nm$suffix"
    break
  fi
done
if [ -z "$SQLITE_GCC" ] || [ ! -f "$SQLITE_READELF" ] || [ ! -f "$SQLITE_NM" ]; then
  echo "ERROR: Tizen $ARCH_LABEL compiler/readelf/nm tools are incomplete in $TOOL_DIR/bin" >&2
  exit 1
fi

ROOTSTRAP=""
for platform in $(ls -d "$TIZEN_STUDIO_PATH"/platforms/tizen-* 2>/dev/null | sort -V -r); do
  rs=$(ls -d "$platform"/tizen/rootstraps/$ROOTSTRAP_PATTERN 2>/dev/null | sort -V | tail -1 || true)
  if [ -n "$rs" ] && [ -d "$rs" ]; then
    ROOTSTRAP="$rs"
    break
  fi
done
if [ -z "$ROOTSTRAP" ]; then
  echo "ERROR: Tizen $ARCH_LABEL device rootstrap ($ROOTSTRAP_PATTERN) not found under $TIZEN_STUDIO_PATH/platforms" >&2
  exit 1
fi

# Resolve the libsqlite3-sys version used by the Rust backend and find its
# bundled SQLite amalgamation in the Cargo registry.
SQLITE_VERSION=$(awk '/name = "libsqlite3-sys"/ { getline; gsub(/version = "/, ""); gsub(/"/, ""); print }' "$RUST_BACKEND/Cargo.lock")
CARGO_HOME_DIR="${CARGO_HOME:-$HOME/.cargo}"
SQLITE_SOURCE=$(find "$CARGO_HOME_DIR/registry/src" -maxdepth 2 -type f -path "*/libsqlite3-sys-${SQLITE_VERSION}/sqlite3/sqlite3.c" 2>/dev/null | head -1)
if [ -z "$SQLITE_SOURCE" ]; then
  echo "ERROR: SQLite amalgamation not found in $CARGO_HOME_DIR/registry/src (expected libsqlite3-sys-$SQLITE_VERSION/sqlite3/sqlite3.c). Run a Rust backend build first." >&2
  exit 1
fi

# Mirrors the sqlite3 Dart package's default defines plus
# SQLITE_ENABLE_COLUMN_METADATA, which requires dropping SQLITE_OMIT_DECLTYPE.
SQLITE_DEFINES=(
  SQLITE_ENABLE_DBSTAT_VTAB
  SQLITE_ENABLE_FTS5
  SQLITE_ENABLE_RTREE
  SQLITE_ENABLE_MATH_FUNCTIONS
  SQLITE_DQS=0
  SQLITE_DEFAULT_MEMSTATUS=0
  SQLITE_TEMP_STORE=2
  SQLITE_MAX_EXPR_DEPTH=0
  SQLITE_STRICT_SUBTYPE=1
  SQLITE_OMIT_AUTHORIZATION
  SQLITE_OMIT_DEPRECATED
  SQLITE_OMIT_PROGRESS_CALLBACK
  SQLITE_OMIT_SHARED_CACHE
  SQLITE_OMIT_TCL_VARIABLE
  SQLITE_USE_ALLOCA
  SQLITE_ENABLE_SESSION
  SQLITE_ENABLE_PREUPDATE_HOOK
  SQLITE_UNTESTABLE
  SQLITE_HAVE_ISNAN
  SQLITE_HAVE_LOCALTIME_R
  SQLITE_HAVE_LOCALTIME_S
  SQLITE_HAVE_MALLOC_USABLE_SIZE
  SQLITE_HAVE_STRCHRNUL
  SQLITE_ENABLE_COLUMN_METADATA
  SQLITE_THREADSAFE=1
)
SQLITE_OUT="$NATIVE_LIB_DIR/libsqlite3.so"
SQLITE_TMP="${TMPDIR:-/tmp}/mornye_libsqlite3_${TARGET_ARCH}_$$.so"
SQLITE_ARGS=(-shared -fPIC -O2 "--sysroot=$ROOTSTRAP" -Wl,-soname,libsqlite3.so)
for define in "${SQLITE_DEFINES[@]}"; do
  SQLITE_ARGS+=("-D$define")
done

echo "Building Tizen $ARCH_LABEL libsqlite3.so from $SQLITE_SOURCE ..."
if ! "$SQLITE_GCC" "${SQLITE_ARGS[@]}" "$SQLITE_SOURCE" -o "$SQLITE_TMP" -lpthread -ldl -lm; then
  rm -f "$SQLITE_TMP"
  echo "ERROR: Failed to build libsqlite3.so for Tizen $ARCH_LABEL" >&2
  exit 1
fi
mv -f "$SQLITE_TMP" "$SQLITE_OUT"

# Refuse to package a library with the wrong ELF class, machine, ABI, or API.
ELF_HEADER=$("$SQLITE_READELF" -h "$SQLITE_OUT")
ELF_DYNAMIC=$("$SQLITE_READELF" -d "$SQLITE_OUT")
case "$TARGET_ARCH" in
  arm)
    if ! printf '%s\n' "$ELF_HEADER" | grep -q 'Machine:.*ARM'; then
      echo "ERROR: libsqlite3.so is not an ARM ELF binary" >&2
      exit 1
    fi
    if ! printf '%s\n' "$ELF_HEADER" | grep -q 'soft-float'; then
      echo "ERROR: libsqlite3.so was not built with the required soft-float ARM ABI" >&2
      exit 1
    fi
    if printf '%s\n' "$ELF_DYNAMIC" | grep -q 'armhf'; then
      echo "ERROR: libsqlite3.so references the incompatible hard-float ARM loader" >&2
      exit 1
    fi
    ;;
  arm64)
    if ! printf '%s\n' "$ELF_HEADER" | grep -q 'Class:.*ELF64'; then
      echo "ERROR: libsqlite3.so is not an ELF64 binary for Tizen ARM64" >&2
      exit 1
    fi
    if ! printf '%s\n' "$ELF_HEADER" | grep -q 'Machine:.*AArch64'; then
      echo "ERROR: libsqlite3.so is not an AArch64 ELF binary" >&2
      exit 1
    fi
    ;;
esac

DEFINED=$("$SQLITE_NM" -D --defined-only "$SQLITE_OUT")
for symbol in sqlite3_initialize sqlite3_open_v2 sqlite3session_create sqlite3changeset_apply sqlite3_column_table_name; do
  if ! printf '%s\n' "$DEFINED" | grep -qw "$symbol"; then
    echo "ERROR: Tizen $ARCH_LABEL libsqlite3.so is missing required symbol $symbol" >&2
    exit 1
  fi
done
echo "SQLite        : Tizen $ARCH_LABEL libsqlite3.so staged and ABI-validated"

# ---- Step 8: Build the TPK ---------------------------------------------------
echo ""
echo "[8/10] Building Tizen TV TPK..."
BUILD_ARGS=(build tpk --device-profile=tv --target-arch="$TARGET_ARCH" "--dart-define=TIZEN_TARGET_ARCH=$TARGET_ARCH")
if [ "$DEBUG_BUILD" = "1" ]; then
  BUILD_ARGS+=(--debug)
else
  BUILD_ARGS+=(--release)
fi
if [ -n "$SECURITY_PROFILE" ]; then
  BUILD_ARGS+=(-s "$SECURITY_PROFILE")
fi

flutter-tizen "${BUILD_ARGS[@]}" 2>&1 || {
  echo "ERROR: TPK build failed" >&2
  exit 1
}

# ---- Step 8: Validate the output ---------------------------------------------
echo ""
echo "[9/10] Validating TPK output..."
TPK_DIR="$PROJECT_ROOT/build/tizen/tpk"
TPK_FILE=$(ls "$TPK_DIR"/*.tpk 2>/dev/null | head -1)
if [ -z "$TPK_FILE" ]; then
  echo "ERROR: No TPK file found in $TPK_DIR" >&2
  exit 1
fi
TPK_SIZE=$(du -m "$TPK_FILE" | cut -f1)
echo "TPK package : $TPK_FILE"
echo "TPK size    : ${TPK_SIZE} MB"

SHA256=$(sha256sum "$TPK_FILE" | cut -d' ' -f1)
echo "SHA-256     : $SHA256"

TPK_ROOT="$TPK_DIR/tpkroot"
if [ "$TARGET_ARCH" = "arm" ] || [ "$TARGET_ARCH" = "arm64" ]; then
  STAGED_SQLITE="$NATIVE_LIB_DIR/libsqlite3.so"
  PACKAGED_SQLITE="$TPK_ROOT/lib/libsqlite3.so"
  if [ ! -f "$PACKAGED_SQLITE" ]; then
    echo "ERROR: TPK is missing lib/libsqlite3.so for $TARGET_ARCH." >&2
    echo "Expected staged file: $STAGED_SQLITE" >&2
    exit 1
  fi
  STAGED_SQLITE_SHA=$(sha256sum "$STAGED_SQLITE" | cut -d' ' -f1)
  PACKAGED_SQLITE_SHA=$(sha256sum "$PACKAGED_SQLITE" | cut -d' ' -f1)
  if [ "$STAGED_SQLITE_SHA" != "$PACKAGED_SQLITE_SHA" ]; then
    echo "ERROR: The SQLite library inside the TPK differs from the Tizen-built library." >&2
    echo "staged=$STAGED_SQLITE_SHA packaged=$PACKAGED_SQLITE_SHA" >&2
    exit 1
  fi
  echo "TPK SQLite   : $TARGET_ARCH library present; SHA-256 matches staged binary"
fi
if [ -f "$TPK_ROOT/author-signature.xml" ]; then
  echo "Signing     : Author signature present"
else
  echo "WARNING: No author signature found — package may not install on device"
fi

# ---- Summary -----------------------------------------------------------------
echo ""
echo "============================================================"
echo " BUILD COMPLETE"
echo "============================================================"
echo "Output: $TPK_FILE"
echo "SHA-256: $SHA256"
echo "To install on a Tizen TV/emulator:"
echo "  sdb install \"$TPK_FILE\""
echo ""

exit 0
