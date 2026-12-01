/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G Braille Screen Input: host test of vot's adapter decisions (src/VoiceOverTouch/
 * VOTBrailleScreenInput.h) on top of the real core (bsi/): the rotor item and its way in and out, the
 * notifications that end it, VoiceOver's double-tap time, touch records into frames, the gate that
 * keeps the rotor's own fingers out, the two-finger scrub, the pinch that leaves Braille Screen Input
 * (and the chords and swipes it must never take), the calibration saved and loaded again,
 * what is spoken for each event, what a delete word says, the deletion echo, how a character is typed
 * with the keyboard's keys, the swipes as vot feeds them (Apple's guide: two fingers right a new line,
 * three fingers up return), which return key a new line and a return may tap, and what a secure
 * (password) field keeps quiet. It runs on the build machine, not on the phone:
 * scripts/m5/test_bsi_adapter.sh compiles it with the host compiler and runs it.
 * Prints PASS/FAIL lines and "test_bsi_adapter: passes=N fails=M"; the exit status is M. */
#include <stdio.h>
#include <string.h>

#include "../VoiceOverTouch/VOTBrailleScreenInput.h"

static int passes = 0, fails = 0;

static void check(int ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) {
        passes++;
    } else {
        fails++;
    }
}

static int speech_is(const bsi_event *ev, int kind, const char *text) {
    char buf[96];
    uint32_t cp;
    int got = VOTBSISpeechForEvent(ev, buf, sizeof(buf), &cp);
    if (got != kind || strcmp(buf, text) != 0) {
        printf("  (got kind %d \"%s\", want kind %d \"%s\")\n", got, buf, kind, text);
        return 0;
    }
    return 1;
}

/* Every event the core has queued, into evs (at most cap); returns how many. */
static size_t drain(bsi_engine *e, bsi_event *evs, size_t cap) {
    size_t n = 0;
    bsi_event ev;
    while (bsi_next_event(e, &ev)) {
        if (n < cap) {
            evs[n] = ev;
        }
        n++;
    }
    return n;
}

static const bsi_event *find(const bsi_event *evs, size_t n, bsi_event_type type) {
    size_t i;
    for (i = 0; i < n; i++) {
        if (evs[i].type == type) {
            return &evs[i];
        }
    }
    return NULL;
}

/* A tap with the fingers at xs/ys landing together at t and lifting 60 ms later. */
static void tap(bsi_engine *e, uint32_t t, const int32_t *xs, const int32_t *ys, size_t n, uint32_t id0) {
    size_t i;
    for (i = 0; i < n; i++) {
        bsi_touch_down(e, t, id0 + (uint32_t)i, xs[i], ys[i]);
    }
    for (i = 0; i < n; i++) {
        bsi_touch_up(e, t + 60, id0 + (uint32_t)i, xs[i], ys[i]);
    }
}

static void test_rotor(void) {
    check(VOTBSIRotorOffered(1, 0) && VOTBSIRotorOffered(0, 1) && VOTBSIRotorOffered(1, 1), "rotor: item offered on a key and in a text field");
    check(!VOTBSIRotorOffered(0, 0), "rotor: no item elsewhere");
    check(VOTBSIRotorTransition(0, 1) == kVOTBSIRotorEnter, "rotor: turning onto the item turns it on");
    check(VOTBSIRotorTransition(1, 1) == kVOTBSIRotorStay, "rotor: staying on the item while on changes nothing");
    check(VOTBSIRotorTransition(1, 0) == kVOTBSIRotorLeave, "rotor: turning off the item while on turns it off");
    check(VOTBSIRotorTransition(0, 0) == kVOTBSIRotorStay, "rotor: other items while off change nothing");
    check(kVOTBSIExitGesture == (kVOTBSIExitRotor | kVOTBSIExitPinch), "way out: the pinch and the rotor, the scrub off");
    check(VOTBSIRotorStepLeaves(1) == 1 && VOTBSIRotorStepLeaves(0) == 0, "way out: a rotor step while on gets through and leaves");
    check(strcmp(kVOTBSIRotorEnglishName, "Braille Screen Input") == 0, "rotor: the item is called Braille Screen Input");
    check(VOTBSINotificationAction(1004) == kVOTBSINotificationLeave && VOTBSINotificationAction(1015) == kVOTBSINotificationLeave,
          "notifications: screen locked and home screen turn it off");
    check(VOTBSINotificationAction(1000) == kVOTBSINotificationForgetKeys && VOTBSINotificationAction(1014) == kVOTBSINotificationForgetKeys,
          "notifications: screen changed and another keyboard only mean finding the keys again");
    check(VOTBSINotificationAction(1001) == kVOTBSINotificationNone && VOTBSINotificationAction(1005) == kVOTBSINotificationNone &&
          VOTBSINotificationAction(1003) == kVOTBSINotificationNone, "notifications: layout, value and touch notifications change nothing");
}

static void test_timing(void) {
    bsi_config cfg;
    check(VOTBSIPairWindowMs(0.66f) == 251, "double-tap time: vot's tap speed 0.66 is 251 ms");
    check(VOTBSIPairWindowMs(0.0f) == 350, "double-tap time: speed 0 is 350 ms");
    check(VOTBSIPairWindowMs(-1.0f) == 500 && VOTBSIPairWindowMs(1.0f) == 200, "double-tap time: speeds -1 and 1 are 500 and 200 ms");
    check(VOTBSIPairWindowMs(5.0f) == 200 && VOTBSIPairWindowMs(-5.0f) == 500, "double-tap time: speeds outside -1..1 are clamped");
    VOTBSIConfigure(&cfg, 0.66f);
    check(cfg.pair_window_ms == 251 && cfg.max_touches == 5 && cfg.mode == BSI_MODE_SCREEN_AWAY && cfg.chord_window_ms == 150,
          "config: VoiceOver's double-tap time, five touches, screen away, 150 ms chords");
    check(VOTBSITicksToMs(5000000u, 1, 1) == 5, "time: 5e6 ns ticks are 5 ms");
    check(VOTBSITicksToMs(24000000u, 125, 3) == 1000, "time: 24e6 ticks at 125/3 are 1000 ms");
    check(VOTBSITicksToMs(123, 1, 0) == 0, "time: a zero denominator gives 0, not a crash");
    check(VOTBSIEventTimeMs(0, 9000000000ull, 1, 1) == 9000, "time: a record with no timestamp is now");
    check(VOTBSIEventTimeMs(9100000000ull, 9000000000ull, 1, 1) == 9000, "time: a record later than now is now");
    check(VOTBSIEventTimeMs(1000000000ull, 12000000000ull, 1, 1) == 12000, "time: a record over 10 s old is now");
    check(VOTBSIEventTimeMs(8950000000ull, 9000000000ull, 1, 1) == 8950, "time: a recent record keeps its own time");
}

static void test_frames(void) {
    VOTBSIPath paths[7] = {
        { 3, 0x02, 10.5f, 20.4f }, { 4, 0x00, 50.0f, 60.0f }, { 3, 0x02, 11.0f, 21.0f },
        { 5, 0x03, 100.0f, 200.0f }, { 6, 0x02, 1.0f, 2.0f }, { 7, 0x02, 3.0f, 4.0f }, { 8, 0x02, 5.0f, 6.0f },
    };
    bsi_touch out[8];
    int n = VOTBSIFrameFromPaths(2, paths, 3, out, 8);
    check(n == 1 && out[0].id == 3 && out[0].x == 11 && out[0].y == 20, "frames: touching paths only, each id once, rounded");
    check(VOTBSIFrameFromPaths(6, paths, 3, out, 8) == 0, "frames: hand type 6 is every finger up");
    check(VOTBSIFrameFromPaths(3, paths, 3, out, 8) == -1, "frames: other hand types are not touches");
    n = VOTBSIFrameFromPaths(1, paths, 7, out, 5);
    check(n == 5 && out[4].id == 8, "frames: at most the cap (the 2G's five)");
    {
        VOTBSIPath neg = { 1, 0x02, -3.5f, -0.4f };
        n = VOTBSIFrameFromPaths(5, &neg, 1, out, 8);
        check(n == 1 && out[0].x == -4 && out[0].y == 0, "frames: negative coordinates round away from zero");
    }
}

