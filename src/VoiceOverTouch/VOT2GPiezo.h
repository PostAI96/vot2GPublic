/* VOT2G: piezo earcons for the iPod touch 1st generation (iPod1,1, board N45), an optional add-on
 * (VOT2G_PIEZO_EARCONS=1; docs/piezo-earcons.md). Not in the 3GS vot: VOT2G's own code.
 *
 * Every VoiceOver sound vot plays through VOTOutputSoundComponent is also sent, by its name, to the
 * buzzer, as a sequence from VoiceOverTouch.app/VoiceOverBuzzToneSequences.plist
 * (scripts/earcons/make_earcons.py; docs/earcons.md). The buzzer is the IOService named "buzzer"
 * (AppleARMPWMDevice); CoreMedia's cmsmBuzz drives it with IORegistryEntrySetCFProperties and
 * {hertz_millisecs: [hz, ms, ...], repeat: false}, and stops it with the CFNumber 0
 * (docs/ipod1-piezo.md). The rules (Stephen, 2026-12-01):
 *   - an audio output present (LineOut, Headphone, Headset, USB, TTY, Bluetooth): the sequence as it
 *     is, with its leading 0 Hz / 40 ms rest (the buzzer stays in step with the line out or dock);
 *   - no audio output (no route, Speaker, Receiver): the leading 0 Hz step is dropped (0 ms);
 *   - a new earcon stops the old one first (stop 0, then the new request);
 *   - sounds vot plays together (the combined "<A>+<B>" entries): A to its end, stop 0, the entry's
 *     reset gap, then B as a new request; B carries no lead-in of its own.
 *
 * This header is the part with no IOKit and no threads, so the host test
 * (scripts/piezo/test_piezo.sh) compiles exactly this code: the dictionary as parsed from the plist,
 * the lookup by sound name, the route rule, and the player that decides what is sent and when. The
 * IOKit calls and the worker thread are in VOT2GPiezo.m. Every function is static: nothing here is
 * exported from vot, so its export trie stays the 3GS vot's. */
#ifndef VOT2G_PIEZO_H
#define VOT2G_PIEZO_H

#ifndef VOT_INTERNAL_H   /* in vot, VOTInternal.h has declared CoreFoundation and libc (src/include) */
#include <CoreFoundation/CoreFoundation.h>
#include <stdlib.h>
#include <string.h>
#endif

#define VOT2G_PIEZO_MAX_NAME     64
#define VOT2G_PIEZO_MAX_REQUESTS 4     /* the dictionary's longest combined entry has 3 */

/* One dictionary entry: a single sound (1 request) or a combined entry (2 or 3 requests). */
typedef struct {
    char name[VOT2G_PIEZO_MAX_NAME];
    int nreq;
    int reset_gap_ms;
    int len[VOT2G_PIEZO_MAX_REQUESTS];      /* number of ints (hz, ms pairs, so even) */
    int *seq[VOT2G_PIEZO_MAX_REQUESTS];
} VOT2GPiezoEntry;

typedef struct {
    int count;
    VOT2GPiezoEntry *entries;
} VOT2GPiezoTable;

/* ------------------------------------------------------------------ dictionary */

/* An array of CFNumbers, even count, every value >= 0, into malloc'd ints. 0 on anything else. */
static inline int vot2g_piezo_parse_seq(CFTypeRef array, int **out, int *outLen) {
    CFIndex n, i;
    int *v;
    if (array == NULL || CFGetTypeID(array) != CFArrayGetTypeID()) {
        return 0;
    }
    n = CFArrayGetCount((CFArrayRef)array);
    if (n <= 0 || (n & 1) != 0 || n > 4096) {
        return 0;
    }
    v = (int *)malloc(sizeof(int) * (size_t)n);
    if (v == NULL) {
        return 0;
    }
    for (i = 0; i < n; i++) {
        CFTypeRef num = CFArrayGetValueAtIndex((CFArrayRef)array, i);
        SInt32 x = -1;
        if (num == NULL || CFGetTypeID(num) != CFNumberGetTypeID()
            || !CFNumberGetValue((CFNumberRef)num, kCFNumberSInt32Type, &x) || x < 0) {
            free(v);
            return 0;
        }
        v[i] = (int)x;
    }
    *out = v;
    *outLen = (int)n;
    return 1;
}

