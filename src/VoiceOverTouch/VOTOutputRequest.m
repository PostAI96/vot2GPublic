/* VOT2G: VOTOutputRequest, an ordered list of output actions (speech, sound, text display) that is
 * sent to the VOTOutputManager as one unit (3GS vot 0x2bf0-0x3830). */
#include "VOTInternal.h"

/* Speech strings longer than this are split at whitespace into several actions when breakWords is set. */
#define VOT_MAX_SPEECH_CHUNK 40

@implementation VOTOutputRequest

- (void)addCompletionDelegate:(id<VOTOutputRequestCompletionProtocol>)delegate {
    _completionDelegate = delegate;
}

- (id<VOTOutputRequestCompletionProtocol>)completionDelegate {
    return _completionDelegate;
}

- (NSString *)language {
    return _language;
}

- (NSMutableArray *)outputActions {
    return _outputActions;
}

- (BOOL)doesNotInterrupt {
    return _doesNotInterrupt;
}

- (void)setDoesNotInterrupt:(BOOL)flag {
    _doesNotInterrupt = flag;
}

- (void)setInterruptsEverything:(BOOL)flag {
    _interruptsEverything = flag;
}

- (BOOL)interruptsEverything {
    return _interruptsEverything;
}

- (void)setSendsToDisplay:(BOOL)flag fromDirection:(int)direction {
    _sendsToDisplay = flag;
    _textDisplayDirection = direction;
}

- (BOOL)sendsToDisplay {
    return _sendsToDisplay;
}

- (BOOL)cannotBeInterrupted {
    return _cannotBeInterrupted;
}

/* Attaches a notification delegate to the last action added. */
- (void)addNotificationEvent:(unsigned long)event forDelegate:(id)delegate {
    if (delegate != nil) {
        [[_outputActions lastObject] setObject:delegate forVariant:(int)event];
    }
}

- (void)addSound:(NSString *)soundPath {
    VOTOutputAction *action = [[VOTOutputAction allocWithZone:NULL] initWithSoundPath:soundPath];
    [action setOutputRequest:self];
    [_outputActions addObject:action];
    [action release];
}

- (void)addString:(NSString *)string breakWords:(BOOL)breakWords withLanguage:(NSString *)language {
    if (_sendsToDisplay) {
        VOTOutputAction *display = [[VOTOutputAction allocWithZone:NULL] initWithTextDisplay:string];
        [display setOutputRequest:self];
        NSNumber *direction = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:(unsigned int)_textDisplayDirection];
        [display setObject:direction forVariant:kVOTVariantTextDisplayDirection];
        [direction release];
        [_outputActions addObject:display];
        [display release];
    }

    VOTOutputAction *action;
    if ([string length] <= VOT_MAX_SPEECH_CHUNK || !breakWords) {
        action = [[VOTOutputAction allocWithZone:NULL] initWithString:string];
        [action setObject:language forVariant:kVOTVariantLanguage];
        [action setOutputRequest:self];
        [_outputActions addObject:action];
        [action release];
        return;
    }

    /* Split into chunks of at most 40 characters, at the last whitespace before position 40.
     * As on the 3GS, split chunks carry no language variant (only the unsplit path sets it). */
    NSCharacterSet *whitespace = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    while ([string length] > VOT_MAX_SPEECH_CHUNK) {
        NSInteger split = VOT_MAX_SPEECH_CHUNK;
        while (split >= 0 && ![whitespace characterIsMember:[string characterAtIndex:(NSUInteger)split]]) {
            split--;
        }
        if (split < 0) {
            split = (NSInteger)[string length];
        }
        NSString *chunk = [string substringToIndex:(NSUInteger)split];
        VOTOutputAction *piece = [[VOTOutputAction allocWithZone:NULL] initWithString:chunk];
        [piece setOutputRequest:self];
        [piece setWasDivided:YES];
        [_outputActions addObject:piece];
        [piece release];
        if ([string length] <= (NSUInteger)split + 1) {
            /* VOT2G: the 3GS breaks here with `string` unchanged and then adds it again below
             * (disassembly 0x2f72 -> 0x2f92), so a >40-character run without whitespace was spoken
             * twice. The chunk just added already holds everything. */
            string = @"";
            break;
        }
        string = [string substringFromIndex:(NSUInteger)split + 1];
    }
    if ([string length] == 0) {
        return;
    }
    action = [[VOTOutputAction allocWithZone:NULL] initWithString:string];
    [action setOutputRequest:self];
    [_outputActions addObject:action];
    [action release];
}

- (void)addString:(NSString *)string withLanguage:(NSString *)language {
    [self addString:string breakWords:NO withLanguage:language];
}

- (void)addString:(NSString *)string {
    [self addString:string breakWords:NO withLanguage:nil];
}

/* One speech action per attribute run; UIAccessibility token attributes become action variants
 * that tell the speech component how to read the run (time, number, phone number, ...). */