static void test_gate_and_scrub(void) {
    VOTBSIGate g;
    VOTBSIScrub s;
    bsi_touch two[2];
    int i, hit = 0, at = -1;
    VOTBSIGateReset(&g);
    check(!VOTBSIGateFrame(&g, 2) && !VOTBSIGateFrame(&g, 1), "gate: the rotor's fingers still down go nowhere");
    check(!VOTBSIGateFrame(&g, 0), "gate: the clear screen itself goes nowhere");
    check(VOTBSIGateFrame(&g, 3) && VOTBSIGateFrame(&g, 0), "gate: from then on every frame goes to the core");
    VOTBSIGateStart(&g, 0);
    check(!VOTBSIGateFrame(&g, 2), "gate: on during a gesture (the rotor), that gesture goes nowhere");
    VOTBSIGateStart(&g, 1);
    check(VOTBSIGateFrame(&g, 2), "gate: on with a new gesture (after a flick), it goes to the core");

    /* Two fingers going right, left, right (30 points each way), 20 ms per 10 points. */
    VOTBSIScrubReset(&s);
    for (i = 0; i <= 9; i++) {
        int32_t x = (i <= 3) ? 100 + 10 * i : (i <= 6) ? 130 - 10 * (i - 3) : 100 + 10 * (i - 6);
        two[0].id = 1; two[0].x = x; two[0].y = 100;
        two[1].id = 2; two[1].x = x + 40; two[1].y = 100;
        if (VOTBSIScrubFrame(&s, (uint32_t)(1000 + 20 * i), two, 2)) {
            hit++;
            at = i;
        }
    }
    check(hit == 1 && at == 9, "scrub: two fingers back and forth three times is a scrub, on the third stroke");
    VOTBSIScrubReset(&s);
    hit = 0;
    for (i = 0; i <= 9; i++) {
        int32_t x = (i <= 3) ? 100 + 5 * i : (i <= 6) ? 115 - 5 * (i - 3) : 100 + 5 * (i - 6);
        two[0].x = x; two[1].x = x + 40;
        hit += VOTBSIScrubFrame(&s, (uint32_t)(1000 + 20 * i), two, 2);
    }
    check(hit == 0, "scrub: strokes shorter than 24 points are not a scrub");
    VOTBSIScrubReset(&s);
    hit = 0;
    for (i = 0; i <= 9; i++) {
        int32_t x = (i <= 3) ? 100 + 10 * i : (i <= 6) ? 130 - 10 * (i - 3) : 100 + 10 * (i - 6);
        two[0].x = x; two[1].x = x + 40;
        hit += VOTBSIScrubFrame(&s, (uint32_t)(1000 + 300 * i), two, 2);
    }
    check(hit == 0, "scrub: too slow (over 1.5 s) is not a scrub");
    VOTBSIScrubReset(&s);
    hit = 0;
    for (i = 0; i <= 9; i++) {
        int32_t x = (i <= 3) ? 100 + 10 * i : (i <= 6) ? 130 - 10 * (i - 3) : 100 + 10 * (i - 6);
        two[0].x = x;
        hit += VOTBSIScrubFrame(&s, (uint32_t)(1000 + 20 * i), two, 1);
    }
    check(hit == 0, "scrub: one finger is not a scrub");
}

static void test_calibration(void) {
    bsi_engine a, b;
    bsi_config cfg;
    bsi_calibration ca, cb, decoded;
    int32_t words[kVOTBSICalibrationWords], bad[kVOTBSICalibrationWords];
    bsi_event evs[16];
    size_t n;
    const bsi_event *ev;
    /* Screen away: the right hand (4-5-6) lands first, on the screen's left; then the left hand. */
    int32_t rx[3] = { 100, 96, 100 }, ry[3] = { 150, 210, 270 };
    int32_t lx[3] = { 220, 224, 220 }, ly[3] = { 150, 210, 270 };
    int i, same = 1;

    VOTBSIConfigure(&cfg, 0.66f);
    bsi_init(&a, &cfg);
    tap(&a, 1000, rx, ry, 3, 10);
    tap(&a, 1000 + 60 + 200, lx, ly, 3, 20);
    bsi_tick(&a, 3000);
    n = drain(&a, evs, 16);
    check(find(evs, n, BSI_EV_CALIBRATED) != NULL, "calibration: two three-finger taps inside 251 ms calibrate");
    check(bsi_get_calibration(&a, &ca) == 1, "calibration: the core has it");
    VOTBSICalibrationEncode(&ca, cfg.mode, words);
    check(words[0] == kVOTBSICalibrationVersion && words[1] == (int32_t)BSI_MODE_SCREEN_AWAY, "calibration: saved with its version and mode");
    check(VOTBSICalibrationDecode(words, kVOTBSICalibrationWords, cfg.mode, &decoded) == 1, "calibration: read back");
    for (i = 0; i < 6; i++) {
        same &= decoded.x[i] == ca.x[i] && decoded.y[i] == ca.y[i];
    }
    check(same && decoded.right_x == ca.right_x && decoded.right_y == ca.right_y && decoded.valid, "calibration: read back unchanged");

    bsi_init(&b, &cfg);
    check(bsi_set_calibration(&b, &decoded) == 1 && bsi_get_calibration(&b, &cb) == 1, "calibration: a new engine (a new vot) takes it");
    {
        int32_t x = cb.x[0], y = cb.y[0];
        tap(&b, 5000, &x, &y, 1, 30);
        n = drain(&b, evs, 16);
        ev = find(evs, n, BSI_EV_CHAR);
        check(ev != NULL && ev->codepoint == 'a', "calibration: after loading, a finger on dot 1 types a");
    }
    {
        int32_t x[2] = { cb.x[0], cb.x[3] }, y[2] = { cb.y[0], cb.y[3] };
        tap(&b, 6000, x, y, 2, 40);
        n = drain(&b, evs, 16);
        ev = find(evs, n, BSI_EV_CHAR);
        check(ev != NULL && ev->codepoint == 'c', "calibration: after loading, dots 1 and 4 type c");
    }

    memcpy(bad, words, sizeof(bad));
    bad[0] = 2;
    check(!VOTBSICalibrationDecode(bad, kVOTBSICalibrationWords, cfg.mode, &decoded), "calibration: another format version is not used");
    check(!VOTBSICalibrationDecode(words, kVOTBSICalibrationWords, BSI_MODE_TABLETOP, &decoded), "calibration: one from the other mode is not used");
    check(!VOTBSICalibrationDecode(words, kVOTBSICalibrationWords - 1, cfg.mode, &decoded), "calibration: a short list is not used");
    memcpy(bad, words, sizeof(bad));
    bad[5] = 40000;
    check(!VOTBSICalibrationDecode(bad, kVOTBSICalibrationWords, cfg.mode, &decoded), "calibration: a value out of range is not used");
    memcpy(bad, words, sizeof(bad));
    bad[14] = bad[15] = 0;
    check(!VOTBSICalibrationDecode(bad, kVOTBSICalibrationWords, cfg.mode, &decoded), "calibration: one with no direction is not used");
    check(!VOTBSICalibrationDecode(NULL, 0, cfg.mode, &decoded), "calibration: nothing saved is not used");
}

