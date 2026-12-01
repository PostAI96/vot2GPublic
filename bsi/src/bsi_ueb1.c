/* SPDX-License-Identifier: GPL-3.0-or-later
 * Braille Screen Input core: uncontracted English braille (UEB grade 1), one cell in, at most one
 * character out. Indicators and multi-cell symbols wait for their next cell. Every entry was checked
 * against liblouis' en-ueb-chardefs.uti (read for reference only; nothing of it is copied here).
 * Cells are written as dot numbers, cells separated by '-'. See docs/bsi-design.md, section 8. */
#include "bsi_internal.h"

enum { K_CHAR = 1, K_QUOTE_OR_QUESTION, K_IND };

typedef struct {
    const char *dots;
    uint8_t kind;
    uint32_t value; /* K_CHAR: the character; K_IND: the bsi_indicator */
} entry;

/* a to z */
static const char *const kLetters[26] = {
    "1", "12", "14", "145", "15", "124", "1245", "125", "24", "245", "13", "123", "134",
    "1345", "135", "1234", "12345", "1235", "234", "2345", "136", "1236", "2456", "1346", "13456", "1356",
};

static const entry kTable[] = {
    /* indicators */
    {"6", K_IND, BSI_IND_CAPITAL_LETTER},
    {"6-6", K_IND, BSI_IND_CAPITAL_WORD},
    {"6-6-6", K_IND, BSI_IND_CAPITAL_PASSAGE},
    {"6-3", K_IND, BSI_IND_CAPITAL_TERMINATOR},
    {"3456", K_IND, BSI_IND_NUMERIC},
    {"56", K_IND, BSI_IND_GRADE1_SYMBOL},
    {"56-56", K_IND, BSI_IND_GRADE1_WORD},
    {"56-56-56", K_IND, BSI_IND_GRADE1_PASSAGE},
    {"56-3", K_IND, BSI_IND_GRADE1_TERMINATOR},
    /* one cell */
    {"2", K_CHAR, ','},
    {"23", K_CHAR, ';'},
    {"25", K_CHAR, ':'},
    {"256", K_CHAR, '.'},
    {"235", K_CHAR, '!'},
    {"236", K_QUOTE_OR_QUESTION, '?'}, /* '"' at the start of a word */
    {"356", K_CHAR, '"'},
    {"3", K_CHAR, '\''},
    {"36", K_CHAR, '-'},
    /* two cells */
    {"6-36", K_CHAR, 0x2014},  /* dash; liblouis back-translates it as the em dash */
    {"6-2356", K_CHAR, '"'},
    {"6-236", K_CHAR, '\''},
    {"6-356", K_CHAR, '\''},
    {"5-126", K_CHAR, '('},
    {"5-345", K_CHAR, ')'},
    {"46-126", K_CHAR, '['},
    {"46-345", K_CHAR, ']'},
    {"456-126", K_CHAR, '{'},
    {"456-345", K_CHAR, '}'},
    {"456-34", K_CHAR, '/'},
    {"456-16", K_CHAR, '\\'},
    {"4-1", K_CHAR, '@'},
    {"4-12346", K_CHAR, '&'},
    {"456-1456", K_CHAR, '#'},
    {"5-35", K_CHAR, '*'},
    {"4-234", K_CHAR, '$'},
    {"46-356", K_CHAR, '%'},
    {"5-235", K_CHAR, '+'},
    {"5-36", K_CHAR, '-'},     /* minus sign; typed as the keyboard's hyphen-minus */
    {"5-2356", K_CHAR, '='},
    {"4-126", K_CHAR, '<'},
    {"4-345", K_CHAR, '>'},
    {"46-36", K_CHAR, '_'},
    {"456-1256", K_CHAR, '|'},
    {"4-26", K_CHAR, '^'},
    {"4-35", K_CHAR, '~'},
    {"5-236", K_CHAR, 0x00D7}, /* multiplication sign */
    {"5-34", K_CHAR, 0x00F7},  /* division sign */
};

#define TABLE_N (sizeof kTable / sizeof kTable[0])

static size_t parse(const char *s, uint8_t *out, size_t cap) {
    size_t n = 0;
    uint8_t cell = 0;
    for (;; s++) {
        if (*s >= '1' && *s <= '6') {
            cell = (uint8_t)(cell | BSI_DOT(*s - '0'));
        } else {
            if (n < cap) {
                out[n] = cell;
            }
            n++;
            cell = 0;
            if (*s == '\0') {
                break;
            }
        }
    }
    return n;
}

