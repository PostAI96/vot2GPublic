/* SPDX-License-Identifier: GPL-3.0-or-later
 * Host test of the Braille Screen Input core (bsi/). Replays synthetic touch sequences through the
 * real interface and checks the events: calibration in both modes and rotated, every letter, sloppy
 * fingers, landings at the edge of the 150 ms chord window, rolling chords, "l" and the prefix against
 * the full cell at the edge of the pair window, recalibration after drift, mirrored swipes, the
 * five-touch limit, clock wrap-round, and the uncontracted English table. The expected braille comes
 * from docs/bsi-design.md (section 8), written out here independently of bsi_ueb1.c.
 * Built and run by bsi/scripts/test_host.sh. Prints PASS/FAIL lines and "test_bsi: fails=N"; exits N. */
#include <stdio.h>
#include <string.h>

#include "../include/bsi.h"

static int fails, passes;

static void check(int ok, const char *what) {
    if (ok) {
        passes++;
        printf("PASS %s\n", what);
    } else {
        fails++;
        printf("FAIL %s\n", what);
    }
}

static void check_str(const char *got, const char *want, const char *what) {
    int ok = strcmp(got, want) == 0;
    check(ok, what);
    if (!ok) {
        printf("     want: \"%s\"\n     got:  \"%s\"\n", want, got);
    }
}

/* ------------------------------------------------------------ harness */

static bsi_engine E;
static bsi_config C;
static uint32_t T;
static uint32_t next_id = 1;
static char LOG[8192];
static char TEXT[2048];
static size_t text_len;
static unsigned lcg = 12345;

typedef struct {
    int32_t x, y;
} pt;
static pt L[6]; /* where each dot's finger lands, in input coordinates */

static int rnd(int span) { /* -span .. +span */
    lcg = lcg * 1103515245u + 12345u;
    return (int)((lcg >> 16) % (unsigned)(2 * span + 1)) - span;
}

static void put_utf8(uint32_t cp) {
    if (cp < 0x80) {
        TEXT[text_len++] = (char)cp;
    } else if (cp < 0x800) {
        TEXT[text_len++] = (char)(0xC0 | (cp >> 6));
        TEXT[text_len++] = (char)(0x80 | (cp & 0x3F));
    } else {
        TEXT[text_len++] = (char)(0xE0 | (cp >> 12));
        TEXT[text_len++] = (char)(0x80 | ((cp >> 6) & 0x3F));
        TEXT[text_len++] = (char)(0x80 | (cp & 0x3F));
    }
    TEXT[text_len] = '\0';
}

static void delete_chars(int n) {
    while (n-- > 0 && text_len > 0) {
        do {
            text_len--;
        } while (text_len > 0 && (TEXT[text_len] & 0xC0) == 0x80);
    }
    TEXT[text_len] = '\0';
}

static void logf_(const char *s) {
    if (LOG[0]) {
        strcat(LOG, " ");
    }
    strcat(LOG, s);
}

static const char *dots_s(uint8_t d) {
    static char b[4][8];
    static int i;
    i = (i + 1) & 3;
    bsi_dots_string(d, b[i], sizeof b[i]);
    return b[i];
}

static void cells_s(const bsi_event *ev, char *out) {
    int i;
    out[0] = '\0';
    for (i = 0; i < ev->ncells; i++) {
        if (i) {
            strcat(out, "-");
        }
        strcat(out, dots_s(ev->cells[i]));
    }
}

static const char *kInd[] = {"none", "cap", "capword", "cappassage", "capterm", "num", "g1", "g1word", "g1passage", "g1term"};
static const char *kDir[] = {"right", "left", "up", "down"};
static const char *kReason[] = {"none", "mixed", "directions", "toomany", "notthree", "timeout", "tooclose", "overflow"};

/* Takes every queued event into LOG (and applies text events to TEXT). */
static void drain(void) {
    bsi_event ev;
    char s[64], c[32];
    while (bsi_next_event(&E, &ev)) {
        switch (ev.type) {
        case BSI_EV_CALIBRATED: snprintf(s, sizeof s, "CAL%s", ev.flags & BSI_FLAG_RECALIBRATED ? "+re" : ""); break;
        case BSI_EV_CALIBRATION_FAILED: snprintf(s, sizeof s, "CALFAIL:%s", kReason[ev.reason]); break;
        case BSI_EV_NOT_CALIBRATED: snprintf(s, sizeof s, "NOCAL:%d", ev.fingers); break;
        case BSI_EV_CELL:
            snprintf(s, sizeof s, "CELL:%s%s%s%s", dots_s(ev.dots), ev.flags & BSI_FLAG_FULL_CELL ? "+full" : "",
                     ev.flags & BSI_FLAG_CAPPED ? "+capped" : "", ev.flags & BSI_FLAG_OVERLAPPED ? "+overlap" : "");
            break;
        case BSI_EV_CHAR: {
            size_t before = text_len;
            put_utf8(ev.codepoint);
            snprintf(s, sizeof s, "CHAR:%s", TEXT + before);
            break;
        }
        case BSI_EV_INDICATOR: snprintf(s, sizeof s, "IND:%s", kInd[ev.indicator]); break;
        case BSI_EV_PENDING: cells_s(&ev, c); snprintf(s, sizeof s, "PEND:%s", c); break;
        case BSI_EV_UNKNOWN: cells_s(&ev, c); snprintf(s, sizeof s, "UNK:%s", c); break;
        case BSI_EV_SPACE: put_utf8(' '); snprintf(s, sizeof s, "SPACE"); break;
        case BSI_EV_RETURN: put_utf8('\n'); snprintf(s, sizeof s, "RET"); break;
        case BSI_EV_NEW_LINE: put_utf8('\n'); snprintf(s, sizeof s, "NL"); break;
        case BSI_EV_DELETE: delete_chars(ev.count); snprintf(s, sizeof s, "DEL:%d", ev.count); break;
        case BSI_EV_DELETE_WORD:
            delete_chars(ev.count);
            snprintf(s, sizeof s, "DELW:%d%s", ev.count, ev.flags & BSI_FLAG_INCOMPLETE ? "+incomplete" : "");
            break;
        case BSI_EV_SWIPE: snprintf(s, sizeof s, "SWIPE:%s%d", kDir[ev.direction], ev.fingers); break;
        case BSI_EV_IGNORED: snprintf(s, sizeof s, "IGN:%s", kReason[ev.reason]); break;
        default: snprintf(s, sizeof s, "?%d", (int)ev.type); break;
        }
        logf_(s);
    }
}

