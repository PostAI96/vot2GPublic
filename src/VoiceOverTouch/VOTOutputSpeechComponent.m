/* VOT2G: VOTOutputSpeechComponent, the output component that speaks (3GS vot 0xc9d4-0xfa80), and the
 * NSValue (VOTSortAdditions) category its text processing sorts ranges with (0xdac0).
 *
 * Threads:
 *  - The request runner's thread calls -performAction:owner: (VOTOutputComponent). That runs
 *    -preprocessAction:, so ALL the text rewriting below (punctuation names, times, phone numbers,
 *    IP addresses, pauses) happens on the runner's thread, then queues event 6 for -handleEvent:.
 *  - Everything else runs on the component's own SCRCThread, _speechThread: both
 *    -performSelector:withThreadKey:... overrides send work there instead of to a thread keyed by
 *    the component. -handleEvent: (perform, stop, pause, continue), -_initializeSynthesizer,
 *    -_setRate: and -_setVolume: run there, and so do the VSSpeechSynthesizer delegate callbacks,
 *    which VoiceServices delivers on the run loop of the thread that started the speech.
 *  - -stopSpeakingAtBoundary:..., -pauseSpeakingAtBoundary:, -continueSpeaking, -setRate: and
 *    -setVolume: may be called from any thread: they only queue work. -isSpeaking, -isPaused and
 *    -volume read the current state directly.
 *
 * A speech action is synchronous (synchronization bit 0): the runner waits until
 * -speechSynthesizer:didFinishSpeaking:withError: reports it back with -notifyActionComplete:.
 *
 * Resources come from the main bundle (VoiceOverTouch.app): VOTOutputTextProcessing.plist,
 * VOTLanguageToLocale.plist, VOTLanguageExceptions.plist, VOTEmojiCharacters.plist and the
 * VOTOutputPunctuation and VOTLocalizedStrings strings tables. */
#include "VOTInternal.h"
#include "VOTSpeechExtras.h"

/* Values of kVOTEventKeyType handled by -handleEvent: besides kVOTOutputEventPerformAction (6). */
enum {
    kVOTOutputEventStopSpeaking     = 7,   /* -stopSpeakingAtBoundary:allRequests: */
    kVOTOutputEventPauseSpeaking    = 8,   /* -pauseSpeakingAtBoundary: */
    kVOTOutputEventContinueSpeaking = 9,   /* -continueSpeaking */
};

/* SCRCIndexMap keys of the stop/pause events. */
enum {
    kVOTEventKeyBoundary         = 11,   /* NSNumber: boundary; 1 = next word boundary, else immediately
                                          * (same number as kVOTEventKeyCompletedAction, other events) */
    kVOTEventKeyStopAllRequests  = 22,   /* NSNumber BOOL: stop even an action that cannot be interrupted */
};

/* VOTOutputAction variants read only by this component. */
enum {
    kVOTVariantSpeechFinishedDelegate = 0x10,   /* told -speechSynthesizer:didFinishSpeaking:withError: */
    kVOTVariantSpeechRangeDelegate    = 0x11,   /* told -speechSynthesizer:willSpeakRangeOfSpeechString: */
    kVOTVariantSpeaksWhenMuted        = 0x17,   /* spoken even while speech is muted ("VoiceOver muted") */
    kVOTVariantWebContent             = 0x18,   /* from web content: no "unpronounceable" for an unknown language */
};

/* SCRCThread cancel masks: queueing a task drops the queued tasks whose mask shares a bit with it. */
enum {
    kVOTSpeechCancelMaskVolume  = 0x00100000,   /* -setVolume: */
    kVOTSpeechCancelMaskControl = 0x00200000,   /* stop, pause, continue */
    kVOTSpeechCancelMaskRate    = 0x00400000,   /* -setRate: */
    kVOTSpeechCancelMaskAll     = 0xffffffffU,  /* what VOTOutputComponent asks for ... */
    kVOTSpeechCancelMaskAction  = 0xffafffffU,  /* ... and what is used: keeps queued rate/volume changes */
};

/* Punctuation verbosity levels in VOTOutputTextProcessing.plist (VOTPunctuationVerbosenessLevels:
 * dictionaries "0".."3", character -> kind). A table loaded "with level n" holds levels 0..n. */
enum {
    kVOTPunctuationLevelWords   = 1,   /* _wordPunctuationTable: symbols named inside text */
    kVOTPunctuationLevelLetters = 3,   /* _letterPunctuationTable: a character spoken on its own */
};

/* Kinds in the level dictionaries: 1, 2, 3 = speak the VOTOutputPunctuation name, 4 = silent. */
enum {
    kVOTPunctuationKindSilent = 4,
};

enum {
    kVOTLiteralSearch = 2,                  /* NSLiteralSearch */
    kVOTEmojiFirstCharacter = 0xe000,       /* the private-use emoji named in VOTEmojiCharacters.plist */
    kVOTEmojiLastCharacter  = 0xe600,
    kVOTNoBreakSpace        = 0x00a0,
};

/* Embedded TTS commands (ESC \pause=n\ is a pause of n ms). */
#define kVOTPause20   @"\x1b\\pause=20\\"
#define kVOTPause300  @"\x1b\\pause=300\\"
#define kVOTPause400  @"\x1b\\pause=400\\"
#define kVOTPause800  @"\x1b\\pause=800\\"

#define kVOTPunctuationTable   @"VOTOutputPunctuation"
#define kVOTUnicodeHexPrefix   @"UnicodeHex."

/* Compiled lazily, kept for the life of the process (3GS __bss 0x2a2e0-0x2a2f4). */
static URegularExpression *sEmailExpression = NULL;       /* 0x2a2e0 */
static URegularExpression *sURLExpression = NULL;         /* 0x2a2e4 */
static URegularExpression *sTelephoneExpression = NULL;   /* 0x2a2e8 */
static URegularExpression *sIPv6Expression = NULL;        /* 0x2a2ec */
static URegularExpression *sIPv4Expression = NULL;        /* 0x2a2f0 */
static URegularExpression *sTimeExpression = NULL;        /* 0x2a2f4 */

