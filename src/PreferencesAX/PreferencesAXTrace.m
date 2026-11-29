#include "PreferencesAXInternal.h"

/* VOT2G: verification aid, not part of the 3GS bundle. The iPhone 2G has no syslog and NSLog output
 * from the apps is invisible there, so while the flag file APPAX_DEBUG_FLAG_PATH exists each traced
 * event appends one line to APPAX_DEBUG_LOG_PATH, in the same format as UIKit.axbundle's trace:
 * "<CFAbsoluteTime> <process name>[<pid>] VOT2G: ...". The flag is tested on every call (one access()
 * per traced event; nothing hot is traced). Both functions are hidden, so the bundle's non-ObjC
 * exports stay exactly the 3GS four (_Failover, _accessibilityBundle, _accessibilityLocalizedString,
 * _accessibilityNonLocalizedStringForKey). */

BOOL AppAXDebugEnabled(void) {
    return (access(APPAX_DEBUG_FLAG_PATH, F_OK) == 0) ? YES : NO;
}

void AppAXTrace(NSString *format, ...) {
    if (!AppAXDebugEnabled()) {
        return;
    }
    va_list ap;
    va_start(ap, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);

    char line[1024];
    const char *name = getprogname();
    int n = snprintf(line, sizeof(line) - 1, "%.3f %s[%d] %s", CFAbsoluteTimeGetCurrent(),
                     (name != NULL) ? name : "?", (int)getpid(), [message UTF8String]);
    [message release];
    if (n < 0) {
        return;
    }
    if (n > (int)sizeof(line) - 2) {
        n = (int)sizeof(line) - 2; /* truncated: keep the line terminated */
    }
    line[n++] = '\n';

    int fd = open(APPAX_DEBUG_LOG_PATH, APPAX_O_WRONLY | APPAX_O_APPEND | APPAX_O_CREAT, 0666);
    if (fd < 0) {
        return;
    }
    (void)fchmod(fd, 0666); /* only the creator can; lets mobile and root processes share the file */
    (void)write(fd, line, (size_t)n);
    close(fd);
}

NSString *AppAXTraceFirstAppLabel(NSString *label) {
    static BOOL decided = NO;
    if (!decided) {
        decided = YES;
        APPAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] answered by %s (first query in this process): \"%@\"",
                    APPAX_BUNDLE_NAME, label);
    }
    return label;
}

void AppAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        APPAX_TRACE(@"VOT2G: %s: safe category %@ is not in this build, skipped", APPAX_BUNDLE_NAME, categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

void AppAXInstallCategoryOnClassNamed(Class category, NSString *targetClassName) {
    if (AppAXDebugEnabled()) {
        if (NSClassFromString(targetClassName) == Nil) {
            AppAXTrace(@"VOT2G: %s: safe category %@: target class %@ missing in this process", APPAX_BUNDLE_NAME,
                       NSStringFromClass(category), targetClassName);
        } else {
            AppAXTrace(@"VOT2G: %s: safe category %@ installed on %@", APPAX_BUNDLE_NAME, NSStringFromClass(category),
                       targetClassName);
        }
    }
    [category installCategoryOnClassNamed:targetClassName];
}
