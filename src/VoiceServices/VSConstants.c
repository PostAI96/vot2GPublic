#include "VSInternal.h"

/* Active log mask (mangles to ___ActiveLogOptions) */
uint8_t __ActiveLogOptions = 0;

const CFStringRef kVSErrorDomain = CFSTR("VSErrorDomain");
const CFStringRef kVSFrameworkPath = CFSTR("/System/Library/PrivateFrameworks/VoiceServices.framework");
const CFStringRef kVSKeywordIndexDidChangeNotification = CFSTR("com.apple.voiceservices.kwidxchanged");
const CFStringRef kVSLogBundlePlistExtension = CFSTR("vsplist");
const CFStringRef kVSPreferencesSpokenLanguageChangedNotification = CFSTR("com.apple.voiceservices.language");
const CFStringRef kVSRecognitionAllDefaultModelIdentifier = CFSTR("_default");
const CFStringRef kVSRecognitionSessionKeywordsDidChangeNotification = CFSTR("VSRecognitionSessionKeywordsDidChangeNotification");
const CFStringRef kVSServerDiedNotification = CFSTR("note.server.died");
const CFStringRef kVSServerRecognitionCancelledNotification = CFSTR("note.recog.cancel");
const CFStringRef kVSServerRecognitionErrorCodeKey = CFSTR("key.recog.errorcode");
const CFStringRef kVSServerRecognitionErrorDescriptionKey = CFSTR("key.recog.errordesc");
const CFStringRef kVSServerRecognitionErrorNotification = CFSTR("note.recog.error");
const CFStringRef kVSServerRecognitionPreparedNotification = CFSTR("note.recog.prepare");
const CFStringRef kVSServerRecognitionResultsKey = CFSTR("key.recog.results");
const CFStringRef kVSServerRecognitionResultsNotification = CFSTR("note.recog.results");
const CFStringRef kVSServerRecognitionStartedNotification = CFSTR("note.recog.start");
const CFStringRef kVSServerSpeechContinuedNotification = CFSTR("note.speech.cont");
const CFStringRef kVSServerSpeechErrorCodeKey = CFSTR("key.speech.code");
const CFStringRef kVSServerSpeechErrorDescriptionKey = CFSTR("key.speech.errordesc");
const CFStringRef kVSServerSpeechFinishedKey = CFSTR("key.speech.finished");
const CFStringRef kVSServerSpeechMarkCharLengthKey = CFSTR("key.speech.marklen");
const CFStringRef kVSServerSpeechMarkCharOffsetKey = CFSTR("key.speech.markpos");
const CFStringRef kVSServerSpeechMarkStartedNotification = CFSTR("note.speech.mark");
const CFStringRef kVSServerSpeechMarkTypeKey = CFSTR("key.speech.marktype");
const CFStringRef kVSServerSpeechPausedNotification = CFSTR("note.speech.pause");
const CFStringRef kVSServerSpeechStartedNotification = CFSTR("note.speech.start");
const CFStringRef kVSServerSpeechStoppedNotification = CFSTR("note.speech.stop");

static pthread_once_t g_log_options_once = PTHREAD_ONCE_INIT;

static void vs_log_apply_array(CFPropertyListRef plist, Boolean enable) {
    if (plist == NULL || CFGetTypeID(plist) != CFArrayGetTypeID()) {
        return;
    }
    CFArrayRef arr = (CFArrayRef)plist;
    CFIndex count = CFArrayGetCount(arr);
    struct {
        CFStringRef name;
        uint8_t bit;
    } table[] = {
        { CFSTR("debug"),         0x01 },
        { CFSTR("error"),         0x02 },
        { CFSTR("dataprovider"),  0x04 },
        { CFSTR("pronunciation"), 0x08 },
        { CFSTR("audio"),         0x10 },
        { CFSTR("audiosession"),  0x20 },
    };
    for (CFIndex i = 0; i < count; i++) {
        CFTypeRef item = CFArrayGetValueAtIndex(arr, i);
        if (item == NULL || CFGetTypeID(item) != CFStringGetTypeID()) {
            continue;
        }
        CFStringRef s = (CFStringRef)item;
        for (size_t j = 0; j < sizeof(table) / sizeof(table[0]); j++) {
            if (CFStringCompare(s, table[j].name, kCFCompareCaseInsensitive) == kCFCompareEqualTo) {
                if (enable) {
                    __ActiveLogOptions |= table[j].bit;
                } else {
                    __ActiveLogOptions &= (uint8_t)~table[j].bit;
                }
                break;
            }
        }
    }
}

static void vs_log_options_init_once(void) {
    __ActiveLogOptions = 0x0A; /* error + pronunciation */
    CFPropertyListRef enableArr = VSPreferencesCopyValueForKey(CFSTR("Logging"));
    CFPropertyListRef disableArr = VSPreferencesCopyValueForKey(CFSTR("Unlogging"));
    vs_log_apply_array(enableArr, true);
    vs_log_apply_array(disableArr, false);
    if (enableArr != NULL) {
        CFRelease(enableArr);
    }
    if (disableArr != NULL) {
        CFRelease(disableArr);
    }
}

void VSLogOptionsInitialize(void) {
    pthread_once(&g_log_options_once, vs_log_options_init_once);
}

CFErrorRef VSErrorCreate(CFAllocatorRef allocator, CFStringRef domain, CFIndex code, CFStringRef description) {
    const void *keys[1] = { kCFErrorDescriptionKey };
    const void *values[1] = { description };
    return CFErrorCreateWithUserInfoKeysAndValues(allocator, domain, code, keys, values, description != NULL ? 1 : 0);
}
