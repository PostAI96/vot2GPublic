/* SPDX-License-Identifier: GPL-3.0-or-later
 * Braille Screen Input core: touches, chords, swipes, calibration, the full cell, the event queue.
 * Integer arithmetic only, and no division by a variable (the ARM1176 has no divide instruction, and
 * the core must not need the compiler's helpers). Coordinates must stay within +-32767 touch units.
 * See docs/bsi-design.md, sections 4 to 7. */
#include "bsi_internal.h"

#define CELL_123 ((uint8_t)0x07)
#define CELL_456 ((uint8_t)0x38)

/* ---------------------------------------------------------------- events */

void bsi__event(bsi_event *ev, bsi_event_type type, uint32_t t) {
    size_t i;
    unsigned char *p = (unsigned char *)ev;
    for (i = 0; i < sizeof *ev; i++) {
        p[i] = 0;
    }
    ev->type = type;
    ev->time_ms = t;
}

void bsi__emit(bsi_engine *e, const bsi_event *ev) {
    if (e->q_n == BSI_QUEUE_SIZE) {
        if (e->q_lost < 0x7FFF) {
            e->q_lost++;
        }
        return;
    }
    e->q[(e->q_head + e->q_n) % BSI_QUEUE_SIZE] = *ev;
    e->q_n++;
}

int bsi_next_event(bsi_engine *e, bsi_event *out) {
    if (e->q_n == 0) {
        if (e->q_lost) {
            bsi__event(out, BSI_EV_IGNORED, e->now);
            out->reason = BSI_REASON_QUEUE_OVERFLOW;
            out->count = (int16_t)e->q_lost;
            e->q_lost = 0;
            return 1;
        }
        return 0;
    }
    *out = e->q[e->q_head];
    e->q_head = (uint8_t)((e->q_head + 1) % BSI_QUEUE_SIZE);
    e->q_n--;
    return 1;
}

static void emit_simple(bsi_engine *e, bsi_event_type type, uint32_t t, uint8_t fingers, uint8_t reason) {
    bsi_event ev;
    bsi__event(&ev, type, t);
    ev.fingers = fingers;
    ev.reason = reason;
    bsi__emit(e, &ev);
}

/* ---------------------------------------------------------------- setup */

void bsi_config_default(bsi_config *cfg) {
    cfg->mode = BSI_MODE_SCREEN_AWAY;
    cfg->max_touches = 5;
    cfg->y_up = 0;
    cfg->adapt_shift = 0;
    cfg->chord_window_ms = 150;
    cfg->pair_window_ms = 350;
    cfg->swipe_min_distance = 40;
    cfg->min_hand_separation = 60;
}

void bsi_init(bsi_engine *e, const bsi_config *cfg) {
    size_t i;
    unsigned char *p = (unsigned char *)e;
    for (i = 0; i < sizeof *e; i++) {
        p[i] = 0;
    }
    if (cfg) {
        e->cfg = *cfg;
    } else {
        bsi_config_default(&e->cfg);
    }
    if (e->cfg.max_touches == 0 || e->cfg.max_touches > BSI_MAX_TOUCHES) {
        e->cfg.max_touches = BSI_MAX_TOUCHES;
    }
    bsi__x_reset(&e->x);
}

void bsi_reset_input(bsi_engine *e) {
    e->ngroups = 0;
    e->nignored = 0;
    e->held.valid = 0;
    e->calibrating = 0;
}

void bsi_reset_text(bsi_engine *e) { bsi__x_reset(&e->x); }

/* ---------------------------------------------------------------- geometry */

static int64_t dot64(int32_t ax, int32_t ay, int32_t bx, int32_t by) {
    return (int64_t)ax * bx + (int64_t)ay * by;
}

/* The user's up from the user's right: a quarter turn one way looking at the screen (tabletop), the
 * other way through the back of a phone held facing away (mirrored). y grows downwards here. This
 * is the only place the mode is used. */
