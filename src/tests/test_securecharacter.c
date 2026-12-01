/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G SecureCharacter: host test of vot's decisions in src/include/VOT2GSecureCharacter.h, as
 * -[VOTElementManager _handleValueChangedNotification:] and -_handleSimulatedPress: use them with
 * VOT2G_SECURE_CHARACTER=1: nothing is spoken for a change to a secure field, and a pressed key in a
 * secure field is spoken only when it is a button or a control key (VOTTouchTyping.h's table, which
 * vot matches by the key's spoken label). It runs on the build machine, not on the phone:
 * scripts/m5/test_securecharacter.sh compiles it with the host compiler and runs it, then checks the
 * announcement's value and the sound path against the iPad's 3.2 binaries (or their committed
 * snapshot), and a built vot's -_handleAnnouncement: against the iPad's.
 * Prints PASS/FAIL lines and "test_securecharacter: fails=N"; the exit status is N. */
#include <stdio.h>
#include <string.h>
#ifdef __APPLE__
#include <CoreGraphics/CoreGraphics.h>
#else
#include <stdbool.h>
typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
static CGRect CGRectInset(CGRect r, CGFloat dx, CGFloat dy) {
    r.origin.x += dx; r.origin.y += dy; r.size.width -= 2 * dx; r.size.height -= 2 * dy; return r;
}
static bool CGRectContainsPoint(CGRect r, CGPoint p) {
    return p.x >= r.origin.x && p.x < r.origin.x + r.size.width && p.y >= r.origin.y && p.y < r.origin.y + r.size.height;
}
#endif
#include "../VoiceOverTouch/VOTTouchTyping.h"
#include "VOT2GSecureCharacter.h"

static int fails = 0;

static void check(int ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) {
        fails++;
    }
}

int main(void) {
    char what[200];

    /* _handleValueChangedNotification: skips a secure field only. */
    check(VOT2GSecureCharacterIgnoresValueChange(1) == 1, "value change in a secure field: nothing spoken");
    check(VOT2GSecureCharacterIgnoresValueChange(0) == 0, "value change in an ordinary field: handled as in 3.1.3");

    /* _handleSimulatedPress: every combination of secure field, button and control key. */
    for (int secure = 0; secure <= 1; secure++) {
        for (int button = 0; button <= 1; button++) {
            for (int control = 0; control <= 1; control++) {
                int want = secure && !button && !control;
                snprintf(what, sizeof what, "key press: %s field, %sbutton, %scontrol key -> %s", secure ? "secure" : "ordinary",
                         button ? "" : "not a ", control ? "" : "not a ", want ? "silent" : "spoken");
                check(VOT2GSecureCharacterKeyIsSilent(secure, button, control) == want, what);
            }
        }
    }

    /* The keys of the 3.1.3 keyboards and keypads, as vot recognises them (by the strings-table key of
     * their label): in a secure field the keys that type no character are still spoken, the space bar
     * and the characters are not. */
    static const char *const spoken[] = { "shift.key", "delete.key", "pin.key.backspace", "more.key",
        "more.numbers.key", "next.international.keyboard.key", "keyboard.return.key.default",
        "keyboard.return.key.go", "keyboard.return.key.done", 0 };
    static const char *const silent[] = { "spacebar.key", "pin.key.1", "pin.key.0", 0 };
    for (int i = 0; spoken[i] != 0; i++) {
        snprintf(what, sizeof what, "secure field: \"%s\" is still spoken", spoken[i]);
        check(!VOT2GSecureCharacterKeyIsSilent(1, 0, VOTTouchTypingIsControlKeyStringKey(spoken[i])), what);
    }
    for (int i = 0; silent[i] != 0; i++) {
        snprintf(what, sizeof what, "secure field: \"%s\" types a character, not spoken", silent[i]);
        check(VOT2GSecureCharacterKeyIsSilent(1, 0, VOTTouchTypingIsControlKeyStringKey(silent[i])), what);
    }
    /* A character key (its label is the character itself, not a strings-table key). */
    check(VOT2GSecureCharacterKeyIsSilent(1, 0, VOTTouchTypingIsControlKeyStringKey("a")), "secure field: the key \"a\" is not spoken");
    check(!VOT2GSecureCharacterKeyIsSilent(0, 0, VOTTouchTypingIsControlKeyStringKey("a")), "ordinary field: the key \"a\" is spoken");

    /* The values vot and UIKit.axbundle share (checked against the iPad's binaries by the script). */
    check(strcmp(VOT2G_AX_ANNOUNCEMENT_TYPE_SECURE_TEXT_ENTRY_SOUND, "AXAnnouncementTypeSecureTextEntrySound") == 0 &&
          strlen(VOT2G_AX_ANNOUNCEMENT_TYPE_SECURE_TEXT_ENTRY_SOUND) == 38,
          "the announcement is 3.2's constant value, 38 characters");
    check(strcmp(VOT2G_SECURE_CHARACTER_SOUND, "Sounds/SecureCharacter.aiff") == 0, "the sound is Sounds/SecureCharacter.aiff");

    printf("test_securecharacter: fails=%d\n", fails);
    return fails;
}