static void clear(void) {
    drain();
    LOG[0] = '\0';
    TEXT[0] = '\0';
    text_len = 0;
}

static void setup_cfg(const bsi_config *cfg, uint32_t t0) {
    C = *cfg;
    bsi_init(&E, &C);
    T = t0;
    LOG[0] = '\0';
    TEXT[0] = '\0';
    text_len = 0;
}

static void setup(bsi_mode mode) {
    bsi_config cfg;
    bsi_config_default(&cfg);
    cfg.mode = mode;
    setup_cfg(&cfg, 1000);
}

static void set_layout(const pt *p) {
    int i;
    for (i = 0; i < 6; i++) {
        L[i] = p[i];
    }
}

static void flush_time(void) { /* well past any held tap */
    T += 1000;
    bsi_tick(&E, T);
    drain();
}

/* Lands one finger per dot (in dot order, unless `order` gives one), `stagger` ms apart, then lifts them
 * in reverse after `hold` ms; T ends at the last lift. jitter: random offset in each axis. */
static void chord_full(uint8_t dots, uint32_t stagger, uint32_t hold, int jitter, const int *order, int32_t sx,
                       int32_t sy) {
    uint32_t ids[6];
    int32_t xs[6], ys[6];
    int n = 0, i, k;
    for (k = 0; k < 6; k++) {
        int d = order ? order[k] : k;
        if (d < 0 || !(dots & BSI_DOT(d + 1))) {
            continue;
        }
        ids[n] = next_id++;
        xs[n] = L[d].x + sx + (jitter ? rnd(jitter) : 0);
        ys[n] = L[d].y + sy + (jitter ? rnd(jitter) : 0);
        bsi_touch_down(&E, T, ids[n], xs[n], ys[n]);
        n++;
        if (k < 5) {
            T += stagger;
        }
    }
    T += hold;
    for (i = n - 1; i >= 0; i--) {
        bsi_touch_up(&E, T, ids[i], xs[i], ys[i]);
        T += 5;
    }
}

static void chord(uint8_t dots) { chord_full(dots, 10, 60, 0, NULL, 0, 0); }

static uint8_t D(const char *s) {
    uint8_t m = 0;
    for (; *s; s++) {
        if (*s >= '1' && *s <= '6') {
            m = (uint8_t)(m | BSI_DOT(*s - '0'));
        }
    }
    return m;
}

/* The two calibration taps (4-5-6 then 1-2-3), fingers landing in a scrambled order. */
static void calibrate_shift(int32_t sx, int32_t sy) {
    static const int o456[6] = {5, 3, 4, -1, -1, -1}, o123[6] = {1, 2, 0, -1, -1, -1};
    chord_full(D("456"), 10, 60, 0, o456, sx, sy);
    T += 100;
    chord_full(D("123"), 10, 60, 0, o123, sx, sy);
    T += 400;
}
static void calibrate(void) { calibrate_shift(0, 0); }

/* n fingers land near (x, y), 30 units apart across the motion, and move (dx, dy) in 4 steps. */
static void swipe_at(int n, int32_t x, int32_t y, int32_t dx, int32_t dy) {
    uint32_t ids[4];
    int i, s;
    for (i = 0; i < n; i++) {
        ids[i] = next_id++;
        bsi_touch_down(&E, T, ids[i], x + 30 * i * (dy != 0), y + 30 * i * (dx != 0));
        T += 10;
    }
    for (s = 1; s <= 4; s++) {
        T += 20;
        for (i = 0; i < n; i++) {
            bsi_touch_move(&E, T, ids[i], x + 30 * i * (dy != 0) + dx * s / 4, y + 30 * i * (dx != 0) + dy * s / 4);
        }
    }
    for (i = 0; i < n; i++) {
        bsi_touch_up(&E, T, ids[i], x + 30 * i * (dy != 0) + dx, y + 30 * i * (dx != 0) + dy);
    }
    T += 300;
}
static void swipe(int n, int32_t dx, int32_t dy) { swipe_at(n, 240, 120, dx, dy); }

/* Types cells given as "1-12-145 ..." (space-separated cells; "_" is a space, "<" delete, "<<" delete word,
 * "NL" a new line, "RET" return). */
static void type(const char *s) {
    char buf[16];
    while (*s) {
        size_t n = 0;
        while (*s == ' ') {
            s++;
        }
        while (*s && *s != ' ' && n < sizeof buf - 1) {
            buf[n++] = *s++;
        }
        buf[n] = '\0';
        if (!n) {
            break;
        }
        T += 10;
        if (strcmp(buf, "_") == 0) {
            bsi_type_space(&E, T);
        } else if (strcmp(buf, "<") == 0) {
            bsi_type_delete(&E, T);
        } else if (strcmp(buf, "<<") == 0) {
            bsi_type_delete_word(&E, T);
        } else if (strcmp(buf, "RET") == 0) {
            bsi_type_return(&E, T);
        } else if (strcmp(buf, "NL") == 0) {
            bsi_type_new_line(&E, T);
        } else {
            bsi_type_cell(&E, T, D(buf));
        }
    }
    drain();
}

/* ------------------------------------------------------------ layouts (y grows downwards) */

/* Screen away, landscape 480 x 320: the user's left hand (1-2-3) is on the SCREEN's right, mirrored. */
static const pt kAway[6] = {{400, 80}, {400, 160}, {400, 240}, {80, 80}, {80, 160}, {80, 240}};
/* Tabletop, two columns: 1-2-3 on the left. */
static const pt kTableCols[6] = {{80, 80}, {80, 160}, {80, 240}, {400, 80}, {400, 160}, {400, 240}};
/* Tabletop, one row as on a Perkins: 3 2 1  4 5 6, slightly arched. */
static const pt kTableRow[6] = {{160, 200}, {100, 190}, {40, 200}, {320, 200}, {380, 190}, {440, 200}};
/* Screen away, phone turned a quarter turn (portrait 320 x 480): the user's right is the screen's -y. */
/* Screen away, the phone upside down: 1-2-3 on the screen's left, the top finger at the screen's bottom. */
static const pt kAwayUpsideDown[6] = {{80, 240}, {80, 160}, {80, 80}, {400, 240}, {400, 160}, {400, 80}};
static const pt kAwayTurned[6] = {{240, 400}, {160, 400}, {80, 400}, {240, 80}, {160, 80}, {80, 80}};