static void test_speech(void) {
    bsi_engine e;
    bsi_config cfg;
    bsi_event evs[16], ev;
    size_t n;
    const bsi_event *x;
    char buf[16];

    VOTBSIConfigure(&cfg, 0.66f);
    bsi_init(&e, &cfg);
    bsi_type_cell(&e, 100, 0x01);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_CELL);
    check(x != NULL && speech_is(x, kVOTBSISpeakNothing, ""), "speech: the cell itself says nothing (its character follows)");
    x = find(evs, n, BSI_EV_CHAR);
    check(x != NULL && speech_is(x, kVOTBSISpeakCharacter, "a"), "speech: dot 1 says the character a");

    bsi_type_cell(&e, 200, BSI_DOT(6));
    bsi_type_cell(&e, 300, 0x03);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_INDICATOR);
    check(x != NULL && speech_is(x, kVOTBSISpeakText, "capital"), "speech: dot 6 says capital");
    x = find(evs, n, BSI_EV_CHAR);
    check(x != NULL && speech_is(x, kVOTBSISpeakCharacter, "B"), "speech: then dots 1 2 say B");

    bsi_type_space(&e, 400);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_SPACE);
    check(x != NULL && speech_is(x, kVOTBSISpeakText, "space"), "speech: space says space");
    bsi_type_return(&e, 450);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_RETURN);
    check(x != NULL && speech_is(x, kVOTBSISpeakText, "return"), "speech: return says return");
    bsi_type_new_line(&e, 460);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_NEW_LINE);
    check(x != NULL && speech_is(x, kVOTBSISpeakText, "new line"), "speech: new line says new line");
    bsi_type_delete(&e, 470);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->count == 1 && speech_is(x, kVOTBSISpeakText, "new line") && VOTBSIDeleteSpokenByAdapter(x),
          "speech: deleting a new line says new line (and the field's echo stays quiet)");
    bsi_type_delete(&e, 480);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->count == 1 && speech_is(x, kVOTBSISpeakText, "return") && VOTBSIDeleteSpokenByAdapter(x),
          "speech: deleting a return says return");
    bsi_type_space(&e, 490);
    drain(&e, evs, 16);

    bsi_type_cell(&e, 500, 0x3C); /* 3456 */
    bsi_type_cell(&e, 600, 0x01);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_INDICATOR);
    check(x != NULL && speech_is(x, kVOTBSISpeakText, "number"), "speech: the numeric indicator says number");
    x = find(evs, n, BSI_EV_CHAR);
    check(x != NULL && speech_is(x, kVOTBSISpeakCharacter, "1"), "speech: then dot 1 says 1");

    bsi_type_space(&e, 650);
    drain(&e, evs, 16);
    bsi_type_cell(&e, 700, BSI_FULL_CELL);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_UNKNOWN);
    check(x != NULL && speech_is(x, kVOTBSISpeakText, "dots 1 2 3 4 5 6"), "speech: an unknown cell says its dots");

    bsi_type_cell(&e, 800, 0x38); /* 456: a prefix */
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_PENDING);
    check(x != NULL && speech_is(x, kVOTBSISpeakText, "dots 4 5 6"), "speech: a waiting prefix says its dots");
    bsi_type_delete(&e, 900);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->count == 0 && speech_is(x, kVOTBSISpeakText, "dots 4 5 6"), "speech: deleting the prefix says its dots");
    check(x != NULL && !VOTBSIDeleteSpokenByAdapter(x), "speech: deleting a prefix removes nothing from the field");

    bsi_type_delete(&e, 1000); /* the unknown full cell */
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->count == 0 && speech_is(x, kVOTBSISpeakText, "dots 1 2 3 4 5 6"), "speech: deleting an unknown cell says its dots");
    bsi_type_delete(&e, 1100); /* the space */
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->count == 1 && speech_is(x, kVOTBSISpeakText, "space") && VOTBSIDeleteSpokenByAdapter(x),
          "speech: deleting a space says space (and the field's echo stays quiet)");
    bsi_type_delete(&e, 1200); /* the 1 */
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->count == 1 && speech_is(x, kVOTBSISpeakCharacter, "1") && VOTBSIDeleteSpokenByAdapter(x),
          "speech: deleting a character says the deleted character");
    bsi_type_delete(&e, 1300); /* the numeric indicator */
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->count == 0 && speech_is(x, kVOTBSISpeakText, "number"), "speech: deleting the numeric indicator says number");

    bsi_init(&e, &cfg);
    bsi_type_delete(&e, 100);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->count == 1 && speech_is(x, kVOTBSISpeakNothing, "") && !VOTBSIDeleteSpokenByAdapter(x),
          "speech: a delete beyond the core's memory is left to VoiceOver's echo of the field");

    memset(&ev, 0, sizeof(ev));
    ev.type = BSI_EV_CALIBRATED;
    check(speech_is(&ev, kVOTBSISpeakText, "calibrated"), "speech: calibrated");
    ev.type = BSI_EV_CALIBRATION_FAILED;
    check(speech_is(&ev, kVOTBSISpeakText, "calibration failed"), "speech: calibration failed");
    ev.type = BSI_EV_NOT_CALIBRATED;
    check(speech_is(&ev, kVOTBSISpeakText, "not calibrated"), "speech: not calibrated");
    ev.type = BSI_EV_SWIPE;
    check(speech_is(&ev, kVOTBSISpeakNothing, ""), "speech: other swipes say nothing");
    ev.type = BSI_EV_IGNORED;
    check(speech_is(&ev, kVOTBSISpeakNothing, ""), "speech: ignored gestures say nothing");
    ev.type = BSI_EV_PENDING;
    ev.ncells = 1;
    ev.cells[0] = BSI_DOT(4);
    check(speech_is(&ev, kVOTBSISpeakText, "dot 4"), "speech: one dot is dot 4");
    ev.type = BSI_EV_CHAR;
    ev.codepoint = 0x2014;
    check(speech_is(&ev, kVOTBSISpeakCharacter, "\xE2\x80\x94"), "speech: a character outside ASCII comes as UTF-8 (the dash)");
    check(VOTBSIUTF8(0x1F600, buf, sizeof(buf)) == 4 && strcmp(buf, "\xF0\x9F\x98\x80") == 0, "speech: four-byte UTF-8");
    check(VOTBSIUTF8(0xE9, buf, 2) == 2 && buf[0] == 0, "speech: a character that does not fit leaves an empty buffer");
    {
        int ind, all = 1;
        for (ind = BSI_IND_CAPITAL_LETTER; ind <= BSI_IND_GRADE1_TERMINATOR; ind++) {
            all &= VOTBSIIndicatorName((uint8_t)ind)[0] != 0;
        }
        check(all && VOTBSIIndicatorName(BSI_IND_NONE)[0] == 0, "speech: every indicator has a name");
    }
}

static void test_mirror_and_echo(void) {
    VOTBSIMirror m;
    VOTBSIEchoGuard g;
    uint32_t out[8];
    uint32_t i;
    VOTBSIMirrorReset(&m);
    VOTBSIMirrorPush(&m, 'h');
    VOTBSIMirrorPush(&m, 'i');
    VOTBSIMirrorPush(&m, ' ');
    check(VOTBSIMirrorPop(&m, 2, out, 8) == 2 && out[0] == 'i' && out[1] == ' ' && m.n == 1,
          "delete word: what was typed comes back in typing order");
    check(VOTBSIMirrorPop(&m, 5, out, 8) == 1 && out[0] == 'h' && m.n == 0, "delete word: never more than was typed");
    for (i = 0; i < 70; i++) {
        VOTBSIMirrorPush(&m, 'a' + i % 26);
    }
    check(m.n == kVOTBSIMirrorSize && m.c[0] == 'a' + 6 % 26 && m.c[63] == 'a' + 69 % 26, "delete word: the last 64 characters are kept");
    check(VOTBSIMirrorPop(&m, 3, NULL, 0) == 3 && m.n == 61, "delete word: a plain delete takes characters back too");

    VOTBSIEchoReset(&g);
    check(!VOTBSIEchoConsume(&g, 100), "echo: VoiceOver's own echo speaks when the adapter said nothing");
    VOTBSIEchoExpect(&g, 2, 1000);
    check(VOTBSIEchoConsume(&g, 1100) && VOTBSIEchoConsume(&g, 1200), "echo: the deletions the adapter said are kept quiet");
    check(!VOTBSIEchoConsume(&g, 1300), "echo: and no more than those");
    VOTBSIEchoExpect(&g, 1, 5000);
    check(!VOTBSIEchoConsume(&g, 7500), "echo: an expected echo that never came stops counting after 2 s");
    VOTBSIEchoExpect(&g, 1, 0xFFFFFF00u);
    check(VOTBSIEchoConsume(&g, 0x00000100u), "echo: the window works across the clock wrapping");
}

/* A 3.1.3 portrait keyboard's three key planes, as vot reads them (roles and characters). */
static size_t plane_letters(VOTBSIKey *k, int shifted) {
    const char *letters = "qwertyuiopasdfghjklzxcvbnm";
    size_t n = 0, i;
    for (i = 0; letters[i]; i++) {
        k[n].role = kVOTBSIKeyChar;
        k[n++].codepoint = shifted ? (uint32_t)letters[i] - 32u : (uint32_t)letters[i];
    }
    k[n].role = kVOTBSIKeyShift; k[n++].codepoint = 0;
    k[n].role = kVOTBSIKeyDelete; k[n++].codepoint = 0;
    k[n].role = kVOTBSIKeyNumbers; k[n++].codepoint = 0;
    k[n].role = kVOTBSIKeyOther; k[n++].codepoint = 0; /* the international key */
    k[n].role = kVOTBSIKeySpace; k[n++].codepoint = 0;
    k[n].role = kVOTBSIKeyReturn; k[n++].codepoint = 0;
    return n;
}

static size_t plane_with(VOTBSIKey *k, const char *chars, uint8_t corner, uint8_t back) {
    size_t n = 0, i;
    for (i = 0; chars[i]; i++) {
        k[n].role = kVOTBSIKeyChar;
        k[n++].codepoint = (uint8_t)chars[i];
    }
    k[n].role = corner; k[n++].codepoint = 0;          /* #+= or 123, where shift is on the letters */
    k[n].role = kVOTBSIKeyDelete; k[n++].codepoint = 0;
    k[n].role = back; k[n++].codepoint = 0;            /* ABC */
    k[n].role = kVOTBSIKeySpace; k[n++].codepoint = 0;
    k[n].role = kVOTBSIKeyReturn; k[n++].codepoint = 0;
    return n;
}

/* Every return key of a plane made the field's action key instead (Go, Search ... : returnKeyType). */
static void action_return(VOTBSIKey *k, size_t n) {
    size_t i;
    for (i = 0; i < n; i++) {
        if (k[i].role == kVOTBSIKeyReturn) {
            k[i].role = kVOTBSIKeyReturnAction;
        }
    }
}

