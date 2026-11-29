#ifndef VOICESERVICES_H
#define VOICESERVICES_H

#include "vo2g_cf.h"

#ifdef __OBJC__
#include "vo2g_objc.h"
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef const struct __VSSpeech *VSSpeechRef;
typedef struct __VSKeepAlive *VSKeepAliveRef;

typedef struct {
    void (*didStart)(VSSpeechRef speech, void *info);
    void (*didPause)(VSSpeechRef speech, void *info);
    void (*didContinue)(VSSpeechRef speech, void *info);
    void (*didFinish)(VSSpeechRef speech, Boolean finished, CFErrorRef error, void *info);
    void (*willSpeakMark)(VSSpeechRef speech, int32_t markType, CFIndex offset, CFIndex len, void *info);
} VSSpeechCallbacks;

enum {
    VSErrorRequestFailed = -4001,
    VSErrorCancelled = -4002,
    VSErrorInvalidState = -4003,
    VSErrorConnectionFailed = -4004,
    VSErrorBadParameter = -4005,
    VSErrorPathConversion = -4007
};

/* Global active log options mask */
extern uint8_t __ActiveLogOptions;

/* Exported CFString constants */
extern const CFStringRef kVSErrorDomain;
extern const CFStringRef kVSFrameworkPath;
extern const CFStringRef kVSKeywordIndexDidChangeNotification;
extern const CFStringRef kVSLogBundlePlistExtension;
extern const CFStringRef kVSPreferencesSpokenLanguageChangedNotification;
extern const CFStringRef kVSRecognitionAllDefaultModelIdentifier;
extern const CFStringRef kVSRecognitionSessionKeywordsDidChangeNotification;
extern const CFStringRef kVSServerDiedNotification;
extern const CFStringRef kVSServerRecognitionCancelledNotification;
extern const CFStringRef kVSServerRecognitionErrorCodeKey;
extern const CFStringRef kVSServerRecognitionErrorDescriptionKey;
extern const CFStringRef kVSServerRecognitionErrorNotification;
extern const CFStringRef kVSServerRecognitionPreparedNotification;
extern const CFStringRef kVSServerRecognitionResultsKey;
extern const CFStringRef kVSServerRecognitionResultsNotification;
extern const CFStringRef kVSServerRecognitionStartedNotification;
extern const CFStringRef kVSServerSpeechContinuedNotification;
extern const CFStringRef kVSServerSpeechErrorCodeKey;
extern const CFStringRef kVSServerSpeechErrorDescriptionKey;
extern const CFStringRef kVSServerSpeechFinishedKey;
extern const CFStringRef kVSServerSpeechMarkCharLengthKey;
extern const CFStringRef kVSServerSpeechMarkCharOffsetKey;
extern const CFStringRef kVSServerSpeechMarkStartedNotification;
extern const CFStringRef kVSServerSpeechMarkTypeKey;
extern const CFStringRef kVSServerSpeechPausedNotification;
extern const CFStringRef kVSServerSpeechStartedNotification;
extern const CFStringRef kVSServerSpeechStoppedNotification;

/* Logging & Error */
extern void VSLogOptionsInitialize(void);
extern CFErrorRef VSErrorCreate(CFAllocatorRef allocator, CFStringRef domain, CFIndex code, CFStringRef description);

/* VSSpeech C API */
extern CFTypeID VSSpeechGetTypeID(void);
extern VSSpeechRef VSSpeechCreate(CFAllocatorRef allocator, CFStringRef text, const VSSpeechCallbacks *callbacks, void *info);
extern Boolean VSSpeechStart(VSSpeechRef speech, Boolean failIfBusy, CFErrorRef *error);
extern Boolean VSSpeechGenerateToFile(VSSpeechRef speech, CFStringRef path, CFErrorRef *error);
extern Boolean VSSpeechStop(VSSpeechRef speech, CFErrorRef *error);
extern Boolean VSSpeechStopAtNextMark(VSSpeechRef speech, uint32_t atNextMark, Boolean synchronously, CFErrorRef *error);
extern Boolean VSSpeechPauseAtNextMark(VSSpeechRef speech, uint32_t atNextMark, Boolean synchronously, CFErrorRef *error);
extern Boolean VSSpeechContinue(VSSpeechRef speech, CFErrorRef *error);
extern Boolean VSSpeechSetRate(VSSpeechRef speech, float rate, CFErrorRef *error);
extern Boolean VSSpeechSetPitch(VSSpeechRef speech, float pitch, CFErrorRef *error);
extern Boolean VSSpeechSetVolume(VSSpeechRef speech, float volume, CFErrorRef *error);
extern Boolean VSSpeechSetVoiceName(VSSpeechRef speech, CFStringRef voiceName);
extern Boolean VSSpeechSetLanguageCode(VSSpeechRef speech, CFStringRef languageCode);
extern Boolean VSSpeechSetMaintainsInput(VSSpeechRef speech, Boolean maintainsInput);
extern Boolean VSSpeechIsActive(VSSpeechRef speech);
extern Boolean VSSpeechIsAnyActive(void);
extern CFStringRef VSSpeechCopyText(VSSpeechRef speech);
extern CFArrayRef VSSpeechCopyAvailableVoiceNames(CFAllocatorRef allocator, CFStringRef languageCode);

