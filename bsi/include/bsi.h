/* SPDX-License-Identifier: GPL-3.0-or-later
 * Braille Screen Input core (VOT2G). Portable C99: no Apple frameworks, no Objective-C, no C library,
 * no allocation, no floating point. Only <stdint.h> and <stddef.h>.
 *
 * Touches in (ids, positions, milliseconds), events out (cell, character, space, new line, return,
 * delete, calibration). The caller owns the bsi_engine struct. Not thread-safe: call it from one thread.
 * Design: docs/bsi-design.md. */
#ifndef BSI_H
#define BSI_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define BSI_VERSION_MAJOR 0
#define BSI_VERSION_MINOR 2

/* Dots: bit 0 is dot 1 ... bit 5 is dot 6, as in Unicode's braille patterns (U+2800 + dots). */
#define BSI_DOT(n) ((uint8_t)(1u << ((n) - 1)))
#define BSI_FULL_CELL ((uint8_t)0x3F)

#define BSI_MAX_TOUCHES 10 /* most touches one gesture may hold, whatever max_touches says */
#define BSI_MAX_GROUPS 6   /* chords in progress at once (rolling typing) */
#define BSI_QUEUE_SIZE 64
#define BSI_HISTORY_SIZE 64
#define BSI_MAX_PENDING 3 /* longest multi-cell sequence in a table */

typedef enum {
    BSI_MODE_SCREEN_AWAY = 0, /* held facing away, fingers wrapped round: mirrored (the default) */
    BSI_MODE_TABLETOP = 1     /* lying screen up, the user looking at it */
} bsi_mode;

typedef struct {
    bsi_mode mode;
    uint8_t max_touches;         /* touches the device reports at once; 5 on the iPhone 2G */
    uint8_t y_up;                /* 0: y grows downwards (UIKit); 1: upwards */
    uint8_t adapt_shift;         /* 0: off; n: after each chord a dot moves 1/2^n of the way to its finger */
    uint16_t chord_window_ms;    /* fingers landing within this of the first are one chord (150) */
    uint16_t pair_window_ms;     /* first 3-finger tap lifted -> second lands, for calibration and full cell (350) */
    int32_t swipe_min_distance;  /* a touch that moved this far (touch units) is a swipe (40) */
    int32_t min_hand_separation; /* calibration fails if the hands are closer than this (60) */
} bsi_config;

typedef struct {
    uint32_t id;
    int32_t x, y;
} bsi_touch;

/* Saved by the adapter and put back with bsi_set_calibration. Positions in input coordinates. */
typedef struct {
    int32_t x[6], y[6];       /* dots 1 to 6 */
    int32_t right_x, right_y; /* the user's right: centre of 1-2-3 to centre of 4-5-6 */
    uint8_t valid;
} bsi_calibration;

typedef enum {
    BSI_EV_NONE = 0,
    BSI_EV_CALIBRATED,         /* fingers = 6 */
    BSI_EV_CALIBRATION_FAILED, /* reason */
    BSI_EV_NOT_CALIBRATED,     /* a chord before any calibration; fingers */
    BSI_EV_CELL,               /* dots, fingers, flags: a cell was entered (always before its translation) */
    BSI_EV_CHAR,               /* codepoint: type this character */
    BSI_EV_INDICATOR,          /* indicator: capital, number... (types nothing) */
    BSI_EV_PENDING,            /* cells, ncells: waiting for the next cell (a prefix) */
    BSI_EV_UNKNOWN,            /* cells, ncells: no meaning in the table; nothing typed */
    BSI_EV_SPACE,              /* type a space */
    BSI_EV_RETURN,             /* the return key's action: a carriage return, or a field's Go, Search, Send... */
    BSI_EV_DELETE,             /* count characters to remove (0: only a prefix or indicator went); what */
    BSI_EV_DELETE_WORD,        /* count characters to remove; BSI_FLAG_INCOMPLETE: finish from the field */
    BSI_EV_SWIPE,              /* direction, fingers: a swipe with no built-in meaning */
    BSI_EV_IGNORED,            /* reason */
    BSI_EV_NEW_LINE            /* type a line break (added in 0.2, so the numbers above stay as they were) */
} bsi_event_type;