static void test_keys(void) {
    VOTBSIKey letters[40], upper[40], numbers[40], symbols[40], noshift[40], go[40], gonumbers[40];
    size_t nl = plane_letters(letters, 0), nu = plane_letters(upper, 1);
    size_t nn = plane_with(numbers, "1234567890-/:;()$&@.,?!'", kVOTBSIKeySymbols, kVOTBSIKeyLetters);
    size_t ns = plane_with(symbols, "[]{}#%^*+=_\\|~<>.,?!'", kVOTBSIKeyNumbers, kVOTBSIKeyLetters);
    size_t nx;
    VOTBSIPlan p;
    int i, roles_ok = 1;

    p = VOTBSIPlanKey(letters, nl, 'a', 0);
    check(p.action == kVOTBSIPlanTap && letters[p.key].codepoint == 'a', "keys: a is its own key");
    p = VOTBSIPlanKey(letters, nl, 'A', 0);
    check(p.action == kVOTBSIPlanShiftTap && letters[p.shift].role == kVOTBSIKeyShift && letters[p.key].codepoint == 'a',
          "keys: A is shift, then the a key");
    p = VOTBSIPlanKey(upper, nu, 'a', 0);
    check(p.action == kVOTBSIPlanShiftTap && upper[p.key].codepoint == 'A', "keys: a on a shifted keyboard is shift, then the key");
    p = VOTBSIPlanKey(upper, nu, 'Q', 0);
    check(p.action == kVOTBSIPlanTap && upper[p.key].codepoint == 'Q', "keys: Q on a shifted keyboard is the key");
    p = VOTBSIPlanKey(letters, nl, kVOTBSIWantSpace, 0);
    check(p.action == kVOTBSIPlanTap && letters[p.key].role == kVOTBSIKeySpace, "keys: space is the space bar");
    p = VOTBSIPlanKey(letters, nl, kVOTBSIWantReturn, 0);
    check(p.action == kVOTBSIPlanTap && letters[p.key].role == kVOTBSIKeyReturn, "keys: return is the return key");
    p = VOTBSIPlanKey(letters, nl, kVOTBSIWantNewLine, 0);
    check(p.action == kVOTBSIPlanTap && letters[p.key].role == kVOTBSIKeyReturn,
          "keys: a new line is the plain return key (a line break in a text area)");
    memcpy(go, letters, sizeof(go));
    action_return(go, nl);
    p = VOTBSIPlanKey(go, nl, kVOTBSIWantReturn, 0);
    check(p.action == kVOTBSIPlanTap && go[p.key].role == kVOTBSIKeyReturnAction,
          "keys: return is the return key when it is Go, Search, Send ... too (the field's action)");
    p = VOTBSIPlanKey(go, nl, kVOTBSIWantNewLine, 0);
    check(p.action == kVOTBSIPlanFail, "keys: a new line never taps Go, Search, Send ...: nothing to tap");
    memcpy(gonumbers, numbers, sizeof(gonumbers));
    action_return(gonumbers, nn);
    p = VOTBSIPlanKey(gonumbers, nn, kVOTBSIWantNewLine, kVOTBSITriedNumbers);
    check(p.action == kVOTBSIPlanFail, "keys: nor does it switch planes looking for a line break");
    p = VOTBSIPlanKey(numbers, nn, kVOTBSIWantNewLine, kVOTBSITriedNumbers);
    check(p.action == kVOTBSIPlanTap && numbers[p.key].role == kVOTBSIKeyReturn, "keys: a new line on the numbers plane is its return key");
    check(kVOTBSIWantNewLine != kVOTBSIWantReturn && kVOTBSIWantNewLine == '\n',
          "keys: a new line and a return are different things to type");
    p = VOTBSIPlanKey(numbers, nn, kVOTBSIWantDelete, 0);
    check(p.action == kVOTBSIPlanTap && numbers[p.key].role == kVOTBSIKeyDelete, "keys: delete is the delete key, on any plane");
    p = VOTBSIPlanKey(letters, nl, '1', 0);
    check(p.action == kVOTBSIPlanSwitch && letters[p.key].role == kVOTBSIKeyNumbers && p.tried == kVOTBSITriedNumbers,
          "keys: 1 on the letters is the 123 key first");
    p = VOTBSIPlanKey(numbers, nn, '1', kVOTBSITriedNumbers);
    check(p.action == kVOTBSIPlanTap && numbers[p.key].codepoint == '1', "keys: then the 1 key");
    p = VOTBSIPlanKey(numbers, nn, '[', kVOTBSITriedNumbers);
    check(p.action == kVOTBSIPlanSwitch && numbers[p.key].role == kVOTBSIKeySymbols, "keys: [ on the numbers is the #+= key");
    p = VOTBSIPlanKey(symbols, ns, '[', kVOTBSITriedNumbers | kVOTBSITriedSymbols);
    check(p.action == kVOTBSIPlanTap && symbols[p.key].codepoint == '[', "keys: then the [ key");
    p = VOTBSIPlanKey(symbols, ns, '(', 0);
    check(p.action == kVOTBSIPlanSwitch && symbols[p.key].role == kVOTBSIKeyNumbers, "keys: ( on the symbols is the 123 key");
    p = VOTBSIPlanKey(numbers, nn, 'a', kVOTBSITriedNumbers);
    check(p.action == kVOTBSIPlanSwitch && numbers[p.key].role == kVOTBSIKeyLetters, "keys: a on the numbers is the ABC key");
    p = VOTBSIPlanKey(numbers, nn, 'a', kVOTBSITriedLetters);
    check(p.action == kVOTBSIPlanFail, "keys: a letter the letters plane did not have fails");
    p = VOTBSIPlanKey(symbols, ns, 0x00D7, kVOTBSITriedNumbers | kVOTBSITriedSymbols);
    check(p.action == kVOTBSIPlanFail, "keys: the multiplication sign is on no plane, and fails after both planes");
    p = VOTBSIPlanKey(numbers, nn, 0x2014, kVOTBSITriedNumbers);
    check(p.action == kVOTBSIPlanSwitch && numbers[p.key].role == kVOTBSIKeySymbols, "keys: the dash looks on the symbols too");
    p = VOTBSIPlanKey(numbers, nn, '\'', 0);
    check(p.action == kVOTBSIPlanTap, "keys: the apostrophe is on the numbers plane");
    nx = 0;
    for (i = 0; i < (int)nl; i++) {
        if (letters[i].role != kVOTBSIKeyShift) {
            noshift[nx++] = letters[i];
        }
    }
    p = VOTBSIPlanKey(noshift, nx, 'A', 0);
    check(p.action == kVOTBSIPlanTap && noshift[p.key].codepoint == 'a', "keys: with no shift key, the key in the case it has");
    p = VOTBSIPlanKey(letters, 0, 'a', 0);
    check(p.action == kVOTBSIPlanFail, "keys: no keys, nothing to tap");

    for (i = 0; kVOTBSIKeyRoleStrings[i].key != NULL; i++) {
        int j;
        for (j = 0; j < i; j++) {
            roles_ok &= strcmp(kVOTBSIKeyRoleStrings[i].key, kVOTBSIKeyRoleStrings[j].key) != 0;
        }
        roles_ok &= kVOTBSIKeyRoleStrings[i].role > kVOTBSIKeyChar;
    }
    check(roles_ok && i == 22, "keys: 22 control key strings, each once, none a character key");
    {
        int plain = 0, action = 0;
        for (i = 0; kVOTBSIKeyRoleStrings[i].key != NULL; i++) {
            if (kVOTBSIKeyRoleStrings[i].role == kVOTBSIKeyReturn) {
                plain += strcmp(kVOTBSIKeyRoleStrings[i].key, "keyboard.return.key.default") == 0 ? 1 : 100;
            }
            action += kVOTBSIKeyRoleStrings[i].role == kVOTBSIKeyReturnAction &&
                      strncmp(kVOTBSIKeyRoleStrings[i].key, "keyboard.return.key.", 20) == 0;
        }
        check(plain == 1 && action == 10, "keys: only the plain return key is a line break; the other 10 return keys are actions");
    }
}

static void test_line_outcome(void) {
    bsi_engine e;
    bsi_config cfg;
    bsi_event evs[16];
    size_t n;
    const bsi_event *x;
    check(VOTBSILineOutcome(1, kVOTBSIKeyReturn) == kVOTBSILineKept, "line: the plain return key tapped: a line break, kept");
    check(VOTBSILineOutcome(1, kVOTBSIKeyReturnAction) == kVOTBSILineForgetText,
          "line: Go, Search, Next ... tapped: the field's action, the text is no longer known");
    check(VOTBSILineOutcome(0, kVOTBSIKeyNone) == kVOTBSILineTakeBack && VOTBSILineOutcome(-1, kVOTBSIKeyNone) == kVOTBSILineTakeBack,
          "line: no key tapped (or no keyboard): nothing went in, taken back");

    VOTBSIConfigure(&cfg, 0.66f);
    bsi_init(&e, &cfg);
    bsi_type_cell(&e, 100, 0x01);
    bsi_type_new_line(&e, 200);
    drain(&e, evs, 16);
    check(bsi_untype_last(&e) == 1, "line: a new line where the return key is Go is taken back from the core");
    bsi_type_delete(&e, 300);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->what == BSI_DEL_CHAR && speech_is(x, kVOTBSISpeakCharacter, "a"),
          "line: so the next delete takes back the a, and says it");

    bsi_init(&e, &cfg);
    bsi_type_cell(&e, 100, 0x01);
    bsi_type_return(&e, 200);
    drain(&e, evs, 16);
    bsi_reset_text(&e); /* the Go key did the field's action */
    bsi_type_delete(&e, 300);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->what == BSI_DEL_UNKNOWN && !VOTBSIDeleteSpokenByAdapter(x),
          "line: after the field's action, a delete is left to VoiceOver's echo of the field");
}