/* The 3GS compiles each pattern from a fresh NSString copy of the constant. */
static URegularExpression *VOTCreateRegularExpression(NSString *pattern) {
    NSString *copy = [[NSString allocWithZone:NULL] initWithString:pattern];
    URegularExpression *expression = [SCRCRegularExpression createRegularExpressionFromString:copy];
    [copy release];
    return expression;
}

@interface VOTOutputSpeechComponent ()
@property (nonatomic, readonly) BOOL isPaused;
@property (nonatomic, readonly) BOOL isSpeaking;
- (void)speechSynthesizer:(VSSpeechSynthesizer *)synthesizer didFinishSpeaking:(BOOL)finished withError:(NSError *)error;
- (void)speechSynthesizer:(VSSpeechSynthesizer *)synthesizer willSpeakRangeOfSpeechString:(NSRange)range;
- (void)_handlePerformAction:(SCRCIndexMap *)event;
- (void)_speakAsNormalText:(VOTOutputAction *)action;
- (void)_speakAsLiteralText:(VOTOutputAction *)action;
- (void)_formatTimeDuration:(NSMutableString *)text didMatch:(BOOL *)didMatch;
- (void)_formatExplicitTimeDuration:(NSMutableString *)text isMMSS:(BOOL)isMMSS;
- (void)_formatIPAddress:(NSMutableString *)text;
- (void)_formatTelephoneNumber:(NSMutableString *)text;
- (void)_applyTelephoneFormatting:(NSMutableString *)text withRanges:(NSArray *)ranges;
- (void)_insertLongerPausesForSymbol:(NSString *)symbol withText:(NSMutableString *)text;
- (BOOL)_stringMatchesSpecialCases:(NSString *)text forSymbol:(NSString *)symbol ranges:(NSArray **)ranges;
- (void)_replaceEmbeddedTTSCommands:(NSMutableString *)text;
- (void)_replaceHintMarkerWithText:(NSMutableString *)text;
- (void)_handleStopSpeaking:(SCRCIndexMap *)event;
- (void)_handleContinueSpeaking:(SCRCIndexMap *)event;
- (void)_handlePauseSpeaking:(SCRCIndexMap *)event;
- (void)_setRate:(NSNumber *)rate;
- (void)_setVolume:(NSNumber *)volume;
- (void)_loadPunctuationTable:(SCRCIndexMap *)table withLevel:(int)level;
- (void)_loadEmojiTable;
- (void)_initializeSynthesizer;
@end

@interface NSValue (VOTSortAdditions)
- (NSComparisonResult)compare:(id)other;
@end

/* ---- text helpers (plain C so the class keeps exactly the 3GS method list) ---- */

/* The character loop of -_speakAsNormalText: (0xea4c-0xeb1c): rebuilds the first `length`
 * characters of text, naming each word-level punctuation symbol (" name "), or giving the
 * language exception unpadded. In a phone context the PhoneContext names win ("pound", "star").
 * No-break space maps to a plain space without padding. As on the 3GS, `length` is the length
 * of the action's string before -_replaceEmbeddedTTSCommands: lengthened it, so text after an
 * expanded "[[" or "]]" is cut by one character per expansion. */
static void VOTNamePunctuation(NSMutableString *text, NSUInteger length, BOOL phoneContext,
                               SCRCIndexMap *wordTable, SCRCIndexMap *exceptions) {
    NSMutableString *spoken = [[NSMutableString allocWithZone:NULL] init];
    int index;
    for (index = 0; index < (int)length; index++) {
        unichar character = [text characterAtIndex:(NSUInteger)index];
        if (phoneContext) {
            NSString *phoneName = VOTLocalizedStringForCharacter(character, @"UnicodeHex.PhoneContext.",
                                                                 kVOTPunctuationTable);
            if (phoneName != nil) {
                [spoken appendFormat:@"%@%@ ", (index < 1) ? @"" : @" ", phoneName];
                continue;
            }
        }
        id name = [wordTable objectForIndex:character];
        BOOL padded = YES;
        if (name != nil && [exceptions count] != 0) {
            id exception = [exceptions objectForIndex:character];
            if (exception != nil) {
                name = exception;
                padded = NO;
            }
        }
        if (character == kVOTNoBreakSpace) {
            padded = NO;
        }
        if (name == nil) {
            [spoken appendFormat:@"%C", character];
        } else if (padded) {
            [spoken appendFormat:@" %@ ", name];
        } else {
            [spoken appendFormat:@"%@", name];
        }
    }
    [text setString:spoken];
    [spoken release];
}

/* The parts of [0, length) outside the sorted special ranges (URLs, e-mail addresses), from
 * -_insertLongerPausesForSymbol:withText: (0xef6a-0xf0bc). No special ranges: the whole text. */
static NSArray *VOTRangesOutside(NSArray *specialRanges, NSInteger length) {
    if ([specialRanges count] == 0) {
        return [NSArray arrayWithObject:[NSValue valueWithRange:NSMakeRange(0, (NSUInteger)length)]];
    }
    NSMutableArray *spans = [NSMutableArray array];
    NSInteger position = 0;
    for (NSValue *value in specialRanges) {
        NSRange range = [value rangeValue];
        if ((NSInteger)range.location - position > 0) {
            [spans addObject:[NSValue valueWithRange:NSMakeRange((NSUInteger)position, range.location - (NSUInteger)position)]];
        }
        position = (NSInteger)(range.location + range.length);
    }
    if (length > position) {
        [spans addObject:[NSValue valueWithRange:NSMakeRange((NSUInteger)position, (NSUInteger)(length - position))]];
    }
    return spans;
}

@implementation VOTOutputSpeechComponent

@synthesize isPaused = _isPaused;
@synthesize isSpeaking = _isSpeaking;

/* ---- life cycle ---- */

