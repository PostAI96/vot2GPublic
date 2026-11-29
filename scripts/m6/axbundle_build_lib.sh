# Sourced by the VOT2G Milestone 6 scripts/m6/build_<name>_ax.sh scripts (Tier B app bundles and Tier A
# framework bundles; modelled on scripts/m5/build_telephonyui_ax.sh). The caller sets:
#   NAME   bundle name (MobileTimer)          LABEL  report label (mobiletimer_ax)
#   LINK   build_local.sh link flags for the 3GS bundle's two-level libraries (otool -L of the 3GS
#          binary), e.g. (--framework UIKit); libSystem and libgcc_s are always linked
#   SRCS   sources, in the 3GS __text order
# Builds stage/rootfs/System/Library/AccessibilityBundles/<NAME>.axbundle/<NAME> (the binary only; the
# coordinator stages the 3GS Info.plist and .lproj folders), logs to build/m6/<lowercase name>ax/,
# reports the warning count and runs scripts/m6/check_<LABEL>.sh unless VOT2G_NO_CHECK=1.
#
# Like the 3GS bundles everything not in LINK is a flat-namespace lookup resolved in the host process:
# --no-libobjc plus -undefined dynamic_lookup (ld-classic warns once that dynamic_lookup is deprecated
# on iOS; that is expected). -no_objc_category_merging keeps every category separate, as on the 3GS.
set -euo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export VO2G_ROOT="$ROOT"
export PYTHONDONTWRITEBYTECODE=1
cd "$ROOT"
BUILD="$ROOT/scripts/build_local.sh"
REL="System/Library/AccessibilityBundles/$NAME.axbundle"
OUT="$ROOT/stage/rootfs/$REL/$NAME"
LOG_DIR="$ROOT/build/m6/$(echo "$NAME" | tr 'A-Z' 'a-z')ax"
mkdir -p "$(dirname "$OUT")" "$LOG_DIR"

echo "== $NAME.axbundle/$NAME (${#SRCS[@]} sources)"
set +e
"$BUILD" --type bundle --out "$OUT" --objc --no-libobjc \
  ${LINK[@]+"${LINK[@]}"} \
  --cflag -Wall --cflag -Wextra \
  --ldflag -undefined --ldflag dynamic_lookup \
  --ldflag -no_objc_category_merging \
  "${SRCS[@]}" > "$LOG_DIR/build.log" 2>&1
status=$?
set -e
cat "$LOG_DIR/build.log"
if [[ $status -ne 0 ]]; then
  echo "build_${LABEL}.sh: build failed ($status)" >&2
  exit $status
fi
warnings=$(grep -c "warning:" "$LOG_DIR/build.log" || true)
dl=$(grep -c "dynamic_lookup is deprecated" "$LOG_DIR/build.log" || true)
echo "== warnings: $warnings total ($dl of them the expected ld 'dynamic_lookup is deprecated' note)"

if [[ "${VOT2G_NO_CHECK:-0}" != "1" ]]; then
  "$ROOT/scripts/m6/check_${LABEL}.sh"
fi
