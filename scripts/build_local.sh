#!/usr/bin/env bash
set -euo pipefail

# Every path can be overridden from the environment; otherwise scripts/tool_paths.sh finds them:
#   VO2G_ROOT   repo checkout            (default: the folder above scripts/)
#   CLANG       clang with ARM support   (default: Homebrew's llvm, else Apple's clang)
#   LD_CLASSIC  ld-classic               (default: Xcode's or the command line tools')
#   LDID        ldid for fake-signing    (default: bin/<platform>/ldid here or in Legacy-iOS-Kit/, else PATH)
#   VO2G_SKIP_SIGN=1  leave the output unsigned (also automatic when $LDID is missing;
#                     scripts/m3_deploy_and_test.sh then signs before pushing)
# --no-libobjc: compile Objective-C but do not link libobjc.A (for bundles such as the 3GS
#               SpringBoard.axbundle, which link only a few dylibs and resolve the rest with
#               -undefined dynamic_lookup against the host process).
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
source "$(dirname "${BASH_SOURCE[0]}")/tool_paths.sh"   # CLANG, LD_CLASSIC, LLVM_OBJDUMP, LDID
TBD_ROOT="$ROOT/sdk/tbd"
VO2G_TBD_ROOT="$ROOT/sdk/tbd_vo2g"

TYPE="exec"
OUT=""
INSTALL_NAME=""
COMPAT_VER="1.0.0"
CUR_VER="1.0.0"
HAS_OBJC=0
NO_LIBOBJC=0
FRAMEWORKS=()
PFRAMEWORKS=()
LIBS=()
EXTRA_TBD=()
WEAK_TBD=()
LDFLAGS_EXTRA=()
CFLAGS=()
SRCS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --type) TYPE="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --install-name) INSTALL_NAME="$2"; shift 2 ;;
    --compat-version) COMPAT_VER="$2"; shift 2 ;;
    --current-version) CUR_VER="$2"; shift 2 ;;
    --objc) HAS_OBJC=1; shift ;;
    --no-libobjc) NO_LIBOBJC=1; shift ;;
    --framework) FRAMEWORKS+=("$2"); shift 2 ;;
    --pframework) PFRAMEWORKS+=("$2"); shift 2 ;;
    --lib) LIBS+=("$2"); shift 2 ;;
    --tbd) EXTRA_TBD+=("$2"); shift 2 ;;
    --weak-lib) WEAK_TBD+=("usr/lib/lib${2}.tbd"); shift 2 ;;
    --ldflag) LDFLAGS_EXTRA+=("$2"); shift 2 ;;
    --cflag) CFLAGS+=("$2"); shift 2 ;;
    --) shift; while [[ $# -gt 0 ]]; do SRCS+=("$1"); shift; done ;;
    *) SRCS+=("$1"); shift ;;
  esac
done

if [[ -z "$OUT" || ${#SRCS[@]} -eq 0 ]]; then
  echo "Usage: $0 --type <exec|dylib|bundle> --out <out> [--install-name <name>] [--compat-version <ver>] [--current-version <ver>] [--objc] [--framework Name] [--pframework Name] [--lib name] [--tbd path] [--weak-lib name] [--ldflag flag] [--cflag flag] <src...>" >&2
  exit 1
fi

mkdir -p "$(dirname "$OUT")"
OBJ_DIR="$ROOT/build/obj/$(basename "$OUT")"
rm -rf "$OBJ_DIR"
mkdir -p "$OBJ_DIR"

COMMON_FLAGS=(
  --target=armv6-apple-ios3.1.3
  # The sources include only clang's own headers (stdint, stddef, stdbool, stdarg); never the host's
  # (on Linux they would be glibc's). Checked: macOS objects are byte-identical with or without it.
  -nostdlibinc
  -marm
  -Os
  -fno-stack-protector
  -fconstant-cfstrings
  -I"$ROOT/src/include"
)
OBJC_FLAGS=(
  -fobjc-runtime=ios-3.1.3
  -fno-objc-arc
  -fobjc-exceptions
)

OBJS=()
if [[ "$TYPE" == "exec" ]]; then
  "$CLANG" "${COMMON_FLAGS[@]}" -c "$ROOT/sdk/crt1.S" -o "$OBJ_DIR/crt1.o"
  OBJS+=("$OBJ_DIR/crt1.o")
fi

idx=0
for src in "${SRCS[@]}"; do
  obj="$OBJ_DIR/${idx}_$(basename "$src").o"
  idx=$((idx + 1))
  case "$src" in
    *.m|*.mm)
      HAS_OBJC=1
      "$CLANG" "${COMMON_FLAGS[@]}" "${OBJC_FLAGS[@]}" ${CFLAGS[@]+"${CFLAGS[@]}"} -c "$src" -o "$obj"
      ;;
    *)
      "$CLANG" "${COMMON_FLAGS[@]}" ${CFLAGS[@]+"${CFLAGS[@]}"} -c "$src" -o "$obj"
      ;;
  esac
  OBJS+=("$obj")
done

LD_ARGS=(-arch armv6)
case "$TYPE" in
  exec)
    LD_ARGS+=(-e _start)
    ;;
  dylib)
    LD_ARGS+=(-dylib)
    if [[ -n "$INSTALL_NAME" ]]; then
      LD_ARGS+=(-install_name "$INSTALL_NAME")
    fi
    LD_ARGS+=(-compatibility_version "$COMPAT_VER" -current_version "$CUR_VER")
    ;;
  bundle)
    LD_ARGS+=(-bundle)
    ;;
  *)
    echo "Unknown --type: $TYPE" >&2
    exit 1
    ;;
