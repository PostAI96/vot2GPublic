#include "vo2g_objc.h"
#include "VSInternal.h"

static pthread_once_t g_locale_change_once = PTHREAD_ONCE_INIT;
static NSArray *g_available_voices = nil;

static void vs_synthesizer_register_locale_change(void) {
    [[NSNotificationCenter defaultCenter]
        addObserver:[VSSpeechSynthesizer class]
           selector:@selector(_localeDidChange)
               name:(NSString *)kCFLocaleCurrentLocaleDidChangeNotification
             object:nil];
}

static void vs_speech_started_cb(VSSpeechRef speech, void *info) {
    [(VSSpeechSynthesizer *)info _handleSpeechStarted:speech];
}

static void vs_speech_paused_cb(VSSpeechRef speech, void *info) {
    [(VSSpeechSynthesizer *)info _handleSpeechPaused:speech];
}

static void vs_speech_continued_cb(VSSpeechRef speech, void *info) {
    [(VSSpeechSynthesizer *)info _handleSpeechContinued:speech];
}

static void vs_speech_completed_cb(VSSpeechRef speech, Boolean finished, CFErrorRef error, void *info) {
    [(VSSpeechSynthesizer *)info _handleSpeech:speech completed:(finished ? YES : NO) withError:(NSError *)error];
}

static void vs_speech_mark_started_cb(VSSpeechRef speech, int32_t markType, CFIndex offset, CFIndex len, void *info) {
    [(VSSpeechSynthesizer *)info _handleSpeech:speech willSpeakMarkType:markType inRange:NSMakeRange((NSUInteger)offset, (NSUInteger)len)];
}

@implementation VSSpeechSynthesizer

+ (void)_localeDidChange {
    if (g_available_voices != nil) {
        [g_available_voices release];
        g_available_voices = nil;
    }
}

+ (NSArray *)availableVoices {
    pthread_once(&g_locale_change_once, vs_synthesizer_register_locale_change);
    if (g_available_voices == nil) {
        g_available_voices = [[self availableVoicesForLanguageCode:nil] retain];
    }
    return g_available_voices;
}

+ (NSArray *)availableVoicesForLanguageCode:(NSString *)languageCode {
    CFArrayRef names = VSSpeechCopyAvailableVoiceNames(kCFAllocatorDefault, (CFStringRef)languageCode);
    return [(NSArray *)names autorelease];
}

+ (NSArray *)availableLanguageCodes {
    CFSetRef codes = VSPreferencesCopyAvailableOutputLanguageIdentifiers();
    return [(NSArray *)codes autorelease];
}

+ (BOOL)isSystemSpeaking {
    return VSSpeechIsAnyActive() ? YES : NO;
}

- (id)init {
    self = [super init];
    if (self != nil) {
        _pitch = 0.5f;
        _rate = 1.0f;
        _volume = 0.8f;
    }
    return self;
}

- (id)initForInputFeedback {
    self = [self init];
    if (self != nil) {
        _synthesizerFlags.willUseInput = 1;
    }
    return self;
}

- (void)dealloc {
    [self stopSpeakingAtNextBoundary:0];
    [self setMaintainPersistentConnection:NO];
    if (_speechJob != NULL) {
        CFRelease((VSSpeechRef)_speechJob);
    }
    [_voice release];
    [super dealloc];
}

- (void)setDelegate:(id<VSSpeechSynthesizerDelegate>)delegate {
    if (_delegate != delegate) {
        _delegate = delegate;
        _synthesizerFlags.delegateStart = [delegate respondsToSelector:@selector(speechSynthesizerDidStartSpeaking:)] ? 1 : 0;
        _synthesizerFlags.delegateFinish = [delegate respondsToSelector:@selector(speechSynthesizer:didFinishSpeaking:withError:)] ? 1 : 0;
        _synthesizerFlags.delegatePause = [delegate respondsToSelector:@selector(speechSynthesizerDidPauseSpeaking:)] ? 1 : 0;
        _synthesizerFlags.delegateContinue = [delegate respondsToSelector:@selector(speechSynthesizerDidContinueSpeaking:)] ? 1 : 0;
        _synthesizerFlags.delegateWillSpeak = [delegate respondsToSelector:@selector(speechSynthesizer:willSpeakRangeOfSpeechString:)] ? 1 : 0;
    }
}

- (NSError *)startSpeakingString:(NSString *)string {
    return [self startSpeakingString:string toURL:nil withLanguageCode:nil];
}

