/* VOT2G: host test of the piezo earcons (VOT2G_PIEZO_EARCONS=1; src/VoiceOverTouch/VOT2GPiezo.{h,m}).
 * Run by scripts/m5/test_piezo.sh on the Mac (or any host with CoreFoundation); no device needed.
 *
 * Part 1 drives the decisions in VOT2GPiezo.h with recorded stand-ins for the IOKit calls: the real
 * dictionary (scripts/earcons/VoiceOverBuzzToneSequences.plist), the lookup by sound name, the
 * combined entries split into requests, the lead-in rule by route, and the stop before every new
 * request. Part 2 includes vot's own VOT2GPiezo.m, with IOKit replaced by recording functions, and
 * runs it with its real worker thread: what reaches IORegistryEntrySetCFProperties, in what order and
 * when, and that vot's calls return at once while the buzzer call is slow.
 *
 *   test_piezo                  parts 1 and 2
 *   test_piezo nobuzzer         part 2 without a "buzzer" service: nothing is ever sent
 *   test_piezo refused          part 2 with every call refused (kIOReturnNotPrivileged): it stops trying */
#import <Foundation/Foundation.h>
#include <mach/mach.h>
#include <pthread.h>
#include <stdio.h>
#include <sys/time.h>
#include <unistd.h>

#ifndef VOT2G_PIEZO_TEST_DICTIONARY
#error "build with -DVOT2G_PIEZO_TEST_DICTIONARY=\"<path to VoiceOverBuzzToneSequences.plist>\""
#endif

/* ---- stand-ins for what vot's VOTInternal.h provides ---- */
#define VOT_HIDDEN __attribute__((visibility("hidden")))
static BOOL VOT2GDebugEnabled(void) { return NO; }
static void VOT2GDebugLog(NSString *format, ...) { (void)format; }

/* ---- recorded IOKit ---- */
#define MAXCALLS 64
typedef struct { int stop; int len; int seq[256]; int repeat; double t_ms; } Call;
static pthread_mutex_t gRec = PTHREAD_MUTEX_INITIALIZER;
static Call gCalls[MAXCALLS];
static int gNCalls;
static int gHaveBuzzer = 1;
static kern_return_t gReturn = 0;
static int gSlowMs = 0;          /* each IOKit property call takes this long */
static char gMatchedName[64];
static double gT0;

static double nowMs(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec * 1000.0 + tv.tv_usec / 1000.0;
}

const mach_port_t kIOMasterPortDefault = 0;
CFMutableDictionaryRef IOServiceNameMatching(const char *name) {
    snprintf(gMatchedName, sizeof(gMatchedName), "%s", name);
    return CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
}
mach_port_t IOServiceGetMatchingService(mach_port_t masterPort, CFDictionaryRef matching) {
    (void)masterPort;
    CFRelease(matching);   /* the real one consumes a reference */
    return gHaveBuzzer ? 0x1234 : 0;
}
kern_return_t IORegistryEntrySetCFProperties(mach_port_t entry, CFTypeRef props) {
    Call c;
    memset(&c, 0, sizeof(c));
    if (entry != 0x1234) {
        return 1;
    }
    if (gSlowMs) {
        usleep((useconds_t)gSlowMs * 1000);
    }
    c.t_ms = nowMs() - gT0;
    if (CFGetTypeID(props) == CFNumberGetTypeID()) {
        SInt32 v = -1;
        CFNumberGetValue((CFNumberRef)props, kCFNumberSInt32Type, &v);
        c.stop = (v == 0) ? 1 : -1;
    } else if (CFGetTypeID(props) == CFDictionaryGetTypeID()) {
        CFArrayRef a = (CFArrayRef)CFDictionaryGetValue((CFDictionaryRef)props, CFSTR("hertz_millisecs"));
        CFTypeRef r = CFDictionaryGetValue((CFDictionaryRef)props, CFSTR("repeat"));
        CFIndex i;
        c.len = a ? (int)CFArrayGetCount(a) : -1;
        for (i = 0; a && i < c.len && i < 256; i++) {
            SInt32 v;
            CFNumberGetValue((CFNumberRef)CFArrayGetValueAtIndex(a, i), kCFNumberSInt32Type, &v);
            c.seq[i] = (int)v;
        }
        c.repeat = (r == kCFBooleanFalse) ? 0 : (r == kCFBooleanTrue ? 1 : -1);
    }
    pthread_mutex_lock(&gRec);
    if (gNCalls < MAXCALLS) {
        gCalls[gNCalls++] = c;
    }
    pthread_mutex_unlock(&gRec);
    return gReturn;
}

