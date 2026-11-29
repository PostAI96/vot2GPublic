/* VOT2G Milestone 6 on-device test: the app and framework accessibility bundles, silently.
 *
 * Run on the iPhone 2G after scripts/m6_deploy.sh has installed the M6 bundles and application
 * accessibility is on (m6_deploy.sh --axserver runs it as mobile). Read-only: nothing is spoken,
 * tapped or performed.
 *   1. For every /Applications/<App>.app it reads CFBundleIdentifier and CFBundleExecutable, and the
 *      names the 3GS bundle /System/Library/AccessibilityBundles/<Executable>.axbundle would say at
 *      launch ("application.name", "app.name", "app.name.photos", "app.name.camera" in its
 *      English.lproj/Accessibility.strings).
 *   2. For each running application pid (--pids), the per-app AX server must be registered, and its
 *      application element's label (attribute 2001, what vot speaks when the app comes to the front)
 *      must be one of those names, not the CFBundleName or bundle id UIKit.axbundle falls back to
 *      (Stephen's M5 report: "MobilePhone", "MobileMusicPlayer", "com.apple.Preferences").
 *   3. The frontmost application's first elements (3000, then 2501), which exercises the M6 UIKit
 *      families (tables, pickers, web) in whatever app is in front.
 * Prints PASS:/FAIL:/INFO: lines and ends with "test_m6 done: fails=N"; the exit status is N.
 *
 * Usage: test_m6 --pids a,b,... [--walk N] */
#include "vo2g_objc.h"
#include "vo2g_system.h"
#include "AXRuntime.h"

extern int strcmp(const char *a, const char *b);
extern int fflush(void *stream);
extern long strtol(const char *str, char **endptr, int base);
extern int access(const char *path, int mode);

@interface NSString (VOT2GTestM6)
- (NSString *)lowercaseString;
@end
@interface NSArray (VOT2GTestM6)
- (NSString *)componentsJoinedByString:(NSString *)separator;
@end
@interface NSFileManager : NSObject
+ (NSFileManager *)defaultManager;
- (NSArray *)directoryContentsAtPath:(NSString *)path;
@end
@interface NSDictionary (VOT2GTestM6)
- (NSArray *)allKeys;
@end

static int g_fails = 0;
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

static void info(NSString *text) {
    printf("INFO: %s\n", [text UTF8String]);
    fflush(NULL);
}

static NSString *string_attr(AXUIElementRef element, uint32_t attribute, AXError *outErr) {
    CFTypeRef v = NULL;
    AXError err = AXUIElementCopyAttributeValue(element, attribute, &v);
    if (outErr != NULL) {
        *outErr = err;
    }
    if (err != kAXErrorSuccess || v == NULL) {
        return nil;
    }
    NSString *s = [(id)v isKindOfClass:[NSString class]] ? [NSString stringWithString:(id)v] : [(id)v description];
    CFRelease(v);
    return s;
}

/* bundle id -> { "executable": ..., "names": [...] } for every app with an installed axbundle. */
static NSMutableDictionary *expected_names(void) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    /* NSFileManager rather than readdir: struct dirent's layout differs between SDKs. */
    NSArray *apps = [[NSFileManager defaultManager] directoryContentsAtPath:@"/Applications"];
    for (NSString *name in apps) {
        if (![name hasSuffix:@".app"]) {
            continue;
        }
        NSString *appPath = [@"/Applications" stringByAppendingPathComponent:name];
        NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:[appPath stringByAppendingPathComponent:@"Info.plist"]];
        NSString *identifier = [plist objectForKey:@"CFBundleIdentifier"];
        NSString *executable = [plist objectForKey:@"CFBundleExecutable"];
        if (identifier == nil || executable == nil) {
            continue;
        }
        NSString *axPath = [NSString stringWithFormat:@"/System/Library/AccessibilityBundles/%@.axbundle", executable];
        NSString *axBinary = [axPath stringByAppendingPathComponent:executable];
        if (access([axBinary UTF8String], 0) != 0) {
            info([NSString stringWithFormat:@"%@ (%@): no %@.axbundle installed", identifier, executable, executable]);
            continue;
        }
        NSDictionary *strings = [NSDictionary dictionaryWithContentsOfFile:
                                 [axPath stringByAppendingPathComponent:@"English.lproj/Accessibility.strings"]];
        NSMutableArray *names = [NSMutableArray array];
        static NSString *const keys[] = { @"application.name", @"app.name", @"app.name.photos", @"app.name.camera" };
        for (unsigned i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
            NSString *value = [strings objectForKey:keys[i]];
            if (value != nil) {
                [names addObject:value];
            }
        }
        NSMutableDictionary *e = [NSMutableDictionary dictionary];
        [e setObject:executable forKey:@"executable"];
        [e setObject:names forKey:@"names"];
        [result setObject:e forKey:[identifier lowercaseString]];
    }
    return result;
}