static const char *kAlphabet[26] = {"1", "12", "14", "145", "15", "124", "1245", "125", "24", "245", "13", "123", "134",
                                    "1345", "135", "1234", "12345", "1235", "234", "2345", "136", "1236", "2456", "1346",
                                    "13456", "1356"};

static void type_alphabet(int jitter, int32_t sx, int32_t sy) {
    int i;
    for (i = 0; i < 26; i++) {
        T += 200;
        chord_full(D(kAlphabet[i]), 10, 60, jitter, NULL, sx, sy);
    }
    flush_time();
}

/* ------------------------------------------------------------ tests */

static void test_calibration_and_alphabet(void) {
    bsi_calibration cal;
    int i, ok = 1;
    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    calibrate();
    drain();
    check_str(LOG, "CAL", "screen away (mirrored): 4-5-6 then 1-2-3 calibrates");
    check(bsi_get_calibration(&E, &cal) == 1, "calibration is reported as valid");
    for (i = 0; i < 6; i++) {
        ok &= cal.x[i] == kAway[i].x && cal.y[i] == kAway[i].y;
    }
    check(ok, "screen away: dot 1 is the top finger of the hand on the screen's right, dot 4 on its left");
    check(cal.right_x < 0 && cal.right_y == 0, "screen away: the user's right is the screen's left (-x)");
    clear();
    type_alphabet(0, 0, 0);
    check_str(TEXT, "abcdefghijklmnopqrstuvwxyz", "screen away: all 26 letters at the calibrated places");

    setup(BSI_MODE_TABLETOP);
    set_layout(kTableCols);
    calibrate();
    clear();
    type_alphabet(0, 0, 0);
    check_str(TEXT, "abcdefghijklmnopqrstuvwxyz", "tabletop, two columns: all 26 letters");

    setup(BSI_MODE_TABLETOP);
    set_layout(kTableRow);
    calibrate();
    bsi_get_calibration(&E, &cal);
    ok = 1;
    for (i = 0; i < 6; i++) {
        ok &= cal.x[i] == kTableRow[i].x && cal.y[i] == kTableRow[i].y;
    }
    check(ok, "tabletop, one row (3 2 1 4 5 6): the index fingers are the ones nearest the middle");
    clear();
    type_alphabet(0, 0, 0);
    check_str(TEXT, "abcdefghijklmnopqrstuvwxyz", "tabletop, one row: all 26 letters");

    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAwayTurned);
    calibrate();
    clear();
    type_alphabet(0, 0, 0);
    check_str(TEXT, "abcdefghijklmnopqrstuvwxyz", "screen away, phone turned a quarter turn: all 26 letters");

    /* The mode only says which way is up: the mirrored layout read as tabletop swaps top and bottom. */
    setup(BSI_MODE_TABLETOP);
    set_layout(kAway);
    calibrate();
    bsi_get_calibration(&E, &cal);
    check(cal.x[0] == 400 && cal.y[0] == 240 && cal.y[2] == 80,
          "the same touches calibrated as tabletop take the bottom finger as dot 1 (mirroring matters)");
}

static void test_sloppy(void) {
    int i, right = 0, n = 300;
    char want[512];
    size_t w = 0;
    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    calibrate();
    clear();
    lcg = 4242;
    for (i = 0; i < n; i++) {
        int letter = (rnd(1000) + 1000) % 26;
        want[w++] = (char)('a' + letter);
        T += 200;
        chord_full(D(kAlphabet[letter]), (uint32_t)(10 + rnd(10)), (uint32_t)(60 + rnd(40)), 30, NULL, 0, 0);
        drain();
    }
    want[w] = '\0';
    flush_time();
    for (i = 0; i < n && TEXT[i]; i++) {
        right += TEXT[i] == want[i];
    }
    check(right == n && strlen(TEXT) == (size_t)n, "sloppy: 300 random letters, each finger up to 30 off in x and y");
    if (right != n) {
        printf("     %d of %d right\n     want: %s\n     got:  %s\n", right, n, want, TEXT);
    }

    /* Two fingers whose nearest dot is the same: distinct dots by least total distance. */
    clear();
    T += 500;
    bsi_touch_down(&E, T, 900, 400, 80);
    bsi_touch_down(&E, T + 10, 901, 400, 115); /* 35 from dot 1, 45 from dot 2 */
    bsi_touch_up(&E, T + 80, 900, 400, 80);
    bsi_touch_up(&E, T + 85, 901, 400, 115);
    T += 400;
    drain();
    check_str(LOG, "CELL:12 CHAR:b", "two fingers nearest the same dot are read as two dots (b, not a)");
}