static uint8_t one_cell(const char *s) {
    uint8_t c[1];
    parse(s, c, 1);
    return c[0];
}

static int letter_index(uint8_t cell) {
    int i;
    for (i = 0; i < 26; i++) {
        if (one_cell(kLetters[i]) == cell) {
            return i;
        }
    }
    return -1;
}

/* In number mode: a to j are 1 to 9 and 0; the full stop and the comma stay in the number. */
static uint32_t numeric_char(uint8_t cell) {
    int i = letter_index(cell);
    if (i >= 0 && i < 10) {
        return i == 9 ? '0' : (uint32_t)('1' + i);
    }
    if (cell == one_cell("256")) {
        return '.';
    }
    if (cell == one_cell("2")) {
        return ',';
    }
    return 0;
}

/* exact: the entry that is exactly these cells (or NULL); *letter: their letter (or -1); returns
 * whether some longer entry starts with them. */
static int lookup(const uint8_t *cells, size_t n, const entry **exact, int *letter) {
    size_t i, k, len;
    uint8_t seq[BSI_MAX_PENDING + 1];
    int longer = 0;
    *exact = NULL;
    *letter = n == 1 ? letter_index(cells[0]) : -1;
    for (i = 0; i < TABLE_N; i++) {
        len = parse(kTable[i].dots, seq, sizeof seq);
        if (len < n || len > BSI_MAX_PENDING) {
            continue;
        }
        for (k = 0; k < n && seq[k] == cells[k]; k++) {
        }
        if (k < n) {
            continue;
        }
        if (len == n) {
            *exact = &kTable[i];
        } else {
            longer = 1;
        }
    }
    return longer;
}

static int word_start(uint32_t c) {
    return c == 0 || c == ' ' || c == '\n' || c == '(' || c == '[' || c == '{' || c == '"' || c == '\'' ||
           c == 0x2014;
}

static void state_default(bsi_xstate *s) {
    s->numeric = s->cap_next = s->cap_word = s->cap_passage = 0;
    s->last_char = 0;
}

void bsi__x_reset(bsi_translator *x) {
    state_default(&x->st);
    x->npend = 0;
    x->hist_head = x->hist_n = x->hist_truncated = 0;
}

static void push(bsi_translator *x, const bsi_xstate *before, uint8_t what, uint8_t nchars, uint8_t ind,
                 uint32_t cp, const uint8_t *cells, size_t ncells) {
    bsi_unit *u = &x->hist[x->hist_head];
    size_t i;
    u->before = *before;
    u->what = what;
    u->nchars = nchars;
    u->indicator = ind;
    u->codepoint = cp;
    u->ncells = (uint8_t)ncells;
    for (i = 0; i < ncells && i < BSI_MAX_PENDING; i++) {
        u->cells[i] = cells[i];
    }
    x->hist_head = (uint8_t)((x->hist_head + 1) % BSI_HISTORY_SIZE);
    if (x->hist_n < BSI_HISTORY_SIZE) {
        x->hist_n++;
    } else {
        x->hist_truncated = 1;
    }
}

static int pop(bsi_translator *x, bsi_unit *out) {
    if (x->hist_n == 0) {
        return 0;
    }
    x->hist_head = (uint8_t)((x->hist_head + BSI_HISTORY_SIZE - 1) % BSI_HISTORY_SIZE);
    x->hist_n--;
    *out = x->hist[x->hist_head];
    return 1;
}

static const bsi_unit *top(const bsi_translator *x) {
    return x->hist_n ? &x->hist[(x->hist_head + BSI_HISTORY_SIZE - 1) % BSI_HISTORY_SIZE] : NULL;
}

static void cells_into(bsi_event *ev, const uint8_t *cells, size_t n) {
    size_t i;
    ev->ncells = (uint8_t)(n > BSI_MAX_PENDING ? BSI_MAX_PENDING : n);
    for (i = 0; i < ev->ncells; i++) {
        ev->cells[i] = cells[i];
    }
}