/* vot's own file, as built into vot (its VOTInternal.h include is the only part left out). */
#define VOT2G_PIEZO_HOST_TEST 1
#include "../VoiceOverTouch/VOT2GPiezo.m"

/* ---- checks ---- */
static int gFails, gPasses;
#define CHECK(cond, ...) do { if (cond) { gPasses++; printf("PASS "); } else { gFails++; printf("FAIL "); } \
                              printf(__VA_ARGS__); printf("\n"); } while (0)

static int seqEq(const int *a, int na, const int *b, int nb) {
    return na == nb && memcmp(a, b, sizeof(int) * (size_t)na) == 0;
}

/* ================================================================ part 1: VOT2GPiezo.h */

typedef struct { char op; int len; int seq[256]; int ms; } Op;
typedef struct {
    Op ops[64];
    int n;
    VOT2GPiezoPlayer *p;
    int injectAtWait;          /* at this wait_ms call (1-based) ... */
    const char *injectName;    /* ... vot plays this sound */
    int injectInterrupts;      /* whether the wait then ends early (only when the player says restart) */
    int waits;
} Rec;

static void rLock(void *c) { (void)c; }
static void rUnlock(void *c) { (void)c; }
static int rWait(void *c, VOT2GPiezoPlayer *p, int ms) {
    Rec *r = (Rec *)c;
    Op *o = &r->ops[r->n++];
    memset(o, 0, sizeof(*o));
    o->op = 'w';
    o->ms = ms;
    r->waits++;
    if (r->injectName && r->waits == r->injectAtWait) {
        vot2g_piezo_player_play(p, r->injectName);
    }
    return p->restart;
}
static void rSend(void *c, const int *seq, int len) {
    Rec *r = (Rec *)c;
    Op *o = &r->ops[r->n++];
    memset(o, 0, sizeof(*o));
    o->op = 's';
    o->len = len;
    memcpy(o->seq, seq, sizeof(int) * (size_t)len);
}
static void rStop(void *c) {
    Rec *r = (Rec *)c;
    Op *o = &r->ops[r->n++];
    memset(o, 0, sizeof(*o));
    o->op = '0';
}

static void runPlayer(VOT2GPiezoPlayer *p, Rec *r) {
    VOT2GPiezoOps ops = { r, rLock, rUnlock, rWait, rSend, rStop };
    int guard = 0;
    r->p = p;
    while (p->active && guard++ < 20) {
        vot2g_piezo_player_step(p, &ops);
    }
}

static const char *opString(const Rec *r, char *buf, size_t n) {
    int i;
    buf[0] = '\0';
    for (i = 0; i < r->n; i++) {
        char one[32];
        if (r->ops[i].op == 's') snprintf(one, sizeof(one), "send(%d) ", r->ops[i].len);
        else if (r->ops[i].op == 'w') snprintf(one, sizeof(one), "wait(%d) ", r->ops[i].ms);
        else snprintf(one, sizeof(one), "stop ");
        strncat(buf, one, n - strlen(buf) - 1);
    }
    return buf;
}

