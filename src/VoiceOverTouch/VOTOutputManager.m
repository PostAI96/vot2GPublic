/* VOT2G: VOTOutputManager, the singleton that queues output requests and owns the three output
 * components (0 speech, 1 sound, 2 text) and the request runner (3GS vot 0x3ff8-0x4dd4).
 *
 * Interruption rules (from -_handleProcessRequest:): a new request normally empties the queue and
 * goes first. It is appended instead when it "does not interrupt" and something is running, or when
 * the last request "should not be interrupted" and the new one does not "interrupt everything";
 * after more than 3 such appends the next request interrupts anyway. */
#include "VOTInternal.h"

static VOTOutputManager *sOutputManager = nil;

@implementation VOTOutputManager

+ (VOTOutputManager *)outputManager {
    return sOutputManager;
}

- (void)alterVoiceOverVolume:(BOOL)flag {
    (void)flag;
}

- (void)playSoundFast:(NSString *)soundPath {
    if ([VOTSharedWorkspace AXInspectorEnabled]) {
        return;
    }
    VOT2GDebugLog(@"VOT2G: sound %@", soundPath);   /* VOT2G (M5): flag-gated trace */
    VOTOutputAction *action = [[VOTOutputAction allocWithZone:NULL] initWithSoundPath:soundPath];
    [(VOTOutputSoundComponent *)[self componentForType:kVOTOutputComponentSound] playSoundFast:action];
    [action release];
}

- (void)speakSimpleString:(NSString *)string {
    if ([string length] == 0) {
        return;
    }
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:string];
    [request send];
    [request release];
}

- (BOOL)isSpeaking {
    return [(VOTOutputSpeechComponent *)[self componentForType:kVOTOutputComponentSpeech] isSpeaking];
}

- (BOOL)isPaused {
    return [(VOTOutputSpeechComponent *)[self componentForType:kVOTOutputComponentSpeech] isPaused];
}

- (void)stopSpeakingAtBoundary:(int)boundary allRequests:(BOOL)allRequests {
    [(VOTOutputSpeechComponent *)[self componentForType:kVOTOutputComponentSpeech] stopSpeakingAtBoundary:boundary allRequests:allRequests];
}

- (void)stopSpeakingAtBoundary:(int)boundary {
    [self stopSpeakingAtBoundary:boundary allRequests:NO];
}

- (void)continueSpeaking {
    [(VOTOutputSpeechComponent *)[self componentForType:kVOTOutputComponentSpeech] continueSpeaking];
}

- (void)pauseSpeakingAtBoundary:(int)boundary {
    [(VOTOutputSpeechComponent *)[self componentForType:kVOTOutputComponentSpeech] pauseSpeakingAtBoundary:boundary];
}

- (void)setRate:(float)rate {
    [(VOTOutputSpeechComponent *)[self componentForType:kVOTOutputComponentSpeech] setRate:rate];
}

- (void)resetSpeechRate {
    _cachedRate = FLT_MAX;
    [self setRate:[self defaultSpeechRate]];
}

/* The components always play at full volume (the 3GS asks -isAudioRoutedToSpeaker and then sets
 * 1.0 on both paths, disassembly 0x4284/0x428a); the requested level is only remembered in the
 * Volume preference. */
- (void)setVolume:(float)volume {
    VOTOutputSpeechComponent *speech = [self componentForType:kVOTOutputComponentSpeech];
    VOTOutputSoundComponent *sound = [self componentForType:kVOTOutputComponentSound];
    float componentVolume = [VOTSharedWorkspace isAudioRoutedToSpeaker] ? 1.0f : 1.0f;
    [speech setVolume:componentVolume];
    [sound setVolume:componentVolume];
    [[VOTConfiguration rootConfiguration] setPreference:[NSNumber numberWithFloat:volume] forKey:@"Volume"];
}

- (float)volume {
    return [(VOTOutputSpeechComponent *)[self componentForType:kVOTOutputComponentSpeech] volume];
}

/* Volume preference, or the system's active category volume (1.0 if that cannot be read). */
- (void)updateVolume {
    float volume = [[[VOTConfiguration rootConfiguration] preferenceForKey:@"Volume"] floatValue];
    if (volume == 0.0f) {
        NSString *category = nil;
        float systemVolume = 0.0f;
        if ([[AVSystemController sharedAVSystemController] getActiveCategoryVolume:&systemVolume andName:&category]) {
            volume = systemVolume;
        } else {
            volume = 1.0f;
        }
    }
    [self setVolume:volume];
}

- (void)synchVolumeWithSystem {
    [[VOTConfiguration rootConfiguration] setPreference:nil forKey:@"Volume"];
    [self updateVolume];
}

- (id)componentForType:(int)type {
    return [_components objectForIndex:(unsigned long)type];
}

/* Called by the runner when a request is done: event 3 on the manager's thread. */
- (void)finishedOutputRequest:(VOTOutputRequest *)request {
    NSNumber *type = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTOutputEventRequestFinished];
    SCRCIndexMap *event = [[SCRCIndexMap allocWithZone:NULL] init];
    [event setObject:type forIndex:kVOTEventKeyType];
    [event setObject:request forIndex:kVOTEventKeyObject];
    [type release];
    [self performSelector:@selector(handleEvent:) withThreadKey:self count:1 objects:event];
    [event release];
}

- (void)_handleRequestFinished:(SCRCIndexMap *)event {
    VOTOutputRequest *request = [event objectForIndex:kVOTEventKeyObject];
    [[request completionDelegate] outputRequestFinished:request];
    _lastRequestShouldNotBeInterrupted = NO;
    _numberOfRequestSinceLastUninterruptable = 0;
    _requestIsRunning = NO;
    [self _dispatchNextQueuedRequest];
}