static void type_char(bsi_engine *e, uint32_t t, uint32_t cp, const bsi_xstate *before, const uint8_t *cells,
                      size_t n) {
    bsi_event ev;
    e->x.st.last_char = cp;
    bsi__event(&ev, BSI_EV_CHAR, t);
    ev.codepoint = cp;
    cells_into(&ev, cells, n);
    bsi__emit(e, &ev);
    push(&e->x, before, BSI_DEL_CHAR, 1, BSI_IND_NONE, cp, cells, n);
}

/* Applies one complete unit made of these cells. */
static void apply(bsi_engine *e, uint32_t t, const entry *ent, int letter, const uint8_t *cells, size_t n) {
    bsi_xstate before = e->x.st, *st = &e->x.st;
    bsi_event ev;
    if (ent && ent->kind == K_IND) {
        uint8_t ind = (uint8_t)ent->value;
        if (ind != BSI_IND_NUMERIC) {
            st->numeric = 0;
        }
        switch (ind) {
        case BSI_IND_CAPITAL_LETTER: st->cap_next = 1; break;
        case BSI_IND_CAPITAL_WORD: st->cap_word = 1; st->cap_next = 0; break;
        case BSI_IND_CAPITAL_PASSAGE: st->cap_passage = 1; st->cap_next = 0; break;
        case BSI_IND_CAPITAL_TERMINATOR: st->cap_next = st->cap_word = st->cap_passage = 0; break;
        case BSI_IND_NUMERIC: st->numeric = 1; break;
        default: break; /* grade 1 indicators: end number mode only */
        }
        bsi__event(&ev, BSI_EV_INDICATOR, t);
        ev.indicator = ind;
        cells_into(&ev, cells, n);
        bsi__emit(e, &ev);
        push(&e->x, &before, BSI_DEL_INDICATOR, 0, ind, 0, cells, n);
        return;
    }
    st->numeric = 0;
    if (letter >= 0) {
        uint32_t cp = (uint32_t)('a' + letter);
        if (st->cap_next || st->cap_word || st->cap_passage) {
            cp = (uint32_t)('A' + letter);
        }
        st->cap_next = 0;
        type_char(e, t, cp, &before, cells, n);
        return;
    }
    {
        uint32_t cp = ent->value;
        if (ent->kind == K_QUOTE_OR_QUESTION && word_start(st->last_char)) {
            cp = '"';
        }
        st->cap_next = 0;
        if (cp != '\'') {
            st->cap_word = 0; /* a capitalised word ends at any non-letter but the apostrophe */
        }
        type_char(e, t, cp, &before, cells, n);
    }
}

static void unknown(bsi_engine *e, uint32_t t, const uint8_t *cells, size_t n) {
    bsi_event ev;
    bsi__event(&ev, BSI_EV_UNKNOWN, t);
    cells_into(&ev, cells, n);
    bsi__emit(e, &ev);
    push(&e->x, &e->x.st, BSI_DEL_UNKNOWN_CELL, 0, BSI_IND_NONE, 0, cells, n);
}

static void drop_front(bsi_translator *x, size_t k) {
    size_t i;
    for (i = k; i < x->npend; i++) {
        x->pend[i - k] = x->pend[i];
    }
    x->npend = (uint8_t)(x->npend - k);
}

/* Turns waiting cells into units. final: nothing more will come (a space, a return). */
static void resolve(bsi_engine *e, uint32_t t, int final) {
    bsi_translator *x = &e->x;
    while (x->npend) {
        const entry *ex;
        int letter, longer;
        size_t k;
        if (x->st.numeric) {
            uint32_t d = numeric_char(x->pend[0]);
            if (d) {
                bsi_xstate before = x->st;
                x->st.cap_next = 0;
                type_char(e, t, d, &before, x->pend, 1);
                drop_front(x, 1);
                continue;
            }
        }
        longer = lookup(x->pend, x->npend, &ex, &letter);
        if (longer && !final) {
            bsi_event ev;
            bsi__event(&ev, BSI_EV_PENDING, t);
            cells_into(&ev, x->pend, x->npend);
            bsi__emit(e, &ev);
            return;
        }
        if (ex || letter >= 0) {
            apply(e, t, ex, letter, x->pend, x->npend);
            drop_front(x, x->npend);
            continue;
        }
        for (k = (size_t)x->npend - 1; k >= 1; k--) {
            lookup(x->pend, k, &ex, &letter);
            if (ex || letter >= 0) {
                apply(e, t, ex, letter, x->pend, k);
                drop_front(x, k);
                break;
            }
        }
        if (k == 0) {
            unknown(e, t, x->pend, 1);
            drop_front(x, 1);
        }
    }
}

