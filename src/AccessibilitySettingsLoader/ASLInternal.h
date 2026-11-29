#ifndef ASL_INTERNAL_H
#define ASL_INTERNAL_H

/* /System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle (iPhoneOS 3.1.3),
 * reconstructed for armv6 from analysis/ghidra/core/AccessibilitySettingsLoader.c and
 * analysis/headers_3gs/AccessibilitySettingsLoader.h. UIKit loads this bundle into every
 * application (SpringBoard included) once accessibility is enabled. */

#include "vo2g_uikit.h"
#include "libAccessibility.h"
#include "VoiceServices.h"

/* libAccessibility is weak-linked (LC_LOAD_WEAK_DYLIB, as on 3GS). These four are null-checked
 * before use, so the compiler must not assume their addresses are non-null. */
extern Boolean _AXSVoiceOverTouchEnabled(void) __attribute__((weak_import));
extern Boolean _AXSZoomTouchEnabled(void) __attribute__((weak_import));
extern Boolean _AXSMonoAudioEnabled(void) __attribute__((weak_import));
extern Boolean _AXSSpeakCorrectionsEnabled(void) __attribute__((weak_import));

/* GraphicsServices event record as the 3.1.3 SDK spells it (anonymous struct, so the method type
 * encoding of -captureTripleHome: matches the 3GS: ^{?=iI{CGPoint=ff}{CGPoint=ff}IQ^viiI*}). */
typedef struct {
    int type;
    unsigned int subtype;
    CGPoint location;
    CGPoint windowLocation;
    unsigned int windowContextId;
    unsigned long long timestamp;
    void *window;
    int flags;
    int senderPID;
    unsigned int infoSize;
    char *info;
} ASLGSEventRecord;

typedef Boolean (*ASLEventTapCallback)(ASLGSEventRecord *record);

#ifdef __OBJC__

@interface NSString (ASLDecls)
- (id)initWithFormat:(NSString *)format arguments:(va_list)args;
@end

@interface UIApplication (ASLPrivate)
- (BOOL)_accessibilityApplicationIsSystemWideServer;
- (ASLEventTapCallback)_accessibilityEventTapCallback;
- (void)_accessibilitySetEventTapCallback:(ASLEventTapCallback)callback;
@end

@interface SpeakCorrections : NSObject {
@public
    VSSpeechSynthesizer *_synthesizer;
    BOOL _correctionCanceled;
    NSDictionary *_keyboardToLanguage;
    NSArray *_availableLanguageCodes;
}
+ (void)_safeUpdateRingerState;
+ (void)_updateRingerState;
+ (void)disable;
+ (void)enable;
+ (void)updateStatus;
- (void)_speakCorrection:(NSString *)correction;
- (void)_correctionDisplayed:(NSNotification *)notification;
- (void)_ringerChanged:(NSNotification *)notification;
@end

@interface AccessibilitySettingsLoader : NSObject
+ (void)_update;
+ (void)_updateITunesSettings;
+ (void)updateITunesSettings;
+ (void)update;
+ (void)_registerForNotifications;
+ (void)_checkAccessibilityOptionsSetByiTunes;
+ (void)checkAccessibilityOptions;
+ (void)_checkSpeakAutofillSetByiTunes;
+ (void)_checkMonoAudioSetByiTunes;
+ (void)_checkInvertColorsSetByiTunes;
+ (void)_checkZoomTouchSetByiTunes;
+ (void)_checkVoiceOverTouchSetByiTunes;
+ (void)_setVoiceOverTouchSettings:(unsigned char)enabled;
+ (void)_updateAccessibilitySpeakCorrections;
+ (BOOL)_lockdownOptionEnabled:(CFStringRef)option wasSet:(BOOL *)wasSet;
@end

@interface TripleHomeController : NSObject <UIActionSheetDelegate> {
@public
    UIActionSheet *_askSheet;
    UIWindow *_presentationWindow;
}
+ (id)controller;
- (BOOL)captureTripleHome:(ASLGSEventRecord *)record;
- (void)_fireHomeButtons;
- (void)_toggleDisplayAskSheet;
- (void)_toggleWhiteOnBlack;
- (void)_toggleZoom;
- (void)_toggleVoiceOver;
- (void)_updateTripleHomeSettings;
- (BOOL)isTripleHomeEnabled;
@end

#ifdef __cplusplus
extern "C" {
#endif
/* VOT2G verification aid (not in the 3GS bundle): while the flag file exists, each entry point
 * UIKit calls appends one line to ASL_DEBUG_LOG_PATH (and NSLogs it). The 2G has no persistent
 * syslog, so the file is how the respring test sees which processes loaded the bundle.
 * scripts/m3_deploy_and_test.sh creates the flag for the test and removes it afterwards. */
#define ASL_DEBUG_FLAG_PATH "/var/tmp/vo2g-m3-debug"
#define ASL_DEBUG_LOG_PATH "/var/tmp/vo2g-m3-debug.log"
extern FILE *fopen(const char *path, const char *mode);
extern int fclose(FILE *stream);
__attribute__((visibility("hidden"))) extern BOOL ASLDebugEnabled(void);
__attribute__((visibility("hidden"))) extern void ASLDebugLog(NSString *format, ...);
#ifdef __cplusplus
}
#endif

#endif /* __OBJC__ */

#endif /* ASL_INTERNAL_H */