static void test_chord_timing(void) {
    static const int g_order[6] = {0, 1, 3, 4, -1, -1};
    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    calibrate();
    clear();
    T += 200;
    chord_full(D("1245"), 50, 60, 0, g_order, 0, 0); /* fingers at 0, 50, 100, 150 ms */
    drain();
    check_str(LOG, "CELL:1245 CHAR:g", "chord: four fingers landing over exactly 150 ms are one chord (g)");
    clear();
    T += 200;
    {
        uint32_t t0 = T;
        bsi_touch_down(&E, t0, 1, L[0].x, L[0].y);
        bsi_touch_down(&E, t0 + 50, 2, L[1].x, L[1].y);
        bsi_touch_down(&E, t0 + 100, 3, L[3].x, L[3].y);
        bsi_touch_down(&E, t0 + 151, 4, L[4].x, L[4].y);
        bsi_touch_up(&E, t0 + 220, 4, L[4].x, L[4].y);
        bsi_touch_up(&E, t0 + 225, 3, L[3].x, L[3].y);
        bsi_touch_up(&E, t0 + 230, 2, L[1].x, L[1].y);
        bsi_touch_up(&E, t0 + 235, 1, L[0].x, L[0].y);
        T = t0 + 600;
    }
    drain();
    check_str(LOG, "CELL:124+overlap CHAR:f CELL:5+overlap PEND:5",
              "chord: a finger landing 151 ms after the first starts the next chord (f, then dot 5)");

    clear();
    bsi_reset_text(&E);
    T += 200;
    {
        uint32_t t0 = T;
        bsi_touch_down(&E, t0, 1, L[0].x, L[0].y);        /* dot 1 */
        bsi_touch_down(&E, t0 + 100, 2, L[1].x, L[1].y);  /* dot 2, inside the window */
        bsi_touch_up(&E, t0 + 120, 1, L[0].x, L[0].y);    /* dot 1 lifts first */
        bsi_touch_up(&E, t0 + 200, 2, L[1].x, L[1].y);
        T = t0 + 600;
    }
    drain();
    check_str(LOG, "CELL:12 CHAR:b", "chord: the union of the dots, even when one finger lifts before another");

    clear();
    T += 200;
    {
        uint32_t t0 = T;
        bsi_touch_down(&E, t0, 1, L[0].x, L[0].y);
        bsi_touch_up(&E, t0 + 40, 1, L[0].x, L[0].y); /* all lifted: the chord is typed */
        bsi_touch_down(&E, t0 + 80, 2, L[1].x, L[1].y);
        bsi_touch_up(&E, t0 + 150, 2, L[1].x, L[1].y);
        T = t0 + 600;
    }
    drain();
    check_str(LOG, "CELL:1 CHAR:a CELL:2 CHAR:,", "chord: one that is fully lifted is typed, so the next finger is a new chord");

    clear();
    T += 200;
    {
        uint32_t t0 = T; /* rolling: k (1-3) still down when i (2-4) lands; k lifts first, then i */
        bsi_touch_down(&E, t0, 1, L[0].x, L[0].y);
        bsi_touch_down(&E, t0 + 10, 2, L[2].x, L[2].y);
        bsi_touch_down(&E, t0 + 200, 3, L[1].x, L[1].y);
        bsi_touch_down(&E, t0 + 210, 4, L[3].x, L[3].y);
        bsi_touch_up(&E, t0 + 250, 1, L[0].x, L[0].y);
        bsi_touch_up(&E, t0 + 255, 2, L[2].x, L[2].y);
        bsi_touch_up(&E, t0 + 300, 3, L[1].x, L[1].y);
        bsi_touch_up(&E, t0 + 305, 4, L[3].x, L[3].y);
        t0 += 600; /* again, but i lifts first: still typed in landing order */
        bsi_touch_down(&E, t0, 5, L[0].x, L[0].y);
        bsi_touch_down(&E, t0 + 10, 6, L[2].x, L[2].y);
        bsi_touch_down(&E, t0 + 200, 7, L[1].x, L[1].y);
        bsi_touch_down(&E, t0 + 210, 8, L[3].x, L[3].y);
        bsi_touch_up(&E, t0 + 250, 7, L[1].x, L[1].y);
        bsi_touch_up(&E, t0 + 255, 8, L[3].x, L[3].y);
        bsi_touch_up(&E, t0 + 300, 5, L[0].x, L[0].y);
        bsi_touch_up(&E, t0 + 305, 6, L[2].x, L[2].y);
        T = t0 + 600;
    }
    drain();
    check_str(TEXT, "kiki", "rolling chords are typed in the order they landed, whichever lifts first");
}

static void test_pairs(void) {
    uint32_t lifted, dl = 0;
    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    calibrate();
    clear();

    T += 200;
    chord(D("123"));
    lifted = T - 5;
    drain();
    check_str(LOG, "", "l: 1-2-3 is held back while a full cell could still follow");
    check(bsi_next_deadline(&E, &dl) == 1 && dl == lifted + 351, "l: the deadline is the pair window after the lift");
    bsi_tick(&E, lifted + 350);
    drain();
    check_str(LOG, "", "l: still held at exactly 350 ms");
    bsi_tick(&E, lifted + 351);
    drain();
    check_str(LOG, "CELL:123 CHAR:l", "l: typed when the pair window has passed");
    check(bsi_next_deadline(&E, &dl) == 0, "l: no deadline left");

    clear();
    T += 500;
    chord(D("123"));
    T += 100;
    chord(D("456"));
    flush_time();
    check_str(LOG, "CELL:123456+full UNK:123456", "full cell: 1-2-3 then 4-5-6 inside the window (no meaning in grade 1)");
    check_str(TEXT, "", "full cell: no l, no prefix, nothing typed in uncontracted English");

    clear();
    T += 500;
    chord(D("123"));
    T += 345; /* the last finger lifted 5 ms after the T the chord helper reports */
    chord(D("456"));
    flush_time();
    check_str(LOG, "CELL:123456+full UNK:123456", "full cell: the second tap landing exactly 350 ms after the lift");

    clear();
    T += 500;
    chord(D("123"));
    T += 346;
    chord(D("456"));
    flush_time();
    check_str(LOG, "CELL:123 CHAR:l CELL:456 PEND:456", "guard: at 351 ms they are two cells, l and the 4-5-6 prefix");

    clear();
    bsi_reset_text(&E);
    T += 500;
    chord(D("123"));
    T += 100;
    chord(D("3456"));
    flush_time();
    check_str(LOG, "CELL:123 CHAR:l CELL:3456 IND:num", "guard: 1-2-3 then four fingers is l and the numeric indicator");

    clear();
    bsi_reset_text(&E);
    T += 500;
    chord(D("123"));
    T += 100;
    {
        uint32_t t0 = T; /* 4-5-6 with dot 6 landing 160 ms after dot 4: not a clean three-finger tap */
        bsi_touch_down(&E, t0, 70, L[3].x, L[3].y);
        bsi_touch_down(&E, t0 + 10, 71, L[4].x, L[4].y);
        bsi_touch_down(&E, t0 + 160, 72, L[5].x, L[5].y);
        bsi_touch_up(&E, t0 + 220, 70, L[3].x, L[3].y);
        bsi_touch_up(&E, t0 + 225, 71, L[4].x, L[4].y);
        bsi_touch_up(&E, t0 + 230, 72, L[5].x, L[5].y);
        T = t0 + 400;
    }
    flush_time();
    check_str(LOG, "CELL:123 CHAR:l CELL:45+overlap UNK:45 CELL:6+overlap PEND:6",
              "guard: a sloppy 4-5-6 (one finger late) is not the full cell");

    clear();
    bsi_reset_text(&E);
    T += 500;
    chord(D("123"));
    T += 100;
    {
        uint32_t t0 = T; /* 4-5-6 where one finger slides 50: not a tap */
        bsi_touch_down(&E, t0, 80, L[3].x, L[3].y);
        bsi_touch_down(&E, t0 + 10, 81, L[4].x, L[4].y);
        bsi_touch_down(&E, t0 + 20, 82, L[5].x, L[5].y);
        bsi_touch_up(&E, t0 + 80, 80, L[3].x, L[3].y);
        bsi_touch_up(&E, t0 + 85, 81, L[4].x, L[4].y + 50);
        bsi_touch_up(&E, t0 + 90, 82, L[5].x, L[5].y);
        T = t0 + 400;
    }
    flush_time();
    check_str(LOG, "CELL:123 CHAR:l IGN:mixed", "guard: 1-2-3 then a 4-5-6 with a sliding finger is l, then ignored");

    clear();
    bsi_reset_text(&E);
    T += 500;
    chord(D("123"));
    T += 100;
    chord(D("123"));
    flush_time();
    check_str(TEXT, "ll", "two quick l's are two l's (not calibration, not the full cell)");

    clear();
    T += 500;
    chord(D("123"));
    T += 100;
    swipe(1, -80, 0);
    flush_time();
    check_str(LOG, "CELL:123 CHAR:l SPACE", "l then a quick swipe: l, then the space");
}

