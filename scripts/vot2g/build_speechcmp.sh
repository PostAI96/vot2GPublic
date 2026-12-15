#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds build/speechcmp/vot2g-speechcmp (src/tests/vot2g_speechcmp.c), the phone-side half of the Voice Control
# speech check (scripts/vot2g/voicecontrol_device_check.sh speech; docs/voicecontrol-313.md): it renders a fixed
# phrase set through a given VoiceServices build and logs the delegate callbacks. armv6, linked against the 2G's
# own CoreFoundation, libobjc and libSystem (sdk/tbd); it loads VoiceServices itself, by path.
#
#   scripts/vot2g/build_speechcmp.sh [--dry-run]
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
done
# shellcheck source=scripts/tool_paths.sh
source "$VOT2G_REPO/scripts/tool_paths.sh" > /dev/null 2>&1   # CLANG, LD_CLASSIC, LDID
T="$VOT2G_REPO/sdk/tbd"
OUT="$VOT2G_REPO/build/speechcmp/vot2g-speechcmp"; OBJ="$VOT2G_REPO/build/obj/vot2g-speechcmp"
FLAGS=(--target=armv6-apple-ios3.1.3 -nostdlibinc -marm -Os -fno-stack-protector -Wall -Werror)
for f in "$T/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation.tbd" "$T/usr/lib/libobjc.A.tbd" "$T/usr/lib/libSystem.B.tbd"; do
    [[ -f $f || $VOT2G_DRY_RUN == 1 ]] || die "no $f (the 2G link stubs, scripts/gen_2g_tbds.py)"
done
step "Building the speech check ($OUT)"
run mkdir -p "$OBJ" "$(dirname "$OUT")"
run "$CLANG" "${FLAGS[@]}" -c "$VOT2G_REPO/sdk/crt1.S" -o "$OBJ/crt1.o" || die "could not assemble sdk/crt1.S"
run "$CLANG" "${FLAGS[@]}" -c "$VOT2G_REPO/src/tests/vot2g_speechcmp.c" -o "$OBJ/vot2g_speechcmp.o" || die "could not compile src/tests/vot2g_speechcmp.c"
run "$LD_CLASSIC" -arch armv6 -e _start -o "$OUT" "$OBJ/crt1.o" "$OBJ/vot2g_speechcmp.o" \
    "$T/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation.tbd" "$T/usr/lib/libobjc.A.tbd" "$T/usr/lib/libSystem.B.tbd" \
    || die "could not link the speech check for armv6"
run "$LDID" -S "$OUT" || die "ldid -S failed on $OUT"
ok "speech check built: $OUT"
