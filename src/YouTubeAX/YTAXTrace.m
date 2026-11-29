#include "YTAXInternal.h"

/* VOT2G: verification aid, not part of the 3GS bundle. The iPhone 2G has no syslog and NSLog
 * output is invisible there, so while the flag file YTAX_TRACE_FLAG_PATH exists (checked once per
 * process, the first time anything traces) each traced event appends one line to
 * YTAX_TRACE_LOG_PATH: "<CFAbsoluteTime> [YouTube.axbundle pid N] VOT2G: ...".
 * Without the flag every trace point costs one test of a cached int and builds no strings. Both
 * functions are hidden, so the bundle's exports stay exactly the 3GS set; the format CFStrings all
 * start with "VOT2G: ". */

int gYTAXTraceState = -1;

int YTAXTraceCheck(void) {
    gYTAXTraceState = (access(YTAX_TRACE_FLAG_PATH, F_OK) == 0) ? 1 : 0;
    return gYTAXTraceState;
}

void YTAXTraceLog(NSString *format, ...) {
    if (!YTAXTraceEnabled()) {
        return;
    }
    va_list ap;
    va_start(ap, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);
    FILE *log = fopen(YTAX_TRACE_LOG_PATH, "a");
    if (log != NULL) {
        fprintf(log, "%.3f [YouTube.axbundle pid %d] %s\n", CFAbsoluteTimeGetCurrent(), (int)getpid(),
                [message UTF8String]);
        fclose(log);
    }
    [message release];
}