static void up_from_right(bsi_mode mode, int32_t rx, int32_t ry, int32_t *ux, int32_t *uy) {
    if (mode == BSI_MODE_TABLETOP) {
        *ux = ry;
        *uy = -rx;
    } else {
        *ux = -ry;
        *uy = rx;
    }
}

/* The user's right (calibrated, or the default before calibration) and up. */
static void axes(const bsi_engine *e, int32_t *rx, int32_t *ry, int32_t *ux, int32_t *uy) {
    if (e->cal.valid) {
        *rx = e->cal.right_x;
        *ry = e->cal.right_y;
    } else {
        *rx = e->cfg.mode == BSI_MODE_TABLETOP ? 1 : -1;
        *ry = 0;
    }
    up_from_right(e->cfg.mode, *rx, *ry, ux, uy);
}

static void recompute_right(bsi_engine *e) {
    int32_t lx = e->cal.x[0] + e->cal.x[1] + e->cal.x[2], ly = e->cal.y[0] + e->cal.y[1] + e->cal.y[2];
    int32_t rx = e->cal.x[3] + e->cal.x[4] + e->cal.x[5], ry = e->cal.y[3] + e->cal.y[4] + e->cal.y[5];
    e->cal.right_x = (rx - lx) / 3;
    e->cal.right_y = (ry - ly) / 3;
}

/* Each touch to its nearest dot; if two would share one, the distinct assignment with the smallest
 * total squared distance (which is the nearest-dot one whenever that is already distinct). */
static void best_assign(const int64_t d[][6], size_t n, size_t i, uint8_t used, int64_t sum, int8_t *cur,
                        int64_t *best, int8_t *out) {
    size_t j, k;
    if (i == n) {
        if (*best < 0 || sum < *best) {
            *best = sum;
            for (k = 0; k < n; k++) {
                out[k] = cur[k];
            }
        }
        return;
    }
    for (j = 0; j < 6; j++) {
        if (used & (1u << j)) {
            continue;
        }
        if (*best >= 0 && sum + d[i][j] >= *best) {
            continue;
        }
        cur[i] = (int8_t)j;
        best_assign(d, n, i + 1, (uint8_t)(used | (1u << j)), sum + d[i][j], cur, best, out);
    }
}

static uint8_t map_touches(const bsi_engine *e, const int32_t *xs, const int32_t *ys, size_t n, int8_t *assign) {
    int64_t d[6][6], best = -1;
    int8_t cur[6];
    uint8_t mask = 0, dup = 0;
    size_t i, j;
    for (i = 0; i < n; i++) {
        size_t nearest = 0;
        for (j = 0; j < 6; j++) {
            int32_t dx = xs[i] - e->cal.x[j], dy = ys[i] - e->cal.y[j];
            d[i][j] = dot64(dx, dy, dx, dy);
            if (d[i][j] < d[i][nearest]) {
                nearest = j;
            }
        }
        assign[i] = (int8_t)nearest;
        if (mask & BSI_DOT(nearest + 1)) {
            dup = 1;
        }
        mask = (uint8_t)(mask | BSI_DOT(nearest + 1));
    }
    if (!dup) {
        return mask;
    }
    best_assign((const int64_t(*)[6])d, n, 0, 0, 0, cur, &best, assign);
    mask = 0;
    for (i = 0; i < n; i++) {
        mask = (uint8_t)(mask | BSI_DOT(assign[i] + 1));
    }
    return mask;
}

static int32_t step_toward(int32_t from, int32_t to, uint8_t shift) {
    int32_t d = to - from;
    return from + (d < 0 ? -((-d) >> shift) : d >> shift);
}

static void adapt(bsi_engine *e, const int32_t *xs, const int32_t *ys, size_t n, const int8_t *assign) {
    size_t i;
    if (!e->cfg.adapt_shift || !e->cal.valid) {
        return;
    }
    for (i = 0; i < n; i++) {
        int j = assign[i];
        e->cal.x[j] = step_toward(e->cal.x[j], xs[i], e->cfg.adapt_shift);
        e->cal.y[j] = step_toward(e->cal.y[j], ys[i], e->cfg.adapt_shift);
    }
    recompute_right(e);
}