/* VSKeepAlive C API */
extern VSKeepAliveRef VSKeepAliveCreate(CFAllocatorRef allocator, uint32_t activityType);
extern void VSKeepAliveMaintain(VSKeepAliveRef keepAlive);
extern void VSKeepAliveCancel(VSKeepAliveRef keepAlive);

/* VSPreferences & Language/Bundle Helpers */
extern void VSPreferencesInitialize(void);
extern CFPropertyListRef VSPreferencesCopyValueForKey(CFStringRef key);
extern void VSPreferencesSetValueForKey(CFStringRef key, CFPropertyListRef value);
extern CFSetRef VSPreferencesCopyAvailableLanguageIdentifiers(void);
extern CFSetRef VSPreferencesCopyAvailableOutputLanguageIdentifiers(void);
extern CFStringRef VSPreferencesCopyDefaultSpokenLanguageIdentifierForUserPreferences(void);
extern CFStringRef VSPreferencesCopyDefaultOutputLanguageIdentifierForUserPreferences(void);
extern CFStringRef _VSPreferencesCopyDefaultOutputLanguageIdentifierForUserPreferences(void);
extern CFStringRef VSPreferencesCopySpokenLanguageIdentifier(void);
extern CFArrayRef VSPreferencesCopySpokenLanguageIdentifierArray(void);
extern void VSPreferencesSetSpokenLanguageIdentifier(CFStringRef languageIdentifier);
extern void VSPreferencesHandleLanguageChange(void);

extern CFURLRef _VSBundleCopyResourceURL(CFBundleRef bundle, CFStringRef localizationPref, CFStringRef resourceName, CFStringRef resourceType, CFStringRef subDirName);
extern CFMutableSetRef _VSCopyAvailableLanguageIdentifiers(void);
extern CFMutableSetRef _VSCopyAvailableOutputLanguageIdentifiers(void);
extern CFStringRef _VSCopyLanguageCodeFromLanguageIdentifier(CFStringRef languageIdentifier);
extern CFArrayRef _VSCopyLanguageArrayForLanguageIdentifier(CFStringRef languageIdentifier);
extern CFStringRef _VSCopyLanguageIdentifierForLocale(CFLocaleRef locale);
extern CFStringRef _VSCopyFallbackLanguageIdentifierForLanguageIdentifier(CFStringRef languageIdentifier, CFURLRef fallbackMapURL);
extern CFStringRef _VSCopyFallbackLanguageIdentifierForLocale(CFLocaleRef locale, CFURLRef fallbackMapURL);
extern CFStringRef _VSCopyLocalizedString(CFStringRef key, CFStringRef tableName);
extern CFURLRef _VSCopyDefaultOutputLanguageIdentifierFallbackMapURL(void);
extern CFURLRef _VSCopyDefaultLanguageIdentifierFallbackMapURL(void);
extern CFArrayRef VSRecognitionModelCopyActiveLanguageIdentifierArray(void);
extern CFStringRef VSRecognitionModelCopyActiveLanguageIdentifier(void);

/* VSCF / VSFile / VSLogBundle Helpers */
extern CFPropertyListRef VSCFPropertyListCreateFromBinaryXMLData(CFAllocatorRef allocator, CFDataRef data);
extern CFDataRef VSCFPropertyListCreateBinaryXMLData(CFAllocatorRef allocator, CFPropertyListRef plist);
extern const void *VSCFArrayGetValueAtIndexIfType(CFArrayRef array, CFIndex idx, CFTypeID typeID);
extern const void *VSCFDictionaryGetValueIfType(CFDictionaryRef dict, const void *key, CFTypeID typeID);
extern void VSCFSetSendDifferences(CFSetRef set1, CFSetRef set2, void (*callback)(const void *value, void *context), void *context);
extern CFMutableArrayRef VSCFSetCreateMutableArray(CFAllocatorRef allocator, CFSetRef set, CFIndex capacity, const CFArrayCallBacks *callBacks);

