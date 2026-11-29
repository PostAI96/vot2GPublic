#!/usr/bin/env bash
# Stages the 3GS (Apple) resources of the three Milestone 5 accessibility bundles from vot/3gs_3.1.3
# into stage/rootfs: everything in SpringBoard.axbundle, UIKit.axbundle and TelephonyUIFramework.axbundle
# (the lock-screen slider and passcode keypad) except the executables
# (Info.plist, the .lproj folders with Accessibility.strings, and SpringBoard.axbundle's
# closebox.png, full-background.png and minimized-background.png). Apple's files, so the staged
# copies are gitignored. The executables are ours (scripts/m5/build_*_ax.sh).
# Without vot/ this prints what is missing and exits 0; the bundles then have no Info.plist and
# NSBundle cannot load them, so scripts/m5_deploy.sh refuses to install.
set -euo pipefail

ROOT="${VO2G_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC_ROOT="$ROOT/vot/3gs_3.1.3"
DST_ROOT="$ROOT/stage/rootfs"
AXB=System/Library/AccessibilityBundles

for b in SpringBoard UIKit TelephonyUIFramework; do
  rel="$AXB/$b.axbundle"
  if [[ ! -d "$SRC_ROOT/$rel" ]]; then
    echo "stage_m5_resources.sh: $SRC_ROOT/$rel not found; 3GS resources of $b.axbundle not staged."
    continue
  fi
  n=0
  while IFS= read -r f; do
    mkdir -p "$DST_ROOT/$rel/$(dirname "$f")"
    cp -f "$SRC_ROOT/$rel/$f" "$DST_ROOT/$rel/$f"
    chmod 644 "$DST_ROOT/$rel/$f"
    n=$((n+1))
  done < <(cd "$SRC_ROOT/$rel" && find . -type f ! -name "$b" ! -name .DS_Store | sed 's|^\./||')
  find "$DST_ROOT/$rel" -type d -exec chmod 755 {} +
  echo "  staged $n files of $rel"
done