- (id)init {
    self = [super init];
    if (self != nil) {
        _speechThread = [[SCRCThread allocWithZone:NULL] init];
        [self performSelector:@selector(_initializeSynthesizer) withThreadKey:self count:0 objects:nil];
        _letterPunctuationTable = [[SCRCIndexMap allocWithZone:NULL] init];
        _wordPunctuationTable = [[SCRCIndexMap allocWithZone:NULL] init];
        _languageExceptions = [[SCRCIndexMap allocWithZone:NULL] init];
        [self _loadPunctuationTable:_letterPunctuationTable withLevel:kVOTPunctuationLevelLetters];
        [self _loadPunctuationTable:_wordPunctuationTable withLevel:kVOTPunctuationLevelWords];

        /* Symbols the current voice language says itself (VOTLanguageExceptions.plist, e.g. fr-FR
         * "#" -> "#"): character -> replacement. */
        _spokenLanguage = (NSString *)VSPreferencesCopyDefaultOutputLanguageIdentifierForUserPreferences();
        NSString *path = [[NSBundle mainBundle] pathForResource:@"VOTLanguageExceptions" ofType:@"plist"];
        NSDictionary *exceptions = [[NSDictionary dictionaryWithContentsOfFile:path] objectForKey:_spokenLanguage];
        for (NSString *key in exceptions) {
            unichar character = [key characterAtIndex:0];
            [_languageExceptions setObject:[exceptions objectForKey:key] forIndex:character];
        }
    }
    return self;
}

/* Runs on the speech thread (queued by -init). With speech muted at start-up no synthesizer is
 * made at all, so later speech goes to nil. -availableVoices is called for its side effect only. */
- (void)_initializeSynthesizer {
    if ([VOTSharedWorkspace speechMuted]) {
        return;
    }
    VSSpeechSynthesizer *previous = _synthesizer;
    [VSSpeechSynthesizer availableVoices];
    _synthesizer = [[VSSpeechSynthesizer allocWithZone:NULL] init];
    [_synthesizer setMaintainPersistentConnection:YES];
    /* An immutable dictionary in the NSMutableDictionary ivar, as on the 3GS (never mutated). */
    NSString *path = [[NSBundle mainBundle] pathForResource:@"VOTLanguageToLocale" ofType:@"plist"];
    _languageToLangLocale = (NSMutableDictionary *)[[NSDictionary allocWithZone:NULL] initWithContentsOfFile:path];
    [previous autorelease];
}

/* As on the 3GS, _currentAction and _currentOwner are not released (the component lives as long
 * as the output manager, i.e. the process). */
- (void)dealloc {
    [_emojiTable release];
    [_languageExceptions release];
    [_spokenLanguage release];
    [_languageToLangLocale release];
    [_wordPunctuationTable release];
    [_letterPunctuationTable release];
    [_speechThread setIsInvalid:YES];
    [_speechThread release];
    [_synthesizer release];
    [super dealloc];
}

/* ---- thread routing: work for "the thread keyed by this component" goes to _speechThread ---- */

/* Only the first object is passed on, as on the 3GS (every caller passes at most one). The wait
 * time is ignored; a cancel-everything mask spares queued -setRate:/-setVolume: tasks. */
- (double)performSelector:(SEL)selector withThreadKey:(id)key waitTime:(double)waitTime
               cancelMask:(unsigned long)cancelMask count:(unsigned long)count objects:(id)firstObject, ... {
    (void)key;
    (void)waitTime;
    if (cancelMask == kVOTSpeechCancelMaskAll) {
        cancelMask = kVOTSpeechCancelMaskAction;
    }
    return [_speechThread performSelector:selector onTarget:self cancelMask:cancelMask count:count objects:firstObject];
}

- (double)performSelector:(SEL)selector withThreadKey:(id)key count:(unsigned long)count objects:(id)firstObject, ... {
    (void)key;
    return [_speechThread performSelector:selector onTarget:self count:count objects:firstObject];
}

/* ---- control, callable from any thread ---- */

- (void)stopSpeakingAtBoundary:(int)boundary {
    [self stopSpeakingAtBoundary:boundary allRequests:NO];
}

- (void)stopSpeakingAtBoundary:(int)boundary allRequests:(BOOL)allRequests {
    if (![self isSpeaking]) {
        return;
    }
    NSNumber *boundaryNumber = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:(unsigned int)boundary];
    NSNumber *type = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTOutputEventStopSpeaking];
    SCRCIndexMap *event = [[SCRCIndexMap allocWithZone:NULL] init];
    [event setObject:boundaryNumber forIndex:kVOTEventKeyBoundary];
    [event setObject:type forIndex:kVOTEventKeyType];
    [event setObject:[NSNumber numberWithBool:allRequests] forIndex:kVOTEventKeyStopAllRequests];
    [self performSelector:@selector(handleEvent:) withThreadKey:self waitTime:kSCRCThreadNoWait
               cancelMask:kVOTSpeechCancelMaskControl count:1 objects:event];
    [event release];
    [boundaryNumber release];
    [type release];
}

- (void)continueSpeaking {
    SCRCIndexMap *event = [[SCRCIndexMap allocWithZone:NULL] init];
    [event setObject:[NSNumber numberWithUnsignedInt:kVOTOutputEventContinueSpeaking] forIndex:kVOTEventKeyType];
    [self performSelector:@selector(handleEvent:) withThreadKey:self waitTime:kSCRCThreadNoWait
               cancelMask:kVOTSpeechCancelMaskControl count:1 objects:event];
    [event release];
}

- (void)pauseSpeakingAtBoundary:(int)boundary {
    SCRCIndexMap *event = [[SCRCIndexMap allocWithZone:NULL] init];
    [event setObject:[NSNumber numberWithUnsignedInt:(unsigned int)boundary] forIndex:kVOTEventKeyBoundary];
    [event setObject:[NSNumber numberWithUnsignedInt:kVOTOutputEventPauseSpeaking] forIndex:kVOTEventKeyType];
    [self performSelector:@selector(handleEvent:) withThreadKey:self waitTime:kSCRCThreadNoWait
               cancelMask:kVOTSpeechCancelMaskControl count:1 objects:event];
    [event release];
}