- (NSError *)startSpeakingString:(NSString *)string toURL:(NSURL *)url {
    return [self startSpeakingString:string toURL:url withLanguageCode:nil];
}

- (NSError *)startSpeakingString:(NSString *)string toURL:(NSURL *)url withLanguageCode:(NSString *)languageCode {
    if ([string length] == 0) {
        CFErrorRef err = VSErrorCreate(kCFAllocatorDefault, kVSErrorDomain, VSErrorBadParameter, CFSTR("speech string is empty"));
        return [(NSError *)err autorelease];
    }

    [self stopSpeakingAtNextBoundary:0];

    VSSpeechCallbacks callbacks;
    callbacks.didStart = vs_speech_started_cb;
    callbacks.didPause = vs_speech_paused_cb;
    callbacks.didContinue = vs_speech_continued_cb;
    callbacks.didFinish = vs_speech_completed_cb;
    callbacks.willSpeakMark = _synthesizerFlags.delegateWillSpeak ? vs_speech_mark_started_cb : NULL;

    if (_speechJob != NULL) {
        CFRelease((VSSpeechRef)_speechJob);
        _speechJob = NULL;
    }

    _speechJob = (void *)VSSpeechCreate(kCFAllocatorDefault, (CFStringRef)string, &callbacks, self);
    if (_speechJob == NULL) {
        CFErrorRef err = VSErrorCreate(kCFAllocatorDefault, kVSErrorDomain, VSErrorRequestFailed, CFSTR("could not create speech job"));
        return [(NSError *)err autorelease];
    }

    if (_voice != nil) {
        VSSpeechSetVoiceName((VSSpeechRef)_speechJob, (CFStringRef)_voice);
    }
    if (languageCode != nil) {
        VSSpeechSetLanguageCode((VSSpeechRef)_speechJob, (CFStringRef)languageCode);
    }

    CFErrorRef err = NULL;
    Boolean ok = VSSpeechSetPitch((VSSpeechRef)_speechJob, _pitch, &err);
    if (err == NULL) {
        ok = VSSpeechSetRate((VSSpeechRef)_speechJob, _rate, &err);
    }
    if (err == NULL) {
        ok = VSSpeechSetVolume((VSSpeechRef)_speechJob, _volume, &err);
    }
    if (err == NULL && _synthesizerFlags.willUseInput) {
        VSSpeechSetMaintainsInput((VSSpeechRef)_speechJob, true);
    }
    if (err == NULL) {
        if (url == nil) {
            ok = VSSpeechStart((VSSpeechRef)_speechJob, false, &err);
        } else {
            ok = VSSpeechGenerateToFile((VSSpeechRef)_speechJob, (CFStringRef)[url path], &err);
        }
    }
    if (err != NULL || !ok) {
        CFRelease((VSSpeechRef)_speechJob);
        _speechJob = NULL;
    }
    return [(NSError *)err autorelease];
}

- (NSError *)pauseSpeakingAtNextBoundary:(int)boundary {
    return [self pauseSpeakingAtNextBoundary:boundary synchronously:NO];
}

- (NSError *)pauseSpeakingAtNextBoundary:(int)boundary synchronously:(BOOL)synchronously {
    CFErrorRef err = NULL;
    if (_speechJob == NULL) {
        err = VSErrorCreate(kCFAllocatorDefault, kVSErrorDomain, VSErrorInvalidState, CFSTR("not currently speaking"));
    } else {
        VSSpeechPauseAtNextMark((VSSpeechRef)_speechJob, (boundary == 1) ? 1U : 0U, synchronously ? true : false, &err);
    }
    return [(NSError *)err autorelease];
}

- (NSError *)stopSpeakingAtNextBoundary:(int)boundary {
    return [self stopSpeakingAtNextBoundary:boundary synchronously:NO];
}

- (NSError *)stopSpeakingAtNextBoundary:(int)boundary synchronously:(BOOL)synchronously {
    CFErrorRef err = NULL;
    if (_speechJob == NULL) {
        err = VSErrorCreate(kCFAllocatorDefault, kVSErrorDomain, VSErrorInvalidState, CFSTR("not currently speaking"));
    } else {
        VSSpeechStopAtNextMark((VSSpeechRef)_speechJob, (boundary == 1) ? 1U : 0U, synchronously ? true : false, &err);
    }
    return [(NSError *)err autorelease];
}

