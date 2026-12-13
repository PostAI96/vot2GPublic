#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds VOT2G's first-boot job (src/firstboot/vot2g_firstboot.c), the small armv6 program that applies
# --triple-click yes and --voiceover-on yes once at boot (payload.py adds it, with its launchd plist,
# only when one of them is yes; the 4.2.1 bootstrap always adds it, for the language rotor). The same
# binary serves iPhone OS 3.1.3 and iOS 4.2.1.
#
#   scripts/vot2g/build_firstboot.sh [--out FILE] [--dry-run]     (default build/firstboot/vot2g-firstboot)
#
# Same compiler flags and crt1 as scripts/build_local.sh, but it links against sdk/tbd_firstboot:
# two stubs that list only the libSystem and CoreFoundation names the job imports (54), so it needs
# no firmware (the 4.2.1 bootstrap has no 2G link stubs), plus VOT2G's own libAccessibility stub
# (sdk/tbd_vo2g) for the four setters it calls. Every one of the 58 names was checked against the armv6
# shared caches of 3.1.3 (iPhone 2G, iPhone 3G, iPod touch 1G; libAccessibility there is VOT2G's, in
# the payload) and 4.2.1 (iPhone 3G, iPod touch 2G; Apple's libAccessibility is in their cache), with
# the same compatibility versions. When the 2G link stubs (sdk/tbd) are here, every import is checked
# against them again. Stock 3.1.3 and 4.2.1 have no /bin/sh (their /bin holds only launchctl), so the
# job is a program, not a script. Signed with ldid -S like every VOT2G binary.
set -uo pipefail
# shellcheck source=scripts/vot2g/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
OUT="$VOT2G_REPO/build/firstboot/vot2g-firstboot"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --out) OUT="$2"; shift 2 ;;
        --dry-run) VOT2G_DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,/^set -uo pipefail/p' "$0" | grep -v -e '^set -uo' -e 'SPDX-License-Identifier' | sed -e 's/^# //' -e 's/^#$//'; exit 0 ;;
        *) die "unknown option $1" ;;
    esac
done
[[ $OUT == /* ]] || OUT="$PWD/$OUT"
# shellcheck source=scripts/tool_paths.sh
source "$VOT2G_REPO/scripts/tool_paths.sh"   # CLANG, LD_CLASSIC, LDID
STUBS="$VOT2G_REPO/sdk/tbd_firstboot"
LIBSYSTEM="$STUBS/usr/lib/libSystem.B.tbd"
CF="$STUBS/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation.tbd"
LIBAX="$VOT2G_REPO/sdk/tbd_vo2g/usr/lib/libAccessibility.tbd"
OBJ="$VOT2G_REPO/build/obj/vot2g-firstboot"
FLAGS=(--target=armv6-apple-ios3.1.3 -nostdlibinc -marm -Os -fno-stack-protector -fconstant-cfstrings -Wall -Werror)

step "Building the first-boot job ($OUT)"
run mkdir -p "$OBJ" "$(dirname "$OUT")" || die "could not make $OBJ"
run "$CLANG" "${FLAGS[@]}" -c "$VOT2G_REPO/sdk/crt1.S" -o "$OBJ/crt1.o" || die "$CLANG could not assemble sdk/crt1.S for armv6"
run "$CLANG" "${FLAGS[@]}" -c "$VOT2G_REPO/src/firstboot/vot2g_firstboot.c" -o "$OBJ/vot2g_firstboot.o" \
    || die "$CLANG could not compile src/firstboot/vot2g_firstboot.c for armv6"
run "$LD_CLASSIC" -arch armv6 -e _start -o "$OUT" "$OBJ/crt1.o" "$OBJ/vot2g_firstboot.o" "$CF" "$LIBAX" "$LIBSYSTEM" \
    || die "$LD_CLASSIC could not link the first-boot job for armv6"
[[ -x $LDID || $VOT2G_DRY_RUN == 1 ]] || die "no ldid at $LDID (bootstrap.sh uses Legacy iOS Kit's; set LDID)"
run "$LDID" -S "$OUT" || die "ldid -S failed on $OUT"
[[ $VOT2G_DRY_RUN == 1 ]] && exit 0

# With the 2G link stubs generated from the user's firmware, check every import once more against them.
REAL="$VOT2G_REPO/sdk/tbd"
if [[ -f $REAL/usr/lib/libSystem.B.tbd && -f $REAL/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation.tbd ]]; then
    missing=0
    while IFS= read -r sym; do
        [[ -n $sym ]] || continue
        grep -qF "'$sym'" "$REAL/usr/lib/libSystem.B.tbd" "$REAL/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation.tbd" "$LIBAX" \
            || { warn "$sym is not exported by the 2G's libSystem or CoreFoundation, or by VOT2G's libAccessibility"; missing=$((missing + 1)); }
    done < <(nm -u "$OUT")
    (( missing == 0 )) || die "$missing imports of the first-boot job are missing from the 2G's libraries (sdk/tbd)"
    info "every import is exported by the 2G's own libSystem and CoreFoundation (sdk/tbd) or VOT2G's libAccessibility"
fi
lipo -info "$OUT" | sed 's/^/    /'
ok "first-boot job built and signed: $OUT"