static void part1(const VOT2GPiezoTable *t) {
    const VOT2GPiezoEntry *e, *eb, *wf, *ct, *ebwf, *ebwfct, *sel, *sc;
    char name[64], buf[1024];
    int i, all = 1, combined = 0;

    printf("--- part 1: the dictionary, the route rule and the player (VOT2GPiezo.h)\n");
    CHECK(t->count == 34, "dictionary: %d entries parsed from the plist (26 sounds + 8 combined)", t->count);
    for (i = 0; i < t->count; i++) {
        e = &t->entries[i];
        if (!(e->len[0] >= 4 && e->seq[0][0] == 0 && e->seq[0][1] == 40)) all = 0;
        if (e->nreq > 1) {
            int j;
            combined++;
            if (strchr(e->name, '+') == NULL || e->reset_gap_ms != 0) all = 0;
            for (j = 1; j < e->nreq; j++) if (e->seq[j][0] == 0 && e->seq[j][1] == 40) all = 0;
        } else if (strchr(e->name, '+') != NULL) {
            all = 0;
        }
    }
    CHECK(all, "dictionary: every entry opens with 0 Hz / 40 ms; later parts of a combined entry have no lead-in; reset gap 0");
    CHECK(combined == 8, "dictionary: %d combined entries split into separate requests", combined);

    eb = vot2g_piezo_lookup(t, "ElementBorder");
    wf = vot2g_piezo_lookup(t, "WrapForward");
    ct = vot2g_piezo_lookup(t, "ContainerTouch");
    ebwf = vot2g_piezo_lookup(t, "ElementBorder+WrapForward");
    ebwfct = vot2g_piezo_lookup(t, "ElementBorder+WrapForward+ContainerTouch");
    sel = vot2g_piezo_lookup(t, "Select");
    sc = vot2g_piezo_lookup(t, "ScreenChange");
    CHECK(eb && wf && ct && ebwf && ebwfct && sel && sc, "lookup: ElementBorder, WrapForward, ContainerTouch, Select, ScreenChange and the combined entries found");
    CHECK(vot2g_piezo_lookup(t, "NoSuchSound") == NULL && vot2g_piezo_lookup(t, "") == NULL && vot2g_piezo_lookup(t, NULL) == NULL,
          "lookup: unknown, empty and missing names find nothing");
    CHECK(ebwf && ebwf->nreq == 2 && seqEq(ebwf->seq[0], ebwf->len[0], eb->seq[0], eb->len[0])
          && seqEq(ebwf->seq[1], ebwf->len[1], wf->seq[0] + 2, wf->len[0] - 2),
          "combined: ElementBorder+WrapForward = [ElementBorder with lead-in] then [WrapForward without its lead-in]");
    CHECK(ebwfct && ebwfct->nreq == 3, "combined: ElementBorder+WrapForward+ContainerTouch has 3 requests");

    CHECK(vot2g_piezo_name_from_path("Sounds/ScreenChange.aiff", name, sizeof(name)) && strcmp(name, "ScreenChange") == 0,
          "name: Sounds/ScreenChange.aiff -> ScreenChange");
    CHECK(vot2g_piezo_name_from_path("Sounds/WrapBack-Louder.aiff", name, sizeof(name)) && strcmp(name, "WrapBack-Louder") == 0,
          "name: Sounds/WrapBack-Louder.aiff -> WrapBack-Louder");
    CHECK(!vot2g_piezo_name_from_path("Sounds/.aiff", name, sizeof(name)) && !vot2g_piezo_name_from_path(NULL, name, sizeof(name)),
          "name: no name, no path -> nothing");

    {
        const char *present[] = { "LineOut", "Headphone", "Headset", "HeadsetBT", "HeadphonesBT", "USB", "TTY" };
        const char *none[] = { "Speaker", "Receiver", "" };
        int ok = 1;
        for (i = 0; i < 7; i++) ok &= vot2g_piezo_route_has_output(present[i]) == 1;
        for (i = 0; i < 3; i++) ok &= vot2g_piezo_route_has_output(none[i]) == 0;
        ok &= vot2g_piezo_route_has_output(NULL) == 0;
        CHECK(ok, "route: LineOut, Headphone, Headset, HeadsetBT, HeadphonesBT, USB, TTY = output; Speaker, Receiver, empty, none = no output");
    }

    /* One sound with an output present: stop, then the entry as it is (lead-in kept), then its length. */
    {
        VOT2GPiezoPlayer p; Rec r;
        memset(&p, 0, sizeof(p)); memset(&r, 0, sizeof(r));
        p.table = t; p.output_present = 1;
        CHECK(vot2g_piezo_player_play(&p, "Select") == VOT2G_PIEZO_STARTED, "player: Select starts");
        runPlayer(&p, &r);
        CHECK(r.n == 3 && r.ops[0].op == '0' && r.ops[1].op == 's' && seqEq(r.ops[1].seq, r.ops[1].len, sel->seq[0], sel->len[0])
              && r.ops[2].op == 'w' && r.ops[2].ms == vot2g_piezo_duration_ms(sel->seq[0], sel->len[0]),
              "output present: Select = stop, send(the entry with 0,40), wait its %d ms [%s]",
              vot2g_piezo_duration_ms(sel->seq[0], sel->len[0]), opString(&r, buf, sizeof(buf)));
    }
    /* No output: the leading 0 Hz / 40 ms is dropped, nothing else. */
    {
        VOT2GPiezoPlayer p; Rec r;
        memset(&p, 0, sizeof(p)); memset(&r, 0, sizeof(r));
        p.table = t; p.output_present = 0;
        vot2g_piezo_player_play(&p, "ScreenChange");
        runPlayer(&p, &r);
        CHECK(r.n == 3 && r.ops[1].op == 's' && seqEq(r.ops[1].seq, r.ops[1].len, sc->seq[0] + 2, sc->len[0] - 2)
              && r.ops[1].seq[0] == 0 && r.ops[1].seq[1] == 58,
              "no output: ScreenChange sent without the 0,40 lead-in, its own 58 ms rest kept [%s]", opString(&r, buf, sizeof(buf)));
    }
    /* RotorLeft: as the dictionary has it (no special case). */
    {
        VOT2GPiezoPlayer p; Rec r; const VOT2GPiezoEntry *rl = vot2g_piezo_lookup(t, "RotorLeft");
        memset(&p, 0, sizeof(p)); memset(&r, 0, sizeof(r));
        p.table = t; p.output_present = 1;
        vot2g_piezo_player_play(&p, "RotorLeft");
        runPlayer(&p, &r);
        CHECK(rl && r.n == 3 && seqEq(r.ops[1].seq, r.ops[1].len, rl->seq[0], rl->len[0]), "rotor: RotorLeft sent exactly as in the dictionary");
    }
    /* Back to back (before the worker runs): ElementBorder then WrapForward -> the combined entry. */
    {
        VOT2GPiezoPlayer p; Rec r;
        memset(&p, 0, sizeof(p)); memset(&r, 0, sizeof(r));
        p.table = t; p.output_present = 1;
        vot2g_piezo_player_play(&p, "ElementBorder");
        CHECK(vot2g_piezo_player_play(&p, "WrapForward") == VOT2G_PIEZO_EXTENDED, "overlap: WrapForward right after ElementBorder extends it to ElementBorder+WrapForward");
        runPlayer(&p, &r);
        CHECK(r.n == 6 && r.ops[0].op == '0' && r.ops[1].op == 's' && seqEq(r.ops[1].seq, r.ops[1].len, ebwf->seq[0], ebwf->len[0])
              && r.ops[2].op == 'w' && r.ops[2].ms == 51 && r.ops[3].op == '0' && r.ops[4].op == 's'
              && seqEq(r.ops[4].seq, r.ops[4].len, ebwf->seq[1], ebwf->len[1]) && r.ops[5].op == 'w',
              "overlap: stop, ElementBorder (40+11 ms) to its end, stop (0), WrapForward as a new request [%s]", opString(&r, buf, sizeof(buf)));
    }
    /* While playing: ElementBorder, WrapForward arrives during ElementBorder, ContainerTouch during WrapForward. */
    {
        VOT2GPiezoPlayer p; Rec r;
        memset(&p, 0, sizeof(p)); memset(&r, 0, sizeof(r));
        p.table = t; p.output_present = 0;
        r.injectAtWait = 1; r.injectName = "WrapForward";
        vot2g_piezo_player_play(&p, "ElementBorder");
        {
            VOT2GPiezoOps ops = { &r, rLock, rUnlock, rWait, rSend, rStop };
            vot2g_piezo_player_step(&p, &ops);            /* sends ElementBorder; WrapForward arrives in its wait */
            r.injectAtWait = 2; r.injectName = "ContainerTouch";
            runPlayer(&p, &r);
        }
        CHECK(p.entry == ebwfct && r.n == 9 && r.ops[1].op == 's' && seqEq(r.ops[1].seq, r.ops[1].len, eb->seq[0] + 2, eb->len[0] - 2)
              && r.ops[3].op == '0' && seqEq(r.ops[4].seq, r.ops[4].len, ebwfct->seq[1], ebwfct->len[1])
              && r.ops[6].op == '0' && seqEq(r.ops[7].seq, r.ops[7].len, ebwfct->seq[2], ebwfct->len[2]),
              "overlap, three sounds, no output: ElementBorder (lead-in dropped), stop, WrapForward, stop, ContainerTouch [%s]",
              opString(&r, buf, sizeof(buf)));
    }
    /* A sound with no combined entry replaces the one playing: the wait ends, stop, then the new request. */
    {
        VOT2GPiezoPlayer p; Rec r;
        memset(&p, 0, sizeof(p)); memset(&r, 0, sizeof(r));
        p.table = t; p.output_present = 1;
        r.injectAtWait = 1; r.injectName = "ScreenChange";
        vot2g_piezo_player_play(&p, "Select");
        runPlayer(&p, &r);
        CHECK(r.n == 6 && r.ops[0].op == '0' && seqEq(r.ops[1].seq, r.ops[1].len, sel->seq[0], sel->len[0]) && r.ops[2].op == 'w'
              && r.ops[3].op == '0' && seqEq(r.ops[4].seq, r.ops[4].len, sc->seq[0], sc->len[0]),
              "replace: Select, then ScreenChange (no combined entry): the wait ends, stop (0), then ScreenChange with its lead-in [%s]",
              opString(&r, buf, sizeof(buf)));
    }
    /* After an earcon has finished, the next sound starts fresh (no combining across separate earcons). */
    {
        VOT2GPiezoPlayer p; Rec r;
        memset(&p, 0, sizeof(p)); memset(&r, 0, sizeof(r));
        p.table = t; p.output_present = 1;
        vot2g_piezo_player_play(&p, "ElementBorder");
        runPlayer(&p, &r);
        CHECK(!p.active && vot2g_piezo_player_play(&p, "WrapForward") == VOT2G_PIEZO_STARTED && p.entry == wf,
              "finished: WrapForward after ElementBorder has ended starts on its own (with its own lead-in rule)");
    }
    /* Unknown sound: nothing changes, nothing is sent. */
    {
        VOT2GPiezoPlayer p;
        memset(&p, 0, sizeof(p));
        p.table = t;
        CHECK(vot2g_piezo_player_play(&p, "NotAnEarcon") == VOT2G_PIEZO_NONE && !p.active, "unknown sound: nothing to play");
    }
}