/* n fingers, 40 points apart across the motion, landing at (x, y) 10 ms apart and moving (dx, dy) in
 * four frames of 20 ms, then lifting: touch records as vot reads them (hand type 2, then 6). */
static uint32_t swipe_frames(bsi_engine *e, uint32_t t, int n, float x, float y, float dx, float dy) {
    VOTBSIPath paths[4];
    bsi_touch touches[8];
    int i, step, count;
    for (i = 0; i < n; i++) {
        paths[i].index = (uint32_t)(i + 1);
        paths[i].proximity = 0x03;
        paths[i].x = x + (dy != 0.0f ? 40.0f * (float)i : 0.0f);
        paths[i].y = y + (dx != 0.0f ? 40.0f * (float)i : 0.0f);
        count = VOTBSIFrameFromPaths(2, paths, (size_t)(i + 1), touches, 5);
        bsi_feed_frame(e, t, touches, (size_t)count);
        t += 10;
    }
    for (step = 0; step < 4; step++) {
        for (i = 0; i < n; i++) {
            paths[i].x += dx / 4.0f;
            paths[i].y += dy / 4.0f;
        }
        t += 20;
        count = VOTBSIFrameFromPaths(2, paths, (size_t)n, touches, 5);
        bsi_feed_frame(e, t, touches, (size_t)count);
    }
    count = VOTBSIFrameFromPaths(6, paths, 0, touches, 5);
    bsi_feed_frame(e, t + 10, touches, (size_t)count);
    return t + 400;
}

static void test_gestures(void) {
    bsi_engine e;
    bsi_config cfg;
    bsi_event evs[16];
    size_t n;
    const bsi_event *x;
    uint32_t t;
    /* Screen away, as in test_calibration: the right hand (4-5-6) on the screen's left. */
    int32_t rx[3] = { 100, 96, 100 }, ry[3] = { 150, 210, 270 };
    int32_t lx[3] = { 220, 224, 220 }, ly[3] = { 150, 210, 270 };

    VOTBSIConfigure(&cfg, 0.66f);
    bsi_init(&e, &cfg);
    tap(&e, 1000, rx, ry, 3, 10);
    tap(&e, 1000 + 60 + 200, lx, ly, 3, 20);
    bsi_tick(&e, 3000);
    drain(&e, evs, 16);
    bsi_type_cell(&e, 3000, 0x01);
    drain(&e, evs, 16);

    t = swipe_frames(&e, 4000, 1, 200.0f, 200.0f, -80.0f, 0.0f);
    n = drain(&e, evs, 16);
    check(find(evs, n, BSI_EV_SPACE) != NULL, "gestures: one finger to the user's right (the screen's left, facing away): space");
    t = swipe_frames(&e, t, 2, 200.0f, 150.0f, -80.0f, 0.0f);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_NEW_LINE);
    check(x != NULL && find(evs, n, BSI_EV_RETURN) == NULL && speech_is(x, kVOTBSISpeakText, "new line"),
          "gestures: two fingers to the user's right: new line (Apple's guide), not return");
    t = swipe_frames(&e, t, 3, 120.0f, 260.0f, 0.0f, -80.0f);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_RETURN);
    check(x != NULL && find(evs, n, BSI_EV_NEW_LINE) == NULL && speech_is(x, kVOTBSISpeakText, "return"),
          "gestures: three fingers up: return (Apple's guide)");
    t = swipe_frames(&e, t, 3, 120.0f, 180.0f, 0.0f, 80.0f);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_SWIPE);
    check(n == 1 && x != NULL && x->fingers == 3 && x->direction == BSI_DIR_DOWN && speech_is(x, kVOTBSISpeakNothing, ""),
          "gestures: three fingers down: nothing (no meaning yet)");
    t = swipe_frames(&e, t, 1, 200.0f, 200.0f, 80.0f, 0.0f);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE);
    check(x != NULL && x->what == BSI_DEL_RETURN, "gestures: one finger to the user's left: delete (the return)");
    bsi_type_cell(&e, t, 0x03); /* b, after the new line */
    drain(&e, evs, 16);
    t = swipe_frames(&e, t + 100, 2, 200.0f, 150.0f, 80.0f, 0.0f);
    n = drain(&e, evs, 16);
    x = find(evs, n, BSI_EV_DELETE_WORD);
    check(x != NULL && x->count == 1 && !(x->flags & BSI_FLAG_INCOMPLETE),
          "gestures: two fingers to the user's left: delete word (the b, back to the new line)");
    (void)t;
}

/* Says nothing in a secure field, and the same as anywhere else outside one. */
static int silent_in_secure(const bsi_event *ev) {
    char a[96], b[96];
    uint32_t ca, cb;
    int outside = VOTBSISpeechForEventInField(ev, 0, a, sizeof(a), &ca);
    int plain = VOTBSISpeechForEvent(ev, b, sizeof(b), &cb);
    int inside = VOTBSISpeechForEventInField(ev, 1, a, sizeof(a), &ca);
    return outside == plain && inside == kVOTBSISpeakNothing && a[0] == 0 && ca == 0;
}

/* Says the same in a secure field as outside one (and something). */
static int spoken_in_secure(const bsi_event *ev) {
    char a[96], b[96];
    uint32_t ca, cb;
    int inside = VOTBSISpeechForEventInField(ev, 1, a, sizeof(a), &ca);
    int plain = VOTBSISpeechForEvent(ev, b, sizeof(b), &cb);
    return inside == plain && inside != kVOTBSISpeakNothing && strcmp(a, b) == 0 && ca == cb;
}

/* The events of one typing step into evs[*n...]. */
static void take(bsi_engine *e, bsi_event *evs, size_t *n, size_t cap) {
    bsi_event ev;
    while (bsi_next_event(e, &ev)) {
        if (*n < cap) {
            evs[(*n)++] = ev;
        }
    }
}

static const bsi_event *find_what(const bsi_event *evs, size_t n, bsi_event_type type, uint8_t what) {
    size_t i;
    for (i = 0; i < n; i++) {
        if (evs[i].type == type && (type != BSI_EV_DELETE || evs[i].what == what)) {
            return &evs[i];
        }
    }
    return NULL;
}

