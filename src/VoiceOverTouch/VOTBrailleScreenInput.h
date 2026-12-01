/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G: Braille Screen Input inside vot (milestone 2 of docs/bsi-design.md), built only with
 * VOT2G_BRAILLE_SCREEN_INPUT=1 (scripts/m5/build_vot.sh). With it off, vot is unchanged.
 *
 * The core (bsi/, its own portable C library) turns touches into braille events; vot is one adapter
 * on top of it. What the adapter does, as iOS 8's VoiceOver does it where that is known:
 *   - the rotor gets a "Braille Screen Input" item on a keyboard key or an element with a text cursor;
 *     turning the rotor onto it turns Braille Screen Input on, and turning the rotor off it turns it
 *     off again (as Apple's iPhone User Guide describes iOS's);
 *   - while it is on, every touch goes to the core instead of VoiceOver's own gestures, except the
 *     way out (kVOTBSIExitGesture below);
 *   - each event is spoken (the character, "space", the deleted character, "capital", "number", the
 *     dots of an unknown cell ...), and the text goes in by tapping the on-screen keyboard's keys, the
 *     way VoiceOver's own double tap types a key;
 *   - the swipes follow Apple's guide (the core's bsi_engine.c): one finger right a space, left delete;
 *     two fingers right a new line, left delete word; three fingers up return. Through the keyboard a
 *     new line is the return key only where that key types a line break (VOTBSIPlanKey below);
 *   - the calibration is kept in vot's preferences, and the pair window of the core is VoiceOver's own
 *     double-tap time;
 *   - in a secure (password) field nothing that tells what was typed or deleted is said, as iPhone OS
 *     3.2's VoiceOver does (VOTBSISecureFieldSilences below).
 *
 * These helpers are the adapter's pure decisions, shared with the host test
 * (src/tests/test_bsi_adapter.c). C99, no Apple frameworks: only the core's bsi.h. Every spoken word
 * here is VOT2G's own English text. */
#ifndef VOT_BRAILLE_SCREEN_INPUT_H
#define VOT_BRAILLE_SCREEN_INPUT_H

#include "bsi.h"

/* The rotor item's spoken name, and the VOTLocalizedStrings key a translation may use later. */
#define kVOTBSIRotorEnglishName "Braille Screen Input"
#define kVOTBSIRotorStringKey "search.rotor.braille.screen.input"
/* vot's preference (com.apple.Accessibility, as all of VOTConfiguration's) holding the calibration. */
#define kVOTBSICalibrationPreference "BrailleScreenInputCalibration"

/* ---- the way out ----
 * Two ways (docs/bsi-design.md sections 7 and 12.5):
 *   - a pinch: Stephen, 30 November 2026: "VOT recognizes "pinch" gestures natively, so that could stop
 *     BSI". VoiceOver's own gesture factory keeps watching the touches while Braille Screen Input is on;
 *     a pinch it recognises, which the checks of VOTBSIPinchFrame also take for one, turns Braille Screen
 *     Input off when the fingers lift. The rotor is not moved; "Braille Screen Input off" is said.
 *   - the rotor gesture, as on iOS: its first rotor step turns Braille Screen Input off and moves the
 *     rotor on.
 * The two-finger scrub (iOS's other way out; 3.1.3's VoiceOver has none) is written and tested here too
 * (VOTBSIScrubFrame) but off: to use it as well, change this one constant. */
enum { kVOTBSIExitRotor = 1, kVOTBSIExitTwoFingerScrub = 2, kVOTBSIExitPinch = 4 };
#define kVOTBSIExitGesture (kVOTBSIExitRotor | kVOTBSIExitPinch)

/* ---- the rotor ---- */

/* Where the rotor offers the item: in text fields (an element with a text cursor) and on the
 * keyboard's keys, as the Typing mode item. */
static inline int VOTBSIRotorOffered(int isKeyboardKey, int hasTextCursor) {
    return (isKeyboardKey || hasTextCursor) ? 1 : 0;
}

enum { kVOTBSIRotorStay = 0, kVOTBSIRotorEnter = 1, kVOTBSIRotorLeave = 2 };

/* After the rotor turned: landing on the item turns Braille Screen Input on; leaving it turns it off. */
static inline int VOTBSIRotorTransition(int active, int onItem) {
    if (onItem) {
        return active ? kVOTBSIRotorStay : kVOTBSIRotorEnter;
    }
    return active ? kVOTBSIRotorLeave : kVOTBSIRotorStay;
}

/* While Braille Screen Input is on, does a rotor step of VoiceOver's rotation gesture get through (and
 * end Braille Screen Input first)? Only when the rotor is the way out. */
static inline int VOTBSIRotorStepLeaves(int active) {
    return (active && (kVOTBSIExitGesture & kVOTBSIExitRotor) != 0) ? 1 : 0;
}

/* SpringBoard's AX notifications while Braille Screen Input is on: the screen locked (1004) or the
 * home screen came back (1015) end it, as the home and lock buttons do; the screen changing (1000,
 * also after a rotation) or another keyboard (1014) only mean the keys must be found again. */
enum { kVOTBSINotificationNone = 0, kVOTBSINotificationForgetKeys = 1, kVOTBSINotificationLeave = 2 };

static inline int VOTBSINotificationAction(int notification) {
    switch (notification) {
        case 1004:
        case 1015:
            return kVOTBSINotificationLeave;
        case 1000:
        case 1014:
            return kVOTBSINotificationForgetKeys;
        default:
            return kVOTBSINotificationNone;
    }
}

/* ---- timing ---- */

/* VoiceOver's own double-tap time from its gesture factory's tap speed (-[SCRCGestureFactory
 * tapSpeed], -1 to 1): 0.35 s - 0.15 s x speed, in milliseconds, rounded. vot sets the speed to 0.66,
 * which is 251 ms. */
