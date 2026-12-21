#!/usr/bin/env bash
# Cross-compile the Rust desktop backend (libmornye_desktop.so) for Tizen
# using Tizen Studio's GCC toolchains and device/emulator rootstraps.
#
# Usage: scripts/build_rust_backend_tizen.sh [x64|arm|arm64]
#
# Output: rust_backend/target/<triple>/release/libmornye_desktop.so

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
RUST_BACKEND_DIR="$PROJECT_DIR/rust_backend"
TARGET_ARCH="${1:-x64}"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) IS_WINDOWS=1 ;;
  *) IS_WINDOWS=0 ;;
esac

TIZEN_STUDIO_PATH="${TIZEN_STUDIO_PATH:-}"
if [ -z "$TIZEN_STUDIO_PATH" ]; then
  if [ "$IS_WINDOWS" -eq 1 ]; then
    TIZEN_STUDIO_PATH="/c/tizen-studio"
  else
    TIZEN_STUDIO_PATH="$HOME/tizen-studio"
  fi
fi

case "$TARGET_ARCH" in
  x64)
    RUST_TRIPLE="x86_64-unknown-linux-gnu"
    TOOL_PREFIX="x86_64-linux-gnu"
    ROOTSTRAP_NAME="tizen-10.0-emulator64.core"
    CLANG_TARGET="x86_64-linux-gnu"
    ENV_TRIPLE="x86_64_unknown_linux_gnu"
    CARGO_TRIPLE="X86_64_UNKNOWN_LINUX_GNU"
    ;;
  arm)
    RUST_TRIPLE="armv7-unknown-linux-gnueabi"
    TOOL_PREFIX="arm-linux-gnueabi"
    ROOTSTRAP_NAME="tizen-10.0-device.core"
    CLANG_TARGET="arm-linux-gnueabi"
    ENV_TRIPLE="armv7_unknown_linux_gnueabi"
    CARGO_TRIPLE="ARMV7_UNKNOWN_LINUX_GNUEABI"
    ;;
  arm64)
    RUST_TRIPLE="aarch64-unknown-linux-gnu"
    TOOL_PREFIX="aarch64-linux-gnu"
    ROOTSTRAP_NAME="tizen-10.0-device64.core"
    CLANG_TARGET="aarch64-linux-gnu"
    ENV_TRIPLE="aarch64_unknown_linux_gnu"
    CARGO_TRIPLE="AARCH64_UNKNOWN_LINUX_GNU"
    ;;
  *)
    echo "Usage: $0 [x64|arm|arm64]" >&2
    exit 1
    ;;
esac

GCC=""
AR=""
TOOL_DIR=$(ls -d "$TIZEN_STUDIO_PATH"/tools/"$TOOL_PREFIX"-gcc-* 2>/dev/null | sort -V | tail -1 || true)
if [ -n "$TOOL_DIR" ] && [ -d "$TOOL_DIR" ]; then
  for suffix in "" ".exe"; do
    if [ -f "$TOOL_DIR/bin/$TOOL_PREFIX-gcc$suffix" ]; then
      GCC="$TOOL_DIR/bin/$TOOL_PREFIX-gcc$suffix"
      AR="$TOOL_DIR/bin/$TOOL_PREFIX-ar$suffix"
    fi
  done
fi
if [ -z "$GCC" ]; then
  echo "ERROR: Tizen GCC toolchain for $TOOL_PREFIX not found under $TIZEN_STUDIO_PATH/tools" >&2
  exit 1
fi

ROOTSTRAP="$TIZEN_STUDIO_PATH/platforms/tizen-10.0/tizen/rootstraps/$ROOTSTRAP_NAME"
if [ ! -f "$ROOTSTRAP/usr/include/stdint.h" ]; then
  echo "ERROR: Tizen rootstrap not found at $ROOTSTRAP" >&2
  exit 1
fi