esac

resolve_tbd() {
  local rel="$1"
  if [[ -f "$VO2G_TBD_ROOT/$rel" ]]; then
    echo "$VO2G_TBD_ROOT/$rel"
  elif [[ -f "$TBD_ROOT/$rel" ]]; then
    echo "$TBD_ROOT/$rel"
  else
    return 1
  fi
}

for fw in ${FRAMEWORKS[@]+"${FRAMEWORKS[@]}"}; do
  rel="System/Library/Frameworks/$fw.framework/$fw.tbd"
  if ! t="$(resolve_tbd "$rel")"; then
    echo "Missing framework tbd: $rel" >&2
    exit 1
  fi
  LD_ARGS+=("$t")
done

for pfw in ${PFRAMEWORKS[@]+"${PFRAMEWORKS[@]}"}; do
  rel="System/Library/PrivateFrameworks/$pfw.framework/$pfw.tbd"
  if ! t="$(resolve_tbd "$rel")"; then
    echo "Missing private framework tbd: $rel" >&2
    exit 1
  fi
  LD_ARGS+=("$t")
done

for lib in ${LIBS[@]+"${LIBS[@]}"}; do
  rel="usr/lib/lib${lib}.tbd"
  if ! t="$(resolve_tbd "$rel")"; then
    echo "Missing library tbd: $rel" >&2
    exit 1
  fi
  LD_ARGS+=("$t")
done

for t in ${EXTRA_TBD[@]+"${EXTRA_TBD[@]}"}; do
  LD_ARGS+=("$t")
done

for rel in ${WEAK_TBD[@]+"${WEAK_TBD[@]}"}; do
  if ! t="$(resolve_tbd "$rel")"; then
    echo "Missing weak library tbd: $rel" >&2
    exit 1
  fi
  LD_ARGS+=(-weak_library "$t")
done

for f in ${LDFLAGS_EXTRA[@]+"${LDFLAGS_EXTRA[@]}"}; do
  LD_ARGS+=("$f")
done

if [[ "$HAS_OBJC" -eq 1 && "$NO_LIBOBJC" -eq 0 ]]; then
  LD_ARGS+=("$TBD_ROOT/usr/lib/libobjc.A.tbd")
fi
LD_ARGS+=("$TBD_ROOT/usr/lib/libSystem.B.tbd")
if [[ -f "$TBD_ROOT/usr/lib/libgcc_s.1.tbd" ]]; then
  LD_ARGS+=("$TBD_ROOT/usr/lib/libgcc_s.1.tbd")
fi

"$LD_CLASSIC" "${LD_ARGS[@]}" -o "$OUT" "${OBJS[@]}"
if [[ "${VO2G_SKIP_SIGN:-0}" == "1" ]]; then
  echo "build_local.sh: VO2G_SKIP_SIGN=1, leaving $OUT unsigned" >&2
elif [[ -x "$LDID" ]]; then
  "$LDID" -S "$OUT"
else
  echo "build_local.sh: no ldid at $LDID, leaving $OUT unsigned (sign with ldid -S before pushing to the phone)" >&2
fi
lipo -info "$OUT"