static inline uint16_t VOTBSIPairWindowMs(float tapSpeed) {
    double speed = tapSpeed;
    if (speed < -1.0) {
        speed = -1.0;
    } else if (speed > 1.0) {
        speed = 1.0;
    }
    double seconds = 0.35 + speed * -0.15;
    return (uint16_t)(seconds * 1000.0 + 0.5);
}

/* The core's settings in vot: screen-away mode (the design's first mode; telling it from tabletop
 * with the motion sensor is a later milestone), the 2G's five touches, VoiceOver's double-tap time. */
static inline void VOTBSIConfigure(bsi_config *cfg, float tapSpeed) {
    bsi_config_default(cfg);
    cfg->mode = BSI_MODE_SCREEN_AWAY;
    cfg->max_touches = 5;
    cfg->pair_window_ms = VOTBSIPairWindowMs(tapSpeed);
}

/* Milliseconds from mach_absolute_time ticks (numer / denom from mach_timebase_info). */
static inline uint32_t VOTBSITicksToMs(uint64_t ticks, uint32_t numer, uint32_t denom) {
    if (denom == 0) {
        return 0;
    }
    return (uint32_t)((ticks * numer) / ((uint64_t)denom * 1000000u));
}

/* A touch record's time: its own timestamp (GraphicsServices' mach_absolute_time) when that is
 * plausible, that is not later than now and at most 10 s old; else now. With the record's own time,
 * chords stay right when vot is slow to read the records. */
static inline uint32_t VOTBSIEventTimeMs(uint64_t recordTicks, uint64_t nowTicks, uint32_t numer, uint32_t denom) {
    uint32_t now = VOTBSITicksToMs(nowTicks, numer, denom);
    if (recordTicks == 0 || recordTicks > nowTicks) {
        return now;
    }
    if (VOTBSITicksToMs(nowTicks - recordTicks, numer, denom) > 10000u) {
        return now;
    }
    return VOTBSITicksToMs(recordTicks, numer, denom);
}

/* ---- touches ---- */

/* One path of a GraphicsServices hand event, as vot reads it (VOTGSPathInfo). */
typedef struct {
    uint32_t index;    /* pathIndex: the finger's identity */
    uint8_t proximity; /* bit 1: touching */
    float x, y;        /* screen points */
} VOTBSIPath;

static inline int32_t VOTBSIRound(float v) {
    return (int32_t)(v >= 0.0f ? v + 0.5f : v - 0.5f);
}

/* The touches of one hand event for bsi_feed_frame: -1 when the hand type is none VoiceOver reads (1,
 * 2 and 5 carry fingers, 6 is the last finger up), else how many touches went into out (the paths
 * that are touching, each id once, at most cap). */
static inline int VOTBSIFrameFromPaths(int handType, const VOTBSIPath *paths, size_t n, bsi_touch *out, size_t cap) {
    size_t i, j, k = 0;
    if (handType == 6) {
        return 0;
    }
    if (handType != 1 && handType != 2 && handType != 5) {
        return -1;
    }
    for (i = 0; i < n && k < cap; i++) {
        int seen = 0;
        if (!(paths[i].proximity & 0x02)) {
            continue;
        }
        for (j = 0; j < k; j++) {
            seen |= out[j].id == paths[i].index;
        }
        if (seen) {
            continue;
        }
        out[k].id = paths[i].index;
        out[k].x = VOTBSIRound(paths[i].x);
        out[k].y = VOTBSIRound(paths[i].y);
        k++;
    }
    return (int)k;
}

/* The fingers that turned Braille Screen Input on (the rotor) are still down when it comes on; the
 * core sees nothing until the screen has once been clear, so they type nothing. When it comes on with
 * the first frame of a new gesture (the screen was clear before it: turned on by a flick that had
 * already ended), that gesture is the user's first braille and goes to the core. */
typedef struct {
    uint8_t armed;
} VOTBSIGate;

static inline void VOTBSIGateReset(VOTBSIGate *g) { g->armed = 0; }

static inline void VOTBSIGateStart(VOTBSIGate *g, int screenWasClear) { g->armed = screenWasClear ? 1 : 0; }

/* 1 when this frame (ntouches on the screen) goes to the core. */
static inline int VOTBSIGateFrame(VOTBSIGate *g, size_t ntouches) {
    if (!g->armed) {
        if (ntouches == 0) {
            g->armed = 1;
        }
        return 0;
    }
    return 1;
}

/* The two-finger scrub (iOS: two fingers back and forth three times quickly, a "z"). Off unless
 * kVOTBSIExitGesture has kVOTBSIExitTwoFingerScrub. Exactly two fingers; their middle must turn round
 * twice, each stroke at least kVOTBSIScrubStroke points along the screen's x axis, all within
 * kVOTBSIScrubTimeMs of the first stroke starting. */
#define kVOTBSIScrubStroke 24
#define kVOTBSIScrubTimeMs 1500u
#define kVOTBSIScrubStrokes 3
typedef struct {
    uint8_t tracking, strokes;
    int8_t dir;
    int32_t extreme;
    uint32_t t0;
} VOTBSIScrub;

static inline void VOTBSIScrubReset(VOTBSIScrub *s) {
    s->tracking = 0;
    s->strokes = 0;
    s->dir = 0;
    s->extreme = 0;
    s->t0 = 0;
}