static void test_recalibration(void) {
    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    calibrate();
    clear();
    calibrate_shift(25, 70); /* the hands have slid most of a dot down */
    drain();
    check_str(LOG, "CAL+re", "recalibration: 4-5-6 then 1-2-3 after the hands moved 70 down");
    clear();
    type_alphabet(0, 25, 70);
    check_str(TEXT, "abcdefghijklmnopqrstuvwxyz", "recalibration: all letters at the new places");

    /* Calibrated facing away, then the phone is turned upside down, so 4-5-6 lands where 1-2-3 was:
     * without asking for calibration those taps read as 1-2-3 then 4-5-6, the full cell; after
     * bsi_begin_calibration they calibrate. */
    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    calibrate();
    clear();
    set_layout(kAwayUpsideDown);
    calibrate();
    drain();
    check_str(LOG, "CELL:123456+full UNK:123456", "hands swapped sides: the taps read as the full cell");
    clear();
    bsi_begin_calibration(&E);
    calibrate();
    drain();
    check_str(LOG, "CAL+re", "after bsi_begin_calibration the same taps calibrate");
    {
        bsi_calibration cal;
        bsi_get_calibration(&E, &cal);
        check(cal.x[0] == 80 && cal.y[0] == 240 && cal.right_x > 0,
              "upside down: dot 1 is the screen's bottom-left finger, the user's right is the screen's +x");
    }
    clear();
    type_alphabet(0, 0, 0);
    check_str(TEXT, "abcdefghijklmnopqrstuvwxyz", "and the letters are read at the new places");

    clear();
    bsi_begin_calibration(&E);
    T += 200;
    chord(D("12"));
    drain();
    check_str(LOG, "CALFAIL:notthree", "calibration asked for, then a two-finger tap: fails");
    clear();
    bsi_begin_calibration(&E);
    T += 200;
    chord(D("456"));
    flush_time();
    check_str(LOG, "CALFAIL:timeout", "calibration asked for, one tap and nothing more: fails after the window");

    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    T += 200;
    chord(D("14"));
    drain();
    check_str(LOG, "NOCAL:2", "before calibration a chord types nothing and says so");
    clear();
    T += 200;
    chord(D("123"));
    flush_time();
    check_str(LOG, "NOCAL:3", "before calibration a lone three-finger tap says so after the window");
    clear();
    {
        static const pt close[6] = {{200, 80}, {200, 160}, {200, 240}, {230, 80}, {230, 160}, {230, 240}};
        set_layout(close);
        calibrate();
        drain();
        check_str(LOG, "CALFAIL:tooclose", "calibration with the hands 30 apart fails");
    }
}

