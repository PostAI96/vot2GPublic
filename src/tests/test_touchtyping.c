/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G Touch Typing: host test of the decisions in src/VoiceOverTouch/VOTTouchTyping.h (the key
 * penumbra, lift to type, the control keys that stay double-tap keys in Touch typing, Direct Touch
 * Typing (VOT2G's third mode), and the typing-mode rotor step and saved mode). It runs on the build machine, not on
 * the phone: scripts/m5/test_touchtyping.sh compiles it with the host compiler and runs it.
 * On macOS the geometry is CoreGraphics' own (CGRectInset, CGRectContainsPoint); elsewhere a
 * stand-in with the same rules (a point on the far edge is outside, as in CoreGraphics).
 * Prints PASS/FAIL lines and "test_touchtyping: fails=N"; the exit status is N. */
#include <math.h>
#include <stdio.h>
#ifdef __APPLE__
#include <CoreGraphics/CoreGraphics.h>
#else
#include <stdbool.h>
typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
static CGRect CGRectMake(CGFloat x, CGFloat y, CGFloat w, CGFloat h) { CGRect r = {{x, y}, {w, h}}; return r; }
static CGPoint CGPointMake(CGFloat x, CGFloat y) { CGPoint p = {x, y}; return p; }
static CGRect CGRectInset(CGRect r, CGFloat dx, CGFloat dy) {
    r.origin.x += dx; r.origin.y += dy; r.size.width -= 2 * dx; r.size.height -= 2 * dy; return r;
}
static bool CGRectContainsPoint(CGRect r, CGPoint p) {
    return p.x >= r.origin.x && p.x < r.origin.x + r.size.width && p.y >= r.origin.y && p.y < r.origin.y + r.size.height;
}
#endif
#include "../VoiceOverTouch/VOTTouchTyping.h"

static int fails = 0;

static void check(int ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) {
        fails++;
    }
}

static int near(float a, float b) {
    return fabsf(a - b) < 0.0001f;
}

int main(void) {
    /* Penumbra: five sixths of the width, capped at 33 points. */
    check(near(VOTTouchTypingKeyPenumbra(32.0f), 32.0f - 32.0f / 6.0f), "penumbra of a 32-point key is 5/6 of its width");
    check(near(VOTTouchTypingKeyPenumbra(36.0f), 30.0f), "penumbra of a 36-point key is 30");
    check(near(VOTTouchTypingKeyPenumbra(60.0f), 33.0f), "penumbra is capped at 33 points");
    check(near(VOTTouchTypingKeyPenumbra(0.0f), 0.0f), "a zero-width key has no penumbra");

    /* A key 36 points wide at (10, 300), 42 high: its penumbra is exactly 30, so it reaches
     * x -20 ... 76 and y 270 ... 372 (exact in float and double alike). */
    CGRect key = CGRectMake(10, 300, 36, 42);
    check(VOTTouchTypingShouldTypeOnLift(1, 0, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)), "touch typing: lift on the key types it");
    check(VOTTouchTypingShouldTypeOnLift(1, 0, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(75.5, 321)),
          "touch typing: lift just inside the penumbra types the key");
    check(!VOTTouchTypingShouldTypeOnLift(1, 0, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(76.5, 321)),
          "touch typing: lift beyond the penumbra does not type");
    check(VOTTouchTypingShouldTypeOnLift(1, 0, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(-20, 270)),
          "touch typing: the near corner of the reach counts (CGRectContainsPoint includes the minimum edge)");
    check(!VOTTouchTypingShouldTypeOnLift(1, 0, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 372)),
          "touch typing: the far edge of the reach does not count (CGRectContainsPoint excludes it)");
    check(!VOTTouchTypingShouldTypeOnLift(0, 0, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)), "standard typing: a lift never types");
    check(!VOTTouchTypingShouldTypeOnLift(1, 1, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)),
          "touch typing: not when SpringBoard says the touch simulates a press");
    check(!VOTTouchTypingShouldTypeOnLift(1, 0, 0, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)), "touch typing: only keyboard keys");
    check(!VOTTouchTypingShouldTypeOnLift(1, 0, 1, 1, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)),
          "touch typing: a keyboard key that is also a button is not typed on lift");
    /* A wide key (the space bar, 160 points): the penumbra stays at 33. */
    CGRect space = CGRectMake(80, 420, 160, 42);
    check(VOTTouchTypingShouldTypeOnLift(1, 0, 1, 0, 0, space, VOTTouchTypingKeyPenumbra(160.0f), CGPointMake(80 + 160 + 32.5f, 440)), "space bar: 32.5 points out still types");
    check(!VOTTouchTypingShouldTypeOnLift(1, 0, 1, 0, 0, space, VOTTouchTypingKeyPenumbra(160.0f), CGPointMake(80 + 160 + 33.5f, 440)), "space bar: 33.5 points out does not");

    /* Control keys (Stephen's correction, as the iPad's 3.2 UIKit.axbundle has it): keys that type no
     * character stay double-tap keys in Touch typing, wherever the finger lifts. */
    {
        static const struct { const char *stringKey, *what; } control[] = {
            {"shift.key", "shift"}, {"delete.key", "delete"}, {"pin.key.backspace", "passcode keypad delete"},
            {"next.international.keyboard.key", "international (next keyboard)"},
            {"more.key", "more"}, {"more.numbers.key", "more, numbers (123)"}, {"more.letters.key", "more, letters (ABC)"},
            {"more.symbols.key", "more, symbols (#+=)"}, {"more.phone.key", "more, phone pad"},
            {"more.glyph.key", "more, glyphs"}, {"more.handwriting.key", "more, handwriting"},
            {"keyboard.return.key.default", "return"}, {"keyboard.return.key.go", "go"},
            {"keyboard.return.key.google", "Google"}, {"keyboard.return.key.join", "join"},
            {"keyboard.return.key.next", "next"}, {"keyboard.return.key.route", "route"},
            {"keyboard.return.key.search", "search"}, {"keyboard.return.key.send", "send"},
            {"keyboard.return.key.yahoo", "Yahoo"}, {"keyboard.return.key.done", "done"},
            {"keyboard.return.key.emergency", "emergency call"},
        };
        int n = (int)(sizeof control / sizeof control[0]), listed = 0;
        while (kVOTTouchTypingControlKeyStringKeys[listed] != 0) {
            listed++;
        }
        char what[160];
        for (int i = 0; i < n; i++) {
            int isControl = VOTTouchTypingIsControlKeyStringKey(control[i].stringKey);
            snprintf(what, sizeof what, "control key %s (%s) is not typed on lift, only by double tap", control[i].what,
                     control[i].stringKey);
            check(isControl && !VOTTouchTypingShouldTypeOnLift(1, 0, 1, 0, isControl, key, VOTTouchTypingKeyPenumbra(36.0f),
                                                                CGPointMake(26, 321)), what);
        }
        check(listed == n, "the control-key table has exactly the keys tested here");
        check(!VOTTouchTypingIsControlKeyStringKey("spacebar.key") &&
              VOTTouchTypingShouldTypeOnLift(1, 0, 1, 0, VOTTouchTypingIsControlKeyStringKey("spacebar.key"), space,
                                             VOTTouchTypingKeyPenumbra(160.0f), CGPointMake(150, 440)),
              "the space bar types a character: still typed on lift");
        check(!VOTTouchTypingIsControlKeyStringKey("pin.key.1") && !VOTTouchTypingIsControlKeyStringKey("pin.key.0"),
              "passcode digits are not control keys");
        check(!VOTTouchTypingIsControlKeyStringKey("shift") && !VOTTouchTypingIsControlKeyStringKey("shift.key.x") &&
              !VOTTouchTypingIsControlKeyStringKey("") && !VOTTouchTypingIsControlKeyStringKey(0),
              "only whole strings-table keys match");
    }

    /* Direct Touch Typing (mode 2, VOT2G's): every keyboard key, control keys included, is typed on
     * lift; buttons, simulated presses and the reach still count as in Touch typing. */
    {
        CGRect shift = CGRectMake(0, 380, 42, 42);
        float pen = VOTTouchTypingKeyPenumbra(42.0f);
        int ctl = VOTTouchTypingIsControlKeyStringKey("shift.key");
        check(VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeDirect, 0, 1, 0, ctl, shift, pen, CGPointMake(20, 400)),
              "direct touch typing: shift (a control key) is typed on lift");
        check(!VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeTouch, 0, 1, 0, ctl, shift, pen, CGPointMake(20, 400)),
              "touch typing: the same shift lift is not typed");
        check(!VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeStandard, 0, 1, 0, ctl, shift, pen, CGPointMake(20, 400)),
              "standard typing: the same shift lift is not typed");
        static const char *const keys[] = {"delete.key", "keyboard.return.key.default", "keyboard.return.key.search",
                                           "keyboard.return.key.go", "more.numbers.key", "next.international.keyboard.key",
                                           "pin.key.backspace"};
        int all = 1;
        for (unsigned i = 0; i < sizeof keys / sizeof keys[0]; i++) {
            int c = VOTTouchTypingIsControlKeyStringKey(keys[i]);
            all = all && c &&
                  VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeDirect, 0, 1, 0, c, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)) &&
                  !VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeTouch, 0, 1, 0, c, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321));
        }
        check(all, "delete, return, search, go, 123, next keyboard, passcode delete: typed on lift only in direct touch typing");
        check(VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeDirect, 0, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)),
              "direct touch typing: a character key is typed on lift");
        check(VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeDirect, 0, 1, 0, 0, space, VOTTouchTypingKeyPenumbra(160.0f), CGPointMake(150, 440)),
              "direct touch typing: the space bar is typed on lift");
        check(!VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeDirect, 0, 1, 1, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)),
              "direct touch typing: a keyboard key that is also a button (the Calculator's) is not typed on lift");
        check(!VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeDirect, 1, 1, 0, ctl, shift, pen, CGPointMake(20, 400)),
              "direct touch typing: not when SpringBoard says the touch simulates a press");
        check(!VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeDirect, 0, 0, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)),
              "direct touch typing: only keyboard keys");
        check(!VOTTouchTypingShouldTypeOnLift(kVOTTouchTypingModeDirect, 0, 1, 0, ctl, shift, pen, CGPointMake(42 + pen + 1, 400)),
              "direct touch typing: a lift beyond the reach does not type");
        check(!VOTTouchTypingShouldTypeOnLift(3, 0, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)) &&
              !VOTTouchTypingShouldTypeOnLift(-1, 0, 1, 0, 0, key, VOTTouchTypingKeyPenumbra(36.0f), CGPointMake(26, 321)),
              "an unknown mode never types");
    }

    /* The saved mode: each mode's name is the value kept under TypingMode and maps back to its
     * index, so the mode survives a restart; anything else is no mode. */
    check(VOTTouchTypingModeIndexForName("TypingModeStandard") == kVOTTouchTypingModeStandard &&
          VOTTouchTypingModeIndexForName("TypingModeTouchTyping") == kVOTTouchTypingModeTouch &&
          VOTTouchTypingModeIndexForName("TypingModeDirectTouchTyping") == kVOTTouchTypingModeDirect,
          "saved mode names: Standard 0, Touch typing 1, Direct Touch Typing 2");
    {
        int round = 1;
        for (int i = 0; i < kVOTTouchTypingModeCount; i++) {
            round = round && VOTTouchTypingModeIndexForName(kVOTTouchTypingModeNames[i]) == i;
        }
        check(round, "every mode round-trips through its saved name");
    }
    check(VOTTouchTypingModeIndexForName("TypingModeDirect") == -1 && VOTTouchTypingModeIndexForName("") == -1 &&
          VOTTouchTypingModeIndexForName(0) == -1, "an unknown saved name is no mode");
    check(kVOTTouchTypingModeCount == 3, "three typing modes");

    /* Which modes each build has (VOT2G_TOUCH_TYPING, VOT2G_DIRECT_TOUCH_TYPING): Standard plus the
     * ones built in, in rotor order. Neither built: vot has no Typing mode item at all. */
    {
        int m[kVOTTouchTypingModeCount], n;
        n = VOTTouchTypingAvailableModes(0, 0, m);
        check(n == 1 && m[0] == kVOTTouchTypingModeStandard, "build with neither: only Standard (and vot has no Typing mode item)");
        n = VOTTouchTypingAvailableModes(1, 0, m);
        check(n == 2 && m[0] == kVOTTouchTypingModeStandard && m[1] == kVOTTouchTypingModeTouch,
              "Touch Typing only: Standard, Touch typing");
        n = VOTTouchTypingAvailableModes(0, 1, m);
        check(n == 2 && m[0] == kVOTTouchTypingModeStandard && m[1] == kVOTTouchTypingModeDirect,
              "Direct Touch Typing only: Standard, Direct Touch Typing");
        check(VOTTouchTypingNextModeIndex(n, 0, 1) == 1 && VOTTouchTypingNextModeIndex(n, 1, 1) == 0 &&
              VOTTouchTypingNextModeIndex(n, 0, 2) == 1 && VOTTouchTypingNextModeIndex(n, 1, 2) == 0,
              "Direct Touch Typing only: the rotor toggles Standard and Direct both ways");
        n = VOTTouchTypingAvailableModes(1, 1, m);
        check(n == 3 && m[0] == kVOTTouchTypingModeStandard && m[1] == kVOTTouchTypingModeTouch &&
              m[2] == kVOTTouchTypingModeDirect, "both: Standard, Touch typing, Direct Touch Typing");
    }

    /* The three-mode rotor: down Standard -> Touch -> Direct -> Standard, up the other way. */
    check(VOTTouchTypingNextModeIndex(kVOTTouchTypingModeCount, 0, 1) == 1, "3 modes, down from Standard: Touch typing");
    check(VOTTouchTypingNextModeIndex(kVOTTouchTypingModeCount, 1, 1) == 2, "3 modes, down from Touch typing: Direct Touch Typing");
    check(VOTTouchTypingNextModeIndex(kVOTTouchTypingModeCount, 2, 1) == 0, "3 modes, down from Direct Touch Typing wraps to Standard");
    check(VOTTouchTypingNextModeIndex(kVOTTouchTypingModeCount, 0, 2) == 2, "3 modes, up from Standard wraps to Direct Touch Typing");
    check(VOTTouchTypingNextModeIndex(kVOTTouchTypingModeCount, 2, 2) == 1, "3 modes, up from Direct Touch Typing: Touch typing");
    check(VOTTouchTypingNextModeIndex(kVOTTouchTypingModeCount, 1, 2) == 0, "3 modes, up from Touch typing: Standard");
    check(VOTTouchTypingNextModeIndex(kVOTTouchTypingModeCount, -1, 1) == 0, "3 modes, an unknown saved mode moves to Standard");

    /* The typing-mode rotor's step, with two modes (the iPad's). */
    check(VOTTouchTypingNextModeIndex(2, 0, 1) == 1, "rotor down from Standard: Touch typing");
    check(VOTTouchTypingNextModeIndex(2, 1, 1) == 0, "rotor down from Touch typing wraps to Standard");
    check(VOTTouchTypingNextModeIndex(2, 0, 2) == 1, "rotor up from Standard wraps to Touch typing");
    check(VOTTouchTypingNextModeIndex(2, 1, 2) == 0, "rotor up from Touch typing: Standard");
    check(VOTTouchTypingNextModeIndex(2, -1, 1) == 0 && VOTTouchTypingNextModeIndex(2, -1, 2) == 0,
          "an unknown saved mode moves to the first mode");

    printf("test_touchtyping: fails=%d\n", fails);
    return fails;
}