static inline void vot2g_piezo_free_entry(VOT2GPiezoEntry *e) {
    int i;
    for (i = 0; i < e->nreq; i++) {
        free(e->seq[i]);
        e->seq[i] = NULL;
    }
    e->nreq = 0;
}

/* {hertz_millisecs: [...]} or {requests: [{hertz_millisecs: [...]}, ...], reset_gap_ms: n}. */
static inline int vot2g_piezo_parse_entry(CFStringRef key, CFTypeRef value, VOT2GPiezoEntry *e) {
    CFTypeRef seq, requests, gap;
    memset(e, 0, sizeof(*e));
    if (key == NULL || CFGetTypeID(key) != CFStringGetTypeID()
        || !CFStringGetCString(key, e->name, sizeof(e->name), kCFStringEncodingUTF8)
        || value == NULL || CFGetTypeID(value) != CFDictionaryGetTypeID()) {
        return 0;
    }
    seq = CFDictionaryGetValue((CFDictionaryRef)value, CFSTR("hertz_millisecs"));
    if (seq != NULL) {
        if (!vot2g_piezo_parse_seq(seq, &e->seq[0], &e->len[0])) {
            return 0;
        }
        e->nreq = 1;
        return 1;
    }
    requests = CFDictionaryGetValue((CFDictionaryRef)value, CFSTR("requests"));
    if (requests == NULL || CFGetTypeID(requests) != CFArrayGetTypeID()) {
        return 0;
    }
    {
        CFIndex n = CFArrayGetCount((CFArrayRef)requests), i;
        if (n < 1 || n > VOT2G_PIEZO_MAX_REQUESTS) {
            return 0;
        }
        for (i = 0; i < n; i++) {
            CFTypeRef r = CFArrayGetValueAtIndex((CFArrayRef)requests, i);
            if (r == NULL || CFGetTypeID(r) != CFDictionaryGetTypeID()
                || !vot2g_piezo_parse_seq(CFDictionaryGetValue((CFDictionaryRef)r, CFSTR("hertz_millisecs")),
                                          &e->seq[i], &e->len[i])) {
                vot2g_piezo_free_entry(e);
                return 0;
            }
            e->nreq = (int)i + 1;
        }
    }
    gap = CFDictionaryGetValue((CFDictionaryRef)value, CFSTR("reset_gap_ms"));
    if (gap != NULL && CFGetTypeID(gap) == CFNumberGetTypeID()) {
        SInt32 g = 0;
        if (CFNumberGetValue((CFNumberRef)gap, kCFNumberSInt32Type, &g) && g > 0 && g < 10000) {
            e->reset_gap_ms = (int)g;
        }
    }
    return 1;
}

/* The whole plist (a dictionary of entries) into t. Malformed entries are left out. Returns the
 * number of entries kept. */
static inline int vot2g_piezo_table_from_plist(CFTypeRef plist, VOT2GPiezoTable *t) {
    CFIndex n, i;
    const void **keys, **values;
    t->count = 0;
    t->entries = NULL;
    if (plist == NULL || CFGetTypeID(plist) != CFDictionaryGetTypeID()) {
        return 0;
    }
    n = CFDictionaryGetCount((CFDictionaryRef)plist);
    if (n <= 0) {
        return 0;
    }
    keys = (const void **)malloc(sizeof(void *) * (size_t)n * 2);
    t->entries = (VOT2GPiezoEntry *)malloc(sizeof(VOT2GPiezoEntry) * (size_t)n);
    if (keys == NULL || t->entries == NULL) {
        free(keys);
        free(t->entries);
        t->entries = NULL;
        return 0;
    }
    memset(t->entries, 0, sizeof(VOT2GPiezoEntry) * (size_t)n);
    values = keys + n;
    CFDictionaryGetKeysAndValues((CFDictionaryRef)plist, keys, values);
    for (i = 0; i < n; i++) {
        if (vot2g_piezo_parse_entry((CFStringRef)keys[i], (CFTypeRef)values[i], &t->entries[t->count])) {
            t->count++;
        }
    }
    free(keys);
    return t->count;
}

