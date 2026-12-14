/* VOT2G: VOTScrubberManager (3GS vot 0x10594-0x115fc). It holds the current element (the element
 * manager reads and sets it here) and is the VOTScrubber's data source: it turns elements into
 * attributed text, one marker per element, with web-navigation attributes ("Link", "Header" ...)
 * for the rotor, and reacts when the scrubber moves on to another element (the border sound, the
 * wrap sounds when the line changes, speaking it, moving the cursor).
 *
 * _flags.scrubberNeedsLoading is set whenever the element is set; the next reload hands the new
 * text to the scrubber, and a move asked for meanwhile starts after the content has loaded. */
#include "VOTInternal.h"
#include "VOTScrubberText.h"

@interface NSCharacterSet (VOTScrubberManager)
+ (id)whitespaceAndNewlineCharacterSet;
@end

@implementation VOTScrubberManager

- (NSString *)scrubberAttribute {
    return _scrubberAttribute;
}

- (void)didFinishSpeakingContinously:(BOOL)finished {
    (void)finished;
    _flags.isReadingAll = 0;
}

- (BOOL)isReadingAll {
    return _flags.isReadingAll;
}

- (VOTElement *)scrubberElement {
    return _scrubberElement;
}

- (void)setScrubberElement:(VOTElement *)element {
    if (![element isEqual:_scrubberElement]) {
        _flags.wasMovingDirectionReverse = 1;
    }
    [self _setScrubberElement:element];
    _flags.scrubberNeedsLoading = 1;
    _lastPosition = 0;
}

- (void)_setScrubberElement:(VOTElement *)element {
    [element retain];
    [_scrubberElement release];
    _scrubberElement = element;
}

- (void)forceReload {
    [self setScrubberElement:nil];
    [self reloadScrubber];
}

/* direction 1 previous, 2 next, 3 left, 4 right (1 and 3 go backward); chunk 0 letter, 1 word,
 * 2 element, 3 the current attribute. */
- (void)moveInDirection:(int)direction withChunkType:(int)chunkType {
    _flags.movingDirectionReverse = (direction == 1 || direction == 3) ? 1 : 0;
    _currentScrubberType = chunkType;
    if (_flags.scrubberNeedsLoading) {
        _flags.startMovingScrubElement = 1;
        [self reloadScrubber];
    } else if (!_flags.startMovingScrubElement) {
        [self _speakAndMoveInDirection:[NSNumber numberWithBool:_flags.movingDirectionReverse]];
    }
}

/* Letters and words: the first step after a change of direction speaks the current one again. */
- (void)_speakAndMoveInDirection:(NSNumber *)reverseNumber {
    BOOL reverse = [reverseNumber boolValue];
    BOOL turned = (_flags.wasMovingDirectionReverse != (unsigned int)(int)reverse);
    unsigned int type = (unsigned int)_currentScrubberType;
    if (type > 1 || !turned) {
        if (_scrubberAttribute == nil) {
            [_scrubber moveToNextChunk:(int)type skip:0 reverse:reverse];
        } else {
            [_scrubber moveToNextAttribute:(CFMutableStringRef)_scrubberAttribute skip:0 reverse:reverse];
        }
    }
    _flags.wasMovingDirectionReverse = reverse & 1;
    if ((unsigned int)_currentScrubberType < 2) {
        BOOL shouldSpeak = YES;
        if (turned) {
            unsigned long position = _lastPosition;
            if (reverse) {
                position--;
            }
            [self willScrubPosition:position forContext:[self scrubberElement] shouldSpeak:&shouldSpeak];
            if (!shouldSpeak) {
                return;
            }
        }
        [_scrubber speakChunk:_currentScrubberType withRate:3];
    }
}

- (void)stopReadAll {
    BOOL wasReading = _flags.isReadingAll;
    _flags.startReadingAll = 0;
    if (wasReading) {
        [_scrubber stopSpeaking];
    }
}