- (void)handleEvent:(SCRCIndexMap *)event {
    switch ([[event objectForIndex:kVOTEventKeyType] unsignedIntValue]) {
        case kVOTOutputEventProcessRequest:
            [self _handleProcessRequest:event];
            break;
        case kVOTOutputEventRequestFinished:
            [self _handleRequestFinished:event];
            break;
        default:
            break;
    }
}

+ (VOTOutputRequest *)createRequest {
    return [[VOTOutputRequest allocWithZone:NULL] init];
}

+ (void)initialize {
    if ([VOTOutputManager class] == self) {
        sOutputManager = [[VOTOutputManager allocWithZone:NULL] init];
    }
}

- (id)init {
    self = [super init];
    if (self != nil) {
        _queueLock = [[NSLock allocWithZone:NULL] init];
        _cachedRate = FLT_MAX;
        _queuedOutputRequests = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
        _requestRunners = [[NSMutableArray allocWithZone:NULL] init];
        VOTOutputRequestRunner *runner = [[VOTOutputRequestRunner allocWithZone:NULL] init];
        [_requestRunners addObject:runner];
        [runner release];

        _components = [[SCRCIndexMap allocWithZone:NULL] init];
        VOTOutputComponent *component = [[VOTOutputSpeechComponent allocWithZone:NULL] init];
        if (component != nil) {
            [_components setObject:component forIndex:kVOTOutputComponentSpeech];
            [component release];
        }
        component = [[VOTOutputSoundComponent allocWithZone:NULL] init];
        if (component != nil) {
            [_components setObject:component forIndex:kVOTOutputComponentSound];
            [component release];
        }
        component = [[VOTOutputTextComponent allocWithZone:NULL] init];
        if (component != nil) {
            [_components setObject:component forIndex:kVOTOutputComponentText];
            [component release];
        }
        [self resetSpeechRate];
        [self updateVolume];
    }
    return self;
}

- (void)dealloc {
    [_queueLock lock];
    if (_queuedOutputRequests != NULL) {
        CFRelease(_queuedOutputRequests);
    }
    NSLock *lock = _queueLock;
    _queueLock = nil;
    [lock autorelease];
    [lock unlock];
    [_requestRunners release];
    [super dealloc];
}

- (void)_handleProcessRequest:(SCRCIndexMap *)event {
    if ([VOTSharedWorkspace AXInspectorEnabled]) {
        return;
    }
    VOTOutputRequest *request = [event objectForIndex:kVOTEventKeyObject];
    [_queueLock lock];
    BOOL append = NO;
    if ([request doesNotInterrupt] && _requestIsRunning) {
        append = YES;
    } else if (_lastRequestShouldNotBeInterrupted && ![request interruptsEverything]) {
        append = YES;
    }
    if (append && _numberOfRequestSinceLastUninterruptable > 3) {
        append = NO;
    }
    if (append) {
        CFArrayAppendValue(_queuedOutputRequests, request);
        if (_lastRequestShouldNotBeInterrupted) {
            _numberOfRequestSinceLastUninterruptable++;
        }
        [_queueLock unlock];
        return;
    }
    CFArrayRemoveAllValues(_queuedOutputRequests);
    CFArrayInsertValueAtIndex(_queuedOutputRequests, 0, request);
    [_queueLock unlock];
    [self _dispatchNextQueuedRequest];
}

- (void)_dispatchNextQueuedRequest {
    VOTOutputRequestRunner *runner = [_requestRunners objectAtIndex:0];
    [_queueLock lock];
    if (CFArrayGetCount(_queuedOutputRequests) < 1) {
        [_queueLock unlock];
        return;
    }
    VOTOutputRequest *request = [(id)CFArrayGetValueAtIndex(_queuedOutputRequests, 0) retain];
    CFArrayRemoveValueAtIndex(_queuedOutputRequests, 0);
    [runner setIsActive:YES];
    _lastRequestShouldNotBeInterrupted = [request cannotBeInterrupted];
    [_queueLock unlock];
    if (request != nil) {
        [runner runOutputRequest:request];
        [request release];
        _requestIsRunning = YES;
    }
}

/* VoiceOver's rate scale: 1.8 * the Settings slider value (0..1, default 0.32) + 0.7. */
- (float)defaultSpeechRate {
    if (_cachedRate == FLT_MAX) {
        _cachedRate = _AXSVoiceOverTouchSpeakingRate();
    }
    float rate = _cachedRate * 1.8f + 0.7f;
    if (rate == 0.0f) {
        rate = 2.0f;
    }
    return rate;
}

/* Lower-case ICU name of a character ("latin small letter a"), or NULL. Names that start with "<"
 * (ICU's placeholders for unnamed code points) are rejected. */
+ (CFStringRef)copyUnicodeDescriptionStringForCharacter:(int)character {
    char buffer[500];
    int error = 0;
    int32_t length = u_charName((UChar32)character, 2 /* U_EXTENDED_CHAR_NAME */, buffer, (int32_t)sizeof(buffer), &error);
    if (length < 1 || error != 0) {
        return NULL;
    }
    CFStringRef name = CFStringCreateWithCString(kCFAllocatorDefault, buffer, kCFStringEncodingUTF8);
    if (name == NULL) {
        return NULL;
    }
    CFMutableStringRef result = NULL;
    if (CFStringCompareWithOptions(name, CFSTR("<"), CFRangeMake(0, 1), 0) != kCFCompareEqualTo) {
        result = CFStringCreateMutableCopy(kCFAllocatorDefault, 0, name);
        CFStringLowercase(result, CFLocaleGetSystem());
    }
    CFRelease(name);
    return result;
}

@end
