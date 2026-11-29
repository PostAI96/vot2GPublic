/* VOT2G Milestone 5 on-device test: the touch layer's server side, silently.
 *
 * Run on the iPhone 2G after UIKit.axbundle and SpringBoard.axbundle are installed and application
 * accessibility is on (scripts/m5_deploy.sh does both, then runs this as mobile and as root).
 * Nothing is spoken, nothing is tapped, no action is performed: the test only looks up Mach
 * services and asks SpringBoard's system-wide AX server (and the app under each probe point)
 * read-only questions, the way vot does when a finger lands on the screen:
 *   1. bootstrap look-ups: com.apple.iphone.axserver-systemwide (UIKit.axbundle started the
 *      system-wide server in SpringBoard), com.apple.iphone.axserver-<pid> for each --pids entry
 *      (the per-app servers), and com.apple.SpringBoard.VOT (SpringBoard.axbundle's VoiceOver
 *      connection, which vot registers with);
 *   2. the system-wide element: its pid, and attribute 1002 ("system sleeping"), which vot asks
 *      before its greeting (M4 saw -25204 here without the bundles);
 *   3. the application under the centre of the screen;
 *   4. hit tests at fixed points (status bar, the 4 x 4 icon grid, the dock, the lock-screen
 *      slider): label (2001), traits (2004) and frame (2003) of each element found;
 *   5. a walk through the first elements of the frontmost application (attribute 3000, then the
 *      parameterized next-elements attribute 2501), which is what a right flick does.
 *
 * The phone's screen state is not known (locked, home screen, or an app in front), so the
 * home-screen expectations are INFO unless --expect-home is given; --expect-lock does the same for
 * the lock screen. Prints PASS:/FAIL:/INFO: lines and ends with "test_m5 done: fails=N"; the exit
 * status is N.
 *
 * Usage: test_m5 [--sb-pid N] [--pids a,b,...] [--expect-home | --expect-lock] [--walk N]
 *                [--as-accessibility-group] */
#include "vo2g_objc.h"
#include "vo2g_system.h"
#include "AXRuntime.h"

extern int strcmp(const char *a, const char *b);
extern int fflush(void *stream);
extern long strtol(const char *str, char **endptr, int base);
extern int setegid(gid_t gid);
extern gid_t getegid(void);
extern uid_t geteuid(void);

/* The AX attribute numbers of iPhone OS 3.1.3 (src/UIAccessibility/UIAInternal.h). */
enum {
    kT5AttrSystemSleeping = 1002,
    kT5AttrLabel = 2001,
    kT5AttrFrame = 2003,
    kT5AttrTraits = 2004,
    kT5AttrValue = 2006,
    kT5AttrFirstElement = 3000,
    kT5ParamNextElements = 2501,
};

static int g_fails = 0;
static pid_t g_sbPid = 0;
static int g_expectHome = 0;
static int g_expectLock = 0;
static int g_walk = 12;

static void check(int ok, const char *name, NSString *detail) {
    printf("%s: %s", ok ? "PASS" : "FAIL", name);
    if (detail != nil) {
        printf(" (%s)", [detail UTF8String]);
    }
    printf("\n");
    fflush(NULL);
    if (!ok) {
        g_fails++;
    }
}

/* A check that is only hard when the caller says what the screen shows. */
static void soft_check(int hard, int ok, const char *name, NSString *detail) {
    if (hard) {
        check(ok, name, detail);
    } else {
        printf("INFO: %s %s", name, ok ? "yes" : "no");
        if (detail != nil) {
            printf(" (%s)", [detail UTF8String]);
        }
        printf("\n");
        fflush(NULL);
    }
}

static void info(NSString *text) {
    printf("INFO: %s\n", [text UTF8String]);
    fflush(NULL);
}

static NSString *string_from_ax(CFTypeRef value) {
    if (value == NULL) {
        return nil;
    }
    /* Labels arrive as CFString or as AXRuntime's AXAttributedString (an NSString subclass);
     * 3.1.3 has no NSAttributedString (M4 finding). */
    id obj = (id)value;
    if ([obj isKindOfClass:[NSString class]]) {
        return [NSString stringWithString:obj];
    }
    return [obj description];
}

typedef struct {
    AXError labelErr, traitsErr, frameErr;
    NSString *label;
    uint64_t traits;
    CGRect frame;
    pid_t pid;
} T5Element;