- (void)readAll {
    _flags.isReadingAll = 1;
    if (!_flags.scrubberNeedsLoading) {
        [_scrubber speakContinuouslyWithRate:3 reverse:NO];
    } else {
        [self _reloadScrubberForReadAll:YES];
    }
}

- (void)contentWasLoaded {
    if (_flags.startReadingAll) {
        _flags.startReadingAll = 0;
        [_scrubber speakContinuouslyWithRate:3 reverse:NO];
    } else if (_flags.startMovingScrubElement) {
        _flags.startMovingScrubElement = 0;
        [self performSelector:@selector(_speakAndMoveInDirection:) withThreadKey:_threadKey count:1
                      objects:[NSNumber numberWithBool:_flags.movingDirectionReverse]];
    }
}

- (void)contentWasLoadedWithContext:(id)context {
    [self setLastContext:context];
    [self contentWasLoaded];
}

- (void)setLastContext:(id)context {
    [context retain];
    [_lastContext release];
    _lastContext = context;
}

- (void)willScrubPosition:(unsigned long)position forContext:(id)context shouldSpeak:(BOOL *)shouldSpeak {
    (void)position; (void)shouldSpeak;
    [context isKindOfClass:[VOTElement class]];   /* as on the 3GS: nothing else is done */
}

- (void)willSendOutputRequest:(VOTOutputRequest *)request forContext:(id)context {
    [context addTextualInformationToRequest:request options:1];
    [context scrollToElement];
    [[VOTSpringBoardConnection defaultConnection] sendUserEventOccurred];
}

- (void)cancelReloadScrubber {
    [_reloadTimer cancel];
}

- (void)reloadScrubberAfterDelay:(double)delay {
    if (_flags.scrubberNeedsLoading) {
        [_reloadTimer dispatchAfterDelay:delay];
    }
}

- (void)reloadScrubber {
    [self _reloadScrubberForReadAll:NO];
}

- (void)setScrubberAttribute:(NSString *)attribute {
    [attribute retain];
    [_scrubberAttribute release];
    _scrubberAttribute = attribute;
}

- (void)dealloc {
    [_reloadTimer invalidate];
    [_reloadTimer release];
    [_scrubberAttribute release];
    [_scrubber release];
    [_lastContext release];
    [super dealloc];
}

- (id)initWithThreadKey:(id)threadKey {
    self = [super init];
    if (self != nil) {
        _currentScrubberType = 2;
        _scrubber = [[VOTScrubber allocWithZone:NULL] initWithDataSource:self];
        [_scrubber setDelegate:self];
        _reloadTimer = [[SCRCTargetSelectorTimer allocWithZone:NULL] initWithTarget:self
                                                                           selector:@selector(reloadScrubber)
                                                                          threadKey:threadKey];
        _threadKey = threadKey;
    }
    return self;
}

/* Hands the current element's text to the scrubber (nothing when there is no element). A reload
 * clears a pending move (3GS mask 0xdc), and starts reading all when readAll is set. */
- (void)_reloadScrubberForReadAll:(BOOL)readAll {
    if (!_flags.scrubberNeedsLoading) {
        return;
    }
    _flags.startReadingAll = readAll & 1;
    _flags.startMovingScrubElement = 0;
    _flags.scrubberNeedsLoading = 0;
    _scrubberTraits = 0;
    VOTElement *element = [self scrubberElement];
    if (element == nil) {
        [_scrubber setContent:NULL withContext:nil];
        return;
    }
    CFMutableAttributedStringRef content = [self _createScrubberAttributeStringForElement:element];
    [_scrubber setContent:content withContext:element];
    if (content != NULL) {
        CFRelease(content);
    }
}