static void test_secure_field(void) {
    bsi_engine e;
    bsi_config cfg;
    bsi_event evs[64], ev;
    size_t n = 0, i;
    const bsi_event *x;
    int all_silent = 1, all_same_outside = 1, events = 0;

    VOTBSIConfigure(&cfg, 0.66f);
    bsi_init(&e, &cfg);
    bsi_type_cell(&e, 100, 0x01);          /* a */
    bsi_type_cell(&e, 110, BSI_DOT(6));    /* capital */
    bsi_type_cell(&e, 120, 0x03);          /* B */
    bsi_type_cell(&e, 130, 0x3C);          /* number */
    bsi_type_cell(&e, 140, 0x01);          /* 1 */
    bsi_type_space(&e, 150);
    bsi_type_cell(&e, 160, BSI_FULL_CELL); /* unknown */
    bsi_type_cell(&e, 170, 0x38);          /* 456: a prefix, waiting */
    take(&e, evs, &n, 64);
    bsi_type_delete(&e, 200);              /* the prefix */
    bsi_type_delete(&e, 210);              /* the unknown cell */
    bsi_type_delete(&e, 220);              /* the space */
    bsi_type_delete(&e, 230);              /* the 1 */
    bsi_type_delete(&e, 240);              /* the numeric indicator */
    take(&e, evs, &n, 64);
    for (i = 0; i < n; i++) {
        if (VOTBSISecureFieldSilences(&evs[i])) {
            events++;
            all_silent &= silent_in_secure(&evs[i]);
        }
        {
            char a[96], b[96];
            uint32_t ca, cb;
            all_same_outside &= VOTBSISpeechForEventInField(&evs[i], 0, a, sizeof(a), &ca) ==
                                    VOTBSISpeechForEvent(&evs[i], b, sizeof(b), &cb) && strcmp(a, b) == 0;
        }
    }
    check(find(evs, n, BSI_EV_CHAR) && find(evs, n, BSI_EV_INDICATOR) && find(evs, n, BSI_EV_PENDING) &&
          find(evs, n, BSI_EV_UNKNOWN) && find(evs, n, BSI_EV_SPACE) && find(evs, n, BSI_EV_DELETE),
          "secure: the events below are real ones from the core (characters, indicators, prefix, unknown cell, space, deletes)");
    check(all_silent && events >= 14, "secure: in a password field no character, indicator, prefix, unknown cell or space is said");
    check(all_same_outside, "secure: outside a password field everything is said as before");
    x = find(evs, n, BSI_EV_INDICATOR);
    check(x != NULL && silent_in_secure(x), "secure: not even \"capital\" or \"number\"");
    x = find_what(evs, n, BSI_EV_DELETE, BSI_DEL_CHAR);
    check(x != NULL && silent_in_secure(x), "secure: deleting a character says nothing");
    x = find_what(evs, n, BSI_EV_DELETE, BSI_DEL_SPACE);
    check(x != NULL && silent_in_secure(x), "secure: deleting a space says nothing");
    x = find_what(evs, n, BSI_EV_DELETE, BSI_DEL_PENDING);
    check(x != NULL && silent_in_secure(x), "secure: deleting a waiting prefix says no dots");
    x = find_what(evs, n, BSI_EV_DELETE, BSI_DEL_UNKNOWN_CELL);
    check(x != NULL && silent_in_secure(x), "secure: deleting an unknown cell says no dots");
    x = find_what(evs, n, BSI_EV_DELETE, BSI_DEL_INDICATOR);
    check(x != NULL && silent_in_secure(x), "secure: deleting an indicator says nothing");

    n = 0;
    bsi_type_new_line(&e, 300);
    bsi_type_return(&e, 310);
    take(&e, evs, &n, 64);
    x = find(evs, n, BSI_EV_NEW_LINE);
    check(x != NULL && spoken_in_secure(x), "secure: \"new line\" is still said (it tells nothing typed)");
    x = find(evs, n, BSI_EV_RETURN);
    check(x != NULL && spoken_in_secure(x), "secure: \"return\" is still said, as 3.2 speaks the return key");
    memset(&ev, 0, sizeof(ev));
    ev.type = BSI_EV_CALIBRATED;
    check(spoken_in_secure(&ev), "secure: \"calibrated\" is still said");
    ev.type = BSI_EV_CALIBRATION_FAILED;
    check(spoken_in_secure(&ev), "secure: \"calibration failed\" is still said");
    ev.type = BSI_EV_NOT_CALIBRATED;
    check(spoken_in_secure(&ev), "secure: \"not calibrated\" is still said");
    ev.type = BSI_EV_DELETE_WORD;
    check(VOTBSISecureFieldSilences(&ev), "secure: delete word's text is not said");

    /* VoiceOver's own echo of the deletions */
    memset(&ev, 0, sizeof(ev));
    ev.type = BSI_EV_DELETE;
    ev.count = 1;
    ev.what = BSI_DEL_CHAR;
    check(VOTBSIDeleteEchoesToQuiet(&ev, 0, 0) == 1 && VOTBSIDeleteEchoesToQuiet(&ev, 0, 1) == 1,
          "secure echo: outside a password field, the deletion the adapter said is quiet in VoiceOver too, as before");
    ev.what = BSI_DEL_UNKNOWN;
    check(VOTBSIDeleteEchoesToQuiet(&ev, 0, 0) == 0, "secure echo: outside one, a delete beyond memory is still VoiceOver's to say");
    check(VOTBSIDeleteEchoesToQuiet(&ev, 1, 0) == 1,
          "secure echo: in a password field without SecureCharacter, VoiceOver's echo of every deletion is kept quiet");
    check(VOTBSIDeleteEchoesToQuiet(&ev, 1, 1) == 0,
          "secure echo: with SecureCharacter (vot says nothing for a secure field), none is waited for");
    ev.what = BSI_DEL_PENDING;
    ev.count = 0;
    check(VOTBSIDeleteEchoesToQuiet(&ev, 1, 0) == 0, "secure echo: a delete that removed no character expects no echo");
    check(VOTBSIWordEchoesToQuiet(3, 0, 1) == 3 && VOTBSIWordEchoesToQuiet(3, 1, 0) == 3 &&
          VOTBSIWordEchoesToQuiet(3, 1, 1) == 0 && VOTBSIWordEchoesToQuiet(0, 0, 0) == 0,
          "secure echo: delete word likewise");
    memset(&ev, 0, sizeof(ev));
    ev.type = BSI_EV_DELETE_WORD;
    ev.flags = BSI_FLAG_INCOMPLETE;
    check(VOTBSIDeleteWordReadsField(&ev, 0) && !VOTBSIDeleteWordReadsField(&ev, 1),
          "secure: delete word never reads a password field's text (it gives \"n secure characters\")");
    ev.flags = 0;
    check(!VOTBSIDeleteWordReadsField(&ev, 0), "secure: nor any field's when the core remembered the whole word");
}

/* SecureCharacter's sound comes from UIKit.axbundle, once for each key that inserts or deletes text. The
 * adapter plays no sound of its own for a character (only the boundary sound when nothing is typed), and
 * types each character, space or delete with exactly one such key: shift and the plane keys type nothing.
 * So the sound plays once per character, never twice. */
static int typing_taps(VOTBSIKey *const *planes, const size_t *ns, uint32_t want) {
    int cur = 0, step, taps = 0;
    unsigned tried = 0;
    for (step = 0; step < 8; step++) {
        VOTBSIPlan p = VOTBSIPlanKey(planes[cur], ns[cur], want, tried);
        uint8_t role;
        if (p.action == kVOTBSIPlanFail) {
            return -1;
        }
        role = planes[cur][p.key].role;
        if (p.action == kVOTBSIPlanSwitch) {
            if (role == kVOTBSIKeyChar || role == kVOTBSIKeySpace || role == kVOTBSIKeyDelete) {
                return -2; /* a plane key that types */
            }
            tried |= p.tried;
            cur = role == kVOTBSIKeyNumbers ? 2 : role == kVOTBSIKeySymbols ? 3 : 0;
            continue;
        }
        if (p.action == kVOTBSIPlanShiftTap && planes[cur][p.shift].role != kVOTBSIKeyShift) {
            return -3;
        }
        taps += (role == kVOTBSIKeyChar || role == kVOTBSIKeySpace || role == kVOTBSIKeyDelete) ? 1 : 0;
        return taps;
    }
    return -4;
}

static void test_secure_sound_once(void) {
    VOTBSIKey letters[40], upper[40], numbers[40], symbols[40];
    VOTBSIKey *planes[4];
    size_t ns[4];
    const char *chars = "aZ1[ .'?&$";
    int i, once = 1;
    ns[0] = plane_letters(letters, 0);
    ns[1] = plane_letters(upper, 1);
    ns[2] = plane_with(numbers, "1234567890-/:;()$&@.,?!'", kVOTBSIKeySymbols, kVOTBSIKeyLetters);
    ns[3] = plane_with(symbols, "[]{}#%^*+=_\\|~<>.,?!'", kVOTBSIKeyNumbers, kVOTBSIKeyLetters);
    planes[0] = letters; planes[1] = upper; planes[2] = numbers; planes[3] = symbols;
    for (i = 0; chars[i]; i++) {
        once &= typing_taps(planes, ns, (uint32_t)(uint8_t)chars[i] == ' ' ? kVOTBSIWantSpace : (uint32_t)(uint8_t)chars[i]) == 1;
    }
    once &= typing_taps(planes, ns, kVOTBSIWantDelete) == 1;
    check(once, "secure sound: each character, space and delete is one key that types (shift and plane keys type nothing)");
}

static void test_field_word(void) {
    static const char *t1 = "hello world";
    static const char *t2 = "hello world  ";
    uint16_t u1[16], u2[16];
    size_t i;
    for (i = 0; t1[i]; i++) {
        u1[i] = (uint16_t)t1[i];
    }
    for (i = 0; t2[i]; i++) {
        u2[i] = (uint16_t)t2[i];
    }
    check(VOTBSIFieldWordRest(u1, 11, 11, 0, 0) == 5, "delete word from the field: the word before the cursor");
    check(VOTBSIFieldWordRest(u2, 13, 13, 0, 0) == 7, "delete word from the field: trailing spaces and the word");
    check(VOTBSIFieldWordRest(u1, 11, 11, 2, 1) == 3, "delete word from the field: the rest of a word half remembered");
    check(VOTBSIFieldWordRest(u2, 13, 13, 2, 0) == 5, "delete word from the field: after remembered spaces, the word");
    check(VOTBSIFieldWordRest(u1, 11, 5, 0, 0) == 5, "delete word from the field: from a cursor inside the text");
    check(VOTBSIFieldWordRest(u1, 11, 30, 0, 0) == 5, "delete word from the field: a cursor past the end is the end");
    check(VOTBSIFieldWordRest(u1, 11, 4, 4, 1) == 0, "delete word from the field: nothing before the cursor, nothing more");
    check(VOTBSIFieldWordRest(u1, 11, 6, 0, 0) == 6, "delete word from the field: right after a space takes the word before it");
}