static T5Element describe(AXUIElementRef element) {
    T5Element e;
    memset(&e, 0, sizeof(e));
    CFTypeRef v = NULL;
    e.labelErr = AXUIElementCopyAttributeValue(element, kT5AttrLabel, &v);
    if (e.labelErr == kAXErrorSuccess && v != NULL) {
        e.label = string_from_ax(v);
        CFRelease(v);
    }
    v = NULL;
    e.traitsErr = AXUIElementCopyAttributeValue(element, kT5AttrTraits, &v);
    if (e.traitsErr == kAXErrorSuccess && v != NULL) {
        if (CFGetTypeID(v) == CFNumberGetTypeID()) {
            int64_t t = 0;
            CFNumberGetValue((CFNumberRef)v, kCFNumberSInt64Type, &t);
            e.traits = (uint64_t)t;
        }
        CFRelease(v);
    }
    v = NULL;
    e.frameErr = AXUIElementCopyAttributeValue(element, kT5AttrFrame, &v);
    if (e.frameErr == kAXErrorSuccess && v != NULL) {
        if (CFGetTypeID(v) == AXValueGetTypeID()) {
            AXValueGetValue((AXValueRef)v, kAXValueCGRectType, &e.frame);
        }
        CFRelease(v);
    }
    AXUIElementGetPid(element, &e.pid);
    return e;
}

static NSString *element_text(const T5Element *e) {
    return [NSString stringWithFormat:@"label=\"%@\" traits=0x%llx frame={{%.0f,%.0f},{%.0f,%.0f}} pid=%d errs=%d/%d/%d",
            e->label != nil ? e->label : @"", (unsigned long long)e->traits,
            e->frame.origin.x, e->frame.origin.y, e->frame.size.width, e->frame.size.height,
            (int)e->pid, (int)e->labelErr, (int)e->traitsErr, (int)e->frameErr];
}

/* ---- 1. Mach services ---- */

static int look_up(const char *name, mach_port_t *outPort) {
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t kr = bootstrap_look_up(bootstrap_port, name, &port);
    if (outPort != NULL) {
        *outPort = port;
    }
    return (int)kr;
}

static void test_services(const char *pidList) {
    int kr = look_up("com.apple.iphone.axserver-systemwide", NULL);
    check(kr == 0, "axserver_systemwide_registered", [NSString stringWithFormat:@"bootstrap_look_up kr=0x%x", kr]);
    kr = look_up("com.apple.SpringBoard.VOT", NULL);
    check(kr == 0, "springboard_vot_service_registered", [NSString stringWithFormat:@"bootstrap_look_up kr=0x%x", kr]);
    if (g_sbPid > 0) {
        char name[64];
        snprintf(name, sizeof(name), "com.apple.iphone.axserver-%d", (int)g_sbPid);
        kr = look_up(name, NULL);
        info([NSString stringWithFormat:@"%s: kr=0x%x (SpringBoard serves as the system-wide server; a per-pid name is not required)", name, kr]);
    }
    /* --pids a,b,c: the per-application servers, one look-up each. */
    const char *p = pidList;
    while (p != NULL && *p != '\0') {
        char *end = NULL;
        long pid = strtol(p, &end, 10);
        if (end == p) {
            break;
        }
        char name[64];
        snprintf(name, sizeof(name), "com.apple.iphone.axserver-%ld", pid);
        kr = look_up(name, NULL);
        check(kr == 0, "app_axserver_registered", [NSString stringWithFormat:@"%s kr=0x%x", name, kr]);
        p = (*end == ',') ? end + 1 : NULL;
    }
}

/* ---- 2./3. the system-wide element and the frontmost application ---- */

static AXUIElementRef test_system_wide(void) {
    AXUIElementRef systemWide = AXUIElementCreateSystemWide();
    check(systemWide != NULL, "system_wide_element_created", nil);
    if (systemWide == NULL) {
        return NULL;
    }
    /* Bound every query, so a hung server cannot keep the test (and its SSH call) waiting. */
    AXUIElementSetMessagingTimeout(systemWide, 1.0f);
    pid_t pid = 0;
    AXError err = AXUIElementGetPid(systemWide, &pid);
    if (g_sbPid > 0) {
        /* The system-wide element answers pid 0: SpringBoard's own server stands for it (seen on the
         * 2G on 2026-11-22). */
        check(err == kAXErrorSuccess && (pid == g_sbPid || pid == 0), "system_wide_pid_is_springboard",
              [NSString stringWithFormat:@"err=%d pid=%d springboard=%d", (int)err, (int)pid, (int)g_sbPid]);
    } else {
        info([NSString stringWithFormat:@"system-wide pid err=%d pid=%d", (int)err, (int)pid]);
    }
    CFTypeRef value = NULL;
    err = AXUIElementCopyAttributeValue(systemWide, kT5AttrSystemSleeping, &value);
    check(err == kAXErrorSuccess || err == kAXErrorNoValue, "system_wide_attribute_query",
          [NSString stringWithFormat:@"attribute 1002 err=%d value=%@", (int)err, value != NULL ? [(id)value description] : @"(none)"]);
    if (value != NULL) {
        CFRelease(value);
    }
    return systemWide;
}