/* Feed every frame; 1 once the scrub is complete (and the detector starts again). */
static inline int VOTBSIScrubFrame(VOTBSIScrub *s, uint32_t t, const bsi_touch *touches, size_t n) {
    int32_t mid;
    if (n != 2) {
        VOTBSIScrubReset(s);
        return 0;
    }
    mid = (touches[0].x + touches[1].x) / 2;
    if (!s->tracking || (uint32_t)(t - s->t0) > kVOTBSIScrubTimeMs) {
        s->tracking = 1;
        s->strokes = 0;
        s->dir = 0;
        s->extreme = mid;
        s->t0 = t;
        return 0;
    }
    if (s->dir == 0) {
        if (mid - s->extreme >= kVOTBSIScrubStroke || s->extreme - mid >= kVOTBSIScrubStroke) {
            s->dir = (int8_t)(mid > s->extreme ? 1 : -1);
            s->strokes = 1;
            s->extreme = mid;
        }
        return 0;
    }
    if ((s->dir > 0 && mid > s->extreme) || (s->dir < 0 && mid < s->extreme)) {
        s->extreme = mid; /* still going the same way */
        return 0;
    }
    if ((s->dir > 0 ? s->extreme - mid : mid - s->extreme) >= kVOTBSIScrubStroke) {
        s->dir = (int8_t)-s->dir;
        s->strokes++;
        s->extreme = mid;
        if (s->strokes >= kVOTBSIScrubStrokes) {
            VOTBSIScrubReset(s);
            return 1;
        }
    }
    return 0;
}

/* ---- the calibration in vot's preferences ----
 * Saved as 16 numbers: the format version, the mode it was made in, the six dots' x then y, and the
 * user's right (bsi_calibration, input coordinates). A calibration from the other mode, an older
 * format or one out of range is not used. */
#define kVOTBSICalibrationVersion 1
#define kVOTBSICalibrationWords 16
#define kVOTBSICoordinateLimit 32767

static inline void VOTBSICalibrationEncode(const bsi_calibration *cal, bsi_mode mode, int32_t out[kVOTBSICalibrationWords]) {
    int i;
    out[0] = kVOTBSICalibrationVersion;
    out[1] = (int32_t)mode;
    for (i = 0; i < 6; i++) {
        out[2 + i] = cal->x[i];
        out[8 + i] = cal->y[i];
    }
    out[14] = cal->right_x;
    out[15] = cal->right_y;
}

/* 1 and *cal when words (n of them) are a usable calibration for mode. */
static inline int VOTBSICalibrationDecode(const int32_t *words, size_t n, bsi_mode mode, bsi_calibration *cal) {
    size_t i;
    if (words == 0 || n != kVOTBSICalibrationWords || words[0] != kVOTBSICalibrationVersion ||
        words[1] != (int32_t)mode) {
        return 0;
    }
    for (i = 2; i < n; i++) {
        if (words[i] > kVOTBSICoordinateLimit || words[i] < -kVOTBSICoordinateLimit) {
            return 0;
        }
    }
    if (words[14] == 0 && words[15] == 0) {
        return 0;
    }
    for (i = 0; i < 6; i++) {
        cal->x[i] = words[2 + i];
        cal->y[i] = words[8 + i];
    }
    cal->right_x = words[14];
    cal->right_y = words[15];
    cal->valid = 1;
    return 1;
}

/* ---- the pinch, the way out ----
 * A pinch is two fingers that land together and move towards each other, or away from each other, along
 * the line between them. Braille chords are taps of up to five fingers, so a pinch must never take one,
 * nor a swipe that types something. It leaves Braille Screen Input only when all of these hold when the
 * screen is clear again:
 *   1. exactly two touches since the screen was last clear: never a third, and neither touch lifted and
 *      came back or was replaced by another (VoiceOver's gesture factory, missing a finger's id, would
 *      measure a different finger: a jump that it could take for a pinch);
 *   2. the core threw the same gesture away as two fingers that went different ways
 *      (VOTBSIPinchDiscarded): so both moved at least the core's swipe distance (40 points), which no
 *      chord does, however sloppy, and they landed within the core's chord window (150 ms) of each
 *      other, as one gesture, so the core typed nothing for either finger; no tap, no space, delete,
 *      new line, delete word or return is ever a pinch;
 *   3. the shape (VOTBSIPinchShape): each finger moved within 45 degrees of the line between where the
 *      two landed, towards the other finger or away from it, both the same way (in, or out), and the
 *      distance between them changed by at least kVOTBSIPinchMinChange points and by at least a quarter
 *      of the larger distance. A rotation (the fingers moving across that line, the rotor's gesture) is
 *      not a pinch, and fingers that land close together cannot pass by a small wobble that is a large
 *      part of a small distance;
 *   4. VoiceOver's own gesture factory recognised a pinch (its pinching state) during the gesture: the
 *      native pinch Stephen named, with VoiceOver's own thresholds (a change of at least 1 / 2.75 of the
 *      distance, the line turning only a little).
 * A pinch that the factory takes for a rotation first is the rotor's gesture instead, which leaves too
 * (and moves the rotor). */
#define kVOTBSIPinchMinChange 40 /* points */
#define kVOTBSIPinchFactoryNeeded 1 /* 4. above; 0 would leave it to 1 to 3 alone */

typedef struct {
    uint8_t n;       /* touches this gesture has had: 0, 1 or 2 */
    uint8_t spoiled; /* not a pinch (1. above), until the screen is clear */
    uint8_t factory; /* VoiceOver's gesture factory said "pinching" during this gesture */
    uint8_t down[2];
    uint32_t id[2];
    int32_t x0[2], y0[2]; /* where each finger landed */
    int32_t x[2], y[2];   /* where each finger was last */
} VOTBSIPinch;

static inline void VOTBSIPinchReset(VOTBSIPinch *p) {
    int k;
    p->n = 0;
    p->spoiled = 0;
    p->factory = 0;
    for (k = 0; k < 2; k++) {
        p->down[k] = 0;
        p->id[k] = 0;
        p->x0[k] = p->y0[k] = p->x[k] = p->y[k] = 0;
    }
}

/* VoiceOver's gesture factory was in its pinching state after a touch record; counts only while a
 * gesture is on the screen. */
static inline void VOTBSIPinchNoteFactory(VOTBSIPinch *p) {
    if (p->n != 0) {
        p->factory = 1;
    }
}