/* ---------------------------------------------------------------- typing */

static void type_cell(bsi_engine *e, uint32_t t, uint8_t dots, uint8_t fingers, uint8_t flags) {
    bsi_event ev;
    bsi__event(&ev, BSI_EV_CELL, t);
    ev.dots = (uint8_t)(dots & BSI_FULL_CELL);
    ev.fingers = fingers;
    ev.flags = flags;
    bsi__emit(e, &ev);
    bsi__x_cell(e, t, ev.dots);
}

/* The held three-finger tap is not part of a pair after all: type it on its own. */
static void flush_held(bsi_engine *e, uint32_t t) {
    bsi_held *h = &e->held;
    if (!h->valid) {
        return;
    }
    h->valid = 0;
    if (h->calibrating) {
        e->calibrating = 0;
        emit_simple(e, BSI_EV_CALIBRATION_FAILED, t, 3, BSI_REASON_TIMEOUT);
    } else if (!e->cal.valid) {
        emit_simple(e, BSI_EV_NOT_CALIBRATED, t, 3, BSI_REASON_NONE);
    } else {
        int8_t assign[3];
        map_touches(e, h->px, h->py, 3, assign);
        adapt(e, h->px, h->py, 3, assign);
        type_cell(e, t, h->dots, 3, h->flags);
    }
}

static void expire(bsi_engine *e, uint32_t t) {
    e->now = t;
    if (e->held.valid && !e->held.successor && t - e->held.t_commit > e->cfg.pair_window_ms) {
        flush_held(e, t);
    }
}

/* ---------------------------------------------------------------- calibration */

typedef struct {
    int32_t x, y;
    int64_t key;
} ranked;

/* Orders a hand's three landings into its index, middle and ring fingers. */
static void order_hand(const int32_t *xs, const int32_t *ys, int left_hand, int32_t rx, int32_t ry, int32_t ux,
                       int32_t uy, ranked *out) {
    int64_t pr[3], pu[3], minr, maxr, minu, maxu;
    int row, i, j;
    for (i = 0; i < 3; i++) {
        pr[i] = dot64(xs[i], ys[i], rx, ry);
        pu[i] = dot64(xs[i], ys[i], ux, uy);
    }
    minr = maxr = pr[0];
    minu = maxu = pu[0];
    for (i = 1; i < 3; i++) {
        minr = pr[i] < minr ? pr[i] : minr;
        maxr = pr[i] > maxr ? pr[i] : maxr;
        minu = pu[i] < minu ? pu[i] : minu;
        maxu = pu[i] > maxu ? pu[i] : maxu;
    }
    row = (maxr - minr) > (maxu - minu);
    for (i = 0; i < 3; i++) {
        out[i].x = xs[i];
        out[i].y = ys[i];
        /* larger key = nearer the index finger */
        if (row) {
            out[i].key = left_hand ? pr[i] : -pr[i]; /* a row: the index finger is nearest the middle */
        } else {
            out[i].key = pu[i];                       /* two columns: the index finger is on top */
        }
    }
    for (i = 0; i < 3; i++) {
        for (j = i + 1; j < 3; j++) {
            if (out[j].key > out[i].key) {
                ranked tmp = out[i];
                out[i] = out[j];
                out[j] = tmp;
            }
        }
    }
}