typedef enum { BSI_DIR_RIGHT = 0, BSI_DIR_LEFT, BSI_DIR_UP, BSI_DIR_DOWN } bsi_direction; /* the user's */

typedef enum {
    BSI_IND_NONE = 0,
    BSI_IND_CAPITAL_LETTER,
    BSI_IND_CAPITAL_WORD,
    BSI_IND_CAPITAL_PASSAGE,
    BSI_IND_CAPITAL_TERMINATOR,
    BSI_IND_NUMERIC,
    BSI_IND_GRADE1_SYMBOL,
    BSI_IND_GRADE1_WORD,
    BSI_IND_GRADE1_PASSAGE,
    BSI_IND_GRADE1_TERMINATOR
} bsi_indicator;

typedef enum {
    BSI_REASON_NONE = 0,
    BSI_REASON_MIXED_MOVEMENT,   /* some fingers moved, some did not */
    BSI_REASON_DIRECTIONS_DIFFER,/* a multi-finger swipe whose fingers went different ways */
    BSI_REASON_TOO_MANY_FINGERS, /* more than six fingers in a chord */
    BSI_REASON_NOT_THREE,        /* calibration: a tap that was not a clean three-finger tap */
    BSI_REASON_TIMEOUT,          /* calibration: no second tap in time */
    BSI_REASON_HANDS_TOO_CLOSE,  /* calibration: the two taps were not far enough apart */
    BSI_REASON_QUEUE_OVERFLOW    /* events were lost (count says how many) */
} bsi_reason;

/* What a delete took back. */
typedef enum {
    BSI_DEL_UNKNOWN = 0, /* beyond the remembered history: one character of the field */
    BSI_DEL_CHAR,        /* codepoint */
    BSI_DEL_PENDING,     /* a waiting prefix cell (cells) */
    BSI_DEL_INDICATOR,   /* indicator */
    BSI_DEL_UNKNOWN_CELL,/* an unknown cell that typed nothing (cells) */
    BSI_DEL_SPACE,
    BSI_DEL_RETURN,
    BSI_DEL_NEW_LINE
} bsi_deleted;

#define BSI_FLAG_CAPPED 0x01      /* a touch was not followed (max_touches): the chord may be short a dot */
#define BSI_FLAG_FULL_CELL 0x02   /* the full cell came from the 1-2-3 then 4-5-6 gesture */
#define BSI_FLAG_OVERLAPPED 0x04  /* the chord overlapped another in time */
#define BSI_FLAG_INCOMPLETE 0x08  /* delete word: history ran out before a word boundary */
#define BSI_FLAG_RECALIBRATED 0x10/* calibrated: replaced an earlier calibration */

typedef struct {
    bsi_event_type type;
    uint32_t time_ms;
    uint32_t codepoint; /* CHAR; DELETE of a CHAR */
    int16_t count;      /* DELETE, DELETE_WORD: characters to remove; IGNORED overflow: lost events */
    uint8_t dots;       /* CELL */
    uint8_t fingers;    /* CELL, SWIPE, NOT_CALIBRATED, CALIBRATED */
    uint8_t flags;
    uint8_t direction;  /* SWIPE: bsi_direction */
    uint8_t indicator;  /* INDICATOR; DELETE of an indicator: bsi_indicator */
    uint8_t reason;     /* IGNORED, CALIBRATION_FAILED: bsi_reason */
    uint8_t what;       /* DELETE: bsi_deleted */
    uint8_t ncells;     /* PENDING, UNKNOWN, DELETE of a prefix or unknown cell */
    uint8_t cells[BSI_MAX_PENDING];
} bsi_event;

/* ---- internals, visible only so the caller can allocate the struct ---- */
typedef struct {
    uint32_t id;
    int32_t x0, y0, x, y; /* where it landed, where it is (internal coordinates: y down) */
    uint32_t t0;
    uint8_t down;
} bsi_track;

typedef struct {
    uint32_t t_start, t_end;
    uint8_t n, flags;
    bsi_track t[BSI_MAX_TOUCHES];
} bsi_group;

typedef struct {
    uint8_t numeric, cap_next, cap_word, cap_passage;
    uint32_t last_char; /* 0: start of a word */
} bsi_xstate;