static void test_swipes(void) {
    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    calibrate();
    type("1 12");
    clear();
    swipe(1, -80, 0);
    drain();
    check_str(LOG, "SPACE", "screen away: swiping towards the screen's left is the user's right: space");
    clear();
    swipe(1, 80, 0);
    drain();
    check_str(LOG, "DEL:1", "screen away: one finger to the user's left: delete");
    clear();
    swipe(2, -80, 0);
    drain();
    check_str(LOG, "NL", "screen away: two fingers to the user's right: new line");
    clear();
    swipe(3, 0, -80);
    drain();
    check_str(LOG, "RET", "screen away: three fingers up: return");
    clear();
    type("1 12 _ 14 1");
    clear();
    swipe(2, 80, 0);
    drain();
    check_str(LOG, "DELW:2", "screen away: two fingers to the user's left: delete word");
    clear();
    swipe(1, 0, -80);
    swipe(1, 0, 80);
    swipe(3, -80, 0);
    swipe(3, 80, 0);
    swipe(3, 0, 80);
    swipe(2, 0, -80);
    swipe(2, 0, 80);
    drain();
    check_str(LOG, "SWIPE:up1 SWIPE:down1 SWIPE:right3 SWIPE:left3 SWIPE:down3 SWIPE:up2 SWIPE:down2",
              "other swipes are reported with direction and fingers");
    clear();
    swipe_at(1, 90, 85, -30, 0);
    drain();
    check_str(LOG, "CELL:4 PEND:4", "a slide under 40 is a tap, not a swipe");
    clear();
    bsi_reset_text(&E);
    {
        uint32_t t0 = T + 100;
        bsi_touch_down(&E, t0, 500, 200, 100);
        bsi_touch_down(&E, t0 + 10, 501, 200, 200);
        bsi_touch_up(&E, t0 + 100, 500, 120, 100);
        bsi_touch_up(&E, t0 + 105, 501, 280, 200);
        bsi_touch_down(&E, t0 + 400, 502, 200, 100);
        bsi_touch_down(&E, t0 + 410, 503, 200, 200);
        bsi_touch_up(&E, t0 + 500, 502, 120, 100);
        bsi_touch_up(&E, t0 + 505, 503, 200, 200);
        T = t0 + 900;
    }
    drain();
    check_str(LOG, "IGN:directions IGN:mixed", "two fingers going different ways, or one still: ignored");

    setup(BSI_MODE_TABLETOP);
    set_layout(kTableCols);
    calibrate();
    clear();
    swipe(1, 80, 0);
    drain();
    check_str(LOG, "SPACE", "tabletop: swiping towards the screen's right is space");

    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAwayTurned);
    calibrate();
    clear();
    swipe(1, 0, -80);
    swipe(1, 80, 0);
    drain();
    check_str(LOG, "SPACE SWIPE:up1", "screen away, turned: the user's right is the screen's -y, and up is +x");
    clear();
    swipe(2, 0, -80);
    swipe(3, 80, 0);
    swipe(3, 0, -80);
    drain();
    check_str(LOG, "NL RET SWIPE:right3", "screen away, turned: new line and return turn with the phone");

    setup(BSI_MODE_SCREEN_AWAY);
    swipe(1, -80, 0);
    drain();
    check_str(LOG, "SPACE", "before calibration, screen away: the screen's left is the user's right");
}

static void frame(uint32_t t, const uint32_t *ids, size_t n) {
    bsi_touch f[8];
    size_t i;
    for (i = 0; i < n; i++) {
        f[i].id = ids[i];
        f[i].x = L[ids[i] - 1].x;
        f[i].y = L[ids[i] - 1].y;
    }
    bsi_feed_frame(&E, t, f, n);
}

static void test_touch_limit(void) {
    static const uint32_t six[6] = {1, 2, 3, 4, 5, 6}, two_to_six[5] = {2, 3, 4, 5, 6}, five[5] = {1, 2, 3, 4, 5};
    bsi_config cfg;
    setup(BSI_MODE_SCREEN_AWAY); /* max_touches 5 by default, as the iPhone 2G */
    set_layout(kAway);
    calibrate();
    clear();
    T += 200;
    frame(T, six, 6);
    frame(T + 60, six, 6);
    frame(T + 80, NULL, 0);
    T += 600;
    drain();
    check_str(LOG, "CELL:12345+capped CHAR:q", "five-touch limit: six fingers at once give five dots (q), marked capped");
    clear();
    T += 200;
    frame(T, five, 5);
    frame(T + 30, six, 6);       /* a sixth finger: not followed */
    frame(T + 60, two_to_six, 5); /* dot 1 lifts; the sixth must stay ignored */
    frame(T + 90, NULL, 0);
    T += 600;
    drain();
    check_str(LOG, "CELL:12345+capped CHAR:q", "five-touch limit: a finger that was over the limit stays ignored for its life");
    clear();
    T += 200;
    frame(T, five, 5);
    frame(T + 60, five, 5);
    frame(T + 80, NULL, 0);
    T += 600;
    drain();
    check_str(LOG, "CELL:12345 CHAR:q", "frames: five fingers within the limit give q, not capped");

    bsi_config_default(&cfg);
    cfg.max_touches = 6;
    setup_cfg(&cfg, 1000);
    calibrate();
    clear();
    T += 200;
    frame(T, six, 6);
    frame(T + 60, six, 6);
    frame(T + 80, NULL, 0);
    T += 600;
    drain();
    check_str(LOG, "CELL:123456 UNK:123456", "a device reporting six touches types the full cell with six fingers");

    bsi_config_default(&cfg);
    cfg.max_touches = 10;
    setup_cfg(&cfg, 1000);
    calibrate();
    clear();
    {
        uint32_t i;
        T += 200;
        for (i = 0; i < 7; i++) {
            bsi_touch_down(&E, T + i, 300 + i, 50 + 40 * (int32_t)i, 300);
        }
        for (i = 0; i < 7; i++) {
            bsi_touch_up(&E, T + 80 + i, 300 + i, 50 + 40 * (int32_t)i, 300);
        }
        T += 500;
    }
    drain();
    check_str(LOG, "IGN:toomany", "seven fingers in one chord are ignored");
}

static void test_wraparound(void) {
    bsi_config cfg;
    bsi_config_default(&cfg);
    setup_cfg(&cfg, 0xFFFFFE00u);
    set_layout(kAway);
    calibrate(); /* the clock wraps during the next taps */
    clear();
    T = 0xFFFFFF80u;
    chord(D("123"));
    T += 100;
    chord(D("456"));
    T += 200;
    chord(D("123"));
    flush_time();
    check_str(LOG, "CELL:123456+full UNK:123456 CELL:123 CHAR:l", "clock wrap-round: the full cell and the held l still work");
}

static void test_frames_and_moves(void) {
    static const uint32_t a[1] = {1};
    bsi_touch f[1];
    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    calibrate();
    clear();
    T += 200;
    frame(T, a, 1);
    f[0].id = 1;
    f[0].x = L[0].x + 10;
    f[0].y = L[0].y + 10;
    bsi_feed_frame(&E, T + 30, f, 1);
    bsi_feed_frame(&E, T + 60, NULL, 0);
    T += 400;
    drain();
    check_str(LOG, "CELL:1 CHAR:a", "frames: a finger that lands, moves a little and leaves is a tap");
    clear();
    T += 200;
    bsi_touch_down(&E, T, 40, 240, 120);
    bsi_touch_cancel_all(&E, T + 50);
    bsi_touch_up(&E, T + 60, 40, 240, 120);
    T += 400;
    drain();
    check_str(LOG, "", "cancelled touches type nothing");
}