/* ---- the pinch, the way out (docs/bsi-design.md section 12.5) ---- */

/* One two-finger gesture as vot feeds it: finger 1 lands at (ax, ay), finger 2 at (bx, by) `late` ms
 * later, then four frames of 20 ms move them by (adx, ady) and (bdx, bdy) in all; finger 1 lifts
 * `early` ms before finger 2 (0: together), then the screen is clear. Each frame goes to VOTBSIPinchFrame
 * first, then to the core, whose events are kept; `factory` says VoiceOver's gesture factory was in its
 * pinching state after the movement frames. Returns 1 when the adapter would leave (a frame where
 * VOTBSIPinchFrame says 1 and the core's events for that frame have VOTBSIPinchDiscarded). */
typedef struct {
    bsi_event evs[32];
    size_t n;
} pinch_events;

static int feed_pinch_frame(bsi_engine *e, VOTBSIPinch *p, uint32_t t, const bsi_touch *touches, size_t n, pinch_events *out) {
    bsi_event ev;
    int pinch = VOTBSIPinchFrame(p, touches, n), discarded = 0;
    bsi_feed_frame(e, t, touches, n);
    while (bsi_next_event(e, &ev)) {
        discarded |= VOTBSIPinchDiscarded(&ev);
        if (out->n < 32) {
            out->evs[out->n++] = ev;
        }
    }
    return pinch && discarded;
}

static int two_finger(bsi_engine *e, VOTBSIPinch *p, uint32_t *t, int32_t ax, int32_t ay, int32_t bx, int32_t by,
                      uint32_t late, float adx, float ady, float bdx, float bdy, uint32_t early, int factory,
                      pinch_events *out) {
    bsi_touch f[2];
    int left = 0, step;
    out->n = 0;
    f[0].id = 1; f[0].x = ax; f[0].y = ay;
    f[1].id = 2; f[1].x = bx; f[1].y = by;
    if (late > 0) {
        left |= feed_pinch_frame(e, p, *t, f, 1, out);
        *t += late;
    }
    left |= feed_pinch_frame(e, p, *t, f, 2, out);
    for (step = 1; step <= 4; step++) {
        *t += 20;
        f[0].x = ax + VOTBSIRound(adx * (float)step / 4.0f);
        f[0].y = ay + VOTBSIRound(ady * (float)step / 4.0f);
        f[1].x = bx + VOTBSIRound(bdx * (float)step / 4.0f);
        f[1].y = by + VOTBSIRound(bdy * (float)step / 4.0f);
        left |= feed_pinch_frame(e, p, *t, f, 2, out);
        if (factory) {
            VOTBSIPinchNoteFactory(p);
        }
    }
    *t += 10;
    if (early > 0) {
        left |= feed_pinch_frame(e, p, *t, &f[1], 1, out);
        *t += early;
    }
    left |= feed_pinch_frame(e, p, *t, f, 0, out);
    *t += 400;
    return left;
}

/* Something that types, or that says a cell, among the events. */
static int typed_something(const pinch_events *ev) {
    size_t i;
    for (i = 0; i < ev->n; i++) {
        switch (ev->evs[i].type) {
            case BSI_EV_CELL:
            case BSI_EV_CHAR:
            case BSI_EV_INDICATOR:
            case BSI_EV_PENDING:
            case BSI_EV_UNKNOWN:
            case BSI_EV_SPACE:
            case BSI_EV_NEW_LINE:
            case BSI_EV_RETURN:
            case BSI_EV_DELETE:
            case BSI_EV_DELETE_WORD:
                return 1;
            default:
                break;
        }
    }
    return 0;
}