typedef struct {
    bsi_xstate before;
    uint8_t nchars, what, indicator, ncells;
    uint8_t cells[BSI_MAX_PENDING];
    uint32_t codepoint;
} bsi_unit;

typedef struct {
    bsi_xstate st;
    uint8_t pend[BSI_MAX_PENDING], npend;
    bsi_unit hist[BSI_HISTORY_SIZE];
    uint8_t hist_head, hist_n, hist_truncated;
} bsi_translator;

typedef struct {
    uint8_t valid, dots, successor, calibrating;
    uint32_t t_commit;
    int32_t cx, cy; /* centroid of where the three fingers landed */
    int32_t px[3], py[3];
    uint8_t flags;
} bsi_held;

typedef struct bsi_engine {
    bsi_config cfg;
    bsi_calibration cal; /* internal coordinates */
    bsi_group g[BSI_MAX_GROUPS];
    uint8_t ngroups;
    uint32_t ignored[BSI_MAX_TOUCHES];
    uint8_t nignored;
    bsi_held held;
    uint8_t calibrating;
    bsi_translator x;
    bsi_event q[BSI_QUEUE_SIZE];
    uint8_t q_head, q_n;
    uint16_t q_lost;
    uint32_t now;
} bsi_engine;

/* ---- setup ---- */
void bsi_config_default(bsi_config *cfg);
void bsi_init(bsi_engine *e, const bsi_config *cfg); /* no calibration yet */
void bsi_reset_input(bsi_engine *e);                 /* forget all touches and a held tap, keep the rest */
void bsi_reset_text(bsi_engine *e);                  /* the cursor moved: forget modes, prefix and history */

/* ---- touches (time in ms from any clock that only moves forward; it may wrap) ---- */
void bsi_touch_down(bsi_engine *e, uint32_t t, uint32_t id, int32_t x, int32_t y);
void bsi_touch_move(bsi_engine *e, uint32_t t, uint32_t id, int32_t x, int32_t y);
void bsi_touch_up(bsi_engine *e, uint32_t t, uint32_t id, int32_t x, int32_t y);
void bsi_touch_cancel_all(bsi_engine *e, uint32_t t); /* the system took the touches: drop them, type nothing */
/* Every touch now on the screen. A tracked id missing from the frame has lifted where last seen. */
void bsi_feed_frame(bsi_engine *e, uint32_t t, const bsi_touch *touches, size_t n);
void bsi_tick(bsi_engine *e, uint32_t t);
/* 1 and *t when bsi_tick should be called at or after *t (a held tap is waiting); else 0. */
int bsi_next_deadline(const bsi_engine *e, uint32_t *t);

/* ---- typing without touches (tests, hardware braille keyboards) ---- */
void bsi_type_cell(bsi_engine *e, uint32_t t, uint8_t dots);
void bsi_type_space(bsi_engine *e, uint32_t t);
void bsi_type_new_line(bsi_engine *e, uint32_t t);
void bsi_type_return(bsi_engine *e, uint32_t t);
void bsi_type_delete(bsi_engine *e, uint32_t t);
void bsi_type_delete_word(bsi_engine *e, uint32_t t);
/* The adapter could not put the last thing typed into the text (a character, space, new line or return
 * the field did not take): forget it, and the state it changed, with no event. Call it right after that
 * event, before anything else is typed. 1 if something was taken back. */
int bsi_untype_last(bsi_engine *e);

/* ---- calibration ---- */
void bsi_begin_calibration(bsi_engine *e); /* the next two clean three-finger taps calibrate */
int bsi_get_calibration(const bsi_engine *e, bsi_calibration *out); /* 1 if calibrated */
int bsi_set_calibration(bsi_engine *e, const bsi_calibration *in);  /* 1 if accepted */

/* ---- events ---- */
int bsi_next_event(bsi_engine *e, bsi_event *out); /* 1 and the oldest event, or 0 */

/* ---- helpers ---- */
size_t bsi_dots_string(uint8_t dots, char *buf, size_t size); /* "123456"; "0" for none */
static inline uint32_t bsi_cell_unicode(uint8_t dots) { return 0x2800u + (dots & 0x3Fu); }

#ifdef __cplusplus
}
#endif
#endif
