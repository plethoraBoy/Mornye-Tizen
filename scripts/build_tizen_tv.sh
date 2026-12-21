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
#   TIZEN_TARGET_ARCH   Target architecture (x64, arm64, arm, x86; default: x64)
#   MORNYE_TIZEN_DEBUG  Set to "1" for debug build (default: release)
# =============================================================================
set -euo pipefail

# ---- Resolve paths -----------------------------------------------------------
PROJECT_ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
TIZEN_STUDIO_PATH="${TIZEN_STUDIO_PATH:-}"
FLUTTER_TIZEN_PATH="${FLUTTER_TIZEN_PATH:-}"
TARGET_ARCH="${TIZEN_TARGET_ARCH:-x64}"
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

# ---- Step 1: Detect project directory ----------------------------------------
echo ""
echo "[1/9] Checking Flutter SDK..."
if [ ! -f "$FLUTTER_EXE" ]; then
  echo "ERROR: Flutter SDK not found at $FLUTTER_EXE" >&2
  exit 1
fi
"$FLUTTER_EXE" --version | head -1

# ---- Step 2: Check Flutter-Tizen installation --------------------------------
echo ""
echo "[2/9] Checking Flutter-Tizen installation..."
if [ ! -f "$FLUTTER_TIZEN_PATH/bin/flutter-tizen" ]; then
  echo "ERROR: flutter-tizen not found at $FLUTTER_TIZEN_PATH" >&2
  exit 1
fi
"$FLUTTER_TIZEN_PATH/bin/flutter-tizen" --version | head -3

# ---- Step 3: Check Tizen Studio ----------------------------------------------
echo ""
echo "[3/9] Checking Tizen Studio..."
if [ ! -d "$TIZEN_STUDIO_PATH" ]; then
  echo "ERROR: Tizen Studio not found at $TIZEN_STUDIO_PATH" >&2
  exit 1
fi
if [ -f "$TIZEN_STUDIO_PATH/sdk.info" ]; then
  head -3 "$TIZEN_STUDIO_PATH/sdk.info"
fi

# ---- Step 4: Check dependencies ----------------------------------------------
echo ""
echo "[4/9] Checking Flutter dependencies..."
export PATH="$FLUTTER_TIZEN_PATH/bin:$PATH"
flutter-tizen pub get >/dev/null 2>&1 || {
  echo "ERROR: flutter pub get failed" >&2
  exit 1
}
echo "Dependencies resolved."

# ---- Step 5: Check Rust backend ----------------------------------------------
echo ""
echo "[5/9] Checking Rust backend..."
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
echo "[6/9] Checking signing configuration..."
KEYSTORE_DIR="$HOME/tizen-studio-data/keystore"
AUTHOR_CERT="$KEYSTORE_DIR/author/author.p12"
if [ -f "$AUTHOR_CERT" ]; then
  echo "Author certificate found: $AUTHOR_CERT"
else
  echo "WARNING: No author certificate found — TPK may not install on device"
  echo "  Generate one with Tizen Studio Certificate Manager"
fi
echo "Using security profile: $SECURITY_PROFILE"

# ---- Step 7: Build the TPK ---------------------------------------------------
echo ""
echo "[7/9] Building Tizen TV TPK..."
BUILD_ARGS=(build tpk --target-arch="$TARGET_ARCH")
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
echo "[8/9] Validating TPK output..."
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