void bsi__x_cell(bsi_engine *e, uint32_t t, uint8_t dots) {
    bsi_translator *x = &e->x;
    if (x->npend == BSI_MAX_PENDING) {
        resolve(e, t, 1); /* cannot happen with this table; keeps the buffer safe */
    }
    x->pend[x->npend++] = (uint8_t)(dots & BSI_FULL_CELL);
    resolve(e, t, 0);
}

static void end_word(bsi_engine *e, uint32_t t, bsi_event_type type, uint32_t ch, uint8_t what) {
    bsi_xstate before;
    bsi_event ev;
    resolve(e, t, 1);
    before = e->x.st;
    e->x.st.numeric = e->x.st.cap_next = e->x.st.cap_word = 0;
    e->x.st.last_char = ch;
    bsi__event(&ev, type, t);
    bsi__emit(e, &ev);
    push(&e->x, &before, what, 1, BSI_IND_NONE, ch, NULL, 0);
}

void bsi__x_space(bsi_engine *e, uint32_t t) { end_word(e, t, BSI_EV_SPACE, ' ', BSI_DEL_SPACE); }
void bsi__x_new_line(bsi_engine *e, uint32_t t) { end_word(e, t, BSI_EV_NEW_LINE, '\n', BSI_DEL_NEW_LINE); }
/* Return is remembered as a line break, which is what the return key types in a text area; where it
 * is a field's action instead (Go, Search ...) or typed nothing, the adapter says so (bsi_reset_text,
 * bsi_untype_last). */
void bsi__x_return(bsi_engine *e, uint32_t t) { end_word(e, t, BSI_EV_RETURN, '\n', BSI_DEL_RETURN); }

static int is_break(const bsi_unit *p) {
    return p->what == BSI_DEL_SPACE || p->what == BSI_DEL_RETURN || p->what == BSI_DEL_NEW_LINE;
}

int bsi__x_untype(bsi_engine *e) {
    bsi_unit u;
    if (!pop(&e->x, &u)) {
        return 0;
    }
    e->x.st = u.before;
    return 1;
}

void bsi__x_delete(bsi_engine *e, uint32_t t) {
    bsi_translator *x = &e->x;
    bsi_event ev;
    bsi_unit u;
    bsi__event(&ev, BSI_EV_DELETE, t);
    if (x->npend) {
        x->npend--;
        ev.what = BSI_DEL_PENDING;
        cells_into(&ev, &x->pend[x->npend], 1);
    } else if (pop(x, &u)) {
        x->st = u.before;
        ev.count = u.nchars;
        ev.what = u.what;
        ev.codepoint = u.codepoint;
        ev.indicator = u.indicator;
        cells_into(&ev, u.cells, u.ncells);
    } else {
        state_default(&x->st); /* beyond what we know: one character, plain text assumed */
        ev.count = 1;
        ev.what = BSI_DEL_UNKNOWN;
    }
    bsi__emit(e, &ev);
}

void bsi__x_delete_word(bsi_engine *e, uint32_t t) {
    bsi_translator *x = &e->x;
    bsi_event ev;
    bsi_unit u;
    const bsi_unit *p;
    int count = 0, popped = 0, boundary = 0, had_pending = x->npend != 0;
    bsi__event(&ev, BSI_EV_DELETE_WORD, t);
    x->npend = 0;
    while ((p = top(x)) && is_break(p)) {
        pop(x, &u);
        x->st = u.before;
        count += u.nchars;
        popped = 1;
    }
    while ((p = top(x))) {
        if (is_break(p)) {
            boundary = 1;
            break;
        }
        pop(x, &u);
        x->st = u.before;
        count += u.nchars;
        popped = 1;
    }
    if (!popped && !had_pending) {
        state_default(&x->st); /* nothing remembered: plain text assumed */
    }
    ev.count = (int16_t)count;
    if (!boundary) {
        ev.flags |= BSI_FLAG_INCOMPLETE;
    }
    bsi__emit(e, &ev);
}