extern void VSCFURLDeleteDirectoryContents(CFURLRef dirURL);
extern Boolean VSCreateTemporaryDirectory(CFURLRef parentURL, CFStringRef templateName, CFURLRef *outURL);
extern Boolean VSDirectoryExistsAtURL(CFURLRef url, Boolean createIfMissing, Boolean *outDidCreate);
extern Boolean VSFileExistsAtURL(CFURLRef url);
extern Boolean VSCreateDirectory(CFURLRef url);
extern Boolean VSCreateURLAndDirectory(CFURLRef parentURL, CFStringRef name, CFURLRef *outURL);

extern CFURLRef VSLogBundleCreate(CFAllocatorRef allocator);
extern CFURLRef VSLogBundleCreateFromPath(CFAllocatorRef allocator, CFStringRef path);
extern CFURLRef VSLogBundleCopyURL(CFURLRef bundleURL);
extern CFStringRef VSLogBundleCopyPath(CFURLRef bundleURL);
extern CFURLRef VSLogBundleCopyURLForFile(CFURLRef bundleURL, CFStringRef fileName, Boolean includeTimestamp);
extern CFStringRef VSLogBundleCopyPathForFile(CFURLRef bundleURL, CFStringRef fileName, Boolean includeTimestamp);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

@class VSSpeechSynthesizer;

@protocol VSSpeechSynthesizerDelegate <NSObject>
@optional
- (void)speechSynthesizerDidStartSpeaking:(VSSpeechSynthesizer *)sender;
- (void)speechSynthesizerDidPauseSpeaking:(VSSpeechSynthesizer *)sender;
- (void)speechSynthesizerDidContinueSpeaking:(VSSpeechSynthesizer *)sender;
- (void)speechSynthesizer:(VSSpeechSynthesizer *)sender didFinishSpeaking:(BOOL)finishedSpeaking withError:(NSError *)error;
- (void)speechSynthesizer:(VSSpeechSynthesizer *)sender willSpeakRangeOfSpeechString:(NSRange)characterRange;
@end

@interface VSSpeechSynthesizer : NSObject {
@public
    void *_speechJob;
    void *_keepAlive;
    id<VSSpeechSynthesizerDelegate> _delegate;
    NSString *_voice;
    float _rate;
    float _pitch;
    float _volume;
    struct {
        unsigned int delegateStart:1;
        unsigned int delegateFinish:1;
        unsigned int delegatePause:1;
        unsigned int delegateContinue:1;
        unsigned int delegateWillSpeak:1;
        unsigned int willUseInput:1;
    } _synthesizerFlags;
}
+ (NSArray *)availableVoices;
+ (NSArray *)availableVoicesForLanguageCode:(NSString *)languageCode;
+ (NSArray *)availableLanguageCodes;
+ (BOOL)isSystemSpeaking;
+ (void)_localeDidChange;

- (id)init;
- (id)initForInputFeedback;
- (void)dealloc;

- (void)setDelegate:(id<VSSpeechSynthesizerDelegate>)delegate;

- (NSError *)startSpeakingString:(NSString *)string;
- (NSError *)startSpeakingString:(NSString *)string toURL:(NSURL *)url;
- (NSError *)startSpeakingString:(NSString *)string toURL:(NSURL *)url withLanguageCode:(NSString *)languageCode;

- (NSError *)pauseSpeakingAtNextBoundary:(int)boundary;
- (NSError *)pauseSpeakingAtNextBoundary:(int)boundary synchronously:(BOOL)synchronously;
- (NSError *)stopSpeakingAtNextBoundary:(int)boundary;
- (NSError *)stopSpeakingAtNextBoundary:(int)boundary synchronously:(BOOL)synchronously;
- (NSError *)continueSpeaking;

- (BOOL)isSpeaking;
- (NSString *)speechString;

- (float)rate;
- (NSError *)setRate:(float)rate;
- (float)minimumRate;
- (float)maximumRate;

- (float)pitch;
- (NSError *)setPitch:(float)pitch;

- (float)volume;
- (NSError *)setVolume:(float)volume;

- (NSString *)voice;
- (void)setVoice:(NSString *)voice;

- (void)setMaintainPersistentConnection:(BOOL)maintain;

- (void)_handleSpeechStarted:(VSSpeechRef)speech;
- (void)_handleSpeechPaused:(VSSpeechRef)speech;
- (void)_handleSpeechContinued:(VSSpeechRef)speech;
- (void)_handleSpeech:(VSSpeechRef)speech completed:(BOOL)completed withError:(NSError *)error;
- (void)_handleSpeech:(VSSpeechRef)speech willSpeakMarkType:(int)markType inRange:(NSRange)range;
@end

#endif /* __OBJC__ */

#endif /* VOICESERVICES_H */