/* a: the first tap (dots 4-5-6, the right hand); b: the second (dots 1-2-3, the left hand). */
static void calibrate(bsi_engine *e, uint32_t t, const bsi_held *a, const int32_t *bx, const int32_t *by) {
    int32_t bcx = (bx[0] + bx[1] + bx[2]) / 3, bcy = (by[0] + by[1] + by[2]) / 3;
    int32_t rx = a->cx - bcx, ry = a->cy - bcy, ux, uy;
    int64_t sep = (int64_t)e->cfg.min_hand_separation;
    ranked left[3], right[3];
    bsi_event ev;
    int i, was = e->cal.valid;
    e->calibrating = 0;
    if (dot64(rx, ry, rx, ry) < sep * sep) {
        emit_simple(e, BSI_EV_CALIBRATION_FAILED, t, 6, BSI_REASON_HANDS_TOO_CLOSE);
        return;
    }
    up_from_right(e->cfg.mode, rx, ry, &ux, &uy);
    order_hand(bx, by, 1, rx, ry, ux, uy, left);
    order_hand(a->px, a->py, 0, rx, ry, ux, uy, right);
    for (i = 0; i < 3; i++) {
        e->cal.x[i] = left[i].x;
        e->cal.y[i] = left[i].y;
        e->cal.x[3 + i] = right[i].x;
        e->cal.y[3 + i] = right[i].y;
    }
    e->cal.right_x = rx;
    e->cal.right_y = ry;
    e->cal.valid = 1;
    bsi__event(&ev, BSI_EV_CALIBRATED, t);
    ev.fingers = 6;
    ev.flags = was ? BSI_FLAG_RECALIBRATED : 0;
    bsi__emit(e, &ev);
}

void bsi_begin_calibration(bsi_engine *e) {
    e->held.valid = 0;
    e->calibrating = 1;
}

int bsi_get_calibration(const bsi_engine *e, bsi_calibration *out) {
    int i, s = e->cfg.y_up ? -1 : 1;
    *out = e->cal;
    for (i = 0; i < 6; i++) {
        out->y[i] = s * e->cal.y[i];
    }
    out->right_y = s * e->cal.right_y;
    return e->cal.valid;
}

int bsi_set_calibration(bsi_engine *e, const bsi_calibration *in) {
    int i, s = e->cfg.y_up ? -1 : 1;
    if (!in->valid || (in->right_x == 0 && in->right_y == 0)) {
        return 0;
    }
    e->cal = *in;
    for (i = 0; i < 6; i++) {
        e->cal.y[i] = s * in->y[i];
    }
    e->cal.right_y = s * in->right_y;
    e->cal.valid = 1;
    return 1;
}

/* ---------------------------------------------------------------- finished gestures */

static void swipe(bsi_engine *e, const bsi_group *g, uint32_t t) {
    int32_t rx, ry, ux, uy;
    int dir = -1;
    size_t i;
    axes(e, &rx, &ry, &ux, &uy);
    for (i = 0; i < g->n; i++) {
        int32_t dx = g->t[i].x - g->t[i].x0, dy = g->t[i].y - g->t[i].y0;
        int64_t pr = dot64(dx, dy, rx, ry), pu = dot64(dx, dy, ux, uy);
        int64_t ar = pr < 0 ? -pr : pr, au = pu < 0 ? -pu : pu;
        int d = ar >= au ? (pr > 0 ? BSI_DIR_RIGHT : BSI_DIR_LEFT) : (pu > 0 ? BSI_DIR_UP : BSI_DIR_DOWN);
        if (dir >= 0 && d != dir) {
            emit_simple(e, BSI_EV_IGNORED, t, g->n, BSI_REASON_DIRECTIONS_DIFFER);
            return;
        }
        dir = d;
    }
    if (g->n == 1 && dir == BSI_DIR_RIGHT) {
        bsi__x_space(e, t);
    } else if (g->n == 1 && dir == BSI_DIR_LEFT) {
        bsi__x_delete(e, t);
    } else if (g->n == 2 && dir == BSI_DIR_RIGHT) {
        bsi__x_new_line(e, t);
    } else if (g->n == 2 && dir == BSI_DIR_LEFT) {
        bsi__x_delete_word(e, t);
    } else if (g->n == 3 && dir == BSI_DIR_UP) {
        bsi__x_return(e, t);
    } else {
        bsi_event ev;
        bsi__event(&ev, BSI_EV_SWIPE, t);
        ev.direction = (uint8_t)dir;
        ev.fingers = g->n;
        ev.flags = g->flags;
        bsi__emit(e, &ev);
    }
}