static inline void vot2g_piezo_table_free(VOT2GPiezoTable *t) {
    int i;
    for (i = 0; i < t->count; i++) {
        vot2g_piezo_free_entry(&t->entries[i]);
    }
    free(t->entries);
    t->entries = NULL;
    t->count = 0;
}

static inline const VOT2GPiezoEntry *vot2g_piezo_lookup(const VOT2GPiezoTable *t, const char *name) {
    int i;
    if (t == NULL || name == NULL || name[0] == '\0') {
        return NULL;
    }
    for (i = 0; i < t->count; i++) {
        if (strcmp(t->entries[i].name, name) == 0) {
            return &t->entries[i];
        }
    }
    return NULL;
}

/* The dictionary key of a VOT sound path: "Sounds/ScreenChange.aiff" -> "ScreenChange". */
static inline int vot2g_piezo_name_from_path(const char *path, char *out, size_t outSize) {
    const char *base, *dot;
    size_t n;
    if (path == NULL || outSize == 0) {
        return 0;
    }
    base = strrchr(path, '/');
    base = base ? base + 1 : path;
    dot = strrchr(base, '.');
    n = dot ? (size_t)(dot - base) : strlen(base);
    if (n == 0 || n >= outSize) {
        return 0;
    }
    memcpy(out, base, n);
    out[n] = '\0';
    return 1;
}

/* ------------------------------------------------------------------ route rule */

/* AVController_ActiveAudioRouteAttribute's value: an output is present for LineOut, Headphone,
 * Headset, USB, TTY and the Bluetooth routes; none for no route, an empty one, Speaker or Receiver.
 * A route name not seen in the firmware counts as present (the stock behaviour: lead-in kept). */
static inline int vot2g_piezo_route_has_output(const char *route) {
    if (route == NULL || route[0] == '\0') {
        return 0;
    }
    if (strcmp(route, "Speaker") == 0 || strcmp(route, "Receiver") == 0) {
        return 0;
    }
    return 1;
}

/* ------------------------------------------------------------------ player */

/* What the worker does, in order; the host test records these calls. lock/unlock guard the player
 * (vot's main thread calls vot2g_piezo_player_play under the same lock). wait_ms is called with the
 * lock held, waits up to ms milliseconds, and returns early (non-zero) when a new earcon replaced
 * the one playing (p->restart set). */
typedef struct VOT2GPiezoPlayer VOT2GPiezoPlayer;
typedef struct {
    void *ctx;
    void (*lock)(void *ctx);
    void (*unlock)(void *ctx);
    int (*wait_ms)(void *ctx, VOT2GPiezoPlayer *p, int ms);
    void (*send)(void *ctx, const int *seq, int len);   /* {hertz_millisecs: seq, repeat: false} */
    void (*stop)(void *ctx);                             /* the CFNumber 0 */
} VOT2GPiezoOps;

struct VOT2GPiezoPlayer {
    const VOT2GPiezoTable *table;
    int output_present;            /* from the route; read when an earcon starts */
    const VOT2GPiezoEntry *entry;  /* the entry playing (a combined one once extended) */
    int drop_leadin;               /* for this earcon's first request */
    int next;                      /* index of the next request to send */
    int active;                    /* an earcon is playing or about to */
    int restart;                   /* a new earcon replaced it: stop first, then its first request */
};

enum { VOT2G_PIEZO_NONE = 0, VOT2G_PIEZO_STARTED = 1, VOT2G_PIEZO_EXTENDED = 2 };

/* Request i of the playing entry, with the lead-in dropped when it is the first request and no
 * audio output was present when the earcon started. */