- (void)addAttributedString:(id)attributedString {
    NSRange range = NSMakeRange(0, 0);
    NSUInteger length = [attributedString length];
    do {
        NSDictionary *attributes = [attributedString attributesAtIndex:range.location effectiveRange:&range];
        if (range.location == NSNotFound) {
            return;
        }
        [self addString:[attributedString substringWithRange:range]];
        range.location += range.length;
        VOTOutputAction *action = [[self outputActions] lastObject];
        if ([attributes count] != 0) {
            int variant = 0;
            if ([[attributes objectForKey:(id)UIAccessibilityTokenClockTime] boolValue]) {
                variant = kVOTVariantClockTime;
            } else if ([[attributes objectForKey:(id)UIAccessibilityTokenNumber] boolValue]) {
                variant = kVOTVariantNumber;
            } else if ([[attributes objectForKey:(id)UIAccessibilityTokenPhoneNumber] boolValue]) {
                variant = kVOTVariantPhoneNumber;
            } else if ([[attributes objectForKey:(id)UIAccessibilityTokenDurationTimeHHMM] boolValue]) {
                variant = kVOTVariantDurationHHMM;
            } else if ([[attributes objectForKey:(id)UIAccessibilityTokenDurationTimeMMSS] boolValue]) {
                variant = kVOTVariantDurationMMSS;
            } else if ([[attributes objectForKey:(id)UIAccessibilityTokenDate] boolValue]) {
                variant = kVOTVariantDate;
            }
            if (variant != 0) {
                [action setObject:(id)kCFBooleanTrue forVariant:variant];
            }
            if ([[attributes objectForKey:(id)UIAccessibilityTokenPhoneContext] boolValue]) {
                [action setObject:(id)kCFBooleanTrue forVariant:kVOTVariantPhoneContext];
            }
            if ([attributes objectForKey:(id)UIAccessibilityTokenLanguage] != nil) {
                [action setObject:[attributes objectForKey:(id)UIAccessibilityTokenLanguage] forVariant:kVOTVariantLanguage];
            }
        }
        if (range.location == NSNotFound) {
            return;
        }
    } while (range.location < length);
}

- (void)setLanguage:(NSString *)language {
    [language retain];
    [_language release];
    _language = language;
}

- (id)init {
    self = [super init];
    if (self != nil) {
        _outputActions = [[NSMutableArray allocWithZone:NULL] init];
    }
    return self;
}

- (NSString *)description {
    NSMutableString *description = [NSMutableString stringWithString:@"OutputRequest:\n"];
    for (VOTOutputAction *action in _outputActions) {
        [description appendString:@"Action: "];
        [description appendString:([action string] != nil) ? [action string] : @"__NO_STRING__"];
        [description appendString:@"\n"];
    }
    return description;
}

/* Marks every action already added as not interruptible (variant 0x15). */
- (void)setCannotBeInterrupted:(BOOL)flag {
    _cannotBeInterrupted = flag;
    for (VOTOutputAction *action in _outputActions) {
        [action setObject:(id)kCFBooleanTrue forVariant:kVOTVariantCannotBeInterrupted];
    }
}

- (void)dealloc {
    for (VOTOutputAction *action in _outputActions) {
        [action setOutputRequest:nil];
    }
    [_outputActions release];
    [_language release];
    [super dealloc];
}

/* Hands the request to the output manager's thread (event 2, object = self). */
- (void)send {
    if ([_outputActions count] == 0) {
        return;
    }
    NSNumber *type = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTOutputEventProcessRequest];
    SCRCIndexMap *event = [[SCRCIndexMap allocWithZone:NULL] init];
    [event setObject:type forIndex:kVOTEventKeyType];
    [event setObject:self forIndex:kVOTEventKeyObject];
    if (SCRCLogMaskFleizach) {
        NSLog(@"send: %@", _outputActions);
    }
    if (VOT2GDebugEnabled()) {
        /* VOT2G (M5): what VoiceOver says, also when speech is muted (phone tests read this). */
        char text[512] = "";
        for (VOTOutputAction *action in _outputActions) {
            const char *piece = ([action string] != nil) ? [[action string] UTF8String] : [[action soundPath] UTF8String];
            if (piece == NULL) {
                continue;
            }
            if (text[0] != 0) {
                strlcat(text, " | ", sizeof(text));
            }
            strlcat(text, piece, sizeof(text));
        }
        VOT2GDebugLog(@"VOT2G: send \"%s\"", text);
    }
    VOTOutputManager *manager = [VOTOutputManager outputManager];
    [manager performSelector:@selector(handleEvent:) withThreadKey:[VOTOutputManager outputManager]
                    waitTime:kSCRCThreadNoWait cancelMask:0 count:1 objects:event];
    [event release];
    [type release];
}

@end