static inline uint32_t VOTBSIISqrt(uint64_t v) {
    uint64_t r = 0, bit = (uint64_t)1 << 62;
    while (bit > v) {
        bit >>= 2;
    }
    while (bit != 0) {
        if (v >= r + bit) {
            v -= r + bit;
            r = (r >> 1) + bit;
        } else {
            r >>= 1;
        }
        bit >>= 2;
    }
    return (uint32_t)r;
}

static inline int64_t VOTBSIAbs64(int64_t v) { return v < 0 ? -v : v; }

/* 3. above: finger a from (ax0, ay0) to (ax1, ay1), finger b from (bx0, by0) to (bx1, by1). */
static inline int VOTBSIPinchShape(int32_t ax0, int32_t ay0, int32_t bx0, int32_t by0, int32_t ax1, int32_t ay1,
                                   int32_t bx1, int32_t by1) {
    const int32_t lim = kVOTBSICoordinateLimit;
    int64_t vx, vy, dax, day, dbx, dby, ra, ta, rb, tb, ex, ey;
    uint32_t s0, s1, big, small;
    int in;
    if (ax0 > lim || ax0 < -lim || ay0 > lim || ay0 < -lim || bx0 > lim || bx0 < -lim || by0 > lim || by0 < -lim ||
        ax1 > lim || ax1 < -lim || ay1 > lim || ay1 < -lim || bx1 > lim || bx1 < -lim || by1 > lim || by1 < -lim) {
        return 0;
    }
    vx = (int64_t)bx0 - ax0; /* the line between where they landed, from a to b */
    vy = (int64_t)by0 - ay0;
    if (vx == 0 && vy == 0) {
        return 0;
    }
    dax = (int64_t)ax1 - ax0;
    day = (int64_t)ay1 - ay0;
    dbx = (int64_t)bx1 - bx0;
    dby = (int64_t)by1 - by0;
    ra = dax * vx + day * vy; /* along the line: > 0 is towards b */
    ta = dax * vy - day * vx; /* across it */
    rb = dbx * vx + dby * vy; /* < 0 is towards a */
    tb = dbx * vy - dby * vx;
    if (!((ra > 0 && rb < 0) || (ra < 0 && rb > 0))) {
        return 0; /* not towards each other, nor away from each other */
    }
    if (VOTBSIAbs64(ra) <= VOTBSIAbs64(ta) || VOTBSIAbs64(rb) <= VOTBSIAbs64(tb)) {
        return 0; /* a finger moved across the line more than along it */
    }
    in = ra > 0;
    ex = (int64_t)bx1 - ax1;
    ey = (int64_t)by1 - ay1;
    s0 = VOTBSIISqrt((uint64_t)(vx * vx + vy * vy));
    s1 = VOTBSIISqrt((uint64_t)(ex * ex + ey * ey));
    if (in ? s1 >= s0 : s1 <= s0) {
        return 0;
    }
    big = s0 > s1 ? s0 : s1;
    small = s0 > s1 ? s1 : s0;
    return (big - small >= (uint32_t)kVOTBSIPinchMinChange && 4u * (big - small) >= big) ? 1 : 0;
}

/* Feed every frame that goes to the core, before it goes there. 1 when this frame is the clear screen
 * after a gesture that meets 1, 3 and 4 above; the adapter leaves only if the core's events for the same
 * frame meet 2 (VOTBSIPinchDiscarded). The detector then starts again. */
static inline int VOTBSIPinchFrame(VOTBSIPinch *p, const bsi_touch *touches, size_t n) {
    size_t i;
    int k, found;
    uint8_t seen[2] = { 0, 0 };
    if (n == 0) {
        int pinch = !p->spoiled && p->n == 2 && (p->factory || !kVOTBSIPinchFactoryNeeded) &&
                    VOTBSIPinchShape(p->x0[0], p->y0[0], p->x0[1], p->y0[1], p->x[0], p->y[0], p->x[1], p->y[1]);
        VOTBSIPinchReset(p);
        return pinch;
    }
    if (p->spoiled) {
        return 0;
    }
    if (n > 2) {
        p->spoiled = 1;
        return 0;
    }
    for (i = 0; i < n; i++) {
        found = -1;
        for (k = 0; k < (int)p->n; k++) {
            if (p->id[k] == touches[i].id) {
                found = k;
            }
        }
        if (found < 0) {
            if (p->n == 2) {
                p->spoiled = 1; /* a third finger, or one replaced by another */
                return 0;
            }
            found = (int)p->n++;
            p->id[found] = touches[i].id;
            p->x0[found] = touches[i].x;
            p->y0[found] = touches[i].y;
            p->down[found] = 1;
        } else if (!p->down[found]) {
            p->spoiled = 1; /* lifted, and the same id came back */
            return 0;
        }
        p->x[found] = touches[i].x;
        p->y[found] = touches[i].y;
        seen[found] = 1;
    }
    for (k = 0; k < (int)p->n; k++) {
        if (!seen[k]) {
            p->down[k] = 0;
        }
    }
    return 0;
}

/* 2. above: the core threw the gesture away as two fingers that went different ways. */
static inline int VOTBSIPinchDiscarded(const bsi_event *ev) {
    return ev->type == BSI_EV_IGNORED && ev->reason == BSI_REASON_DIRECTIONS_DIFFER && ev->fingers == 2;
}

/* ---- what is spoken ---- */

enum {
    kVOTBSISpeakNothing = 0,
    kVOTBSISpeakText = 1,      /* the text in the buffer */
    kVOTBSISpeakCharacter = 2  /* a character: vot names it (*codepoint; the buffer has it in UTF-8) */
};

static inline size_t VOTBSIAppend(char *buf, size_t size, size_t len, const char *s) {
    while (*s != 0) {
        if (len + 1 < size) {
            buf[len] = *s;
        }
        len++;
        s++;
    }
    if (size != 0) {
        buf[len < size ? len : size - 1] = 0;
    }
    return len;
}