- (void)setRate:(float)rate {
    [_speechThread performSelector:@selector(_setRate:) onTarget:self cancelMask:kVOTSpeechCancelMaskRate
                             count:1 objects:[NSNumber numberWithFloat:rate]];
}

- (void)_setRate:(NSNumber *)rate {
    float value = [rate floatValue];
    if (value != [_synthesizer rate]) {
        [_synthesizer setRate:value];
    }
}

- (float)volume {
    return [_synthesizer volume];
}

- (void)setVolume:(float)volume {
    [_speechThread performSelector:@selector(_setVolume:) onTarget:self cancelMask:kVOTSpeechCancelMaskVolume
                             count:1 objects:[NSNumber numberWithFloat:volume]];
}

- (void)_setVolume:(NSNumber *)volume {
    [_synthesizer setVolume:[volume floatValue]];
}

/* ---- events, on the speech thread ---- */

- (void)handleEvent:(SCRCIndexMap *)event {
    switch ([[event objectForIndex:kVOTEventKeyType] unsignedIntValue]) {
        case kVOTOutputEventPerformAction:
            [self _handlePerformAction:event];
            break;
        case kVOTOutputEventStopSpeaking:
            [self _handleStopSpeaking:event];
            break;
        case kVOTOutputEventPauseSpeaking:
            [self _handlePauseSpeaking:event];
            break;
        case kVOTOutputEventContinueSpeaking:
            [self _handleContinueSpeaking:event];
            break;
        default:
            break;
    }
}

/* An action that cannot be interrupted is only stopped when all requests are being stopped.
 * _userStopped makes the finish callback report the action as not completed. */
- (void)_handleStopSpeaking:(SCRCIndexMap *)event {
    if (![self isSpeaking]) {
        return;
    }
    if ([[_currentAction objectForVariant:kVOTVariantCannotBeInterrupted] boolValue] &&
        ![[event objectForIndex:kVOTEventKeyStopAllRequests] boolValue]) {
        return;
    }
    _userStopped = YES;
    _isPaused = NO;
    [_synthesizer stopSpeakingAtNextBoundary:([[event objectForIndex:kVOTEventKeyBoundary] unsignedIntValue] == 1)];
}

- (void)_handlePauseSpeaking:(SCRCIndexMap *)event {
    if (![self isSpeaking]) {
        return;
    }
    _isPaused = YES;
    [_synthesizer pauseSpeakingAtNextBoundary:([[event objectForIndex:kVOTEventKeyBoundary] unsignedIntValue] == 1)];
}

- (void)_handleContinueSpeaking:(SCRCIndexMap *)event {
    (void)event;
    [_synthesizer continueSpeaking];
    _isPaused = NO;
}

/* Event 6 {14: action, 13: owner (the runner), 15: request language}. With speech muted only a
 * kVOTVariantSpeaksWhenMuted action is spoken; the others are dropped without a completion
 * notification (as on the 3GS: the runner keeps waiting until the next request replaces it).
 * The language picks a voice through VOTLanguageToLocale.plist ("en-gb" -> "en-GB", or the part
 * before "-"); an unknown one is spoken in en-US, prefixed "unpronounceable." unless the action
 * comes from web content. */
- (void)_handlePerformAction:(SCRCIndexMap *)event {
    VOTOutputAction *action = [event objectForIndex:kVOTEventKeyObject];
    if ([VOTSharedWorkspace speechMuted] && ![[action objectForVariant:kVOTVariantSpeaksWhenMuted] boolValue]) {
        return;
    }
    BOOL webContent = [[action objectForVariant:kVOTVariantWebContent] boolValue];
    id owner = [event objectForIndex:kVOTEventKeyOwner];
    NSString *language = [event objectForIndex:kVOTEventKeyLanguage];
    if (language == nil) {
        language = [action objectForVariant:kVOTVariantLanguage];
    }

    VOT2GDebugLog(@"VOT2G: speak \"%@\" (language %@, synthesizer %p)", [action string], language, _synthesizer);
    if ([_synthesizer isSpeaking]) {
        (void)CFAbsoluteTimeGetCurrent();   /* the 3GS takes a timestamp here and never uses it */
        [_synthesizer stopSpeakingAtNextBoundary:0 synchronously:YES];
    }
    [_currentAction release];
    _currentAction = [action retain];
    [_currentOwner release];
    _currentOwner = [owner retain];
    [_synthesizer setDelegate:self];
    _userStopped = NO;
    (void)CFAbsoluteTimeGetCurrent();       /* likewise unused */
    _isSpeaking = YES;

    if ([language length] == 0) {
        [_synthesizer startSpeakingString:[action string]];
        return;
    }

    NSString *string;
    NSString *lowercase = [language lowercaseString];
    NSString *languageCode = [_languageToLangLocale objectForKey:lowercase];
    if (languageCode == nil && [[_languageToLangLocale allKeys] containsObject:lowercase] && lowercase != nil) {
        languageCode = lowercase;           /* unreachable in practice: a listed key has a value */
    }
    if (languageCode != nil) {
        string = [action string];
    } else {
        NSRange dash = [lowercase rangeOfString:@"-"];
        if (dash.location != NSNotFound) {
            lowercase = [lowercase substringToIndex:dash.location];
        }
        languageCode = [_languageToLangLocale objectForKey:lowercase];
        string = [action string];
        if (languageCode == nil) {
            if (!webContent) {
                NSString *unpronounceable = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"unpronounceable", nil);
                string = [NSString stringWithFormat:@"%@. %@.", unpronounceable, string];
            }
            languageCode = @"en-US";
        }
    }
    [_synthesizer startSpeakingString:string toURL:nil withLanguageCode:languageCode];
}

/* ---- VSSpeechSynthesizerDelegate, on the speech thread ---- */

/* Reports the action to the runner: {11: action, 13: owner, 19: !_userStopped}. The action's
 * finished delegate is told first, with a nil synthesizer. */