static AXUIElementRef test_front_application(AXUIElementRef systemWide) {
    AXUIElementRef app = NULL;
    AXError err = AXUIElementCopyApplicationAtPosition(systemWide, 160.0f, 240.0f, &app);
    pid_t pid = 0;
    if (app != NULL) {
        AXUIElementSetMessagingTimeout(app, 1.0f);
        AXUIElementGetPid(app, &pid);
    }
    check(err == kAXErrorSuccess && app != NULL, "application_at_screen_centre",
          [NSString stringWithFormat:@"err=%d pid=%d%@", (int)err, (int)pid,
           (g_sbPid > 0 && pid == g_sbPid) ? @" (SpringBoard: home screen or lock screen in front)" : @""]);
    if (app != NULL) {
        T5Element e = describe(app);
        info([NSString stringWithFormat:@"application element: %@", element_text(&e)]);
    }
    return app;
}

/* ---- 4. hit tests at fixed points (320 x 480 portrait) ---- */

typedef struct { const char *name; float x, y; } T5Probe;

static void add_label(NSMutableArray *labels, NSString *label) {
    if ([label length] != 0 && ![labels containsObject:label]) {
        [labels addObject:label];
    }
}

static void test_hit_tests(AXUIElementRef systemWide, AXUIElementRef app) {
    static const T5Probe probes[] = {
        { "status bar centre", 160, 10 }, { "status bar left", 30, 10 }, { "status bar right", 290, 10 },
        { "icon r1c1", 46, 62 },  { "icon r1c2", 122, 62 },  { "icon r1c3", 198, 62 },  { "icon r1c4", 274, 62 },
        { "icon r2c1", 46, 150 }, { "icon r2c2", 122, 150 }, { "icon r2c3", 198, 150 }, { "icon r2c4", 274, 150 },
        { "icon r3c1", 46, 238 }, { "icon r3c2", 122, 238 }, { "icon r3c3", 198, 238 }, { "icon r3c4", 274, 238 },
        { "icon r4c1", 46, 326 }, { "icon r4c2", 122, 326 }, { "icon r4c3", 198, 326 }, { "icon r4c4", 274, 326 },
        { "dock 1", 46, 437 }, { "dock 2", 122, 437 }, { "dock 3", 198, 437 }, { "dock 4", 274, 437 },
        { "lock clock", 160, 80 }, { "lock slider", 160, 440 }, { "page dots", 160, 395 },
    };
    NSMutableArray *labels = [NSMutableArray array];
    int found = 0, launchIcons = 0, statusBar = 0, errors = 0;
    BOOL sawSlider = NO;
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    for (unsigned i = 0; i < sizeof(probes) / sizeof(probes[0]); i++) {
        if (CFAbsoluteTimeGetCurrent() - start > 25.0) {
            info([NSString stringWithFormat:@"hit tests stopped after 25 s at probe %u (the server is slow)", i]);
            break;
        }
        AXUIElementRef element = NULL;
        AXError err = AXUIElementCopyElementAtPosition(systemWide, probes[i].x, probes[i].y, &element);
        const char *via = "system-wide";
        if ((err != kAXErrorSuccess || element == NULL) && app != NULL) {
            err = AXUIElementCopyElementAtPosition(app, probes[i].x, probes[i].y, &element);
            via = "application";
        }
        if (err != kAXErrorSuccess || element == NULL) {
            errors++;
            info([NSString stringWithFormat:@"hit %-17s (%3.0f,%3.0f): no element, err=%d", probes[i].name,
                  probes[i].x, probes[i].y, (int)err]);
            continue;
        }
        found++;
        T5Element e = describe(element);
        info([NSString stringWithFormat:@"hit %-17s (%3.0f,%3.0f) via %s: %@", probes[i].name, probes[i].x, probes[i].y, via,
              element_text(&e)]);
        if ([e.label length] != 0) {
            add_label(labels, e.label);
        }
        if (e.traits & kAXLaunchIconTrait) {
            launchIcons++;
        }
        if (e.traits & kAXStatusBarElementTrait) {
            statusBar++;
        }
        if (probes[i].y > 420 && probes[i].x == 160 && [e.label length] != 0) {
            sawSlider = YES;
        }
        CFRelease(element);
    }
    check(found > 0, "hit_test_finds_elements", [NSString stringWithFormat:@"%d of %u probe points, %d without",
          found, (unsigned)(sizeof(probes) / sizeof(probes[0])), errors]);
    check([labels count] >= 2, "hit_test_distinct_labels", [NSString stringWithFormat:@"%u distinct non-empty labels",
          (unsigned)[labels count]]);
    soft_check(g_expectHome, launchIcons >= 8, "home_screen_launch_icons",
               [NSString stringWithFormat:@"%d elements with the launch-icon trait 0x%llx", launchIcons,
                (unsigned long long)kAXLaunchIconTrait]);
    soft_check(g_expectHome, statusBar >= 1, "status_bar_elements",
               [NSString stringWithFormat:@"%d elements with the status-bar trait 0x%llx", statusBar,
                (unsigned long long)kAXStatusBarElementTrait]);
    soft_check(g_expectLock, sawSlider, "lock_screen_slider_labelled", nil);
}