/* UTF-8 of one code point (at most 4 bytes and the terminator). */
static inline size_t VOTBSIUTF8(uint32_t cp, char *buf, size_t size) {
    char tmp[5];
    size_t n;
    if (cp < 0x80) {
        tmp[0] = (char)cp;
        n = 1;
    } else if (cp < 0x800) {
        tmp[0] = (char)(0xC0 | (cp >> 6));
        tmp[1] = (char)(0x80 | (cp & 0x3F));
        n = 2;
    } else if (cp < 0x10000) {
        tmp[0] = (char)(0xE0 | (cp >> 12));
        tmp[1] = (char)(0x80 | ((cp >> 6) & 0x3F));
        tmp[2] = (char)(0x80 | (cp & 0x3F));
        n = 3;
    } else {
        tmp[0] = (char)(0xF0 | (cp >> 18));
        tmp[1] = (char)(0x80 | ((cp >> 12) & 0x3F));
        tmp[2] = (char)(0x80 | ((cp >> 6) & 0x3F));
        tmp[3] = (char)(0x80 | (cp & 0x3F));
        n = 4;
    }
    tmp[n] = 0;
    if (size != 0) {
        buf[0] = 0;
        if (n < size) { /* never half a character */
            VOTBSIAppend(buf, size, 0, tmp);
        }
    }
    return n;
}

/* "dot 4" or "dots 1 2 5": how a cell is said. */
static inline size_t VOTBSIAppendDots(char *buf, size_t size, size_t len, uint8_t dots) {
    int i, count = 0;
    char one[3] = { ' ', '0', 0 };
    for (i = 1; i <= 6; i++) {
        count += (dots & BSI_DOT(i)) ? 1 : 0;
    }
    len = VOTBSIAppend(buf, size, len, count == 1 ? "dot" : "dots");
    if (count == 0) {
        return VOTBSIAppend(buf, size, len, " none");
    }
    for (i = 1; i <= 6; i++) {
        if (dots & BSI_DOT(i)) {
            one[1] = (char)('0' + i);
            len = VOTBSIAppend(buf, size, len, one);
        }
    }
    return len;
}

/* Cells one after another: "dots 4 6, dot 1". */
static inline size_t VOTBSIAppendCells(char *buf, size_t size, size_t len, const uint8_t *cells, size_t n) {
    size_t i;
    for (i = 0; i < n; i++) {
        if (i != 0) {
            len = VOTBSIAppend(buf, size, len, ", ");
        }
        len = VOTBSIAppendDots(buf, size, len, cells[i]);
    }
    return len;
}

static inline const char *VOTBSIIndicatorName(uint8_t indicator) {
    switch (indicator) {
        case BSI_IND_CAPITAL_LETTER: return "capital";
        case BSI_IND_CAPITAL_WORD: return "capital word";
        case BSI_IND_CAPITAL_PASSAGE: return "capital passage";
        case BSI_IND_CAPITAL_TERMINATOR: return "capital terminator";
        case BSI_IND_NUMERIC: return "number";
        case BSI_IND_GRADE1_SYMBOL: return "grade 1";
        case BSI_IND_GRADE1_WORD: return "grade 1 word";
        case BSI_IND_GRADE1_PASSAGE: return "grade 1 passage";
        case BSI_IND_GRADE1_TERMINATOR: return "grade 1 terminator";
        default: return "";
    }
}

/* What vot says for one event of the core. Delete word is spoken by the adapter from the text it
 * typed (VOTBSIMirror), and a delete beyond what the core remembers is left to VoiceOver's own echo of
 * the text field, which names the character the field lost. */
static inline int VOTBSISpeechForEvent(const bsi_event *ev, char *buf, size_t size, uint32_t *codepoint) {
    size_t n;
    if (size != 0) {
        buf[0] = 0;
    }
    *codepoint = 0;
    switch (ev->type) {
        case BSI_EV_CHAR:
            *codepoint = ev->codepoint;
            VOTBSIUTF8(ev->codepoint, buf, size);
            return kVOTBSISpeakCharacter;
        case BSI_EV_SPACE:
            VOTBSIAppend(buf, size, 0, "space");
            return kVOTBSISpeakText;
        case BSI_EV_NEW_LINE:
            VOTBSIAppend(buf, size, 0, "new line");
            return kVOTBSISpeakText;
        case BSI_EV_RETURN:
            VOTBSIAppend(buf, size, 0, "return");
            return kVOTBSISpeakText;
        case BSI_EV_INDICATOR:
            n = VOTBSIAppend(buf, size, 0, VOTBSIIndicatorName(ev->indicator));
            return n != 0 ? kVOTBSISpeakText : kVOTBSISpeakNothing;
        case BSI_EV_PENDING: /* a prefix waiting for its next cell: the cell just entered */
            if (ev->ncells == 0) {
                return kVOTBSISpeakNothing;
            }
            VOTBSIAppendDots(buf, size, 0, ev->cells[ev->ncells - 1]);
            return kVOTBSISpeakText;
        case BSI_EV_UNKNOWN:
            VOTBSIAppendCells(buf, size, 0, ev->cells, ev->ncells);
            return kVOTBSISpeakText;
        case BSI_EV_DELETE:
            switch (ev->what) {
                case BSI_DEL_CHAR:
                    *codepoint = ev->codepoint;
                    VOTBSIUTF8(ev->codepoint, buf, size);
                    return kVOTBSISpeakCharacter;
                case BSI_DEL_SPACE:
                    VOTBSIAppend(buf, size, 0, "space");
                    return kVOTBSISpeakText;
                case BSI_DEL_RETURN:
                    VOTBSIAppend(buf, size, 0, "return");
                    return kVOTBSISpeakText;
                case BSI_DEL_NEW_LINE:
                    VOTBSIAppend(buf, size, 0, "new line");
                    return kVOTBSISpeakText;
                case BSI_DEL_PENDING:
                case BSI_DEL_UNKNOWN_CELL:
                    VOTBSIAppendCells(buf, size, 0, ev->cells, ev->ncells);
                    return ev->ncells != 0 ? kVOTBSISpeakText : kVOTBSISpeakNothing;
                case BSI_DEL_INDICATOR:
                    n = VOTBSIAppend(buf, size, 0, VOTBSIIndicatorName(ev->indicator));
                    return n != 0 ? kVOTBSISpeakText : kVOTBSISpeakNothing;
                default:
                    return kVOTBSISpeakNothing;
            }
        case BSI_EV_CALIBRATED:
            VOTBSIAppend(buf, size, 0, "calibrated");
            return kVOTBSISpeakText;
        case BSI_EV_CALIBRATION_FAILED:
            VOTBSIAppend(buf, size, 0, "calibration failed");
            return kVOTBSISpeakText;
        case BSI_EV_NOT_CALIBRATED:
            VOTBSIAppend(buf, size, 0, "not calibrated");
            return kVOTBSISpeakText;
        default: /* CELL (its translation follows), DELETE_WORD, SWIPE, IGNORED */
            return kVOTBSISpeakNothing;
    }
}