static void hold(bsi_engine *e, const bsi_group *g, uint32_t t, uint8_t dots, int calibrating) {
    bsi_held *h = &e->held;
    int i;
    h->valid = 1;
    h->dots = dots;
    h->successor = 0;
    h->calibrating = (uint8_t)calibrating;
    h->t_commit = t;
    h->flags = g->flags;
    for (i = 0; i < 3; i++) {
        h->px[i] = g->t[i].x0;
        h->py[i] = g->t[i].y0;
    }
    h->cx = (h->px[0] + h->px[1] + h->px[2]) / 3;
    h->cy = (h->py[0] + h->py[1] + h->py[2]) / 3;
}

static void tap(bsi_engine *e, const bsi_group *g, uint32_t t) {
    int32_t xs[BSI_MAX_TOUCHES], ys[BSI_MAX_TOUCHES];
    int8_t assign[6];
    int clean3 = g->n == 3 && !(g->flags & (BSI_FLAG_CAPPED | BSI_FLAG_OVERLAPPED));
    uint8_t dots = 0;
    size_t i;
    for (i = 0; i < g->n; i++) {
        xs[i] = g->t[i].x0;
        ys[i] = g->t[i].y0;
    }
    if (g->n > 6) {
        flush_held(e, t);
        emit_simple(e, BSI_EV_IGNORED, t, g->n, BSI_REASON_TOO_MANY_FINGERS);
        return;
    }
    if (e->cal.valid) {
        dots = map_touches(e, xs, ys, g->n, assign);
    }
    if (e->held.valid && clean3) {
        bsi_held a = e->held;
        e->held.valid = 0;
        if (a.calibrating || !e->cal.valid) {
            calibrate(e, t, &a, xs, ys);
            return;
        }
        {
            int32_t rx = e->cal.right_x, ry = e->cal.right_y;
            int32_t cx = (xs[0] + xs[1] + xs[2]) / 3, cy = (ys[0] + ys[1] + ys[2]) / 3;
            /* the first tap on the user's right of the second by over half the hands' distance */
            if (2 * dot64(a.cx - cx, a.cy - cy, rx, ry) > dot64(rx, ry, rx, ry)) {
                calibrate(e, t, &a, xs, ys);
                return;
            }
        }
        if (a.dots == CELL_123 && dots == CELL_456) {
            type_cell(e, t, BSI_FULL_CELL, 6, BSI_FLAG_FULL_CELL);
            return;
        }
        e->held = a;
    }
    flush_held(e, t);
    if (e->calibrating) {
        if (clean3) {
            hold(e, g, t, 0, 1);
        } else {
            e->calibrating = 0;
            emit_simple(e, BSI_EV_CALIBRATION_FAILED, t, g->n, BSI_REASON_NOT_THREE);
        }
        return;
    }
    if (!e->cal.valid) {
        if (clean3) {
            hold(e, g, t, 0, 0);
        } else {
            emit_simple(e, BSI_EV_NOT_CALIBRATED, t, g->n, BSI_REASON_NONE);
        }
        return;
    }
    if (clean3 && (dots == CELL_123 || dots == CELL_456)) {
        hold(e, g, t, dots, 0);
        return;
    }
    adapt(e, xs, ys, g->n, assign);
    type_cell(e, t, dots, g->n, g->flags);
}

static void finish(bsi_engine *e, const bsi_group *g, uint32_t t) {
    int64_t min2 = (int64_t)e->cfg.swipe_min_distance * e->cfg.swipe_min_distance;
    size_t i, moved = 0;
    for (i = 0; i < g->n; i++) {
        int32_t dx = g->t[i].x - g->t[i].x0, dy = g->t[i].y - g->t[i].y0;
        if (dot64(dx, dy, dx, dy) >= min2) {
            moved++;
        }
    }
    if (moved == 0) {
        tap(e, g, t);
        return;
    }
    flush_held(e, t);
    if (moved == g->n) {
        swipe(e, g, t);
    } else {
        emit_simple(e, BSI_EV_IGNORED, t, g->n, BSI_REASON_MIXED_MOVEMENT);
    }
}

/* ---------------------------------------------------------------- touches */

