#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Optional VOT2G component: Touch Typing, backported from the iPad's iPhone OS 3.2 VoiceOver
# (projectRules.md "Later" phase; analysis/phase3_porting_plan.md Milestone 8). NOT IMPLEMENTED YET.
#
# Every scripts/vot2g/components/<name>.sh answers two commands for bootstrap.sh:
#   <name>.sh describe   one line for the y/n question
#   <name>.sh run        do the work; exit 0 when done, 2 when not implemented (bootstrap goes on),
#                        anything else is a failure
# bootstrap.sh exports VOT2G_REPO, VOT2G_LIK_DIR, VOT2G_IPSW_DIR and VOT2G_DRY_RUN to it.
#
# What "run" will have to do once Touch Typing is ported (none of it exists yet):
#   1. get Apple's iPad1,1 3.2 (7B367) IPSW (scripts/vot2g/firmware.conf: FW_IPAD_*; about 457 MiB)
#      and its root filesystem key (not in the repo yet; add it to firmware.conf);
#   2. decrypt and extract its VoiceOverTouch.app, accessibility bundles and dyld_shared_cache
#      the same way scripts/vot2g/firmware.sh does for the 3GS;
#   3. decompile the 3.2 vot (and whatever Touch Typing touches in UIKit.axbundle) with
#      scripts/decompile.sh, and diff its classes against the 3.1.3 headers (header-differ);
#   4. port the Touch Typing classes and methods into src/VoiceOverTouch (armv6), rebuild vot;
#   5. add any 3.2-only resources (strings, sounds) to scripts/vot2g/payload.py's component list.
set -uo pipefail
case "${1:-}" in
    describe)
        echo "Touch Typing from the iPad's iPhone OS 3.2 VoiceOver (needs Apple's iPad 3.2 IPSW, about 457 MiB)" ;;
    run)
        echo "    Touch Typing is not implemented yet; skipping it. (See the notes at the top of $0.)"
        exit 2 ;;
    *)
        echo "usage: $0 describe|run" >&2; exit 64 ;;
esac