/* ================================================================ part 2: VOT2GPiezo.m, real thread */

static void resetCalls(void) {
    pthread_mutex_lock(&gRec);
    gNCalls = 0;
    pthread_mutex_unlock(&gRec);
    gT0 = nowMs();
}
static int nCalls(void) {
    int n;
    pthread_mutex_lock(&gRec);
    n = gNCalls;
    pthread_mutex_unlock(&gRec);
    return n;
}
static void settle(int ms) { usleep((useconds_t)ms * 1000); }

static void part2(const VOT2GPiezoTable *t, const char *mode) {
    const VOT2GPiezoEntry *sel = vot2g_piezo_lookup(t, "Select"), *sc = vot2g_piezo_lookup(t, "ScreenChange");
    const VOT2GPiezoEntry *ebwf = vot2g_piezo_lookup(t, "ElementBorder+WrapForward");
    int i;
    printf("--- part 2: vot's VOT2GPiezo.m with its worker thread, IOKit recorded (%s)\n", mode);
    if (strcmp(mode, "nobuzzer") == 0) gHaveBuzzer = 0;
    if (strcmp(mode, "refused") == 0) gReturn = (kern_return_t)0xe00002c1;

    VOT2GPiezoSetAudioRoute(CFSTR("Headphone"));
    for (i = 0; i < 200 && (gPiezoState == kPiezoUnstarted || gPiezoState == kPiezoStarting); i++) settle(5);
    CHECK(strcmp(gMatchedName, "buzzer") == 0, "service: looked up by IOServiceNameMatching(\"%s\")", gMatchedName);

    if (strcmp(mode, "nobuzzer") == 0) {
        resetCalls();
        VOT2GPiezoPlaySoundPath(CFSTR("Sounds/Select.aiff"));
        settle(150);
        CHECK(gPiezoState == kPiezoOff && nCalls() == 0, "no buzzer service: switched off, nothing sent (devices without the buzzer are unchanged)");
        return;
    }
    if (strcmp(mode, "refused") == 0) {
        resetCalls();
        VOT2GPiezoPlaySoundPath(CFSTR("Sounds/Select.aiff"));
        settle(150);
        i = nCalls();
        VOT2GPiezoPlaySoundPath(CFSTR("Sounds/ScreenChange.aiff"));
        settle(150);
        CHECK(gPiezoState == kPiezoOff && i == 1 && nCalls() == 1, "refused (kIOReturnNotPrivileged): one call tried, then off quietly (%d calls)", nCalls());
        return;
    }
    CHECK(gPiezoState == kPiezoReady, "ready: buzzer found and %d dictionary entries loaded", gPiezoTable.count);

    /* Output present: stop, then Select with its lead-in, repeat false. */
    resetCalls();
    VOT2GPiezoPlaySoundPath(CFSTR("Sounds/Select.aiff"));
    settle(300);
    CHECK(nCalls() == 2 && gCalls[0].stop == 1 && gCalls[1].stop == 0 && gCalls[1].repeat == 0
          && seqEq(gCalls[1].seq, gCalls[1].len, sel->seq[0], sel->len[0]),
          "headphones: stop (CFNumber 0), then {hertz_millisecs: Select with 0,40, repeat: false}");

    /* No output (Speaker, then no route): the lead-in dropped. */
    VOT2GPiezoSetAudioRoute(CFSTR("Speaker"));
    resetCalls();
    VOT2GPiezoPlaySoundPath(CFSTR("Sounds/Select.aiff"));
    settle(300);
    CHECK(nCalls() == 2 && seqEq(gCalls[1].seq, gCalls[1].len, sel->seq[0] + 2, sel->len[0] - 2), "Speaker route: Select without the 0,40 lead-in");
    VOT2GPiezoSetAudioRoute(NULL);
    resetCalls();
    VOT2GPiezoPlaySoundPath(CFSTR("Sounds/Select.aiff"));
    settle(300);
    CHECK(nCalls() == 2 && seqEq(gCalls[1].seq, gCalls[1].len, sel->seq[0] + 2, sel->len[0] - 2), "no route: Select without the 0,40 lead-in");
    VOT2GPiezoSetAudioRoute(CFSTR("LineOut"));

    /* Back to back: ElementBorder then WrapForward -> the combined entry, the second after the first ends. */
    resetCalls();
    VOT2GPiezoPlaySoundPath(CFSTR("Sounds/ElementBorder.aiff"));
    VOT2GPiezoPlaySoundPath(CFSTR("Sounds/WrapForward.aiff"));
    settle(350);
    CHECK(nCalls() == 4 && gCalls[0].stop == 1 && seqEq(gCalls[1].seq, gCalls[1].len, ebwf->seq[0], ebwf->len[0])
          && gCalls[2].stop == 1 && seqEq(gCalls[3].seq, gCalls[3].len, ebwf->seq[1], ebwf->len[1])
          && gCalls[2].t_ms - gCalls[1].t_ms >= 50.0,
          "ElementBorder then WrapForward: stop, ElementBorder, stop no sooner than its %d ms (%.1f ms measured on this host), WrapForward",
          vot2g_piezo_duration_ms(ebwf->seq[0], ebwf->len[0]), nCalls() >= 3 ? gCalls[2].t_ms - gCalls[1].t_ms : -1.0);

    /* Replace: Select, then ScreenChange 20 ms later: stop at once, then ScreenChange. */
    /* (Timed from the second call: a busy host can stretch any sleep or timed wait several times over;
     * the worker is woken by a signal here, not by a timer.) */
    resetCalls();
    VOT2GPiezoPlaySoundPath(CFSTR("Sounds/Select.aiff"));
    for (i = 0; i < 200 && nCalls() < 2; i++) settle(1);   /* Select has been sent */
    {
        double tPlay2 = nowMs() - gT0;
        VOT2GPiezoPlaySoundPath(CFSTR("Sounds/ScreenChange.aiff"));
        settle(400);
        CHECK(nCalls() == 4 && gCalls[1].len == sel->len[0] && gCalls[2].stop == 1 && gCalls[2].t_ms >= tPlay2
              && gCalls[2].t_ms - tPlay2 < 50.0 && seqEq(gCalls[3].seq, gCalls[3].len, sc->seq[0], sc->len[0]),
              "Select then ScreenChange: Select cut short, stop %.2f ms after the new call, then ScreenChange (Select would last %d ms)",
              nCalls() >= 3 ? gCalls[2].t_ms - tPlay2 : -1.0, vot2g_piezo_duration_ms(sel->seq[0], sel->len[0]));
    }

    /* Unknown sound: nothing. */
    resetCalls();
    VOT2GPiezoPlaySoundPath(CFSTR("Sounds/NotAnEarcon.aiff"));
    settle(100);
    CHECK(nCalls() == 0, "a sound the dictionary lacks: nothing sent");

    /* Never blocks: with each IOKit call taking 80 ms, vot's call still returns at once. */
    gSlowMs = 80;
    resetCalls();
    {
        double t0 = nowMs(), worst = 0;
        for (i = 0; i < 5; i++) {
            double a = nowMs();
            VOT2GPiezoPlaySoundPath(CFSTR("Sounds/Select.aiff"));
            if (nowMs() - a > worst) worst = nowMs() - a;
            VOT2GPiezoSetAudioRoute(CFSTR("Headphone"));
        }
        CHECK(worst < 5.0, "never blocks: with an 80 ms buzzer call, vot's call took at most %.2f ms (5 calls in %.1f ms)", worst, nowMs() - t0);
    }
    settle(600);
    gSlowMs = 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        VOT2GPiezoTable t;
        const char *mode = argc > 1 ? argv[1] : "all";
        if (!piezoLoadTable(&t)) {
            printf("FAIL could not load %s\n", VOT2G_PIEZO_TEST_DICTIONARY);
            return 1;
        }
        if (strcmp(mode, "all") == 0) {
            part1(&t);
            part2(&t, "buzzer present");
        } else {
            part2(&t, mode);
        }
        vot2g_piezo_table_free(&t);
        printf("test_piezo (%s): %d passed, %d failed\n", mode, gPasses, gFails);
        return gFails ? 1 : 0;
    }
}