- (void)speechSynthesizer:(VSSpeechSynthesizer *)synthesizer didFinishSpeaking:(BOOL)finished withError:(NSError *)error {
    (void)synthesizer;
    void *pool = NSPushAutoreleasePool(NULL);
    VOT2GDebugLog(@"VOT2G: speech finished %d (error %@, user stopped %d)", (int)finished, error, (int)_userStopped);
    VOTOutputAction *action = [_currentAction retain];
    id owner = [_currentOwner retain];
    id delegate = [action objectForVariant:kVOTVariantSpeechFinishedDelegate];
    if (delegate != nil && [delegate respondsToSelector:@selector(speechSynthesizer:didFinishSpeaking:withError:)]) {
        [delegate speechSynthesizer:nil didFinishSpeaking:finished withError:error];
    }
    if (([action synchronization] & 1) != 0) {
        SCRCIndexMap *info = [[SCRCIndexMap allocWithZone:NULL] init];
        [info setObject:action forIndex:kVOTEventKeyCompletedAction];
        [info setObject:owner forIndex:kVOTEventKeyOwner];
        [info setObject:[NSNumber numberWithBool:!_userStopped] forIndex:kVOTEventKeyActionSucceeded];
        [self notifyActionComplete:info];
        [info release];
    }
    [action release];
    [owner release];
    NSPopAutoreleasePool(pool);
    _isPaused = NO;
    _isSpeaking = NO;
}

- (void)speechSynthesizer:(VSSpeechSynthesizer *)synthesizer willSpeakRangeOfSpeechString:(NSRange)range {
    (void)synthesizer;
    void *pool = NSPushAutoreleasePool(NULL);
    if (SCRCLogMaskFleizach) {
        NSLog(@"will speak: %f", CFAbsoluteTimeGetCurrent());
    }
    id delegate = [_currentAction objectForVariant:kVOTVariantSpeechRangeDelegate];
    if (delegate != nil) {
        [delegate speechSynthesizer:nil willSpeakRangeOfSpeechString:range];
    }
    NSPopAutoreleasePool(pool);
}

/* ---- text processing, on the request runner's thread ---- */

/* A lone character is named ("comma", "pound sign") unless it is a duration; anything else goes
 * through the full text rules. */
- (void)preprocessAction:(VOTOutputAction *)action {
    BOOL isMMSS = [[action objectForVariant:kVOTVariantDurationMMSS] boolValue];
    BOOL isHHMM = [[action objectForVariant:kVOTVariantDurationHHMM] boolValue];
    if ([[action string] length] == 1 && !isHHMM && !isMMSS) {
        [self _speakAsLiteralText:action];
    } else {
        [self _speakAsNormalText:action];
    }
}

/* One character: its phone-context name, letter-level punctuation name or emoji name, padded
 * with spaces, or the language exception as is; otherwise the character itself. */
- (void)_speakAsLiteralText:(VOTOutputAction *)action {
    NSString *string = [action string];
    NSMutableString *spoken = [[NSMutableString allocWithZone:NULL] init];
    unichar character = [string characterAtIndex:0];
    NSString *name = nil;
    if ([[action objectForVariant:kVOTVariantPhoneContext] boolValue]) {
        name = VOTLocalizedStringForCharacter(character, @"UnicodeHex.PhoneContext.", kVOTPunctuationTable);
    }
    if (name == nil) {
        name = [_letterPunctuationTable objectForIndex:character];
        if (name == nil && character >= kVOTEmojiFirstCharacter && character <= kVOTEmojiLastCharacter) {
            if (_emojiTable == nil) {
                [self _loadEmojiTable];
            }
            NSString *key = [[NSString allocWithZone:NULL] initWithFormat:@"%@%04x", kVOTUnicodeHexPrefix, character];
            name = [_emojiTable objectForKey:key];
            [key release];
        }
    }

    if (name == nil) {
        [spoken appendString:string];
    } else {
        NSString *exception = nil;
        if ([_languageExceptions count] != 0) {
            exception = [_languageExceptions objectForIndex:character];
        }
        if (exception != nil) {
            [spoken appendString:exception];
        } else {
            [spoken appendString:@" "];
            [spoken appendString:name];
            [spoken appendString:@" "];
        }
    }
    [action setString:spoken];
    [spoken release];
}

/* The text rules, in the 3GS order. Any exception (e.g. a range that runs past the end) leaves the
 * action's string as it was. */
- (void)_speakAsNormalText:(VOTOutputAction *)action {
    NSString *string = [action string];
    if ([string length] == 0) {
        return;
    }
    NSMutableString *text = [[NSMutableString allocWithZone:NULL] initWithString:string];
    @try {
        BOOL phoneContext = [[action objectForVariant:kVOTVariantPhoneContext] boolValue];
        [self _replaceEmbeddedTTSCommands:text];
        VOTNamePunctuation(text, [string length], phoneContext, _wordPunctuationTable, _languageExceptions);
        [self _formatIPAddress:text];

        BOOL didFormatTime = NO;
        BOOL isClockTime = [[action objectForVariant:kVOTVariantClockTime] boolValue];
        BOOL isDate = [[action objectForVariant:kVOTVariantDate] boolValue];
        BOOL isNumber = [[action objectForVariant:kVOTVariantNumber] boolValue];
        BOOL isMMSS = [[action objectForVariant:kVOTVariantDurationMMSS] boolValue];
        BOOL isHHMM = [[action objectForVariant:kVOTVariantDurationHHMM] boolValue];
        BOOL isPhoneNumber = [[action objectForVariant:kVOTVariantPhoneNumber] boolValue];
        if (isPhoneNumber) {
            NSArray *wholeText = [[NSArray allocWithZone:NULL] initWithObjects:
                                  [NSValue valueWithRange:NSMakeRange(0, [text length])], nil];
            [self _applyTelephoneFormatting:text withRanges:wholeText];
            [wholeText release];
        } else if (isHHMM || isMMSS) {
            [self _formatExplicitTimeDuration:text isMMSS:isMMSS];
            didFormatTime = YES;
        } else if (!isDate && !isClockTime) {
            [self _formatTimeDuration:text didMatch:&didFormatTime];
        }
        if (isClockTime && [text rangeOfString:@"."].location != NSNotFound) {
            [text replaceOccurrencesOfString:@"." withString:@":" options:0 range:NSMakeRange(0, [text length])];
        }
        if (!isDate && !isClockTime && !didFormatTime && !isNumber && !isPhoneNumber) {
            [self _formatTelephoneNumber:text];
        }
        [self _replaceHintMarkerWithText:text];
        [self _insertLongerPausesForSymbol:@"," withText:text];
        [self _insertLongerPausesForSymbol:@"." withText:text];
        [self _insertLongerPausesForSymbol:@"\n" withText:text];
    } @catch (NSException *exception) {
        NSLog(@"Error processing text: %@ %@", string, exception);
        [text release];
        text = [string copyWithZone:NULL];
    }
    [action setString:text];
    [text release];
}