static bsi_track *find_down(bsi_engine *e, uint32_t id) {
    size_t i, j;
    for (i = 0; i < e->ngroups; i++) {
        for (j = 0; j < e->g[i].n; j++) {
            if (e->g[i].t[j].down && e->g[i].t[j].id == id) {
                return &e->g[i].t[j];
            }
        }
    }
    return NULL;
}

static int group_down(const bsi_group *g) {
    size_t j;
    for (j = 0; j < g->n; j++) {
        if (g->t[j].down) {
            return 1;
        }
    }
    return 0;
}

static size_t active(const bsi_engine *e) {
    size_t i, j, n = 0;
    for (i = 0; i < e->ngroups; i++) {
        for (j = 0; j < e->g[i].n; j++) {
            n += e->g[i].t[j].down;
        }
    }
    return n;
}

static int find_ignored(const bsi_engine *e, uint32_t id) {
    size_t i;
    for (i = 0; i < e->nignored; i++) {
        if (e->ignored[i] == id) {
            return (int)i;
        }
    }
    return -1;
}

static void drop_ignored(bsi_engine *e, int i) {
    e->ignored[i] = e->ignored[--e->nignored];
}

/* A touch the core will not follow: remembered so its later moves and lift are ignored too, and the
 * gestures in progress are marked as possibly short of a dot. */
static void ignore(bsi_engine *e, uint32_t id) {
    size_t i;
    if (e->nignored < BSI_MAX_TOUCHES) {
        e->ignored[e->nignored++] = id;
    }
    for (i = 0; i < e->ngroups; i++) {
        if (group_down(&e->g[i])) {
            e->g[i].flags |= BSI_FLAG_CAPPED;
        }
    }
}

static void commit_ready(bsi_engine *e, uint32_t t) {
    while (e->ngroups && !group_down(&e->g[0])) {
        bsi_group g = e->g[0];
        size_t i;
        for (i = 1; i < e->ngroups; i++) {
            e->g[i - 1] = e->g[i];
        }
        e->ngroups--;
        finish(e, &g, t);
    }
}

static void down(bsi_engine *e, uint32_t t, uint32_t id, int32_t x, int32_t y) {
    bsi_group *g = e->ngroups ? &e->g[e->ngroups - 1] : NULL;
    bsi_track *tr = find_down(e, id);
    size_t i;
    if (tr) {
        tr->x = x;
        tr->y = y;
        return;
    }
    if (find_ignored(e, id) >= 0) {
        return;
    }
    if (active(e) >= e->cfg.max_touches) {
        ignore(e, id);
        return;
    }
    if (!g || t - g->t_start > e->cfg.chord_window_ms || g->n >= BSI_MAX_TOUCHES) {
        int overlap = 0;
        if (e->ngroups == BSI_MAX_GROUPS) {
            ignore(e, id);
            return;
        }
        for (i = 0; i < e->ngroups; i++) {
            if (group_down(&e->g[i])) {
                e->g[i].flags |= BSI_FLAG_OVERLAPPED;
                overlap = 1;
            }
        }
        g = &e->g[e->ngroups++];
        g->t_start = t;
        g->t_end = t;
        g->n = 0;
        g->flags = overlap ? BSI_FLAG_OVERLAPPED : 0;
        if (e->held.valid) {
            e->held.successor = 1; /* it started inside the pair window, or expire() typed the held tap */
        }
    }
    tr = &g->t[g->n++];
    tr->id = id;
    tr->x0 = tr->x = x;
    tr->y0 = tr->y = y;
    tr->t0 = t;
    tr->down = 1;
}

static void up(bsi_engine *e, uint32_t t, uint32_t id, int32_t x, int32_t y) {
    bsi_track *tr = find_down(e, id);
    int k;
    (void)t;
    if (!tr) {
        if ((k = find_ignored(e, id)) >= 0) {
            drop_ignored(e, k);
        }
        return;
    }
    tr->x = x;
    tr->y = y;
    tr->down = 0;
}

void bsi_touch_down(bsi_engine *e, uint32_t t, uint32_t id, int32_t x, int32_t y) {
    expire(e, t);
    down(e, t, id, x, e->cfg.y_up ? -y : y);
}