/* ---- 5. element walk (what a right flick does) ---- */

static void test_walk(AXUIElementRef app) {
    if (app == NULL) {
        check(0, "element_walk", @"no application element");
        return;
    }
    CFTypeRef first = NULL;
    AXError err = AXUIElementCopyAttributeValue(app, kT5AttrFirstElement, &first);
    if (err != kAXErrorSuccess || first == NULL || CFGetTypeID(first) != AXUIElementGetTypeID()) {
        check(0, "element_walk_first_element", [NSString stringWithFormat:@"attribute 3000 err=%d", (int)err]);
        if (first != NULL) {
            CFRelease(first);
        }
        return;
    }
    T5Element e = describe((AXUIElementRef)first);
    check(1, "element_walk_first_element", element_text(&e));
    CFNumberRef count = CFNumberCreate(NULL, kCFNumberIntType, &g_walk);
    CFTypeRef next = NULL;
    err = AXUIElementCopyParameterizedAttributeValue((AXUIElementRef)first, kT5ParamNextElements, count, &next);
    CFRelease(count);
    NSMutableArray *labels = [NSMutableArray array];
    if ([e.label length] != 0) {
        add_label(labels, e.label);
    }
    unsigned n = 0;
    if (err == kAXErrorSuccess && next != NULL && CFGetTypeID(next) == CFArrayGetTypeID()) {
        n = (unsigned)CFArrayGetCount((CFArrayRef)next);
        for (unsigned i = 0; i < n; i++) {
            AXUIElementRef element = (AXUIElementRef)CFArrayGetValueAtIndex((CFArrayRef)next, (CFIndex)i);
            T5Element ne = describe(element);
            info([NSString stringWithFormat:@"walk %2u: %@", i + 1, element_text(&ne)]);
            if ([ne.label length] != 0) {
                add_label(labels, ne.label);
            }
        }
    }
    check(err == kAXErrorSuccess && n > 0 && [labels count] >= 2, "element_walk_next_elements",
          [NSString stringWithFormat:@"parameterized 2501 err=%d, %u elements, %u distinct labels", (int)err, n,
           (unsigned)[labels count]]);
    if (next != NULL) {
        CFRelease(next);
    }
    CFRelease(first);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    const char *pidList = NULL;
    int asGroup = 0;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--sb-pid") == 0 && i + 1 < argc) {
            g_sbPid = (pid_t)strtol(argv[++i], NULL, 10);
        } else if (strcmp(argv[i], "--pids") == 0 && i + 1 < argc) {
            pidList = argv[++i];
        } else if (strcmp(argv[i], "--expect-home") == 0) {
            g_expectHome = 1;
        } else if (strcmp(argv[i], "--expect-lock") == 0) {
            g_expectLock = 1;
        } else if (strcmp(argv[i], "--walk") == 0 && i + 1 < argc) {
            g_walk = (int)strtol(argv[++i], NULL, 10);
        } else if (strcmp(argv[i], "--as-accessibility-group") == 0) {
            asGroup = 1;
        }
    }
    if (asGroup) {
        /* The AX server answers clients in the "accessibility" group even while its own API flag is
         * off (AXRuntime _isAXEnabled); root can switch its effective group to it. */
        struct group *gr = getgrnam("accessibility");
        if (gr != NULL) {
            setegid(gr->gr_gid);
        }
    }
    info([NSString stringWithFormat:@"test_m5 uid=%d egid=%d AXAPIEnabled=%d AXIsProcessTrusted=%d springboard=%d",
          (int)geteuid(), (int)getegid(), (int)AXAPIEnabled(), (int)AXIsProcessTrusted(), (int)g_sbPid]);

    test_services(pidList);
    AXUIElementRef systemWide = test_system_wide();
    AXUIElementRef app = NULL;
    if (systemWide != NULL) {
        app = test_front_application(systemWide);
        test_hit_tests(systemWide, app);
    }
    test_walk(app);
    if (app != NULL) {
        CFRelease(app);
    }
    if (systemWide != NULL) {
        CFRelease(systemWide);
    }
    printf("test_m5 done: fails=%d\n", g_fails);
    fflush(NULL);
    [pool release];
    return g_fails;
}