/* "[[" and "]]" would start/end an embedded synthesizer command: split them. */
- (void)_replaceEmbeddedTTSCommands:(NSMutableString *)text {
    [text replaceOccurrencesOfString:@"[[" withString:@"[ [" options:0 range:NSMakeRange(0, [text length])];
    [text replaceOccurrencesOfString:@"]]" withString:@"] ]" options:0 range:NSMakeRange(0, [text length])];
}

/* The marker VOTElement puts before an element's hint becomes a long pause. */
- (void)_replaceHintMarkerWithText:(NSMutableString *)text {
    [text replaceOccurrencesOfString:@"....HINT...." withString:kVOTPause800 options:0 range:NSMakeRange(0, [text length])];
}

/* "h:mm" (with an optional am/pm or control character after it). Matches carrying "AM"/"PM" (as
 * VOTLocalizedStrings spells them, any case) are left alone; the others are read as
 * "<pause> h : mm <pause>". *didMatch says whether anything matched. */
- (void)_formatTimeDuration:(NSMutableString *)text didMatch:(BOOL *)didMatch {
    *didMatch = NO;
    if (sTimeExpression == NULL) {
        sTimeExpression = VOTCreateRegularExpression(@"\\b([0-9]{1,2}:[0-9]{2})\\s?(am|pm|AM|PM|[:cntrl:])?");
    }
    NSArray *ranges = [SCRCRegularExpression matchedRangesForString:text withRegularExpression:sTimeExpression];
    if ([ranges count] == 0) {
        return;
    }
    *didMatch = YES;
    NSMutableString *result = [NSMutableString string];
    NSInteger length = (NSInteger)[text length];
    NSInteger position = 0;
    for (NSValue *value in ranges) {
        NSRange range = [value rangeValue];
        if ((NSUInteger)position != range.location) {
            [result appendString:[text substringWithRange:NSMakeRange((NSUInteger)position, range.location - (NSUInteger)position)]];
        }
        position = (NSInteger)(range.location + range.length);
        NSString *match = [text substringWithRange:range];
        NSString *piece = match;
        NSString *am = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"AM", @"AM");
        if ([match rangeOfString:am options:NSCaseInsensitiveSearch].location == NSNotFound) {
            NSString *pm = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"PM", @"PM");
            if ([match rangeOfString:pm options:NSCaseInsensitiveSearch].location == NSNotFound) {
                NSRange colon = [match rangeOfString:@":"];
                NSString *hours = [match substringToIndex:colon.location];
                NSString *minutes = [match substringFromIndex:colon.location + 1];
                [result appendString:kVOTPause300];
                [result appendFormat:@"%@ : %@", hours, minutes];
                piece = kVOTPause300;
            }
        }
        [result appendString:piece];
    }
    if (position < length) {
        [result appendString:[text substringFromIndex:(NSUInteger)position]];
    }
    [text setString:result];
}

/* A duration given as "h:mm" or "m" (HHMM), or "h:mm:ss", "m:ss" or "s" (MMSS), spoken as
 * "1 hour 5 minutes" (VOTFormatTimeDuration). Other shapes are left alone. */
- (void)_formatExplicitTimeDuration:(NSMutableString *)text isMMSS:(BOOL)isMMSS {
    NSArray *parts = [text componentsSeparatedByString:@":"];
    NSUInteger count = [parts count];
    int seconds;
    if (isMMSS) {
        if (count == 3) {
            seconds = [[parts objectAtIndex:0] integerValue] * 3600 + [[parts objectAtIndex:1] integerValue] * 60 +
                      [[parts objectAtIndex:2] integerValue];
        } else if (count == 2) {
            seconds = [[parts objectAtIndex:0] integerValue] * 60 + [[parts objectAtIndex:1] integerValue];
        } else if (count == 1) {
            seconds = [[parts objectAtIndex:0] integerValue];
        } else {
            return;
        }
    } else {
        if (count == 2) {
            seconds = [[parts objectAtIndex:0] integerValue] * 3600 + [[parts objectAtIndex:1] integerValue] * 60;
        } else if (count == 1) {
            seconds = [[parts objectAtIndex:0] integerValue] * 60;
        } else {
            return;
        }
    }
    if (seconds != -1) {
        [text setString:VOTFormatTimeDuration(seconds)];
    }
}

/* IPv4 and IPv6 addresses: "." becomes "<pause> dot <pause>" (UnicodeHex.Alternate1.002e) and
 * ":" becomes " : ". The two match lists are joined unsorted, as on the 3GS. */