void bsi_touch_move(bsi_engine *e, uint32_t t, uint32_t id, int32_t x, int32_t y) {
    bsi_track *tr;
    expire(e, t);
    tr = find_down(e, id);
    if (tr) {
        tr->x = x;
        tr->y = e->cfg.y_up ? -y : y;
    }
}

void bsi_touch_up(bsi_engine *e, uint32_t t, uint32_t id, int32_t x, int32_t y) {
    expire(e, t);
    up(e, t, id, x, e->cfg.y_up ? -y : y);
    commit_ready(e, t);
}

void bsi_touch_cancel_all(bsi_engine *e, uint32_t t) {
    e->now = t;
    e->ngroups = 0;
    e->nignored = 0;
    if (e->held.valid) {
        e->held.successor = 0; /* its successor is gone; the window decides again */
    }
}

void bsi_feed_frame(bsi_engine *e, uint32_t t, const bsi_touch *touches, size_t n) {
    size_t i, j, k;
    expire(e, t);
    /* lifts first, so a finger that lifted and one that landed in the same frame fit the limit */
    for (i = 0; i < e->ngroups; i++) {
        for (j = 0; j < e->g[i].n; j++) {
            bsi_track *tr = &e->g[i].t[j];
            int present = 0;
            if (!tr->down) {
                continue;
            }
            for (k = 0; k < n; k++) {
                present |= touches[k].id == tr->id;
            }
            if (!present) {
                tr->down = 0;
            }
        }
    }
    for (i = 0; i < e->nignored;) {
        int present = 0;
        for (k = 0; k < n; k++) {
            present |= touches[k].id == e->ignored[i];
        }
        if (present) {
            i++;
        } else {
            drop_ignored(e, (int)i);
        }
    }
    for (k = 0; k < n; k++) {
        down(e, t, touches[k].id, touches[k].x, e->cfg.y_up ? -touches[k].y : touches[k].y);
    }
    commit_ready(e, t);
}

void bsi_tick(bsi_engine *e, uint32_t t) { expire(e, t); }

int bsi_next_deadline(const bsi_engine *e, uint32_t *t) {
    if (e->held.valid && !e->held.successor) {
        *t = e->held.t_commit + e->cfg.pair_window_ms + 1;
        return 1;
    }
    return 0;
}

/* ---------------------------------------------------------------- typing without touches */

void bsi_type_cell(bsi_engine *e, uint32_t t, uint8_t dots) {
    expire(e, t);
    flush_held(e, t);
    type_cell(e, t, dots, 0, 0);
}

void bsi_type_space(bsi_engine *e, uint32_t t) {
    expire(e, t);
    flush_held(e, t);
    bsi__x_space(e, t);
}

void bsi_type_new_line(bsi_engine *e, uint32_t t) {
    expire(e, t);
    flush_held(e, t);
    bsi__x_new_line(e, t);
}

void bsi_type_return(bsi_engine *e, uint32_t t) {
    expire(e, t);
    flush_held(e, t);
    bsi__x_return(e, t);
}

void bsi_type_delete(bsi_engine *e, uint32_t t) {
    expire(e, t);
    flush_held(e, t);
    bsi__x_delete(e, t);
}

void bsi_type_delete_word(bsi_engine *e, uint32_t t) {
    expire(e, t);
    flush_held(e, t);
    bsi__x_delete_word(e, t);
}

int bsi_untype_last(bsi_engine *e) {
    return bsi__x_untype(e);
}

/* ---------------------------------------------------------------- helpers */

size_t bsi_dots_string(uint8_t dots, char *buf, size_t size) {
    size_t n = 0;
    int i;
    char tmp[8];
    for (i = 1; i <= 6; i++) {
        if (dots & BSI_DOT(i)) {
            tmp[n++] = (char)('0' + i);
        }
    }
    if (n == 0) {
        tmp[n++] = '0';
    }
    if (size == 0) {
        return n;
    }
    for (i = 0; (size_t)i < n && (size_t)i + 1 < size; i++) {
        buf[i] = tmp[i];
    }
    buf[i] = '\0';
    return n;
}