static void test_pinch(void) {
    VOTBSIPinch p;
    bsi_touch f[3];
    bsi_engine e;
    bsi_config cfg;
    bsi_calibration cal;
    bsi_event evs[16];
    pinch_events got;
    uint32_t t;
    int i, j, k, ok, left, typed;
    /* Screen away, as in test_gestures: the right hand (4-5-6) on the screen's left. */
    int32_t rx[3] = { 100, 96, 100 }, ry[3] = { 150, 210, 270 };
    int32_t lx[3] = { 220, 224, 220 }, ly[3] = { 150, 210, 270 };

    /* The shape alone. */
    check(VOTBSIPinchShape(100, 200, 220, 200, 140, 200, 180, 200) == 1, "pinch shape: two fingers in along a row (120 to 40 points)");
    check(VOTBSIPinchShape(160, 200, 160, 260, 160, 150, 160, 310) == 1, "pinch shape: two fingers out along a column (60 to 160)");
    check(VOTBSIPinchShape(100, 100, 200, 200, 130, 130, 170, 170) == 1, "pinch shape: in along a diagonal");
    check(VOTBSIPinchShape(100, 200, 220, 200, 160, 200, 280, 200) == 0, "pinch shape: both the same way (a swipe) is not one");
    check(VOTBSIPinchShape(100, 200, 220, 200, 180, 200, 260, 200) == 0,
          "pinch shape: one finger chasing the other the same way (120 to 80 points) is not one");
    check(VOTBSIPinchShape(100, 240, 220, 240, 100, 200, 220, 280) == 0, "pinch shape: across the line, opposite ways (the rotor's turn) is not one");
    check(VOTBSIPinchShape(100, 200, 220, 200, 160, 200, 220, 200) == 0, "pinch shape: one finger still is not one");
    check(VOTBSIPinchShape(100, 200, 200, 200, 120, 200, 181, 200) == 0 && VOTBSIPinchShape(100, 200, 200, 200, 120, 200, 180, 200) == 1,
          "pinch shape: the distance must change by 40 points (100 to 61 no, 100 to 60 yes)");
    check(VOTBSIPinchShape(100, 200, 300, 200, 125, 200, 276, 200) == 0 && VOTBSIPinchShape(100, 200, 300, 200, 125, 200, 275, 200) == 1,
          "pinch shape: and by a quarter of the larger distance (200 to 151 no, 200 to 150 yes)");
    check(VOTBSIPinchShape(150, 200, 170, 200, 158, 200, 162, 200) == 0,
          "pinch shape: fingers landing close (20 points) and wobbling in by 8 each is not one, though a large part of 20");
    check(VOTBSIPinchShape(100, 200, 300, 200, 160, 260, 240, 140) == 0 && VOTBSIPinchShape(100, 200, 300, 200, 160, 259, 240, 141) == 1,
          "pinch shape: each finger within 45 degrees of the line (exactly 45 no, just under yes)");
    check(VOTBSIPinchShape(100, 200, 220, 200, 120, 260, 200, 140) == 0, "pinch shape: in, but a finger going sideways more than in, is not one");
    check(VOTBSIPinchShape(100, 200, 220, 200, 60, 200, 260, 200) == 1 && VOTBSIPinchShape(100, 200, 220, 200, 60, 200, 270, 200) == 1,
          "pinch shape: out along a row");
    check(VOTBSIPinchShape(100, 200, 100, 200, 60, 200, 140, 200) == 0, "pinch shape: two fingers landing on one point is not one");
    check(VOTBSIPinchShape(100, 200, 40000, 200, 140, 200, 39000, 200) == 0, "pinch shape: coordinates out of range are not one");

    /* The detector: two touches, clear screen, the factory's word. */
    VOTBSIPinchReset(&p);
    f[0].id = 1; f[0].x = 100; f[0].y = 200;
    f[1].id = 2; f[1].x = 220; f[1].y = 200;
    ok = VOTBSIPinchFrame(&p, f, 2) == 0;
    f[0].x = 140; f[1].x = 180;
    ok &= VOTBSIPinchFrame(&p, f, 2) == 0;
    VOTBSIPinchNoteFactory(&p);
    check(ok && VOTBSIPinchFrame(&p, f, 0) == 1, "pinch detector: two fingers in, the factory pinching: a pinch when the screen clears, not before");
    VOTBSIPinchReset(&p);
    f[0].x = 100; f[1].x = 220;
    VOTBSIPinchFrame(&p, f, 2);
    f[0].x = 140; f[1].x = 180;
    VOTBSIPinchFrame(&p, f, 2);
    check(VOTBSIPinchFrame(&p, f, 0) == 0, "pinch detector: without the factory's own pinch, none");
    VOTBSIPinchNoteFactory(&p); /* the screen is clear: this counts for nothing */
    f[0].x = 100; f[1].x = 220;
    VOTBSIPinchFrame(&p, f, 2);
    f[0].x = 140; f[1].x = 180;
    VOTBSIPinchFrame(&p, f, 2);
    check(VOTBSIPinchFrame(&p, f, 0) == 0, "pinch detector: the factory's word between gestures does not carry over");
    f[0].x = 100; f[1].x = 220; f[2].id = 3; f[2].x = 160; f[2].y = 300;
    VOTBSIPinchFrame(&p, f, 2);
    VOTBSIPinchFrame(&p, f, 3);
    f[0].x = 140; f[1].x = 180;
    VOTBSIPinchFrame(&p, f, 2);
    VOTBSIPinchNoteFactory(&p);
    check(VOTBSIPinchFrame(&p, f, 0) == 0, "pinch detector: a third finger, even briefly, is not a pinch");
    f[0].x = 100; f[1].x = 220;
    VOTBSIPinchFrame(&p, f, 2);
    f[1].id = 3; f[0].x = 140; f[1].x = 180;
    VOTBSIPinchFrame(&p, f, 2);
    VOTBSIPinchNoteFactory(&p);
    check(VOTBSIPinchFrame(&p, f, 0) == 0, "pinch detector: a finger replaced by another in one record (the factory would measure the wrong one) is not a pinch");
    f[1].id = 2; f[0].x = 100; f[1].x = 220;
    VOTBSIPinchFrame(&p, f, 2);
    f[0].x = 140; f[1].x = 180;
    VOTBSIPinchFrame(&p, f, 2);
    f[0].id = 3;
    VOTBSIPinchFrame(&p, f, 2);
    VOTBSIPinchNoteFactory(&p);
    f[0].id = 1;
    check(VOTBSIPinchFrame(&p, f, 0) == 0, "pinch detector: a finger replaced after the two have moved in is not a pinch either");
    f[1].id = 2; f[0].x = 100; f[1].x = 220;
    VOTBSIPinchFrame(&p, f, 2);
    VOTBSIPinchFrame(&p, f, 1);
    f[0].x = 140; f[1].x = 180;
    VOTBSIPinchFrame(&p, f, 2);
    VOTBSIPinchNoteFactory(&p);
    check(VOTBSIPinchFrame(&p, f, 0) == 0, "pinch detector: a finger lifting and its id coming back is not a pinch");
    f[0].x = 100; f[1].x = 220;
    VOTBSIPinchFrame(&p, f, 2);
    f[0].x = 140; f[1].x = 180;
    VOTBSIPinchFrame(&p, f, 2);
    VOTBSIPinchNoteFactory(&p);
    f[1].x = 300; /* finger 2 is not in this frame: where it was last counts */
    VOTBSIPinchFrame(&p, f, 1);
    check(VOTBSIPinchFrame(&p, f, 0) == 1, "pinch detector: starts again after a spoiled gesture; a finger lifting first keeps its last place");

    /* With the real core, as the adapter decides. */
    VOTBSIConfigure(&cfg, 0.66f);
    bsi_init(&e, &cfg);
    tap(&e, 1000, rx, ry, 3, 10);
    tap(&e, 1000 + 60 + 200, lx, ly, 3, 20);
    bsi_tick(&e, 3000);
    drain(&e, evs, 16);
    bsi_get_calibration(&e, &cal);
    VOTBSIPinchReset(&p);
    t = 4000;

    left = two_finger(&e, &p, &t, 100, 200, 220, 200, 10, 40.0f, 0.0f, -40.0f, 0.0f, 0, 1, &got);
    check(left && !typed_something(&got), "pinch: two fingers in along a row leave, and nothing is typed");
    left = two_finger(&e, &p, &t, 160, 200, 160, 260, 0, 0.0f, -50.0f, 0.0f, 50.0f, 60, 1, &got);
    check(left && !typed_something(&got), "pinch: two fingers out along a column, one lifting first, leave; nothing typed");
    left = two_finger(&e, &p, &t, 100, 200, 220, 200, 150, 40.0f, 0.0f, -40.0f, 0.0f, 0, 1, &got);
    check(left && !typed_something(&got), "pinch: the second finger landing 150 ms after the first (the chord window) still leaves");
    left = two_finger(&e, &p, &t, 100, 200, 220, 200, 151, 40.0f, 0.0f, -40.0f, 0.0f, 0, 1, &got);
    check(!left, "pinch: 151 ms apart they are two one-finger gestures for the core, as before: not a pinch");
    left = two_finger(&e, &p, &t, 100, 200, 220, 200, 10, 40.0f, 0.0f, -40.0f, 0.0f, 0, 0, &got);
    check(!left && !typed_something(&got), "pinch: without VoiceOver's own pinch, nothing happens (the core ignores it, as before)");
    left = two_finger(&e, &p, &t, 100, 200, 220, 200, 10, 45.0f, 0.0f, -39.0f, 0.0f, 0, 1, &got);
    check(!left, "pinch: one finger in by 45 points and the other by 39 (a tap for the core) is not a pinch");
    left = two_finger(&e, &p, &t, 100, 240, 220, 240, 10, 0.0f, -50.0f, 0.0f, 50.0f, 0, 1, &got);
    check(!left, "pinch: a turn (across the line, opposite ways), even with the factory's word, is not a pinch");

    /* Every two-dot chord, each finger drifting 39 points towards the other (the sloppiest tap the core
     * still types), with the factory saying "pinching" (the worst case): typed, never a pinch. And at 40
     * points the fingers are no longer a chord for the core. */
    ok = 1;
    typed = 1;
    for (i = 0; i < 6; i++) {
        for (j = i + 1; j < 6; j++) {
            float vx = (float)(cal.x[j] - cal.x[i]), vy = (float)(cal.y[j] - cal.y[i]);
            float len = 0.0f, g;
            for (k = 0, g = 1.0f; k < 30; k++) { /* sqrt by Newton, no libm */
                g = 0.5f * (g + (vx * vx + vy * vy) / g);
            }
            len = g;
            left = two_finger(&e, &p, &t, cal.x[i], cal.y[i], cal.x[j], cal.y[j], 10, 39.0f * vx / len, 39.0f * vy / len,
                              -39.0f * vx / len, -39.0f * vy / len, 0, 1, &got);
            ok &= !left;
            {
                const bsi_event *c = NULL;
                size_t q;
                for (q = 0; q < got.n; q++) {
                    if (got.evs[q].type == BSI_EV_CELL) {
                        c = &got.evs[q];
                    }
                }
                typed &= c != NULL && c->dots == (uint8_t)(BSI_DOT(i + 1) | BSI_DOT(j + 1));
            }
        }
    }
    check(ok && typed, "pinch: all 15 two-dot chords, fingers drifting 39 points towards each other, factory pinching: each typed, none a pinch");
    left = two_finger(&e, &p, &t, cal.x[0], cal.y[0], cal.x[3], cal.y[3], 10, 0.0f, 0.0f, 0.0f, 0.0f, 0, 1, &got);
    check(!left && typed_something(&got), "pinch: a still two-finger chord with the factory's word is typed");

    /* Two-finger swipes whose fingers splay apart or come together by 40 points or more, with the
     * factory's word: they go one way, so they are typed. */
    left = two_finger(&e, &p, &t, 220, 180, 220, 240, 10, -80.0f, -25.0f, -80.0f, 25.0f, 0, 1, &got);
    check(!left && find(got.evs, got.n, BSI_EV_NEW_LINE) != NULL, "pinch: two fingers to the user's right, splaying 50 points apart: a new line, not a pinch");
    bsi_type_cell(&e, t, 0x01);
    drain(&e, evs, 16);
    left = two_finger(&e, &p, &t, 100, 160, 100, 260, 10, 80.0f, 25.0f, 80.0f, -25.0f, 0, 1, &got);
    check(!left && find(got.evs, got.n, BSI_EV_DELETE_WORD) != NULL, "pinch: two fingers to the user's left, closing 50 points: delete word, not a pinch");

    /* A held "l" (dots 1-2-3 wait for the pair window) and then a pinch: the l is typed, then it leaves. */
    {
        int32_t x3[3], y3[3];
        const bsi_event *c;
        for (i = 0; i < 3; i++) {
            x3[i] = cal.x[i];
            y3[i] = cal.y[i];
        }
        tap(&e, t, x3, y3, 3, 50);
        t += 60 + 100;
        left = two_finger(&e, &p, &t, 100, 200, 220, 200, 10, 40.0f, 0.0f, -40.0f, 0.0f, 0, 1, &got);
        c = find(got.evs, got.n, BSI_EV_CHAR);
        check(left && c != NULL && c->codepoint == 'l', "pinch: a held l (dots 1 2 3) before a pinch is typed, then the pinch leaves");
    }
}

int main(void) {
    test_rotor();
    test_timing();
    test_frames();
    test_gate_and_scrub();
    test_calibration();
    test_speech();
    test_mirror_and_echo();
    test_keys();
    test_line_outcome();
    test_gestures();
    test_pinch();
    test_secure_field();
    test_secure_sound_once();
    test_field_word();
    printf("test_bsi_adapter: passes=%d fails=%d\n", passes, fails);
    return fails;
}