static void test_y_up_and_saved_calibration(void) {
    bsi_config cfg;
    bsi_calibration cal;
    pt flipped[6];
    int i;
    setup(BSI_MODE_SCREEN_AWAY);
    set_layout(kAway);
    calibrate();
    bsi_get_calibration(&E, &cal);
    setup(BSI_MODE_SCREEN_AWAY);
    check(bsi_set_calibration(&E, &cal) == 1, "a saved calibration is accepted");
    set_layout(kAway);
    clear();
    type_alphabet(0, 0, 0);
    check_str(TEXT, "abcdefghijklmnopqrstuvwxyz", "a saved calibration put back into a new engine reads the letters");
    cal.valid = 0;
    check(bsi_set_calibration(&E, &cal) == 0, "an invalid calibration is refused");

    bsi_config_default(&cfg);
    cfg.y_up = 1;
    setup_cfg(&cfg, 1000);
    for (i = 0; i < 6; i++) {
        flipped[i].x = kAway[i].x;
        flipped[i].y = 320 - kAway[i].y; /* the same hands, y measured upwards */
    }
    set_layout(flipped);
    calibrate();
    bsi_get_calibration(&E, &cal);
    check(cal.y[0] == 240 && cal.x[0] == 400, "y_up: calibration is reported in the caller's coordinates");
    clear();
    type_alphabet(0, 0, 0);
    check_str(TEXT, "abcdefghijklmnopqrstuvwxyz", "y_up: all 26 letters");
}

static void test_adapt(void) {
    bsi_config cfg;
    bsi_calibration cal;
    int i;
    bsi_config_default(&cfg);
    cfg.adapt_shift = 2;
    setup_cfg(&cfg, 1000);
    set_layout(kAway);
    calibrate();
    clear();
    for (i = 0; i < 8; i++) {
        T += 200;
        chord_full(D("1"), 10, 60, 0, NULL, -24, 0);
    }
    drain();
    bsi_get_calibration(&E, &cal);
    check_str(TEXT, "aaaaaaaa", "adapt: eight a's typed 24 to the side");
    printf("     dot 1 after eight a's: x %d (calibrated 400, finger at 376)\n", (int)cal.x[0]);
    check(cal.x[0] <= 381 && cal.x[0] >= 376 && cal.x[1] == 400,
          "adapt: dot 1 has moved most of the way to where the finger lands; dot 2 has not");
}

typedef struct {
    const char *cells, *text;
} xcase;

static void test_table(void) {
    /* Section 8 of docs/bsi-design.md, written out independently of the library's table. */
    static const xcase cases[] = {
        {"6-125 15 123 123 135", "Hello"},
        {"6-6 1345 1 234 1 _ 1", "NASA a"},
        {"6-6-6 1 12 _ 14 145 6-3 15", "AB CDe"},
        {"6-6 145 135 1345 3 2345", "DON'T"},
        {"6-6 1 36 1", "A-a"},
        {"3456 1 12 14", "123"},
        {"3456 1 256 15", "1.5"},
        {"3456 1 2 1", "1,1"},
        {"3456 1 56 1", "1a"},
        {"3456 14 1235 145", "3rd"},
        {"3456 245 _ 1", "0 a"},
        {"3456 1 36 3456 12", "1-2"},
        {"3456 1 5-235 3456 12", "1+2"},
        {"125 24 236", "hi?"},
        {"236 125 24 356", "\"hi\""},
        {"6-236 1 6-356", "'a'"},
        {"6-2356 1", "\"a"},
        {"2 23 25 256 235 3 36", ",;:.!'-"},
        {"5-126 5-345 46-126 46-345 456-126 456-345", "()[]{}"},
        {"456-34 456-16 4-1 4-12346 456-1456 5-35", "/\\@&#*"},
        {"4-234 46-356 5-235 5-36 5-2356 4-126 4-345", "$%+-=<>"},
        {"46-36 456-1256 4-26 4-35", "_|^~"},
        {"5-236 5-34 6-36", "\xC3\x97\xC3\xB7\xE2\x80\x94"},
        {"1 RET 12", "a\nb"},
        {"1 NL 12", "a\nb"},
        {"3456 1 NL 1", "1\na"},
        {"6-6 1 NL 1", "A\na"},
    };
    char name[160];
    size_t i;
    for (i = 0; i < sizeof cases / sizeof cases[0]; i++) {
        char cells[96];
        size_t k;
        setup(BSI_MODE_SCREEN_AWAY);
        snprintf(cells, sizeof cells, "%s", cases[i].cells);
        for (k = 0; cells[k]; k++) {
            if (cells[k] == '-') {
                cells[k] = ' '; /* the type() helper takes one cell per word */
            }
        }
        type(cells);
        snprintf(name, sizeof name, "table: %s", cases[i].cells);
        check_str(TEXT, cases[i].text, name);
    }

    setup(BSI_MODE_SCREEN_AWAY);
    type("456");
    check_str(LOG, "CELL:456 PEND:456", "a prefix waits and says so");
    type("34");
    check_str(TEXT, "/", "and the next cell completes it");
    setup(BSI_MODE_SCREEN_AWAY);
    type("45 123456 456 _");
    check_str(LOG, "CELL:45 UNK:45 CELL:123456 UNK:123456 CELL:456 PEND:456 UNK:456 SPACE",
              "unknown: dots 4-5, the full cell, a prefix before a space");
    check_str(TEXT, " ", "unknown cells type nothing");
    setup(BSI_MODE_SCREEN_AWAY);
    type("6 6");
    check_str(LOG, "CELL:6 PEND:6 CELL:6 PEND:6-6", "6-6 waits too (6-6-6 could follow)");
    type("1");
    check_str(LOG, "CELL:6 PEND:6 CELL:6 PEND:6-6 CELL:1 IND:capword CHAR:A", "6-6 then a: the capitalised word, then A");
}