- (void)_formatIPAddress:(NSMutableString *)text {
    if (sIPv4Expression == NULL) {
        sIPv4Expression = VOTCreateRegularExpression(@"\\b([0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3})\\b");
        sIPv6Expression = VOTCreateRegularExpression(@"\\b((?:[0-9a-fA-F]{0,4}:){5,7}[0-9A-Fa-f]{0,4})\\b");
    }
    NSArray *ranges = [SCRCRegularExpression matchedRangesForString:text withRegularExpression:sIPv4Expression];
    ranges = [ranges arrayByAddingObjectsFromArray:
              [SCRCRegularExpression matchedRangesForString:text withRegularExpression:sIPv6Expression]];
    if ([ranges count] == 0) {
        return;
    }
    NSMutableString *result = [NSMutableString string];
    NSInteger length = (NSInteger)[text length];
    NSInteger position = 0;
    for (NSValue *value in ranges) {
        NSRange range = [value rangeValue];
        if ((NSUInteger)position != range.location) {
            [result appendString:[text substringWithRange:NSMakeRange((NSUInteger)position, range.location - (NSUInteger)position)]];
        }
        position = (NSInteger)(range.location + range.length);
        NSMutableString *address = [[text substringWithRange:range] mutableCopyWithZone:NULL];
        NSString *dotName = VOTLocalizedStringForCharacter('.', @"UnicodeHex.Alternate1.", kVOTPunctuationTable);
        NSString *dot = [NSString stringWithFormat:@"%@ %@ %@", kVOTPause300, dotName, kVOTPause300];
        [address replaceOccurrencesOfString:@"." withString:dot options:NSCaseInsensitiveSearch
                                      range:NSMakeRange(0, [address length])];
        [address replaceOccurrencesOfString:@":" withString:@" : " options:NSCaseInsensitiveSearch
                                      range:NSMakeRange(0, [address length])];
        [result appendString:address];
        [address release];   /* VOT2G: the 3GS never releases this copy (leaked per address) */
    }
    if (position < length) {
        [result appendString:[text substringFromIndex:(NSUInteger)position]];
    }
    [text setString:result];
}

/* Anything that looks like a phone number is read digit by digit. */
- (void)_formatTelephoneNumber:(NSMutableString *)text {
    if (sTelephoneExpression == NULL) {
        sTelephoneExpression = VOTCreateRegularExpression(
            @"([+0-9]{6,15}|(((\\s?|\\b)([0-9]{2,3}\\s)?(\\(?[0-9]{3}\\)?)?(\\s|-))|\\s)?([0-9]{2,7})(-|\\s)([0-9]{2,7}))(\\s|\\b)");
    }
    NSArray *ranges = [SCRCRegularExpression matchedRangesForString:text withRegularExpression:sTelephoneExpression];
    if ([ranges count] != 0) {
        [self _applyTelephoneFormatting:text withRanges:ranges];
    }
}

/* Inside each range: digits are spoken one by one with a 20 ms pause, "(" and ")" are dropped,
 * a space becomes a 300 ms pause, "-" and named punctuation are followed by one, and other
 * characters are kept. Each range starts and ends with a 300 ms pause. */
- (void)_applyTelephoneFormatting:(NSMutableString *)text withRanges:(NSArray *)ranges {
    NSInteger length = (NSInteger)[text length];
    NSMutableString *result = [NSMutableString string];
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    NSInteger position = 0;
    for (NSValue *value in ranges) {
        NSRange range = [value rangeValue];
        if ((NSUInteger)position != range.location) {
            [result appendString:[text substringWithRange:NSMakeRange((NSUInteger)position, range.location - (NSUInteger)position)]];
        }
        position = (NSInteger)(range.location + range.length);
        NSMutableString *number = [NSMutableString stringWithString:kVOTPause300];
        NSInteger index;
        for (index = (NSInteger)range.location; index < position; index++) {
            unichar character = [text characterAtIndex:(NSUInteger)index];
            if ([digits characterIsMember:character]) {
                [number appendFormat:@"%C%@ ", character, kVOTPause20];
            } else if (character == '(' || character == ')') {
                /* dropped */
            } else if (character != '-' && character != ' ') {
                id name = [_letterPunctuationTable objectForIndex:character];
                if (name == nil) {
                    [number appendFormat:@"%C", character];
                } else {
                    [number appendFormat:@"%@%@ ", name, kVOTPause300];
                }
            } else if (character == ' ') {
                [number appendString:kVOTPause300];
            } else {
                [number appendFormat:@"%C%@ ", character, kVOTPause300];
            }
        }
        [number appendFormat:kVOTPause300];   /* the 3GS appends the pause as a format (no '%' in it) */
        [result appendString:number];
    }
    if (position < length) {
        [result appendString:[text substringFromIndex:(NSUInteger)position]];
    }
    [text setString:result];
}

/* symbol is ",", "." or "\n". Leading repeats of the symbol are dropped (text that is nothing
 * else is left alone). Then every occurrence not preceded by a digit ("1,000", "3.5" stay)
 * becomes a 400 ms pause, one at the very start of a part is dropped, and for "." the URLs and
 * e-mail addresses are kept whole between pauses. */
