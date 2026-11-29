#include "UIKAXInternal.h"

/* VOT2G: debug trace, not part of the 3GS bundle. The 2G has no syslog and NSLog output from
 * SpringBoard is invisible, so while the flag file exists every traced event appends one line to a
 * shared log file. Nothing here is exported (UIKAX_HIDDEN), so the export set stays the 3GS one.
 * The flag is checked on every call (an access() per traced event; nothing hot is traced), so the
 * trace can be switched on and off without a respring. */

BOOL UIKAXDebugEnabled(void) {
    return (access(UIKAX_DEBUG_FLAG_PATH, F_OK) == 0) ? YES : NO;
}

void UIKAXTrace(NSString *format, ...) {
    if (!UIKAXDebugEnabled()) {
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

    int fd = open(UIKAX_DEBUG_LOG_PATH, UIKAX_O_WRONLY | UIKAX_O_APPEND | UIKAX_O_CREAT, 0666);
    if (fd < 0) {
        return;
    }
    (void)fchmod(fd, 0666); /* only the creator can; lets mobile and root processes share the file */
    (void)write(fd, line, (size_t)n);
    close(fd);
}

void UIKAXInstallCategoryOnClassNamed(Class category, NSString *targetClassName) {
    if (UIKAXDebugEnabled()) {
        if (NSClassFromString(targetClassName) == Nil) {
            UIKAXTrace(@"VOT2G: safe category %@: target class %@ missing in this process", NSStringFromClass(category),
                       targetClassName);
        } else {
            UIKAXTrace(@"VOT2G: safe category %@ installed on %@", NSStringFromClass(category), targetClassName);
        }
    }
    [category installCategoryOnClassNamed:targetClassName];
}
