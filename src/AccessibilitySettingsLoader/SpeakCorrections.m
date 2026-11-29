#include "ASLInternal.h"

/* Speaks keyboard auto-corrections aloud when Settings > Accessibility > Speak Auto-text is on,
 * staying quiet while the ring/silent switch is set to silent. Method order follows the 3GS. */

static NSLock *sSpeakCorrectionsLock = nil;
static SpeakCorrections *sCorrections = nil;
static BOOL sIsRingerMuted = NO;

static CFStringRef const kASLRingerChangedDarwinNotification = CFSTR("AccessibilitySBRingerChangedNotification");

static void _safeUpdateRingerState(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [SpeakCorrections _safeUpdateRingerState];
}

static void _speakCorrectionsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)name; (void)object; (void)userInfo;
    [SpeakCorrections updateStatus];
}

BOOL ASLDebugEnabled(void) {
    static int enabled = -1;
    if (enabled < 0) {
        enabled = (access(ASL_DEBUG_FLAG_PATH, F_OK) == 0) ? 1 : 0;
    }
    return enabled ? YES : NO;
}

void ASLDebugLog(NSString *format, ...) {
    if (!ASLDebugEnabled()) {
        return;
    }
    va_list ap;
    va_start(ap, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);
    NSString *line = [NSString stringWithFormat:@"VOT2G AccessibilitySettingsLoader (armv6) in %@ pid %d uid %d: %@",
                                                [[NSBundle mainBundle] bundleIdentifier], (int)getpid(), (int)geteuid(), message];
    NSLog(@"%@", line);
    FILE *log = fopen(ASL_DEBUG_LOG_PATH, "a");
    if (log != NULL) {
        fprintf(log, "%.3f %s\n", CFAbsoluteTimeGetCurrent(), [line UTF8String]);
        fclose(log);
    }
    [message release];
}

@implementation SpeakCorrections

+ (void)_safeUpdateRingerState {
    [NSThread detachNewThreadSelector:@selector(_updateRingerState) toTarget:self withObject:nil];
}

+ (void)_updateRingerState {
    int state = 0;
    SBGetRingerSwitchState(SBSSpringBoardServerPort(), &state);
    sIsRingerMuted = (state == 0) ? YES : NO;
    if (sIsRingerMuted) {
        [sCorrections _correctionDisplayed:nil];
    }
}

+ (void)disable {
    [sSpeakCorrectionsLock lock];
    [sCorrections release];
    sCorrections = nil;
    [sSpeakCorrectionsLock unlock];
}

+ (void)enable {
    [sSpeakCorrectionsLock lock];
    if (sCorrections == nil) {
        sCorrections = [[SpeakCorrections allocWithZone:NULL] init];
    }
    [sSpeakCorrectionsLock unlock];
}

+ (void)updateStatus {
    if (_AXSSpeakCorrectionsEnabled()) {
        [SpeakCorrections enable];
    } else {
        [SpeakCorrections disable];
    }
}

+ (void)initialize {
    sSpeakCorrectionsLock = [[NSLock allocWithZone:NULL] init];
}

- (void)_speakCorrection:(NSString *)correction {
    if (_correctionCanceled) {
        return;
    }
    NSString *keyboardLanguage = (NSString *)UIKeyboardInputModeGetLanguageWithRegion(UIKeyboardGetCurrentInputMode());
    NSString *languageCode = [keyboardLanguage stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
    if (![_availableLanguageCodes containsObject:languageCode]) {
        languageCode = [_keyboardToLanguage objectForKey:keyboardLanguage];
    }
    [_synthesizer stopSpeakingAtNextBoundary:0 synchronously:YES];
    if (languageCode == nil) {
        [_synthesizer startSpeakingString:correction];
    } else {
        [_synthesizer startSpeakingString:correction toURL:nil withLanguageCode:languageCode];
    }
}

- (void)_correctionDisplayed:(NSNotification *)notification {
    NSString *correction = [[notification userInfo] objectForKey:@"correction"];
    [NSThread cancelPreviousPerformRequestsWithTarget:self];
    if (correction == nil || sIsRingerMuted) {
        _correctionCanceled = YES;
        if ([_synthesizer isSpeaking]) {
            [_synthesizer stopSpeakingAtNextBoundary:0 synchronously:YES];
        }
    } else {
        _correctionCanceled = NO;
        [self performSelector:@selector(_speakCorrection:) withObject:correction afterDelay:(NSTimeInterval)0.2f];
    }
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), self);
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_synthesizer release];
    [_keyboardToLanguage release];
    [_availableLanguageCodes release];
    [super dealloc];
}

- (id)init {
    NSLog(@"********** Accessibility: Loading SpeakCorrections");
    self = [super init];
    if (self != nil) {
        _synthesizer = [[VSSpeechSynthesizer allocWithZone:NULL] init];
        _availableLanguageCodes = [[VSSpeechSynthesizer availableLanguageCodes] retain];
        NSString *mapPath = [[NSBundle bundleWithIdentifier:@"com.apple.AccessibilitySettingsLoader"]
            pathForResource:@"KeyboardToLanguage" ofType:@"plist"];
        _keyboardToLanguage = [[NSDictionary allocWithZone:NULL] initWithContentsOfFile:mapPath];

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_correctionDisplayed:)
                                                     name:UIKeyboardCandidateCorrectionDidChangeNotification object:nil];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), self, _speakCorrectionsChanged,
                                        kAXSSpeakCorrectionsEnabledNotification, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        if (![UIApp _accessibilityApplicationIsSystemWideServer]) {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), self, _safeUpdateRingerState,
                                            kASLRingerChangedDarwinNotification, NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
        } else {
            [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_ringerChanged:)
                                                         name:@"SBRingerChangedNotification" object:nil];
        }
        [SpeakCorrections _safeUpdateRingerState];
    }
    return self;
}

- (void)_ringerChanged:(NSNotification *)notification {
    (void)notification;
    [SpeakCorrections _safeUpdateRingerState];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), kASLRingerChangedDarwinNotification, NULL, NULL, true);
}

@end

@implementation UIApplication (UIAccessibilitySettingsLoaderInitialization)

- (BOOL)_accessibilityIsSystemWideServer {
    return NO;
}

@end
