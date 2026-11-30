/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G: the optional typing modes. Touch typing, the mode the iPad's iPhone OS 3.2 VoiceOver added,
 * is built with VOT2G_TOUCH_TYPING=1; Direct Touch Typing, which 3.2 does not have (later iOS
 * versions do), with VOT2G_DIRECT_TOUCH_TYPING=1 (scripts/m5/build_vot.sh). Either, both or none;
 * with none, vot stays the exact 3GS 3.1.3 port.
 *
 * Behaviour, as the iPad's 3.2 vot does it (docs/touchtyping-plan.md has the evidence):
 *   - the rotor offers a "typing mode" item on a keyboard key, or on an element with a text cursor;
 *   - flicking down or up on it cycles Standard typing and the modes that were built in (wrapping),
 *     speaks the new mode's name and keeps it in vot's own preferences under the TypingMode key; the
 *     default is Standard, and a saved mode that was not built in counts as Standard;
 *   - in Touch typing, lifting the finger types the key VoiceOver last spoke when the lift point is
 *     inside that key's frame grown by the key penumbra, unless the key also has the button trait
 *     or SpringBoard said the touch simulates a press. Double tap and split tap work as before;
 *   - keys that do not type a character (shift, delete, return and its variants, the more/number
 *     keys, the international key) stay double-tap keys in Touch typing too. The iPad gets this
 *     from its 3.2 UIKit.axbundle, which adds the button trait to them; see "Control keys" below;
 *   - Direct Touch Typing (Stephen's request, the name later iOS versions use): as Touch typing, but
 *     every keyboard key, control keys included, is typed on lift. A VOT2G addition, not a port:
 *     its key and English name are VOT2G's (TypingModeDirectTouchTyping).
 *
 * These helpers are the pure decisions, shared with the host test (src/tests/test_touchtyping.c).
 * The includer provides CGRect, CGPoint, CGRectInset and CGRectContainsPoint (vo2g_cg.h on the
 * phone, CoreGraphics on the host). */
#ifndef VOT_TOUCH_TYPING_H
#define VOT_TOUCH_TYPING_H

/* The typing modes, in rotor order: index in -[VOTElementManager _availableTypingModes], and each
 * mode's name, which is also its VOTLocalizedStrings key and the value saved under TypingMode. The
 * first two are the iPad's; Direct Touch Typing is VOT2G's. */
enum {
    kVOTTouchTypingModeStandard = 0,
    kVOTTouchTypingModeTouch = 1,
    kVOTTouchTypingModeDirect = 2,
    kVOTTouchTypingModeCount = 3
};
static const char *const kVOTTouchTypingModeNames[kVOTTouchTypingModeCount] = {
    "TypingModeStandard", "TypingModeTouchTyping", "TypingModeDirectTouchTyping"
};
/* Direct Touch Typing's spoken name when VOTLocalizedStrings has none. */
#define kVOTTouchTypingDirectModeEnglishName "Direct Touch Typing"

static inline int VOTTouchTypingStringsEqual(const char *a, const char *b) {
    if (a == 0 || b == 0) {
        return 0;
    }
    while (*a != 0 && *a == *b) {
        a++;
        b++;
    }
    return *a == 0 && *b == 0;
}

/* The modes the rotor cycles through, in order, for a build with touchBuilt / directBuilt: Standard
 * first, then Touch typing, then Direct Touch Typing, each only when built. Returns the count (1 to
 * 3); out gets the kVOTTouchTypingMode values. With neither built there is no Typing mode item, and
 * vot does not call this. */
static inline int VOTTouchTypingAvailableModes(int touchBuilt, int directBuilt, int out[kVOTTouchTypingModeCount]) {
    int n = 0;
    out[n++] = kVOTTouchTypingModeStandard;
    if (touchBuilt) {
        out[n++] = kVOTTouchTypingModeTouch;
    }
    if (directBuilt) {
        out[n++] = kVOTTouchTypingModeDirect;
    }
    return n;
}

/* The mode index of a saved TypingMode value, -1 when it is none of the modes. */
static inline int VOTTouchTypingModeIndexForName(const char *name) {
    for (int i = 0; i < kVOTTouchTypingModeCount; i++) {
        if (VOTTouchTypingStringsEqual(kVOTTouchTypingModeNames[i], name)) {
            return i;
        }
    }
    return -1;
}

/* How far a finger may stray from a keyboard key and still count as on it: five sixths of the
 * key's width, at most 33 points. vot uses it while tracking and when a finger lifts. */
static inline float VOTTouchTypingKeyPenumbra(float keyWidth) {
    float limit = keyWidth / -6.0f + keyWidth;
    if (limit > 33.0f) {
        limit = 33.0f;
    }
    return limit;
}

/* The lift decision of -[VOTElementManager _handleIdle:]: type the key only in Touch typing or
 * Direct Touch Typing (typingMode, a kVOTTouchTypingMode index), when SpringBoard did not say the
 * touch simulates a press, for a keyboard key that is not also a button and, in Touch typing only,
 * not a control key (VOTTouchTypingIsControlKeyStringKey), and when the lift point is inside the key's frame grown by its penumbra on every side
 * (penumbra: -[VOTElementManager keyboardKeyPenumbra:], that is VOTTouchTypingKeyPenumbra). */
static inline int VOTTouchTypingShouldTypeOnLift(int typingMode, int liftSimulatesPress, int isKeyboardKey,
                                                 int isButton, int isControlKey, CGRect keyFrame, float penumbra,
                                                 CGPoint liftPoint) {
    if ((typingMode != kVOTTouchTypingModeTouch && typingMode != kVOTTouchTypingModeDirect) ||
        liftSimulatesPress || !isKeyboardKey || isButton) {
        return 0;
    }
    if (isControlKey && typingMode == kVOTTouchTypingModeTouch) {
        return 0;
    }
    CGRect reach = CGRectInset(keyFrame, -penumbra, -penumbra);
    return CGRectContainsPoint(reach, liftPoint) ? 1 : 0;
}

/* The next typing mode when the rotor moves: direction 2 (flick up) goes back, any other forward;
 * both ends wrap. current is -1 when the saved mode is not one of the count modes: then the first. */
static inline int VOTTouchTypingNextModeIndex(int count, int current, int direction) {
    if (count <= 0) {
        return 0;
    }
    if (current < 0) {
        return 0;
    }
    int next = (direction == 2) ? current - 1 : current + 1;
    if (next < 0) {
        return count - 1;
    }
    if (next >= count) {
        return 0;
    }
    return next;
}

/* Control keys. The iPad's 3.2 UIKit.axbundle (-[UIAccessibilityElementKBKey accessibilityTraits])
 * adds the button trait to the keys named Return-Key, Shift-Key, More-Key, International-Key,
 * Dismiss-Key, Tab-Key, Delete-Key and Handwriting-Input, and to immediate-accent variant keys, so the
 * lift check above leaves them to a double tap. VOT2G's UIKit.axbundle is the 3GS's 3.1.3 one, which
 * does not, and adding the trait there would also make VoiceOver say "button" on them in both modes.
 * So vot recognises these keys itself, by their spoken label: a key whose label is the text of one of
 * the strings-table keys below, in any language of the accessibility bundle that names it, is a
 * control key. The space bar ("spacebar.key") types a character and is not one. The table names the
 * keys of the 3.1.3 keyboards (UIKit.axbundle) and the passcode keypad's delete key
 * (Preferences.axbundle); the iPad's Dismiss and Tab keys and handwriting input do not exist there. */
static const char *const kVOTTouchTypingControlKeyBundles[] = { "UIKit.axbundle", "Preferences.axbundle", 0 };
static const char *const kVOTTouchTypingControlKeyStringKeys[] = {
    "shift.key", "delete.key", "pin.key.backspace", "next.international.keyboard.key",
    "more.key", "more.letters.key", "more.numbers.key", "more.symbols.key", "more.phone.key",
    "more.glyph.key", "more.handwriting.key",
    "keyboard.return.key.default", "keyboard.return.key.go", "keyboard.return.key.google",
    "keyboard.return.key.join", "keyboard.return.key.next", "keyboard.return.key.route",
    "keyboard.return.key.search", "keyboard.return.key.send", "keyboard.return.key.yahoo",
    "keyboard.return.key.done", "keyboard.return.key.emergency",
    0
};

/* 1 when key (a strings-table key, such as "shift.key") names a control key. */
static inline int VOTTouchTypingIsControlKeyStringKey(const char *key) {
    if (key == 0) {
        return 0;
    }
    for (int i = 0; kVOTTouchTypingControlKeyStringKeys[i] != 0; i++) {
        if (VOTTouchTypingStringsEqual(kVOTTouchTypingControlKeyStringKeys[i], key)) {
            return 1;
        }
    }
    return 0;
}

#endif
