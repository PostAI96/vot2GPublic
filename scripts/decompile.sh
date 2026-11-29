#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <binary_path> <output_c_path> [annotations_tsv] [extra analyzeHeadless flags...]" >&2
  exit 1
fi

# Overridable from the environment (the bootstrap sets them); otherwise found on this machine:
#   VO2G_ROOT          repo checkout
#   GHIDRA_HEADLESS    Ghidra's support/analyzeHeadless (else $GHIDRA_INSTALL_DIR/support/analyzeHeadless,
#                      else Homebrew's ghidra, else /opt/homebrew/Cellar/ghidra/12.1.4)
#   JAVA_HOME          a JDK 21 (else Homebrew's openjdk@21, /usr/libexec/java_home -v 21, or java on PATH)
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
BIN="$1"
OUT_C="$2"
ANN_TSV="${3:-}"
if [[ $# -ge 3 ]]; then
  shift 3
else
  shift 2
fi

RUN_ID="$(basename "$OUT_C" | tr -c 'A-Za-z0-9_' '_')_$$"
RUN_DIR="$ROOT/tmp_rootfs/ghidra_runs/$RUN_ID"
trap 'rm -rf "$RUN_DIR"' EXIT

if [[ -z "${JAVA_HOME:-}" ]]; then
  for j in /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home /usr/local/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home \
           "$(/usr/libexec/java_home -v 21 2>/dev/null)" "$(dirname "$(dirname "$(readlink -f "$(command -v java 2>/dev/null)" 2>/dev/null)")" 2>/dev/null)"; do
    [[ -n "$j" && -x "$j/bin/java" ]] && { JAVA_HOME="$j"; break; }
  done
fi
[[ -n "${JAVA_HOME:-}" && -x "$JAVA_HOME/bin/java" ]] || { echo "decompile.sh: no JDK 21 found (set JAVA_HOME)" >&2; exit 1; }
export JAVA_HOME
if [[ -z "${GHIDRA_HEADLESS:-}" ]]; then
  for g in "${GHIDRA_INSTALL_DIR:+$GHIDRA_INSTALL_DIR/support/analyzeHeadless}" \
           "$(brew --prefix ghidra 2>/dev/null)/libexec/support/analyzeHeadless" \
           /opt/homebrew/Cellar/ghidra/12.1.4/libexec/support/analyzeHeadless; do
    [[ -n "$g" && -x "$g" ]] && { GHIDRA_HEADLESS="$g"; break; }
  done
fi
[[ -n "${GHIDRA_HEADLESS:-}" && -x "$GHIDRA_HEADLESS" ]] || { echo "decompile.sh: Ghidra's analyzeHeadless not found (set GHIDRA_HEADLESS or GHIDRA_INSTALL_DIR)" >&2; exit 1; }
# Ghidra keeps per-version settings (and the JDK it should use) under ghidra_<version>_PUBLIC.
GHIDRA_VER="$(sed -n 's/^application.version=//p' "$(dirname "$GHIDRA_HEADLESS")/../Ghidra/application.properties" 2>/dev/null | head -1)"
GHIDRA_VER="${GHIDRA_VER:-12.1.4}"
# Ghidra's decompiler is a native program. Without one for this platform Ghidra still "succeeds",
# writing C files with no functions in them, so refuse up front. (Platform names as in deps.sh.)
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) GPLAT=mac_arm_64 ;; Darwin-x86_64) GPLAT=mac_x86_64 ;;
  Linux-aarch64|Linux-arm64) GPLAT=linux_arm_64 ;; Linux-x86_64) GPLAT=linux_x86_64 ;; *) GPLAT="" ;;
esac
GDIR="$(dirname "$(dirname "$GHIDRA_HEADLESS")")"
if [[ -n "$GPLAT" && ! -x "$GDIR/Ghidra/Features/Decompiler/os/$GPLAT/decompile" \
      && ! -x "$GDIR/Ghidra/Features/Decompiler/build/os/$GPLAT/decompile" ]]; then
  echo "decompile.sh: Ghidra in $GDIR has no native decompiler for $GPLAT. scripts/vot2g/deps.sh builds it;" \
       "or run: (cd $GDIR/support/gradle && ./gradlew buildNatives)" >&2
  exit 1
fi
export PATH="$JAVA_HOME/bin:$PATH"
export HOME="$RUN_DIR/home"
export XDG_CONFIG_HOME="$HOME/config"
export XDG_CACHE_HOME="$HOME/cache"
export _JAVA_OPTIONS="-Duser.home=$HOME -Djava.io.tmpdir=$HOME/tmp"
export GHIDRA_HEADLESS_JAVA_OPTIONS="-Dapplication.settingsdir=$HOME/settings -Dapplication.cachedir=$HOME/cache -Dapplication.tempdir=$HOME/tmp"
export GHIDRA_HEADLESS_MAXMEM="${GHIDRA_HEADLESS_MAXMEM:-1G}"

for d in "$HOME/Library/ghidra/ghidra_${GHIDRA_VER}_PUBLIC" "$XDG_CONFIG_HOME/ghidra/ghidra_${GHIDRA_VER}_PUBLIC"; do
  mkdir -p "$d"; printf '%s\n' "$JAVA_HOME" > "$d/java_home.save"   # macOS and Linux settings locations
done
mkdir -p "$HOME/config" "$HOME/cache" "$HOME/settings" "$HOME/tmp" "$RUN_DIR/proj" "$(dirname "$OUT_C")"

"$GHIDRA_HEADLESS" \
  "$RUN_DIR/proj" "proj_$RUN_ID" \
  -import "$BIN" \
  -overwrite \
  -scriptPath "$ROOT/scripts" \
  -postScript GhidraDecompileAll.java "$OUT_C" "$ANN_TSV" \
  -deleteProject \
  "$@"