if [ -z "${LIBCLANG_PATH:-}" ] && [ -f "$TIZEN_STUDIO_PATH/tools/llvm-10/bin/libclang.so" ]; then
  export LIBCLANG_PATH="$TIZEN_STUDIO_PATH/tools/llvm-10/bin"
fi
CLANG_RESOURCE_DIR=""
for resource in "$TIZEN_STUDIO_PATH"/tools/llvm-10/lib/clang/*; do
  [ -d "$resource" ] && CLANG_RESOURCE_DIR="$resource"
done

# libclang treats backslashes in arguments as escapes, so pass forward-slash
# paths to every cross-compilation environment variable.
to_fwd() {
  if [ "$IS_WINDOWS" -eq 1 ] && command -v cygpath >/dev/null 2>&1; then
    cygpath -m "$1"
  else
    printf '%s' "$1"
  fi
}
GCC_ENV="$(to_fwd "$GCC")"
AR_ENV="$(to_fwd "$AR")"
ROOTSTRAP_ENV="$(to_fwd "$ROOTSTRAP")"
CLANG_RESOURCE_ENV=""
[ -n "$CLANG_RESOURCE_DIR" ] && CLANG_RESOURCE_ENV="$(to_fwd "$CLANG_RESOURCE_DIR")"

cd "$RUST_BACKEND_DIR"
export CARGO_TARGET_DIR="$RUST_BACKEND_DIR/target"

rustup target add "$RUST_TRIPLE"

# cc-rs picks these up for C dependencies (ring, bundled SQLite, ...).
export "CC_$ENV_TRIPLE=$GCC_ENV"
export "AR_$ENV_TRIPLE=$AR_ENV"
export "CFLAGS_$ENV_TRIPLE=--sysroot=$ROOTSTRAP_ENV ${CFLAGS:-}"
export "CARGO_TARGET_${CARGO_TRIPLE}_LINKER=$GCC_ENV"
BINDGEN_ARGS="--sysroot=$ROOTSTRAP_ENV --target=$CLANG_TARGET"
[ -n "$CLANG_RESOURCE_ENV" ] && BINDGEN_ARGS="$BINDGEN_ARGS -resource-dir=$CLANG_RESOURCE_ENV"
export BINDGEN_EXTRA_CLANG_ARGS="$BINDGEN_ARGS ${BINDGEN_EXTRA_CLANG_ARGS:-}"
export RUSTFLAGS="${RUSTFLAGS:-} -C link-arg=--sysroot=$ROOTSTRAP_ENV"

# Match scripts/build_rust_backend.sh so every platform's bundled SQLite has
# the same feature set (FTS5/trigram, JSON1, WAL, triggers).
BUNDLED_SQLITE_FLAGS="-USQLITE_ENABLE_FTS3 -USQLITE_ENABLE_FTS3_PARENTHESIS -USQLITE_ENABLE_RTREE -USQLITE_ENABLE_MATH_FUNCTIONS -DSQLITE_OMIT_LOAD_EXTENSION -DSQLITE_OMIT_DEPRECATED -DSQLITE_OMIT_UTF16 -DSQLITE_OMIT_GET_TABLE -DSQLITE_OMIT_SHARED_CACHE -DSQLITE_OMIT_COMPLETE -DSQLITE_OMIT_TCL_VARIABLE"
export LIBSQLITE3_FLAGS="${LIBSQLITE3_FLAGS:-} $BUNDLED_SQLITE_FLAGS"

cargo build --locked --release -p mornye-desktop --lib --target "$RUST_TRIPLE"

ARTIFACT="$CARGO_TARGET_DIR/$RUST_TRIPLE/release/libmornye_desktop.so"
if [ ! -f "$ARTIFACT" ]; then
  echo "ERROR: Expected artifact not found: $ARTIFACT" >&2
  exit 1
fi
echo "Tizen $TARGET_ARCH Rust backend built: $ARTIFACT"