static void test_app(pid_t pid, NSDictionary *expected) {
    char service[64];
    snprintf(service, sizeof(service), "com.apple.iphone.axserver-%d", (int)pid);
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t kr = bootstrap_look_up(bootstrap_port, service, &port);
    check(kr == 0, "app_axserver_registered", [NSString stringWithFormat:@"%s kr=0x%x", service, (int)kr]);
    if (kr != 0) {
        return;
    }
    AXUIElementRef app = _AXUIElementCreateInternal(pid, kAXApplicationUID);
    if (app == NULL) {
        check(0, "app_element", [NSString stringWithFormat:@"pid %d", (int)pid]);
        return;
    }
    AXUIElementSetMessagingTimeout(app, 1.0f);
    AXError idErr = 0, labelErr = 0;
    NSString *identifier = string_attr(app, 3003, &idErr);
    NSString *label = string_attr(app, 2001, &labelErr);
    NSDictionary *e = (identifier != nil) ? [expected objectForKey:[identifier lowercaseString]] : nil;
    NSString *detail = [NSString stringWithFormat:@"pid %d %@: label \"%@\" (errs %d/%d)", (int)pid,
                        identifier != nil ? identifier : @"?", label != nil ? label : @"", (int)idErr, (int)labelErr];
    if (e == nil) {
        info([NSString stringWithFormat:@"app name not checked (no axbundle with an app name for it): %@", detail]);
    } else if ([[e objectForKey:@"names"] count] == 0) {
        info([NSString stringWithFormat:@"app name not checked (%@.axbundle has no app-name string): %@",
              [e objectForKey:@"executable"], detail]);
    } else {
        check(label != nil && [[e objectForKey:@"names"] containsObject:label], "app_launch_name_is_localized",
              [NSString stringWithFormat:@"%@, expected one of %@", detail,
               [[e objectForKey:@"names"] componentsJoinedByString:@" / "]]);
    }
    CFRelease(app);
}

static void test_front_walk(void) {
    AXUIElementRef systemWide = AXUIElementCreateSystemWide();
    AXUIElementSetMessagingTimeout(systemWide, 1.0f);
    AXUIElementRef app = NULL;
    AXError err = AXUIElementCopyApplicationAtPosition(systemWide, 160.0f, 240.0f, &app);
    if (err != kAXErrorSuccess || app == NULL) {
        check(0, "front_application", [NSString stringWithFormat:@"err=%d", (int)err]);
        CFRelease(systemWide);
        return;
    }
    AXUIElementSetMessagingTimeout(app, 1.0f);
    info([NSString stringWithFormat:@"front application: %@ \"%@\"", string_attr(app, 3003, NULL), string_attr(app, 2001, NULL)]);
    CFTypeRef first = NULL;
    err = AXUIElementCopyAttributeValue(app, 3000, &first);
    NSMutableArray *labels = [NSMutableArray array];
    unsigned n = 0;
    if (err == kAXErrorSuccess && first != NULL && CFGetTypeID(first) == AXUIElementGetTypeID()) {
        NSString *l = string_attr((AXUIElementRef)first, 2001, NULL);
        info([NSString stringWithFormat:@"walk  0: \"%@\"", l]);
        if ([l length] != 0) {
            [labels addObject:l];
        }
        CFNumberRef count = CFNumberCreate(NULL, kCFNumberIntType, &g_walk);
        CFTypeRef next = NULL;
        err = AXUIElementCopyParameterizedAttributeValue((AXUIElementRef)first, 2501, count, &next);
        CFRelease(count);
        if (err == kAXErrorSuccess && next != NULL && CFGetTypeID(next) == CFArrayGetTypeID()) {
            n = (unsigned)CFArrayGetCount((CFArrayRef)next);
            for (unsigned i = 0; i < n; i++) {
                NSString *nl = string_attr((AXUIElementRef)CFArrayGetValueAtIndex((CFArrayRef)next, (CFIndex)i), 2001, NULL);
                info([NSString stringWithFormat:@"walk %2u: \"%@\"", i + 1, nl]);
                if ([nl length] != 0 && ![labels containsObject:nl]) {
                    [labels addObject:nl];
                }
            }
        }
        if (next != NULL) {
            CFRelease(next);
        }
    }
    /* The lock screen has a single element (the unlock bar), so one label is enough there. */
    check([labels count] >= 1 && (err == kAXErrorSuccess || err == kAXErrorNoValue), "front_application_element_walk",
          [NSString stringWithFormat:@"err=%d, %u next elements, %u distinct labels", (int)err, n, (unsigned)[labels count]]);
    if (first != NULL) {
        CFRelease(first);
    }
    CFRelease(app);
    CFRelease(systemWide);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    const char *pidList = NULL;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--pids") == 0 && i + 1 < argc) {
            pidList = argv[++i];
        } else if (strcmp(argv[i], "--walk") == 0 && i + 1 < argc) {
            g_walk = (int)strtol(argv[++i], NULL, 10);
        }
    }
    NSDictionary *expected = expected_names();
    info([NSString stringWithFormat:@"%u apps with an installed axbundle", (unsigned)[expected count]]);
    for (NSString *identifier in [expected allKeys]) {
        info([NSString stringWithFormat:@"  %@ -> %@", identifier,
              [[[expected objectForKey:identifier] objectForKey:@"names"] componentsJoinedByString:@" / "]]);
    }
    const char *p = pidList;
    while (p != NULL && *p != '\0') {
        char *end = NULL;
        long pid = strtol(p, &end, 10);
        if (end == p) {
            break;
        }
        if (pid > 0) {
            test_app((pid_t)pid, expected);
        }
        p = (*end == ',') ? end + 1 : NULL;
    }
    test_front_walk();
    printf("test_m6 done: fails=%d\n", g_fails);
    fflush(NULL);
    [pool release];
    return g_fails;
}
