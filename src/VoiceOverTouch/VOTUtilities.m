/* VOT2G: vot's globals and C utility functions (3GS vot 0x101e4, 0x10254, 0x14694-0x14940). */
#include "VOTInternal.h"

VOTWorkspace *VOTSharedWorkspace = nil;
NSString *const kVOTLocalizedStringsTable = @"VOTLocalizedStrings";
NSString *const kVOTLocalizedInstructionsTable = @"VOTElementInstructions";
CGSize VOTMainScreenSize = { 0.0f, 0.0f };
BOOL SCRCLogMaskFleizach = NO;
BOOL SCRCLogMaskScrubberFiller = NO;

/* Exported constants of the 3GS vot (__TEXT,__const 0x2361c-0x2362b). */
const int kVOTDefaultRequestRunnerID = 1;
const int kVOTVoiceWPMRateMax = 800;
const int kVOTVoiceWPMRateMin = 75;
const float kVOTTextToHintTransitionDelay = 1.0f;

/* vot's own NSStringFromCGRect (it does not link UIKit, which has one): 3GS vot 0x97a8. */
NSString *NSStringFromCGRect(CGRect rect) {
    return NSStringFromRect(rect);
}

static NSBundle *sVOTMainBundle = nil;


/* VOT2G (not in the 3GS): the flag is looked up once per process. */
BOOL VOT2GDebugEnabled(void) {
    static int enabled = -1;
    if (enabled < 0) {
        enabled = (access(VOT2G_DEBUG_FLAG_PATH, 0) == 0) ? 1 : 0;
    }
    return enabled ? YES : NO;
}

extern int fseek(FILE *stream, long offset, int whence);
extern long ftell(FILE *stream);

void VOT2GDebugLog(NSString *format, ...) {
    if (!VOT2GDebugEnabled()) {
        return;
    }
    va_list ap;
    va_start(ap, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);
    FILE *log = fopen(VOT2G_DEBUG_LOG_PATH, "a");
    if (log != NULL) {
        /* Stop at 4 MB: the trace logs every touch event, and a long session must not fill /var. */
        fseek(log, 0, 2 /* SEEK_END */);
        if (ftell(log) < 4 * 1024 * 1024) {
            fprintf(log, "%.3f vot[%d] %s\n", CFAbsoluteTimeGetCurrent(), (int)getpid(), [message UTF8String]);
        }
        fclose(log);
    }
    [message release];
}

/* Looks key up in table of the main bundle (VoiceOverTouch.app). With no fallback the key itself is
 * the default; if the lookup only returns that default, the result is the fallback (nil when none),
 * so a caller can tell "missing" from "translated". */
NSString *VOTLocalizedStringForOptionalKey(NSString *table, NSString *key, NSString *fallback) {
    if (sVOTMainBundle == nil) {
        sVOTMainBundle = [NSBundle mainBundle];
    }
    NSString *defaultValue = (fallback != nil) ? fallback : key;
    NSString *value = [sVOTMainBundle localizedStringForKey:key value:defaultValue table:table];
    if (value == defaultValue) {
        value = fallback;
    }
    return value;
}

/* Localized name for a character: the key is prefix + 4 hex digits (BMP) or 8 hex digits. */
NSString *VOTLocalizedStringForCharacter(unsigned int character, NSString *prefix, NSString *table) {
    NSString *key;
    if ((character >> 16) == 0) {
        key = [[NSString allocWithZone:NULL] initWithFormat:@"%@%04x", prefix, character];
    } else {
        key = [[NSString allocWithZone:NULL] initWithFormat:@"%@%08x", prefix, character];
    }
    NSString *value = VOTLocalizedStringForOptionalKey(table, key, nil);
    [key release];
    return value;
}

/* "5 seconds", "1 minute 30 seconds", "2 hours 1 minute": the format strings come from
 * VOTLocalizedStrings (seconds.singular, minutes.plural.seconds.singular, ...). */
NSString *VOTFormatTimeDuration(int seconds) {
    NSString *key;
    int first, second;
    if (seconds < 60) {
        key = (seconds == 1) ? @"seconds.singular" : @"seconds.plural";
        return [NSString stringWithFormat:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, key, nil), seconds];
    }
    if (seconds < 3600) {
        first = seconds / 60;
        second = seconds % 60;
        if (first == 1) {
            key = (second == 1) ? @"minutes.singular.seconds.singular" : @"minutes.singular.seconds.plural";
        } else {
            key = (second == 1) ? @"minutes.plural.seconds.singular" : @"minutes.plural.seconds.plural";
        }
    } else {
        first = seconds / 3600;
        second = (seconds % 3600) / 60;
        if (first == 1) {
            key = (second == 1) ? @"hours.singular.minutes.singular" : @"hours.singular.minutes.plural";
        } else {
            key = (second == 1) ? @"hours.plural.minutes.singular" : @"hours.plural.minutes.plural";
        }
    }
    return [NSString stringWithFormat:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, key, nil), first, second];
}

void VOTInitializeUtilities(void) {
    VOTMainScreenSize = GSMainScreenSize();
}

/* Screen point -> 0..1 coordinates, and back. */
void VOTNormalizePoint(CGPoint *out, CGPoint point) {
    out->x = point.x / VOTMainScreenSize.width;
    out->y = point.y / VOTMainScreenSize.height;
}

void VOTDenormalizePoint(CGPoint *out, CGPoint point) {
    out->x = point.x * VOTMainScreenSize.width;
    out->y = point.y * VOTMainScreenSize.height;
}