- (void)_insertLongerPausesForSymbol:(NSString *)symbol withText:(NSMutableString *)text {
    NSInteger length = (NSInteger)[text length];
    if (length == 0) {
        return;
    }
    unichar symbolCharacter = [symbol characterAtIndex:0];
    NSInteger leading = 0;
    while (leading < length && [text characterAtIndex:(NSUInteger)leading] == symbolCharacter) {
        leading++;
    }
    if (leading == length) {
        return;
    }
    if (leading > 1) {
        [text replaceCharactersInRange:NSMakeRange(0, (NSUInteger)leading) withString:@""];
        length = (NSInteger)[text length];
    }
    if (length < 2) {
        return;
    }

    NSArray *specialRanges = nil;
    if ([self _stringMatchesSpecialCases:text forSymbol:symbol ranges:&specialRanges] && specialRanges == nil) {
        return;
    }
    NSArray *spans = VOTRangesOutside(specialRanges, length);

    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    NSMutableString *result = [NSMutableString string];
    NSString *replacement = text;   /* no spans (all special): the 3GS sets the text to itself */
    if ([spans count] != 0) {
        NSUInteger position = 0;
        for (NSValue *value in spans) {
            NSRange span = [value rangeValue];
            if (position != span.location) {
                /* the special text between the previous span and this one */
                [result appendFormat:@"%@ ", kVOTPause400];
                [result appendString:[text substringWithRange:NSMakeRange(position, span.location - position)]];
                [result appendFormat:@" %@", kVOTPause400];
            }
            position = span.location + span.length;

            NSMutableString *piece = [[text substringWithRange:span] mutableCopyWithZone:NULL];
            NSRange search = NSMakeRange(0, span.length);
            for (;;) {
                NSRange found = [piece rangeOfString:symbol options:kVOTLiteralSearch range:search];
                if (found.location == NSNotFound) {
                    break;
                }
                if (found.location == 0) {
                    [piece replaceOccurrencesOfString:symbol withString:@"" options:0 range:found];
                } else if (![digits characterIsMember:[piece characterAtIndex:found.location - 1]]) {
                    [piece replaceOccurrencesOfString:symbol withString:kVOTPause400 options:0 range:found];
                }
                /* As on the 3GS the search resumes after the old occurrence's length, measured in the
                 * edited piece (a piece that was only the symbol makes this range invalid, and the
                 * resulting exception leaves the whole action unprocessed). */
                search.location = found.location + found.length;
                search.length = [piece length] - found.location - found.length;
            }
            [result appendString:piece];
            [piece release];
        }
        if (position < [text length]) {
            [result appendFormat:@"%@ %@", kVOTPause300, [text substringFromIndex:position]];
        }
        replacement = result;
    }
    [text setString:replacement];
}

/* Only for ".": the sorted URL and e-mail ranges in text (an e-mail range overlapping a URL range
 * is merged into it). *ranges is set whenever symbol is "."; the result says whether any matched. */
- (BOOL)_stringMatchesSpecialCases:(NSString *)text forSymbol:(NSString *)symbol ranges:(NSArray **)ranges {
    BOOL matches = [symbol isEqualToString:@"."];
    if (!matches) {
        return matches;
    }
    NSMutableArray *found = [NSMutableArray array];
    if (sURLExpression == NULL) {
        sURLExpression = VOTCreateRegularExpression(@"(((http|www\\.)([\\S]+))|(\\.(com|net|org|edu|gov|mil|co\\.uk)))\\b");
    }
    [found addObjectsFromArray:[SCRCRegularExpression matchedRangesForString:text withRegularExpression:sURLExpression]];
    if (sEmailExpression == NULL) {
        sEmailExpression = VOTCreateRegularExpression(@"\\b([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,5})\\b");
    }
    NSArray *emails = [SCRCRegularExpression matchedRangesForString:text withRegularExpression:sEmailExpression];
    for (NSValue *email in emails) {
        NSRange emailRange = [email rangeValue];
        int count = (int)[found count];
        int index;
        BOOL merged = NO;
        for (index = 0; index < count; index++) {
            NSRange existing = [[found objectAtIndex:(NSUInteger)index] rangeValue];
            if (NSIntersectionRange(emailRange, existing).length != 0) {
                [found replaceObjectAtIndex:(NSUInteger)index
                                 withObject:[NSValue valueWithRange:NSUnionRange(emailRange, existing)]];
                merged = YES;
                break;
            }
        }
        if (!merged) {
            [found addObject:email];
        }
    }
    [found sortUsingSelector:@selector(compare:)];
    *ranges = found;
    return [found count] != 0;
}

/* ---- tables ---- */

/* Fills table (character -> spoken name) from levels 0..level of VOTPunctuationVerbosenessLevels
 * in VOTOutputTextProcessing.plist, names from VOTOutputPunctuation ("UnicodeHex.xxxx"); kind 4
 * is silent (""). No-break space always reads as a space. */
- (void)_loadPunctuationTable:(SCRCIndexMap *)table withLevel:(int)level {
    NSString *path = [[NSBundle mainBundle] pathForResource:@"VOTOutputTextProcessing" ofType:@"plist"];
    NSDictionary *levels = [[NSDictionary dictionaryWithContentsOfFile:path] objectForKey:@"VOTPunctuationVerbosenessLevels"];
    int levelIndex;
    for (levelIndex = 0; levelIndex <= level; levelIndex++) {
        NSString *levelKey = [[NSString allocWithZone:NULL] initWithFormat:@"%d", levelIndex];
        NSDictionary *symbols = [levels objectForKey:levelKey];
        [levelKey release];
        NSArray *characters = [symbols allKeys];
        int count = (int)[characters count];
        int index;
        for (index = 0; index < count; index++) {
            NSString *characterString = [characters objectAtIndex:(NSUInteger)index];
            if ([characterString length] == 0) {
                continue;
            }
            int kind = [[symbols objectForKey:characterString] intValue];
            unichar character = [characterString characterAtIndex:0];
            NSString *name;
            if (kind == 1 || kind == 3 || kind == 2) {
                name = VOTLocalizedStringForCharacter(character, kVOTUnicodeHexPrefix, kVOTPunctuationTable);
                if (name == nil) {
                    continue;
                }
            } else if (kind == kVOTPunctuationKindSilent) {
                name = @"";
            } else {
                continue;
            }
            [table setObject:name forIndex:character];
        }
    }
    [table setObject:@" " forIndex:kVOTNoBreakSpace];
}

/* VOTEmojiCharacters.plist: "UnicodeHex.e001" -> "boys head", loaded on first use. */
- (void)_loadEmojiTable {
    [_emojiTable release];
    NSString *path = [[NSBundle mainBundle] pathForResource:@"VOTEmojiCharacters" ofType:@"plist"];
    _emojiTable = [[NSDictionary allocWithZone:NULL] initWithContentsOfFile:path];
}

@end

/* Orders NSRange values by location (used to sort the special-case ranges above). */
@implementation NSValue (VOTSortAdditions)

- (NSComparisonResult)compare:(id)other {
    NSUInteger location = [self rangeValue].location;
    NSUInteger otherLocation = [other rangeValue].location;
    if (location < otherLocation) {
        return NSOrderedAscending;
    }
    if (location > otherLocation) {
        return NSOrderedDescending;
    }
    return NSOrderedSame;
}

@end