/* Does the adapter speak this delete itself, so VoiceOver's own echo of the field should stay quiet
 * for it? (A character, a space, a new line or a return the core typed: yes. Beyond the core's memory:
 * no.) */
static inline int VOTBSIDeleteSpokenByAdapter(const bsi_event *ev) {
    return ev->type == BSI_EV_DELETE && ev->count > 0 &&
           (ev->what == BSI_DEL_CHAR || ev->what == BSI_DEL_SPACE || ev->what == BSI_DEL_RETURN ||
            ev->what == BSI_DEL_NEW_LINE);
}

/* ---- secure (password) fields ----
 * Stephen, 30 November 2026: "Braille should follow the 3.2 behavior", whether or not SecureCharacter
 * is built in. As iPhone OS 3.2's VoiceOver, in a secure field nothing is said that tells what was
 * typed or deleted: no character, no space, no indicator ("capital", "number" ...), no waiting prefix
 * or unknown cell, and no deletion of any of them, nor delete word's text. What tells nothing of the
 * content is still said: new line and return (3.2 still speaks the return key), calibration and "not
 * calibrated", and Braille Screen Input on, off and "no keyboard"; the boundary sound still plays when
 * nothing could be typed. vot takes a field as secure when its first responder has the secure text
 * field trait, the test SecureCharacter's vot side makes (UIKit.axbundle sets that trait from the
 * field's isSecureTextEntry), asked afresh for each event this applies to. */
static inline int VOTBSISecureFieldSilences(const bsi_event *ev) {
    switch (ev->type) {
        case BSI_EV_CHAR:
        case BSI_EV_INDICATOR:
        case BSI_EV_PENDING:
        case BSI_EV_UNKNOWN:
        case BSI_EV_SPACE:
        case BSI_EV_DELETE:
        case BSI_EV_DELETE_WORD:
            return 1;
        default: /* new line, return, calibration, not calibrated, cell, swipe, ignored */
            return 0;
    }
}

/* What vot says for an event in the field being typed into (secure: 1 for a secure field). */
static inline int VOTBSISpeechForEventInField(const bsi_event *ev, int secure, char *buf, size_t size, uint32_t *codepoint) {
    if (secure && VOTBSISecureFieldSilences(ev)) {
        if (size != 0) {
            buf[0] = 0;
        }
        *codepoint = 0;
        return kVOTBSISpeakNothing;
    }
    return VOTBSISpeechForEvent(ev, buf, size, codepoint);
}

/* How many of VoiceOver's own echoes of a delete (BSI_EV_DELETE) to keep quiet. Outside a secure field,
 * the deletions the adapter said itself. In a secure field the adapter says nothing, and VoiceOver must
 * not either: every character deleted, unless SecureCharacter is built in, whose vot says nothing for
 * any change to a secure field, so no echo comes (and none may be waited for: it would quiet the next
 * field's echo instead). */
static inline int VOTBSIDeleteEchoesToQuiet(const bsi_event *ev, int secure, int secureCharacterBuilt) {
    if (ev->type != BSI_EV_DELETE || ev->count <= 0) {
        return 0;
    }
    if (!secure) {
        return VOTBSIDeleteSpokenByAdapter(ev) ? ev->count : 0;
    }
    return secureCharacterBuilt ? 0 : ev->count;
}

/* The same for a delete word that deletes `deleted` characters: the adapter says the text it takes back
 * (outside a secure field), so every echo is kept quiet, but for a secure field with SecureCharacter. */
static inline int VOTBSIWordEchoesToQuiet(int deleted, int secure, int secureCharacterBuilt) {
    return (deleted <= 0 || (secure && secureCharacterBuilt)) ? 0 : deleted;
}

/* Delete word, when the core's memory ran out, finishes the word from the field's text; a secure field
 * does not give its text (its value is "n secure characters"), so there only what the core remembers
 * is deleted. */
static inline int VOTBSIDeleteWordReadsField(const bsi_event *ev, int secure) {
    return ev->type == BSI_EV_DELETE_WORD && (ev->flags & BSI_FLAG_INCOMPLETE) && !secure;
}

/* ---- what the adapter typed (to say what a delete word took back) ---- */
#define kVOTBSIMirrorSize 64
typedef struct {
    uint32_t c[kVOTBSIMirrorSize];
    uint8_t n;
} VOTBSIMirror;

static inline void VOTBSIMirrorReset(VOTBSIMirror *m) { m->n = 0; }

static inline void VOTBSIMirrorPush(VOTBSIMirror *m, uint32_t cp) {
    size_t i;
    if (m->n == kVOTBSIMirrorSize) {
        for (i = 1; i < kVOTBSIMirrorSize; i++) {
            m->c[i - 1] = m->c[i];
        }
        m->n--;
    }
    m->c[m->n++] = cp;
}