- (NSError *)continueSpeaking {
    CFErrorRef err = NULL;
    if (_speechJob == NULL) {
        err = VSErrorCreate(kCFAllocatorDefault, kVSErrorDomain, VSErrorInvalidState, CFSTR("no active speech job"));
    } else {
        VSSpeechContinue((VSSpeechRef)_speechJob, &err);
    }
    return [(NSError *)err autorelease];
}

- (BOOL)isSpeaking {
    return (_speechJob != NULL && VSSpeechIsActive((VSSpeechRef)_speechJob)) ? YES : NO;
}

- (NSString *)speechString {
    if (_speechJob == NULL) {
        return nil;
    }
    return [(NSString *)VSSpeechCopyText((VSSpeechRef)_speechJob) autorelease];
}

- (float)rate {
    return _rate;
}

- (NSError *)setRate:(float)rate {
    CFErrorRef err = NULL;
    if (_rate != rate) {
        if (_speechJob == NULL || VSSpeechSetRate((VSSpeechRef)_speechJob, rate, &err)) {
            _rate = rate;
        }
    }
    return [(NSError *)err autorelease];
}

- (float)minimumRate {
    return 0.5f;
}

- (float)maximumRate {
    return 4.0f;
}

- (float)pitch {
    return _pitch;
}

- (NSError *)setPitch:(float)pitch {
    CFErrorRef err = NULL;
    if (_pitch != pitch) {
        if (_speechJob == NULL || VSSpeechSetPitch((VSSpeechRef)_speechJob, pitch, &err)) {
            _pitch = pitch;
        }
    }
    return [(NSError *)err autorelease];
}

- (float)volume {
    return _volume;
}

- (NSError *)setVolume:(float)volume {
    CFErrorRef err = NULL;
    if (volume < 0.0f || volume > 1.0f) {
        err = VSErrorCreate(kCFAllocatorDefault, kVSErrorDomain, VSErrorBadParameter, CFSTR("volume must be between 0 and 1"));
    } else if (_volume != volume) {
        if (_speechJob == NULL || VSSpeechSetVolume((VSSpeechRef)_speechJob, volume, &err)) {
            _volume = volume;
        }
    }
    return [(NSError *)err autorelease];
}

- (NSString *)voice {
    if (_voice != nil) {
        return _voice;
    }
    NSArray *voices = [[self class] availableVoices];
    return [voices count] > 0 ? [voices objectAtIndex:0] : nil;
}

- (void)setVoice:(NSString *)voice {
    if (_voice != voice) {
        [_voice release];
        _voice = [voice retain];
    }
}

- (void)setMaintainPersistentConnection:(BOOL)maintain {
    if (maintain == YES) {
        if (_keepAlive == NULL) {
            _keepAlive = VSKeepAliveCreate(kCFAllocatorDefault, 2);
        }
        VSKeepAliveMaintain((VSKeepAliveRef)_keepAlive);
    } else {
        if (_keepAlive != NULL) {
            VSKeepAliveCancel((VSKeepAliveRef)_keepAlive);
            CFRelease((VSKeepAliveRef)_keepAlive);
            _keepAlive = NULL;
        }
    }
}

- (void)_handleSpeechStarted:(VSSpeechRef)speech {
    if (_speechJob == speech && _synthesizerFlags.delegateStart) {
        [_delegate speechSynthesizerDidStartSpeaking:self];
    }
}

- (void)_handleSpeechPaused:(VSSpeechRef)speech {
    if (_speechJob == speech && _synthesizerFlags.delegatePause) {
        [_delegate speechSynthesizerDidPauseSpeaking:self];
    }
}

- (void)_handleSpeechContinued:(VSSpeechRef)speech {
    if (_speechJob == speech && _synthesizerFlags.delegateContinue) {
        [_delegate speechSynthesizerDidContinueSpeaking:self];
    }
}

- (void)_handleSpeech:(VSSpeechRef)speech completed:(BOOL)completed withError:(NSError *)error {
    if (_speechJob == speech) {
        if (_synthesizerFlags.delegateFinish) {
            [_delegate speechSynthesizer:self didFinishSpeaking:completed withError:error];
        }
        if (_speechJob != NULL && _speechJob == speech) {
            CFRelease((VSSpeechRef)_speechJob);
            _speechJob = NULL;
        }
    }
}

- (void)_handleSpeech:(VSSpeechRef)speech willSpeakMarkType:(int)markType inRange:(NSRange)range {
    (void)markType;
    if (_speechJob == speech && _synthesizerFlags.delegateWillSpeak) {
        [_delegate speechSynthesizer:self willSpeakRangeOfSpeechString:range];
    }
}

@end
