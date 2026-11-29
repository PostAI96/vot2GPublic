#!/usr/bin/env bash
# Stages the 3GS (Apple) resources of every accessibility bundle whose armv6 executable is staged in
# stage/rootfs/System/Library/AccessibilityBundles/<Name>.axbundle/<Name> (Milestones 5 and 6):
# Info.plist, the .lproj folders (Accessibility.strings) and any images, from vot/3gs_3.1.3.
# Apple's files, so the staged copies are gitignored. Without vot/ it says what is missing, exits 0.
set -euo pipefail
ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC_ROOT="$ROOT/vot/3gs_3.1.3"
AXB=System/Library/AccessibilityBundles
shopt -s nullglob
for dir in "$ROOT/stage/rootfs/$AXB"/*.axbundle; do
  b="$(basename "$dir" .axbundle)"
  [[ -f "$dir/$b" ]] || continue
  rel="$AXB/$b.axbundle"
  if [[ ! -d "$SRC_ROOT/$rel" ]]; then
    echo "stage_m6_resources.sh: $SRC_ROOT/$rel not found; resources of $b.axbundle not staged."
    continue
  fi
  n=0
  while IFS= read -r f; do
    mkdir -p "$dir/$(dirname "$f")"
    cp -f "$SRC_ROOT/$rel/$f" "$dir/$f"
    chmod 644 "$dir/$f"
    n=$((n+1))
  done < <(cd "$SRC_ROOT/$rel" && find . -type f ! -name "$b" ! -name .DS_Store | sed 's|^\./||')
  find "$dir" -type d -exec chmod 755 {} +
  echo "  staged $n files of $rel"
done