static void test_delete(void) {
    setup(BSI_MODE_SCREEN_AWAY);
    type("1 12 <");
    check_str(TEXT, "a", "delete: removes the last character");
    setup(BSI_MODE_SCREEN_AWAY);
    type("3456 1 < < 1");
    check_str(LOG, "CELL:3456 IND:num CELL:1 CHAR:1 DEL:1 DEL:0 CELL:1 CHAR:a",
              "delete: the digit, then the numeric indicator (number mode off again)");
    check_str(TEXT, "a", "delete: so a is a again");
    setup(BSI_MODE_SCREEN_AWAY);
    type("456 < 1");
    check_str(LOG, "CELL:456 PEND:456 DEL:0 CELL:1 CHAR:a", "delete: a waiting prefix is dropped, nothing removed from the text");
    setup(BSI_MODE_SCREEN_AWAY);
    type("3456 1 _ < 12");
    check_str(TEXT, "12", "delete: removing a space puts number mode back");
    setup(BSI_MODE_SCREEN_AWAY);
    type("6 < 1");
    check_str(TEXT, "a", "delete: removing the capital indicator");
    setup(BSI_MODE_SCREEN_AWAY);
    type("<");
    check_str(LOG, "DEL:1", "delete: with nothing remembered, one character of the field");
    setup(BSI_MODE_SCREEN_AWAY);
    type("125 15 123 123 135 _ 2456 135 1235 123 145 <<");
    check_str(LOG + strlen(LOG) - 6, "DELW:5", "delete word: the last word, five characters");
    check_str(TEXT, "hello ", "delete word: leaves the first word and its space");
    clear();
    type("<<");
    check_str(LOG, "DELW:6+incomplete", "delete word again: the space and hello, history ran out (finish from the field)");
    check_str(TEXT, "", "delete word: empty");
    setup(BSI_MODE_SCREEN_AWAY);
    type("1 12 NL 14 1 <<");
    check_str(LOG + strlen(LOG) - 6, "DELW:2", "delete word: a new line is a word boundary, as a space");
    check_str(TEXT, "ab\n", "delete word: the new line stays");
    clear();
    type("<<");
    check_str(LOG, "DELW:3+incomplete", "delete word again: the new line and the word before it");
    setup(BSI_MODE_SCREEN_AWAY);
    {
        bsi_event ev;
        int nl = 0, ret = 0;
        type("1 NL RET");
        bsi_type_delete(&E, T);
        while (bsi_next_event(&E, &ev)) {
            ret += ev.type == BSI_EV_DELETE && ev.count == 1 && ev.what == BSI_DEL_RETURN;
        }
        bsi_type_delete(&E, T);
        while (bsi_next_event(&E, &ev)) {
            nl += ev.type == BSI_EV_DELETE && ev.count == 1 && ev.what == BSI_DEL_NEW_LINE;
        }
        check(ret == 1 && nl == 1, "delete: a return, then a new line, each one character, each said as itself");
    }
    setup(BSI_MODE_SCREEN_AWAY);
    type("3456 1 NL");
    check(bsi_untype_last(&E) == 1, "untype: the new line the field did not take is taken back");
    type("12");
    check_str(LOG + strlen(LOG) - 6, "CHAR:2", "untype: and number mode is back as before it");
    type("<");
    check_str(LOG + strlen(LOG) - 5, "DEL:1", "untype: a delete then removes the digit, not the new line");
    setup(BSI_MODE_SCREEN_AWAY);
    type("1 RET");
    check(bsi_untype_last(&E) == 1, "untype: a return that was a field's action is taken back");
    {
        bsi_event ev;
        int ch = 0;
        bsi_type_delete(&E, T);
        while (bsi_next_event(&E, &ev)) {
            ch += ev.type == BSI_EV_DELETE && ev.what == BSI_DEL_CHAR && ev.codepoint == 'a';
        }
        check(ch == 1, "untype: so the next delete is the a");
    }
    setup(BSI_MODE_SCREEN_AWAY);
    check(bsi_untype_last(&E) == 0, "untype: nothing typed, nothing taken back");
    setup(BSI_MODE_SCREEN_AWAY);
    {
        int i, known = 0, unknown_ = 0;
        bsi_event ev;
        for (i = 0; i < 70; i++) {
            bsi_type_cell(&E, T, D("1"));
            drain();
        }
        for (i = 0; i < 70; i++) {
            bsi_type_delete(&E, T);
            while (bsi_next_event(&E, &ev)) {
                known += ev.type == BSI_EV_DELETE && ev.what == BSI_DEL_CHAR;
                unknown_ += ev.type == BSI_EV_DELETE && ev.what == BSI_DEL_UNKNOWN;
            }
        }
        check(known == BSI_HISTORY_SIZE && unknown_ == 70 - BSI_HISTORY_SIZE,
              "delete: the last 64 things typed are remembered, older ones are plain characters");
    }
}

static void test_queue_and_helpers(void) {
    bsi_event ev;
    int n = 0, lost = 0, i;
    char b[8];
    setup(BSI_MODE_SCREEN_AWAY);
    for (i = 0; i < 70; i++) {
        bsi_type_cell(&E, T, D("1")); /* two events each, never taken */
    }
    while (bsi_next_event(&E, &ev)) {
        if (ev.type == BSI_EV_IGNORED && ev.reason == BSI_REASON_QUEUE_OVERFLOW) {
            lost = ev.count;
        } else {
            n++;
        }
    }
    check(n == BSI_QUEUE_SIZE && lost == 140 - BSI_QUEUE_SIZE, "queue: 64 events kept, the loss reported with its count");
    bsi_dots_string(BSI_FULL_CELL, b, sizeof b);
    check_str(b, "123456", "bsi_dots_string: the full cell");
    bsi_dots_string(0, b, sizeof b);
    check_str(b, "0", "bsi_dots_string: no dots");
    check(bsi_cell_unicode(D("1245")) == 0x281B, "bsi_cell_unicode: dots 1245 is U+281B");
    check(sizeof(bsi_engine) < 8192, "the engine fits in 8 KiB");
    printf("     sizeof(bsi_engine) = %u bytes\n", (unsigned)sizeof(bsi_engine));
}

int main(void) {
    test_calibration_and_alphabet();
    test_sloppy();
    test_chord_timing();
    test_pairs();
    test_recalibration();
    test_swipes();
    test_touch_limit();
    test_wraparound();
    test_frames_and_moves();
    test_y_up_and_saved_calibration();
    test_adapt();
    test_table();
    test_delete();
    test_queue_and_helpers();
    printf("test_bsi: passes=%d fails=%d\n", passes, fails);
    return fails;
}