static inline void vot2g_piezo_request(const VOT2GPiezoPlayer *p, int i, const int **seq, int *len) {
    const int *s = p->entry->seq[i];
    int n = p->entry->len[i];
    if (i == 0 && p->drop_leadin && n >= 2 && s[0] == 0) {
        s += 2;
        n -= 2;
    }
    *seq = s;
    *len = n;
}

static inline int vot2g_piezo_duration_ms(const int *seq, int len) {
    int i, ms = 0;
    for (i = 1; i < len; i += 2) {
        ms += seq[i];
    }
    return ms;
}

static inline int vot2g_piezo_same_requests(const VOT2GPiezoEntry *a, const VOT2GPiezoEntry *b, int n) {
    int i;
    for (i = 0; i < n; i++) {
        if (a->len[i] != b->len[i] || memcmp(a->seq[i], b->seq[i], sizeof(int) * (size_t)a->len[i]) != 0) {
            return 0;
        }
    }
    return 1;
}

/* vot plays the sound `name` (call with the lock held, then wake the worker). While an earcon is still
 * playing and the dictionary has "<playing>+<name>" starting with the same requests, the earcon is
 * extended to that combined entry: what is playing finishes, the rest follows. Otherwise the new
 * earcon replaces the old one. A sound the dictionary lacks changes nothing. */
static inline int vot2g_piezo_player_play(VOT2GPiezoPlayer *p, const char *name) {
    const VOT2GPiezoEntry *e = vot2g_piezo_lookup(p->table, name);
    if (e == NULL) {
        return VOT2G_PIEZO_NONE;
    }
    if (p->active && p->entry != NULL) {   /* also before the worker has sent it (back-to-back sounds) */
        char chain[VOT2G_PIEZO_MAX_NAME];
        size_t a = strlen(p->entry->name), b = strlen(name);
        if (a + 1 + b < sizeof(chain)) {
            const VOT2GPiezoEntry *c;
            memcpy(chain, p->entry->name, a);
            chain[a] = '+';
            memcpy(chain + a + 1, name, b + 1);
            c = vot2g_piezo_lookup(p->table, chain);
            if (c != NULL && c->nreq > p->entry->nreq && vot2g_piezo_same_requests(c, p->entry, p->entry->nreq)) {
                p->entry = c;
                return VOT2G_PIEZO_EXTENDED;
            }
        }
    }
    p->entry = e;
    p->drop_leadin = !p->output_present;
    p->next = 0;
    p->active = 1;
    p->restart = 1;
    return VOT2G_PIEZO_STARTED;
}

/* One step of the worker (lock held, p->active set): stop what played before, wait the reset gap
 * between the parts of a combined entry, send the next request, and wait for it to finish. Returns
 * early when a new earcon replaces this one; the next step then starts with the stop. */
static inline void vot2g_piezo_player_step(VOT2GPiezoPlayer *p, const VOT2GPiezoOps *ops) {
    const int *seq;
    int len, idx, gap;
    if (p->restart) {
        p->restart = 0;
        p->next = 0;
        gap = 0;
    } else {
        gap = p->entry->reset_gap_ms;   /* next > 0: the next part of a combined entry */
    }
    idx = p->next;
    /* A new earcon stops the old one first; the parts of a combined entry are separated the same way. */
    ops->unlock(ops->ctx);
    ops->stop(ops->ctx);
    ops->lock(ops->ctx);
    if (p->restart) {
        return;
    }
    if (idx > 0 && gap > 0 && ops->wait_ms(ops->ctx, p, gap)) {
        return;
    }
    vot2g_piezo_request(p, idx, &seq, &len);
    p->next = idx + 1;
    if (len > 0) {
        ops->unlock(ops->ctx);
        ops->send(ops->ctx, seq, len);
        ops->lock(ops->ctx);
        if (p->restart) {
            return;
        }
        if (ops->wait_ms(ops->ctx, p, vot2g_piezo_duration_ms(seq, len))) {
            return;
        }
    }
    if (p->next >= p->entry->nreq) {
        p->active = 0;   /* finished; the driver stops by itself at the end of a sequence */
    }
}

#endif /* VOT2G_PIEZO_H */