/* The rotor's web attributes, from the element's traits. */
- (void)_addScrubberMarkerAttributes:(CFMutableAttributedStringRef)string toRange:(VOTScrubberRange)range
                           forTraits:(unsigned long long)traits {
    CFRange cfRange = CFRangeMake(range.location, range.length);
    BOOL link = (traits & kAXLinkTrait) == kAXLinkTrait;
    BOOL visited = (traits & kAXVisitedTrait) == kAXVisitedTrait;
    if (link) {
        CFAttributedStringSetAttribute(string, cfRange, CFSTR("Link"), kCFBooleanTrue);
    }
    if (visited) {
        CFAttributedStringSetAttribute(string, cfRange, CFSTR("VisitedLink"), kCFBooleanTrue);
    }
    if ((traits & kAXTextEntryTrait) == kAXTextEntryTrait || (traits & kAXButtonTrait) == kAXButtonTrait ||
        (traits & kAXPickerElementTrait) == kAXPickerElementTrait) {
        CFAttributedStringSetAttribute(string, cfRange, CFSTR("FormElement"), kCFBooleanTrue);
    }
    if (!visited && link) {
        CFAttributedStringSetAttribute(string, cfRange, CFSTR("NonVisitedLink"), kCFBooleanTrue);
    }
    if ((traits & kAXImageTrait) == kAXImageTrait) {
        CFAttributedStringSetAttribute(string, cfRange, CFSTR("Image"), kCFBooleanTrue);
    }
    if ((traits & kAXHeaderTrait) == kAXHeaderTrait) {
        CFAttributedStringSetAttribute(string, cfRange, CFSTR("Header"), kCFBooleanTrue);
    }
    if ((kAXScrollableTrait | kAXStaticTextTrait | kAXWebContentTrait) == traits) {
        CFAttributedStringSetAttribute(string, cfRange, CFSTR("StaticText"), kCFBooleanTrue);
    }
}

/* An element's text for the scrubber: the trimmed label (a text field's value instead), " " for an
 * element with only a value, "__SKIP__" for empty spacers and trait-less elements.
 * VOT2G: an element with both a label and a value (not a text field, not a header) gets the label,
 * " ", then the trimmed value, so the rotor's Characters and Words reach the value VoiceOver speaks
 * (every Settings row with a title and a value or detail); the 3GS uses the label alone
 * (VOTScrubberText.h). */
- (CFMutableAttributedStringRef)_createScrubberAttributeStringForElement:(VOTElement *)element {
    NSCharacterSet *whitespace = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSString *label = [[element label] stringByTrimmingCharactersInSet:whitespace];
    unsigned int labelLength = [label length];
    NSString *value = [element value];
    unsigned long long traits = [element traits];
    if (labelLength == 0) {
        if ([value length] == 0 && (traits == 0 || (traits & kAXSpacerTrait) != 0)) {
            label = @"__SKIP__";
        } else {
            label = @" ";
        }
    }
    NSMutableString *text = [[NSMutableString allocWithZone:NULL] init];
    BOOL textEntry = [value length] != 0 && [element doesHaveTraits:kAXTextEntryTrait];
    NSString *trimmedValue = nil;
    unsigned long valueLength = [value length];
    if (valueLength != 0 && !textEntry && labelLength != 0) {
        trimmedValue = [value stringByTrimmingCharactersInSet:whitespace];
        valueLength = [trimmedValue length];
    }
    switch (VOTScrubberTextComposition(labelLength, valueLength, textEntry,
                                       (traits & kAXHeaderTrait) == kAXHeaderTrait)) {
        case kVOTScrubberTextValue:
            [text appendString:value];
            break;
        case kVOTScrubberTextLabelAndValue:   /* VOT2G */
            [text appendString:label];
            [text appendString:@" "];
            [text appendString:trimmedValue];
            break;
        default:
            [text appendString:label];
            break;
    }
    _scrubberTraits |= traits;
    unsigned int length = [text length];
    CFAttributedStringRef plain = CFAttributedStringCreate(NULL, (CFStringRef)text, NULL);
    CFMutableAttributedStringRef string = CFAttributedStringCreateMutableCopy(NULL, 0, plain);
    CFRelease(plain);
    CFAttributedStringReplaceString(string, CFRangeMake(0, length), (CFStringRef)text);
    if (traits != 0) {
        VOTScrubberRange range = { 0, (int)length };
        [self _addScrubberMarkerAttributes:string toRange:range forTraits:traits];
    }
    [text release];
    return string;
}