/* Takes back the last count characters (fewer when it holds fewer); writes them in typing order to
 * out (cap of them) and returns how many it had. */
static inline size_t VOTBSIMirrorPop(VOTBSIMirror *m, size_t count, uint32_t *out, size_t cap) {
    size_t k = count < m->n ? count : m->n, i;
    for (i = 0; i < k && i < cap; i++) {
        out[i] = m->c[m->n - k + i];
    }
    m->n = (uint8_t)(m->n - k);
    return k;
}

/* ---- VoiceOver's own echo of deletions, kept quiet for the ones the adapter already said ---- */
#define kVOTBSIEchoWindowMs 2000u
typedef struct {
    int pending;
    uint32_t until;
} VOTBSIEchoGuard;

static inline void VOTBSIEchoReset(VOTBSIEchoGuard *g) {
    g->pending = 0;
    g->until = 0;
}

static inline void VOTBSIEchoExpect(VOTBSIEchoGuard *g, int count, uint32_t now) {
    if ((int32_t)(g->until - now) < 0) {
        g->pending = 0;
    }
    g->pending += count;
    if (g->pending > 64) {
        g->pending = 64;
    }
    g->until = now + kVOTBSIEchoWindowMs;
}

/* 1: this deletion's echo is one the adapter already spoke. */
static inline int VOTBSIEchoConsume(VOTBSIEchoGuard *g, uint32_t now) {
    if (g->pending <= 0 || (int32_t)(g->until - now) < 0) {
        g->pending = 0;
        return 0;
    }
    g->pending--;
    return 1;
}

/* ---- typing through the on-screen keyboard ----
 * vot finds the keyboard's keys through accessibility (a key under a probe point, then the keys before
 * and after it), and reads each key's role from its spoken label: one character, or the label of one of
 * UIKit.axbundle's strings below, in any of its languages. */
enum {
    kVOTBSIKeyNone = 0,
    kVOTBSIKeyChar,    /* codepoint */
    kVOTBSIKeySpace,
    kVOTBSIKeyDelete,
    kVOTBSIKeyReturn,  /* the plain return key: a line break in a text area */
    kVOTBSIKeyReturnAction, /* a return key labelled Go, Search, Send, Done, Next ...: the field's action */
    kVOTBSIKeyShift,
    kVOTBSIKeyLetters, /* ABC */
    kVOTBSIKeyNumbers, /* 123 */
    kVOTBSIKeySymbols, /* #+= */
    kVOTBSIKeyOther
};

typedef struct {
    const char *key; /* UIKit.axbundle Accessibility.strings key */
    uint8_t role;
} VOTBSIKeyRoleString;

static const VOTBSIKeyRoleString kVOTBSIKeyRoleStrings[] = {
    { "spacebar.key", kVOTBSIKeySpace },
    { "delete.key", kVOTBSIKeyDelete },
    { "shift.key", kVOTBSIKeyShift },
    { "more.letters.key", kVOTBSIKeyLetters },
    { "more.numbers.key", kVOTBSIKeyNumbers },
    { "more.symbols.key", kVOTBSIKeySymbols },
    { "keyboard.return.key.default", kVOTBSIKeyReturn },
    { "keyboard.return.key.go", kVOTBSIKeyReturnAction },
    { "keyboard.return.key.google", kVOTBSIKeyReturnAction },
    { "keyboard.return.key.join", kVOTBSIKeyReturnAction },
    { "keyboard.return.key.next", kVOTBSIKeyReturnAction },
    { "keyboard.return.key.route", kVOTBSIKeyReturnAction },
    { "keyboard.return.key.search", kVOTBSIKeyReturnAction },
    { "keyboard.return.key.send", kVOTBSIKeyReturnAction },
    { "keyboard.return.key.yahoo", kVOTBSIKeyReturnAction },
    { "keyboard.return.key.done", kVOTBSIKeyReturnAction },
    { "keyboard.return.key.emergency", kVOTBSIKeyReturnAction },
    { "more.key", kVOTBSIKeyOther },
    { "more.phone.key", kVOTBSIKeyOther },
    { "more.glyph.key", kVOTBSIKeyOther },
    { "more.handwriting.key", kVOTBSIKeyOther },
    { "next.international.keyboard.key", kVOTBSIKeyOther },
    { 0, 0 }
};

typedef struct {
    uint8_t role;
    uint32_t codepoint; /* kVOTBSIKeyChar */
} VOTBSIKey;

/* What to type: a character, or one of these (the core's space, new line, return and delete). */
#define kVOTBSIWantDelete 0x08u
#define kVOTBSIWantNewLine 0x0Au
#define kVOTBSIWantReturn 0x0Du
#define kVOTBSIWantSpace 0x20u

enum { kVOTBSIPlanFail = 0, kVOTBSIPlanTap, kVOTBSIPlanShiftTap, kVOTBSIPlanSwitch };
#define kVOTBSITriedLetters 1u
#define kVOTBSITriedNumbers 2u
#define kVOTBSITriedSymbols 4u

typedef struct {
    uint8_t action; /* kVOTBSIPlan* */
    int key;        /* the key to tap (or, for a switch, the plane key) */
    int shift;      /* kVOTBSIPlanShiftTap: the shift key, tapped first */
    unsigned tried; /* kVOTBSIPlanSwitch: the kVOTBSITried* bit this switch uses */
} VOTBSIPlan;

