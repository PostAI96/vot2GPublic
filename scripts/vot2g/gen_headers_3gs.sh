#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerates the class-dump-style headers of the 3GS binaries that the parity checks compare
# against (analysis/headers_3gs/<Name>.h), from the user's own extracted firmware, with the repo's
# scripts/macho_objc_dump.py. The public repository does not carry these Apple-derived headers, so
# scripts/vot2g/build_all.sh runs this when they are missing. Output matches the private repo's
# copies except for the first line, which names the source binary.
#
#   scripts/vot2g/gen_headers_3gs.sh [out dir, default analysis/headers_3gs]
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
OUT="${1:-$VOT2G_REPO/analysis/headers_3gs}"
REF="$VOT2G_REPO/vot/3gs_3.1.3"; DSC="$VOT2G_REPO/tmp_rootfs/3gs_dyld_shared_cache_armv7"
[[ -d $REF && -f $DSC ]] || die "the 3GS firmware is not extracted (run scripts/vot2g/firmware.sh)"
mkdir -p "$OUT"
dump() { # <out name> <binary> [<cache image>]
    if [[ -n ${3:-} ]]; then
        py "$VOT2G_REPO/scripts/macho_objc_dump.py" "$2" --cache-image "$3" --headers > "$OUT/$1" || die "macho_objc_dump.py failed for $3"
    else
        py "$VOT2G_REPO/scripts/macho_objc_dump.py" "$2" --headers > "$OUT/$1" || die "macho_objc_dump.py failed for $2"
    fi
}
n=0
for img in AXRuntime ScreenReaderCore UIAccessibility VoiceServices; do
    dump "$img.h" "$DSC" "/System/Library/PrivateFrameworks/$img.framework/$img"; n=$((n + 1))
done
dump vot.h "$REF/System/Library/CoreServices/VoiceOverTouch.app/vot"; n=$((n + 1))
dump AccessibilitySettings.h "$REF/System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings"; n=$((n + 1))
dump AccessibilitySettingsLoader.h "$REF/System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle/AccessibilitySettingsLoader"; n=$((n + 1))
for d in "$REF"/System/Library/AccessibilityBundles/*.axbundle; do
    b="$(basename "$d" .axbundle)"
    [[ -f "$d/$b" ]] || continue
    dump "${b// /_}_axbundle.h" "$d/$b"; n=$((n + 1))
done
ok "$n headers in $OUT"