/* The scrubber reached another element: border sound, and the wrap-forward/back sounds when it is
 * on another line (by the orientation), then speak it and move the cursor. */
- (void)willScrubContentWithContext:(id)context {
    if (_lastContext == context || ![context isKindOfClass:[VOTElement class]]) {
        [self setLastContext:context];
        return;
    }
    VOTElement *last = _lastContext;
    [[VOTOutputManager outputManager] playSoundFast:@"Sounds/ElementBorder.aiff"];
    [context updateFrame];
    CGRect lastFrame = [last frame];
    CGRect frame = [context frame];
    BOOL forward, back;
    switch ([[VOTElement systemWideElement] applicationOrientation]) {
        case 1:
            forward = frame.origin.y - CGRectGetMaxY(lastFrame) >= 0.0f;
            back = lastFrame.origin.y - CGRectGetMaxY(frame) >= 0.0f;
            break;
        case 3:
            back = frame.origin.x - CGRectGetMaxX(lastFrame) >= 0.0f;
            forward = lastFrame.origin.x - CGRectGetMaxX(frame) >= 0.0f;
            break;
        case 4:
            forward = frame.origin.x - CGRectGetMaxX(lastFrame) >= 0.0f;
            back = lastFrame.origin.x - CGRectGetMaxX(frame) >= 0.0f;
            break;
        default:
            forward = NO;
            back = NO;
            break;
    }
    if (_currentScrubberType != 3) {
        if (forward) {
            [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapForward.aiff"];
        }
        if (back) {
            [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBack.aiff"];
        }
    }
    [context scrollToElement];
    [context updateLabel];
    [context updateValue];
    [context updateTraits];
    if (![self isReadingAll]) {
        if (_currentScrubberType != 0 || ![context doesHaveTraits:kAXKeyboardKeyTrait]) {
            VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
            [context addTextualInformationToRequest:request options:1];
            if (_currentScrubberType == 0) {
                [request setCannotBeInterrupted:YES];
            }
            [request send];
            [request release];
        }
        CFMutableAttributedStringRef content = [self _createScrubberAttributeStringForElement:context];
        if (content != NULL) {
            [_scrubber replaceContent:content withContext:context];
            CFRelease(content);
        }
    }
    [[VOTDisplayManager displayManager] setCursorFrameForElement:context];
    [self performSelector:@selector(_setScrubberElement:) withThreadKey:_threadKey count:1 objects:context];
    [self setLastContext:context];
}

/* The scrubber asks for count more elements before or after context. */
- (void)getContentArray:(const CFArrayRef *)contentArray andContextArray:(const CFArrayRef *)contextArray
            fromContext:(id)context count:(long)count reverse:(BOOL)reverse {
    CFArrayRef elements = (CFArrayRef)[context elementsInDirection:(reverse != NO) withCount:count];
    if (elements == NULL) {
        return;
    }
    CFIndex total = CFArrayGetCount(elements);
    if (count <= 0) {
        return;
    }
    CFMutableArrayRef contents = CFArrayCreateMutable(NULL, total, &kCFTypeArrayCallBacks);
    CFMutableArrayRef contexts = CFArrayCreateMutable(NULL, total, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < total; i++) {
        VOTElement *element = (VOTElement *)CFArrayGetValueAtIndex(elements, i);
        CFMutableAttributedStringRef content = [self _createScrubberAttributeStringForElement:element];
        if (content != NULL) {
            CFArrayAppendValue(contents, content);
            CFArrayAppendValue(contexts, element);
            CFRelease(content);
        }
    }
    *(CFArrayRef *)contentArray = contents;
    *(CFArrayRef *)contextArray = contexts;
    [(id)contents autorelease];
    [(id)contexts autorelease];
}

@end
