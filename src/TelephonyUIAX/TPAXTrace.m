#include "TPAXInternal.h"

/* VOT2G: verification aid, not part of the 3GS bundle. The iPhone 2G has no syslog and NSLog
 * output is invisible there, so while the flag file TPAX_TRACE_FLAG_PATH exists (checked once per
 * process, the first time anything traces) each traced event appends one line to
 * TPAX_TRACE_LOG_PATH: "<CFAbsoluteTime> [TelephonyUIFramework.axbundle pid N] VOT2G: ...".
 * Without the flag every trace point costs one test of a cached int and builds no strings. Both
 * functions are hidden, so the bundle's non-ObjC exports stay exactly the 3GS pair
 * (_Failover, _accessibilityLocalizedString); the format CFStrings all start with "VOT2G: ". */

int gTPAXTraceState = -1;

int TPAXTraceCheck(void) {
    gTPAXTraceState = (access(TPAX_TRACE_FLAG_PATH, F_OK) == 0) ? 1 : 0;
    return gTPAXTraceState;
}

void TPAXTraceLog(NSString *format, ...) {
    if (!TPAXTraceEnabled()) {
        return;
    }
    va_list ap;
    va_start(ap, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);
    FILE *log = fopen(TPAX_TRACE_LOG_PATH, "a");
    if (log != NULL) {
        fprintf(log, "%.3f [TelephonyUIFramework.axbundle pid %d] %s\n", CFAbsoluteTimeGetCurrent(), (int)getpid(),
                [message UTF8String]);
        fclose(log);
    }
    [message release];
}