static inline int VOTBSIIsAsciiLetter(uint32_t c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
static inline uint32_t VOTBSIAsciiLower(uint32_t c) { return (c >= 'A' && c <= 'Z') ? c + 32u : c; }

static inline int VOTBSIFindRole(const VOTBSIKey *keys, size_t n, uint8_t role) {
    size_t i;
    for (i = 0; i < n; i++) {
        if (keys[i].role == role) {
            return (int)i;
        }
    }
    return -1;
}

static inline int VOTBSIFindChar(const VOTBSIKey *keys, size_t n, uint32_t c, int foldCase) {
    size_t i;
    for (i = 0; i < n; i++) {
        if (keys[i].role != kVOTBSIKeyChar) {
            continue;
        }
        if (keys[i].codepoint == c || (foldCase && VOTBSIAsciiLower(keys[i].codepoint) == VOTBSIAsciiLower(c))) {
            return (int)i;
        }
    }
    return -1;
}

/* The next step to type want on the key plane in keys, having already switched planes as tried says:
 *   the key itself; for a letter in the other case, shift then the key (shift does not move keys, so
 *   no new look at the keyboard is needed); else a plane key (ABC for a letter; 123, then #+= for
 *   anything else), after which vot looks at the keyboard again and asks once more; else fail.
 * Return is the return key whatever it says. A new line is the return key only when it is the plain
 *   one ("return"): one labelled Go, Search, Send, Done, Next ... does the field's action and types no
 *   line break, so a new line there fails (docs/bsi-design.md, section 12.3, the known limit). */
static inline VOTBSIPlan VOTBSIPlanKey(const VOTBSIKey *keys, size_t n, uint32_t want, unsigned tried) {
    VOTBSIPlan p;
    int k;
    p.action = kVOTBSIPlanFail;
    p.key = -1;
    p.shift = -1;
    p.tried = 0;
    if (want == kVOTBSIWantSpace || want == kVOTBSIWantNewLine || want == kVOTBSIWantReturn ||
        want == kVOTBSIWantDelete) {
        uint8_t role = want == kVOTBSIWantSpace ? kVOTBSIKeySpace
                     : (want == kVOTBSIWantNewLine || want == kVOTBSIWantReturn) ? kVOTBSIKeyReturn : kVOTBSIKeyDelete;
        k = VOTBSIFindRole(keys, n, role);
        if (k < 0 && want == kVOTBSIWantSpace) {
            k = VOTBSIFindChar(keys, n, ' ', 0);
        }
        if (k < 0 && want == kVOTBSIWantReturn) {
            k = VOTBSIFindRole(keys, n, kVOTBSIKeyReturnAction);
        }
        if (k >= 0) {
            p.action = kVOTBSIPlanTap;
            p.key = k;
        }
        return p;
    }
    k = VOTBSIFindChar(keys, n, want, 0);
    if (k >= 0) {
        p.action = kVOTBSIPlanTap;
        p.key = k;
        return p;
    }
    if (VOTBSIIsAsciiLetter(want)) {
        k = VOTBSIFindChar(keys, n, want, 1);
        if (k >= 0) {
            int s = VOTBSIFindRole(keys, n, kVOTBSIKeyShift);
            p.key = k;
            if (s >= 0) {
                p.action = kVOTBSIPlanShiftTap;
                p.shift = s;
            } else {
                p.action = kVOTBSIPlanTap; /* no shift key: the case the keyboard gives */
            }
            return p;
        }
        k = VOTBSIFindRole(keys, n, kVOTBSIKeyLetters);
        if (k >= 0 && !(tried & kVOTBSITriedLetters)) {
            p.action = kVOTBSIPlanSwitch;
            p.key = k;
            p.tried = kVOTBSITriedLetters;
        }
        return p;
    }
    k = VOTBSIFindRole(keys, n, kVOTBSIKeyNumbers);
    if (k >= 0 && !(tried & kVOTBSITriedNumbers)) {
        p.action = kVOTBSIPlanSwitch;
        p.key = k;
        p.tried = kVOTBSITriedNumbers;
        return p;
    }
    k = VOTBSIFindRole(keys, n, kVOTBSIKeySymbols);
    if (k >= 0 && !(tried & kVOTBSITriedSymbols)) {
        p.action = kVOTBSIPlanSwitch;
        p.key = k;
        p.tried = kVOTBSITriedSymbols;
    }
    return p;
}

/* After a new line or a return went to the keyboard (typed: 1 a key was tapped, 0 none could be, -1 no
 * keyboard; role: the key tapped), what the core remembers: a line break, kept, when the plain return
 * key was tapped; nothing went into the text when no key was (bsi_untype_last takes it back); and after
 * a return key that does the field's action (Go, Search, Next ...), the text and the cursor are no
 * longer known (bsi_reset_text, so a delete is left to VoiceOver's echo of the field). */
enum { kVOTBSILineKept = 0, kVOTBSILineTakeBack = 1, kVOTBSILineForgetText = 2 };

static inline int VOTBSILineOutcome(int typed, uint8_t role) {
    if (typed <= 0) {
        return kVOTBSILineTakeBack;
    }
    return role == kVOTBSIKeyReturn ? kVOTBSILineKept : kVOTBSILineForgetText;
}

/* Delete word when the core's memory ran out (BSI_FLAG_INCOMPLETE): how many more characters to take
 * from the text field. text (len UTF-16 units) is the field's text and cursor the insertion point
 * before the delete; already characters are being deleted from the core's memory, and deletedWord says
 * whether they held anything but spaces. The rest of the word goes, back to the previous space or
 * new line, which stays; when nothing but spaces went yet, the spaces before the word go too. */
static inline int VOTBSIIsSpaceUnit(uint16_t c) { return c == ' ' || c == '\n' || c == '\t' || c == 0xA0; }

static inline size_t VOTBSIFieldWordRest(const uint16_t *text, size_t len, size_t cursor, size_t already, int deletedWord) {
    size_t pos, start;
    if (cursor > len) {
        cursor = len;
    }
    if (already >= cursor) {
        return 0;
    }
    pos = start = cursor - already;
    if (!deletedWord) {
        while (pos > 0 && VOTBSIIsSpaceUnit(text[pos - 1])) {
            pos--;
        }
    }
    while (pos > 0 && !VOTBSIIsSpaceUnit(text[pos - 1])) {
        pos--;
    }
    return start - pos;
}

#endif
