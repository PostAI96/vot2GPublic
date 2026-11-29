/* VOT2G: VOTScrubber (3GS vot 0x9e38-0xc9d4) and NSObject (VOTScrubberDelegateCategory), VoiceOver's
 * reading engine: it moves through a window of elements by letter, word, element or web attribute
 * and speaks them, also continuously ("read all").
 *
 * Each element is a CFMutableAttributedString (never sent ObjC messages: iPhone OS 3.1.3 has no
 * NSAttributedString) carrying VOTScrubberMarkers as attributes: "votsec" (the element marker, over
 * the whole string), "votses" (element start), "votswc"/"votsws" (the word containing / starting at
 * each character) and "votswh"/"votswt" (the element's first and last word). The markers link into
 * a word list and an element list (_text). _retainer holds the element strings of the window, kept
 * about ten elements either side of the current one by the filler thread (_topOffFromElement:),
 * which asks the data source (VOTScrubberManager) for more. Movement and speech run on the output
 * thread; filling runs on the filler thread (two SCRCThreads). */
#include "VOTInternal.h"

#define kVOTScrubberElementContext CFSTR("votsec")
#define kVOTScrubberElementStart   CFSTR("votses")
#define kVOTScrubberWordContext    CFSTR("votswc")
#define kVOTScrubberWordStart      CFSTR("votsws")
#define kVOTScrubberWordHead       CFSTR("votswh")
#define kVOTScrubberWordTail       CFSTR("votswt")

enum { kVOTScrubberMarkerWord = 0, kVOTScrubberMarkerElement = 1 };

@implementation NSObject (VOTScrubberDelegateCategory)

- (void)willScrubContentWithContext:(id)context {
    (void)context;
}

- (void)willScrubPosition:(unsigned long)position forContext:(id)context shouldSpeak:(BOOL *)shouldSpeak {
    (void)position; (void)context; (void)shouldSpeak;
}

- (void)willSendOutputRequest:(VOTOutputRequest *)request forContext:(id)context {
    (void)request; (void)context;
}

@end

static id VOTScrubberGetMarker(CFAttributedStringRef string, CFIndex location, CFStringRef attribute) {
    return (id)CFAttributedStringGetAttribute(string, location, attribute, NULL);
}

/* _retainer's equal callback (3GS 0xb414): two element strings are equal when their element markers
 * have equal contexts. */
static Boolean VOTScrubberElementsEqual(const void *a, const void *b) {
    id first = VOTScrubberGetMarker((CFAttributedStringRef)a, 0, kVOTScrubberElementContext);
    id second = VOTScrubberGetMarker((CFAttributedStringRef)b, 0, kVOTScrubberElementContext);
    return [[first context] isEqual:[second context]];
}

@implementation VOTScrubber

- (id)delegate {
    return _delegate;
}

/* VSSpeechSynthesizer callbacks (through the output request's delegate variants 0x10 and 0x11),
 * forwarded to the output thread. */
- (void)speechSynthesizer:(VSSpeechSynthesizer *)synthesizer didFinishSpeaking:(BOOL)finished withError:(NSError *)error {
    (void)synthesizer; (void)error;
    [_outputThread performSelector:@selector(_speechFinished:) onTarget:self count:1
                           objects:[NSNumber numberWithBool:finished]];
}

- (void)speechSynthesizer:(VSSpeechSynthesizer *)synthesizer willSpeakRangeOfSpeechString:(NSRange)range {
    (void)synthesizer;
    [_outputThread performSelector:@selector(_willSpeakWordAtLocation:) onTarget:self count:1
                           objects:[NSNumber numberWithInt:(int)range.location]];
}

/* Reading continuously: when an element has been spoken, the next one. */
- (void)_speechFinished:(NSNumber *)finished {
    (void)finished;
    _ignoreSpeakingCallbacks = NO;
    _isSpeaking = NO;
    VOTScrubberMarker *marker = _text.marker;
    if (marker == nil) {
        return;
    }
    if (_stopping) {
        _stopping = NO;
        return;
    }
    if (_continuous) {
        if (!_changing) {
            [self _moveToNextChunk:[NSNumber numberWithInt:2] attribute:NULL skip:[NSNumber numberWithInt:0]
                           reverse:[NSNumber numberWithBool:_reverse]];
            if (marker == _text.marker) {
                [_delegate didFinishSpeakingContinously:YES];
                goto done;
            }
        }
        [self _speakCurrentElement];
    }
done:
    _changing = NO;
}

- (void)_willSpeakWordAtLocation:(NSNumber *)location {
    if (_text.marker != nil && _continuous && !_ignoreSpeakingCallbacks) {
        _text.index = [location intValue] + _speakingBase;
    }
}

- (void)setDelegate:(id)delegate {
    [delegate retain];
    [_delegate release];
    _delegate = delegate;
}

- (void)_speakString:(id)string {
    _isSpeaking = YES;
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:string];
    [request addNotificationEvent:0x10 forDelegate:self];
    [request addNotificationEvent:0x11 forDelegate:self];
    [request send];
    [request release];
}

/* chunk 0 letter, 1 word, 2 or 3 element */
- (void)_speakChunk:(NSNumber *)chunk withRate:(NSNumber *)rate {
    (void)rate;
    if (_text.marker == nil || [self _cancelSearchAndReset:YES]) {
        return;
    }
    CFMutableStringRef string;
    switch ([chunk intValue]) {
        case 0: string = [self _currentLetter]; break;
        case 1: string = [self _currentWord]; break;
        case 2:
        case 3: string = [self _currentElement]; break;
        default: return;
    }
    if (string != NULL) {
        _speakingBase = _text.index;
        _continuous = NO;
        [self _speakString:(id)string];
    }
}

- (void)_moveToNextAttribute:(CFMutableStringRef)attribute skip:(NSNumber *)skip reverse:(NSNumber *)reverse {
    [self _moveToNextChunk:[NSNumber numberWithInt:3] attribute:attribute skip:skip reverse:reverse];
}

- (void)_moveToNextChunk:(NSNumber *)chunk skip:(NSNumber *)skip reverse:(NSNumber *)reverse {
    [self _moveToNextChunk:chunk attribute:NULL skip:skip reverse:reverse];
}

/* Speaks the current element; its text comes from the delegate (-willSendOutputRequest:forContext:). */
- (void)_speakCurrentElement {
    if ([self _currentElement] == NULL) {
        _continuous = NO;
        return;
    }
    _speakingBase = _text.index;
    _continuous = YES;
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [_delegate willSendOutputRequest:request forContext:[_text.marker context]];
    [request addNotificationEvent:0x10 forDelegate:self];
    [request addNotificationEvent:0x11 forDelegate:self];
    [request send];
    [request release];
}

- (void)_checkTankAndSearch {
    [self _checkTank];
    [_fillerThread performSelector:@selector(_startSearchFromFillerThread) onTarget:self count:0 objects:nil];
}

/* After moving to another element, the filler tops the window off around it. */
- (void)_checkTank {
    VOTScrubberMarker *marker = _text.marker;
    if (_text.lastMarker != marker) {
        _text.lastMarker = marker;
        [_fillerThread performSelector:@selector(_topOffFromElement:) onTarget:self cancelMask:4 count:1
                               objects:(id)[[marker elementMarker] string]];
    }
}

- (void)_checkTankAlways {
    VOTScrubberMarker *marker = _text.marker;
    _text.lastMarker = marker;
    [_fillerThread performSelector:@selector(_topOffFromElement:) onTarget:self cancelMask:4 count:1
                           objects:(id)[[marker elementMarker] string]];
}

- (void)_notifyContentWasLoaded {
    [_dataSource contentWasLoaded];
}

- (void)_notifyContentWasLoadedWithContext:(id)context {
    [_dataSource contentWasLoadedWithContext:context];
}

- (void)_startSearchFromFillerThread {
    [_searchTimer dispatchAfterDelay:0.0];
}

/* ---- the public interface: everything is queued on the two threads ---- */

- (void)stopSpeaking {
    [_outputThread performSelector:@selector(_stopSpeaking) onTarget:self cancelMask:2 count:0 objects:nil];
}

- (void)speakChunk:(int)chunk withRate:(int)rate {
    [_outputThread performSelector:@selector(_speakChunk:withRate:) onTarget:self cancelMask:2 count:2
                           objects:[NSNumber numberWithInt:chunk], [NSNumber numberWithInt:rate]];
}

- (void)speakContinuouslyWithRate:(int)rate reverse:(BOOL)reverse {
    [_outputThread performSelector:@selector(_speakContinuouslyWithRate:reverse:) onTarget:self cancelMask:2 count:2
                           objects:[NSNumber numberWithInt:rate], [NSNumber numberWithBool:reverse]];
}

- (void)moveToNextAttributeIfNeeded:(CFMutableStringRef)attribute reverse:(BOOL)reverse {
    [_outputThread performSelector:@selector(_moveToNextAttributeIfNeeded:reverse:) onTarget:self count:2
                           objects:(id)attribute, [NSNumber numberWithBool:reverse]];
}

- (void)moveToNextAttribute:(CFMutableStringRef)attribute skip:(long)skip reverse:(BOOL)reverse {
    [_outputThread performSelector:@selector(_moveToNextAttribute:skip:reverse:) onTarget:self count:3
                           objects:(id)attribute, [NSNumber numberWithInt:(int)skip], [NSNumber numberWithBool:reverse]];
}

- (void)moveToNextChunk:(int)chunk skip:(long)skip reverse:(BOOL)reverse {
    [_outputThread performSelector:@selector(_moveToNextChunk:skip:reverse:) onTarget:self count:3
                           objects:[NSNumber numberWithInt:chunk], [NSNumber numberWithInt:(int)skip],
                                   [NSNumber numberWithBool:reverse]];
}

/* Replaces the element with the same context (no top-off); setContent: starts afresh. */
- (void)replaceContent:(CFMutableAttributedStringRef)content withContext:(id)context {
    [_fillerThread performSelector:@selector(_setContent:withContext:topOff:) onTarget:self cancelMask:1 count:3
                           objects:(id)content, context, [NSNumber numberWithBool:NO]];
}

- (void)setContent:(CFMutableAttributedStringRef)content withContext:(id)context {
    [_fillerThread performSelector:@selector(_setContent:withContext:topOff:) onTarget:self cancelMask:1 count:3
                           objects:(id)content, context, [NSNumber numberWithBool:YES]];
}

- (id)initWithDataSource:(id)dataSource {
    self = [self init];
    if (self != nil) {
        _dataSource = dataSource;
        _rate = 3;
        _fillerThread = [[SCRCThread allocWithZone:NULL] init];
        _outputThread = [[SCRCThread allocWithZone:NULL] init];
        _searchTimer = [[SCRCTargetSelectorTimer allocWithZone:NULL] initWithTarget:self
                                                                           selector:@selector(_performSearch)
                                                                          threadKey:_outputThread];
    }
    return self;
}

/* Read all from the current element (rate 3: the default speech rate). */
- (void)_speakContinuouslyWithRate:(NSNumber *)rate reverse:(NSNumber *)reverse {
    if (_text.marker == nil || [self _cancelSearchAndReset:YES]) {
        return;
    }
    _stopping = NO;
    _rate = [rate intValue];
    _reverse = (BOOL)[reverse intValue];
    _ignoreSpeakingCallbacks = YES;
    _speakingBase = _text.index;
    if (_rate == 3) {
        [[VOTOutputManager outputManager] defaultSpeechRate];   /* as on the 3GS: the result is not used */
    }
    _continuous = YES;
    if (!_isSpeaking) {
        [self _speakCurrentElement];
    } else {
        _changing = YES;
        [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0];
    }
}

/* Ends an attribute search; with reset, the content it started from is loaded again.
 * YES if a search was running. */
- (BOOL)_cancelSearchAndReset:(BOOL)reset {
    [_searchTimer cancel];
    if (_searchStartString == NULL) {
        return NO;
    }
    if (reset) {
        [self setContent:_searchStartString withContext:_searchStartContext];
    }
    CFRelease(_searchStartString);
    _searchStartString = NULL;
    [_searchStartContext release];
    _searchStartContext = nil;
    [_searchDictionary release];
    _searchDictionary = nil;
    return YES;
}

- (void)dealloc {
    [_searchTimer invalidate];
    [_searchTimer release];
    if (_searchStartString != NULL) {
        CFRelease(_searchStartString);
    }
    [_searchStartContext release];
    [_searchDictionary release];
    if (_retainer != NULL) {
        CFRelease(_retainer);
    }
    [_fillerThread release];
    [_outputThread release];
    [super dealloc];   /* as on the 3GS: the delegate is not released */
}

/* One step of an attribute search (the rotor's headings, links ...): the next element marker; when
 * it has the attribute, stop there and speak it, else move on (the filler tops off on the way).
 * Back at the start, or at the end of the list, the wrap sound and the content is restored. */
- (void)_performSearch {
    BOOL cancelled = [_searchTimer isCancelled];
    if (cancelled || _searchDictionary == nil) {
        return;
    }
    id skip = [_searchDictionary objectForKey:@"skip"];
    id reverse = [_searchDictionary objectForKey:@"reverse"];
    id attribute = [_searchDictionary objectForKey:@"attribute"];
    VOTScrubberMarker *next = [self _nextMarkerAfterMarker:_text.marker skip:skip reverse:reverse];
    if (next == nil || next == _searchStopMarker) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
        [self _cancelSearchAndReset:YES];
        return;
    }
    id value = VOTScrubberGetMarker([next string], [next location], (CFStringRef)attribute);
    if (value == nil || ![value boolValue]) {
        _text.marker = next;
        _text.index = (int)[next location];
        _searchStopMarker = next;
        [self _checkTankAndSearch];
    } else {
        _text.marker = next;
        _text.index = (int)[next location];
        [self _cancelSearchAndReset:cancelled];
        [_delegate willScrubContentWithContext:[_text.marker context]];
        [self _checkTank];
    }
}

- (void)_moveToNextAttributeIfNeeded:(CFMutableStringRef)attribute reverse:(NSNumber *)reverse {
    id value = VOTScrubberGetMarker([_text.marker string], _text.index, attribute);
    if (value == nil || ![value boolValue]) {
        [self _moveToNextChunk:[NSNumber numberWithInt:3] attribute:attribute skip:[NSNumber numberWithInt:0]
                       reverse:reverse];
    }
}

/* Unlinks the elements the filler dropped (left/right: the outermost elements removed on that side)
 * and lets the garbage go. */
- (void)_purgeGarbage:(CFMutableArrayRef)garbage leftElement:(CFMutableAttributedStringRef)left
         rightElement:(CFMutableAttributedStringRef)right {
    VOTScrubberMarker *marker;
    if (left != NULL) {
        marker = [VOTScrubberGetMarker(left, 0, kVOTScrubberWordTail) nextMarker];
        [marker setPreviousMarker:nil];
        _text.wordMarkers.head = marker;
        marker = [VOTScrubberGetMarker(left, 0, kVOTScrubberElementContext) nextMarker];
        [marker setPreviousMarker:nil];
        _text.elementMarkers.head = marker;
    }
    if (right != NULL) {
        marker = [VOTScrubberGetMarker(right, 0, kVOTScrubberWordHead) previousMarker];
        [marker setNextMarker:nil];
        _text.wordMarkers.tail = marker;
        marker = [VOTScrubberGetMarker(right, 0, kVOTScrubberElementContext) previousMarker];
        [marker setNextMarker:nil];
        _text.elementMarkers.tail = marker;
    }
    if (garbage != NULL) {
        CFRelease(garbage);
    }
}

/* Links an element at the end of the word and element lists (output thread). */
- (void)_appendElement:(CFMutableAttributedStringRef)element {
    VOTScrubberMarker *head = VOTScrubberGetMarker(element, 0, kVOTScrubberWordHead);
    VOTScrubberMarker *tail = VOTScrubberGetMarker(element, 0, kVOTScrubberWordTail);
    VOTScrubberMarker *elementMarker = VOTScrubberGetMarker(element, 0, kVOTScrubberElementContext);
    VOTScrubberMarker *wordTail = _text.wordMarkers.tail;
    if (wordTail == nil) {
        _text.wordMarkers.head = head;
        _text.wordMarkers.tail = tail;
    } else if (head != nil) {
        [wordTail setNextMarker:head];
        [head setPreviousMarker:_text.wordMarkers.tail];
        _text.wordMarkers.tail = tail;
    }
    VOTScrubberMarker *elementTail = _text.elementMarkers.tail;
    if (elementTail == nil) {
        _text.elementMarkers.head = elementMarker;
        _text.elementMarkers.tail = elementMarker;
    } else if (elementMarker != nil) {
        [elementTail setNextMarker:elementMarker];
        [elementMarker setPreviousMarker:_text.elementMarkers.tail];
        _text.elementMarkers.tail = elementMarker;
    }
    if (_text.marker == nil) {
        _text.marker = elementMarker;
        _text.lastMarker = nil;
        _text.index = 0;
    }
}

/* Links an element at the start of the lists (output thread). */
- (void)_prependElement:(CFMutableAttributedStringRef)element {
    VOTScrubberMarker *head = VOTScrubberGetMarker(element, 0, kVOTScrubberWordHead);
    VOTScrubberMarker *tail = VOTScrubberGetMarker(element, 0, kVOTScrubberWordTail);
    VOTScrubberMarker *elementMarker = VOTScrubberGetMarker(element, 0, kVOTScrubberElementContext);
    VOTScrubberMarker *wordHead = _text.wordMarkers.head;
    if (wordHead == nil) {
        _text.wordMarkers.head = head;
        _text.wordMarkers.tail = tail;
    } else if (tail != nil) {
        [wordHead setPreviousMarker:tail];
        [tail setNextMarker:_text.wordMarkers.head];
        _text.wordMarkers.head = head;
    }
    VOTScrubberMarker *elementHead = _text.elementMarkers.head;
    if (elementHead == nil) {
        _text.elementMarkers.head = elementMarker;
        _text.elementMarkers.tail = elementMarker;
    } else if (elementMarker != nil) {
        [elementHead setPreviousMarker:elementMarker];
        [elementMarker setNextMarker:_text.elementMarkers.head];
        _text.elementMarkers.head = elementMarker;
    }
    if (_text.marker == nil) {
        _text.marker = elementMarker;
        _text.lastMarker = nil;
        _text.index = 0;
    }
}

/* The element was reloaded: put the new markers in the old ones' place and make it current
 * (output thread; releases the old element, which the filler retained). */
- (void)_setCurrentElement:(CFMutableAttributedStringRef)element withReplacement:(CFMutableAttributedStringRef)replacement {
    VOTScrubberMarker *oldHead = VOTScrubberGetMarker(element, 0, kVOTScrubberWordHead);
    VOTScrubberMarker *oldTail = VOTScrubberGetMarker(element, 0, kVOTScrubberWordTail);
    VOTScrubberMarker *oldElement = VOTScrubberGetMarker(element, 0, kVOTScrubberElementContext);
    VOTScrubberMarker *newHead = VOTScrubberGetMarker(replacement, 0, kVOTScrubberWordHead);
    VOTScrubberMarker *newTail = VOTScrubberGetMarker(replacement, 0, kVOTScrubberWordTail);
    VOTScrubberMarker *newElement = VOTScrubberGetMarker(replacement, 0, kVOTScrubberElementContext);
    VOTScrubberMarker *neighbour = [oldHead previousMarker];
    [newHead setPreviousMarker:neighbour];
    [neighbour setNextMarker:newHead];
    neighbour = [oldTail nextMarker];
    [newTail setNextMarker:neighbour];
    [neighbour setPreviousMarker:newTail];
    neighbour = [oldElement previousMarker];
    [newElement setPreviousMarker:neighbour];
    [neighbour setNextMarker:newElement];
    neighbour = [oldElement nextMarker];
    [newElement setNextMarker:neighbour];
    [neighbour setPreviousMarker:newElement];
    if (_text.wordMarkers.head == oldHead) {
        _text.wordMarkers.head = newHead;
    }
    if (_text.wordMarkers.tail == oldTail) {
        _text.wordMarkers.tail = newTail;
    }
    if (_text.elementMarkers.head == oldElement) {
        _text.elementMarkers.head = newElement;
    }
    if (_text.elementMarkers.tail == oldElement) {
        _text.elementMarkers.tail = newElement;
    }
    _text.marker = newElement;
    _text.lastMarker = nil;
    _text.index = 0;
    CFRelease(element);
}

- (void)_purgeElementsWithGarbage:(CFMutableArrayRef)garbage {
    memset(&_text, 0, sizeof(_text));
    if (garbage != NULL) {
        CFRelease(garbage);
    }
}

/* Asks the data source for count elements past context (filler thread) and links them in on the
 * output thread. Returns how many were added. */
- (long)_addContentWithCount:(long)count context:(id)context reverse:(BOOL)reverse {
    long added = 0;
    CFArrayRef contents = NULL;
    CFArrayRef contexts = NULL;
    [_dataSource getContentArray:&contents andContextArray:&contexts fromContext:context count:count reverse:reverse];
    if (contents == NULL) {
        return 0;
    }
    CFIndex total = CFArrayGetCount(contents);
    for (CFIndex i = 0; i < total; i++) {
        CFMutableAttributedStringRef content = (CFMutableAttributedStringRef)CFArrayGetValueAtIndex(contents, i);
        id elementContext = (id)CFArrayGetValueAtIndex(contexts, i);
        VOTScrubberMarker *marker = nil;
        CFMutableAttributedStringRef element = [self _createElementWithContent:content context:elementContext marker:&marker];
        if (element == NULL) {
            continue;
        }
        SEL link;
        if (!reverse) {
            CFArrayAppendValue(_retainer, element);
            _bookEndMarkers.tail = marker;
            link = @selector(_appendElement:);
        } else {
            CFArrayInsertValueAtIndex(_retainer, 0, element);
            _bookEndMarkers.head = marker;
            link = @selector(_prependElement:);
        }
        [_outputThread performSelector:link onTarget:self count:1 objects:(id)element];
        added++;
        CFRelease(element);
    }
    if (added > 0) {
        [_outputThread performSelector:@selector(_notifyContentWasLoaded) onTarget:self count:0 objects:nil];
    }
    return added;
}

/* skip + 1 steps along the list (forward or reverse), not counting "__SKIP__" elements; at the end
 * of the list, the last marker reached. */
- (id)_nextMarkerAfterMarker:(VOTScrubberMarker *)marker skip:(NSNumber *)skip reverse:(NSNumber *)reverse {
    SEL step = [reverse boolValue] ? @selector(previousMarker) : @selector(nextMarker);
    int steps = 0;
    int limit = [skip intValue] + 1;
    while (steps < limit) {
        VOTScrubberMarker *next = ((id (*)(id, SEL))(void *)objc_msgSend)(marker, step);
        if (next == nil) {
            break;
        }
        if ([(NSString *)CFAttributedStringGetString([next string]) isEqualToString:@"__SKIP__"]) {
            steps--;
        }
        steps++;
        marker = next;
    }
    return marker;
}

/* The heart of movement (output thread): chunk 0 letter, 1 word, 2 element, 3 the next element with
 * attribute (a search). At either end, or onto a "__SKIP__" element, the wrap sound. */
- (void)_moveToNextChunk:(NSNumber *)chunk attribute:(CFMutableStringRef)attribute skip:(NSNumber *)skip
                 reverse:(NSNumber *)reverse {
    if (_text.marker == nil || [self _cancelSearchAndReset:YES]) {
        return;
    }
    VOTScrubberMarker *start = _text.marker;
    _reverse = [reverse boolValue];
    BOOL moved = NO;
    VOTScrubberMarker *next;
    switch ([chunk intValue]) {
        case 0: {
            int offset = [skip intValue] + 1;
            if ([reverse boolValue]) {
                offset = -offset;
            }
            int index = offset + _text.index;
            if (index < 0 || index >= CFAttributedStringGetLength([_text.marker string])) {
                _borderHit = YES;
            } else {
                _text.index = index;
            }
            if ([(NSString *)CFAttributedStringGetString([_text.marker string]) isEqualToString:@"__SKIP__"]) {
                _borderHit = YES;
            }
            BOOL shouldSpeak = YES;
            [_delegate willScrubPosition:_text.index forContext:[_text.marker context] shouldSpeak:&shouldSpeak];
            if (!shouldSpeak) {
                _borderHit = NO;
            }
            break;
        }
        case 1:
            [self _moveToMarkerWithType:kVOTScrubberMarkerWord usingAttribute:(CFMutableStringRef)kVOTScrubberWordContext];
            next = [self _nextMarkerAfterMarker:_text.marker skip:skip reverse:reverse];
            if (next == nil || start == next) {
                _borderHit = YES;
                break;
            }
            if (![[next context] isEqual:[start context]]) {
                /* words stay inside the element */
                _text.marker = start;
                _text.index = (int)[_text.marker location];
                _borderHit = YES;
                break;
            }
            _text.marker = next;
            _text.index = (int)[_text.marker location];
            moved = YES;
            break;
        case 2:
            [self _moveToMarkerWithType:kVOTScrubberMarkerElement usingAttribute:(CFMutableStringRef)kVOTScrubberElementContext];
            next = [self _nextMarkerAfterMarker:_text.marker skip:skip reverse:reverse];
            if (next == nil || start == next) {
                _borderHit = YES;
                break;
            }
            if ([(NSString *)CFAttributedStringGetString([next string]) isEqualToString:@"__SKIP__"]) {
                _borderHit = YES;
                break;
            }
            _text.marker = next;
            _text.index = (int)[_text.marker location];
            moved = YES;
            break;
        case 3:
            if (attribute != NULL) {
                [self _moveToMarkerWithType:kVOTScrubberMarkerElement usingAttribute:(CFMutableStringRef)kVOTScrubberElementContext];
                [self _startSearchWithAttribute:(NSString *)attribute skip:skip reverse:reverse];
            }
            break;
        default:
            break;
    }
    if (!_borderHit) {
        if (moved) {
            [_delegate willScrubContentWithContext:[_text.marker context]];
            [self _checkTank];
        }
    } else {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
        _borderHit = NO;
    }
}

- (CFMutableStringRef)_currentLetter {
    CFStringRef string = CFAttributedStringGetString([_text.marker string]);
    CFStringRef letter = CFStringCreateWithSubstring(NULL, string, CFRangeMake(_text.index, 1));
    return (CFMutableStringRef)[(id)letter autorelease];
}

- (CFMutableStringRef)_currentElement {
    [self _moveToMarkerWithType:kVOTScrubberMarkerElement usingAttribute:(CFMutableStringRef)kVOTScrubberElementContext];
    CFStringRef string = CFAttributedStringGetString([_text.marker string]);
    VOTScrubberRange range = [_text.marker range];
    CFStringRef element = CFStringCreateWithSubstring(NULL, string, CFRangeMake(range.location, range.length));
    return (CFMutableStringRef)[(id)element autorelease];
}

- (CFMutableStringRef)_currentWord {
    [self _moveToMarkerWithType:kVOTScrubberMarkerWord usingAttribute:(CFMutableStringRef)kVOTScrubberWordContext];
    CFStringRef string = CFAttributedStringGetString([_text.marker string]);
    VOTScrubberRange range = [_text.marker range];
    CFStringRef word = CFStringCreateWithSubstring(NULL, string, CFRangeMake(range.location, range.length));
    return (CFMutableStringRef)[(id)word autorelease];
}

- (void)_stopSpeaking {
    if (SCRCLogMaskFleizach) {
        NSLog(@"**** STOP ****");
    }
    if (_continuous) {
        [_delegate didFinishSpeakingContinously:NO];
    }
    _changing = NO;
    _continuous = NO;
    _isSpeaking = NO;
    VOTOutputManager *outputManager = [VOTOutputManager outputManager];
    _stopping = YES;
    [outputManager stopSpeakingAtBoundary:1];
}

/* Remembers where the search started (to come back to if it finds nothing) and starts the timer. */
- (void)_startSearchWithAttribute:(NSString *)attribute skip:(NSNumber *)skip reverse:(NSNumber *)reverse {
    if (_searchStartString != NULL) {
        CFRelease(_searchStartString);
    }
    [_searchStartContext release];
    _searchStartContext = nil;   /* VOT2G: the 3GS releases it again below without clearing it (it is always nil here) */
    [_searchDictionary release];
    _searchStartString = (CFMutableAttributedStringRef)CFRetain([_text.marker string]);
    if (_searchStartString != NULL) {
        [_searchStartContext release];
        _searchStartContext = [[_text.marker context] retain];
        if (_searchStartContext != nil) {
            _searchDictionary = [[NSDictionary allocWithZone:NULL] initWithObjectsAndKeys:attribute, @"attribute", skip,
                                                                                          @"skip", reverse, @"reverse", nil];
            _searchStopMarker = _text.marker;
            [_searchTimer dispatchAfterDelay:0.0];
            return;
        }
        CFRelease(_searchStartString);
        _searchStartString = NULL;
    }
    NSLog(@"ERROR: could not remember current location before searching");
}

/* Makes the current marker one of type (word or element), from the attribute at the current
 * index, or the nearest index that has it (searching alternately forward and backward). */
- (void)_moveToMarkerWithType:(int)type usingAttribute:(CFMutableStringRef)attribute {
    if ([_text.marker type] == type) {
        return;
    }
    CFMutableAttributedStringRef string = [_text.marker string];
    VOTScrubberMarker *found = VOTScrubberGetMarker(string, _text.index, attribute);
    if (found != nil) {
        _text.marker = found;
        return;
    }
    CFIndex last = CFAttributedStringGetLength(string) - 1;
    int position = _text.index;
    BOOL forwardDone = NO, backwardDone = NO, forwardTurn = YES;
    int forwardStep = 1, backwardStep = 1;
    for (;;) {
        if (!forwardDone && forwardTurn) {
            position = _text.index + forwardStep;
            if (position > last) {
                position = (int)last;
                forwardDone = YES;
            } else {
                forwardStep++;
            }
            forwardTurn = backwardDone;
        } else if (!backwardDone && !forwardTurn) {
            position = _text.index - backwardStep;
            if (position < 0) {
                position = 0;
                backwardDone = YES;
            } else {
                backwardStep++;
            }
            forwardTurn = !forwardDone;
        }
        if (backwardDone && forwardDone) {
            NSLog(@"**** can't find requested marker: %@ ****", attribute);
            _text.marker = nil;   /* as on the 3GS */
            return;
        }
        found = VOTScrubberGetMarker(string, position, attribute);
        if (found != nil) {
            break;
        }
    }
    _text.index = position;
    _text.marker = found;
    [self _checkTank];
}

/* New content (filler thread). With content for an element already in the window, that element is
 * replaced in place; otherwise the window starts afresh from it. Then the data source is told. */
- (void)_setContent:(CFMutableAttributedStringRef)content withContext:(id)context topOff:(NSNumber *)topOff {
    if (_retainer != NULL) {
        CFIndex count = CFArrayGetCount(_retainer);
        if (content != NULL && count > 0) {
            VOTScrubberMarker *marker = nil;
            CFMutableAttributedStringRef element = [self _createElementWithContent:content context:context marker:&marker];
            if (element != NULL) {
                CFIndex index = CFArrayGetFirstIndexOfValue(_retainer, CFRangeMake(0, count), element);
                CFMutableAttributedStringRef old;
                if (index != -1 && (old = (CFMutableAttributedStringRef)CFArrayGetValueAtIndex(_retainer, index)) != NULL) {
                    VOTScrubberMarker *oldMarker = VOTScrubberGetMarker(old, 0, kVOTScrubberElementContext);
                    if (_bookEndMarkers.head == oldMarker) {
                        _bookEndMarkers.head = marker;
                    }
                    if (_bookEndMarkers.tail == oldMarker) {
                        _bookEndMarkers.tail = marker;
                    }
                    CFRetain(old);
                    const void *values[1] = { element };
                    CFArrayReplaceValues(_retainer, CFRangeMake(index, 1), values, 1);
                    [_outputThread performSelector:@selector(_setCurrentElement:withReplacement:) onTarget:self count:2
                                           objects:(id)old, (id)element];
                    if ([topOff boolValue]) {
                        [self _topOffFromElement:element];
                    }
                    CFRelease(element);
                    goto notify;
                }
                CFRelease(element);
            }
        }
        _bookEndMarkers.head = nil;
        _bookEndMarkers.tail = nil;
        [_outputThread performSelector:@selector(_purgeElementsWithGarbage:) onTarget:self count:1 objects:(id)_retainer];
        _retainer = NULL;
    }
    if (content != NULL) {
        CFArrayCallBacks callbacks = kCFTypeArrayCallBacks;
        callbacks.equal = VOTScrubberElementsEqual;
        _retainer = CFArrayCreateMutable(NULL, 0, &callbacks);
        VOTScrubberMarker *marker = nil;
        CFMutableAttributedStringRef element = [self _createElementWithContent:content context:context marker:&marker];
        if (element != NULL) {
            CFArrayAppendValue(_retainer, element);
            _bookEndMarkers.head = marker;
            _bookEndMarkers.tail = marker;
            [_outputThread performSelector:@selector(_appendElement:) onTarget:self count:1 objects:(id)element];
            _lastFillIndex = 0;
            [self _topOffFromElement:element];
            CFRelease(element);
        }
    }
notify:
    [_outputThread performSelector:@selector(_notifyContentWasLoadedWithContext:) onTarget:self count:1 objects:context];
}

/* An element string with its markers: one element marker, and a word marker for each run of
 * characters outside whitespace and newlines (one word over everything when there is none). */
- (CFMutableAttributedStringRef)_createElementWithContent:(CFMutableAttributedStringRef)content context:(id)context
                                                   marker:(VOTScrubberMarker **)marker {
    CFMutableAttributedStringRef element = CFAttributedStringCreateMutableCopy(NULL, 0, content);
    CFIndex length = CFAttributedStringGetLength(element);
    if (length == 0) {
        CFAttributedStringReplaceString(element, CFRangeMake(0, 0), CFSTR(" "));
        length = 1;
    }
    VOTScrubberMarker *elementMarker = [[VOTScrubberMarker allocWithZone:NULL] initWithString:element
                                                                                         type:kVOTScrubberMarkerElement];
    VOTScrubberRange whole = { 0, (int)length };
    [elementMarker setRange:whole];
    [elementMarker setContext:context];
    CFAttributedStringSetAttribute(element, CFRangeMake(0, 1), kVOTScrubberElementStart, elementMarker);
    CFAttributedStringSetAttribute(element, CFRangeMake(0, length), kVOTScrubberElementContext, elementMarker);
    *marker = elementMarker;
    CFCharacterSetRef whitespace = CFCharacterSetGetPredefined(3);   /* kCFCharacterSetWhitespaceAndNewline */
    CFStringRef text = CFAttributedStringGetString(content);
    CFIndex textLength = CFStringGetLength(text);
    CFAttributedStringBeginEditing(element);
    VOTScrubberMarker *firstWord = nil;
    VOTScrubberMarker *word = nil;
    BOOL atBreak = YES;
    for (CFIndex i = 0; i < length; i++) {
        /* VOT2G: the 3GS reads through a CFStringInlineBuffer over range (0, length); for i beyond
         * the content it would read outside the string, here it reads 0 (content is never empty). */
        UniChar c = (i < textLength) ? CFStringGetCharacterAtIndex(text, i) : 0;
        if (CFCharacterSetIsCharacterMember(whitespace, c)) {
            atBreak = YES;
            continue;
        }
        if (!atBreak) {
            continue;
        }
        VOTScrubberMarker *next = [[VOTScrubberMarker allocWithZone:NULL] initWithString:element type:kVOTScrubberMarkerWord];
        [next setLocation:i];
        [next setContext:context];
        [next setElementMarker:elementMarker];
        if (firstWord != nil) {
            [word setLength:i - [word location]];
            [word setNextMarker:next];
            [next setPreviousMarker:word];
        } else {
            firstWord = next;
        }
        [next setLength:length - i];
        CFAttributedStringSetAttribute(element, CFRangeMake(i, 1), kVOTScrubberWordStart, next);
        CFAttributedStringSetAttribute(element, CFRangeMake(i, length - i), kVOTScrubberWordContext, next);
        [next release];
        atBreak = NO;
        word = next;
    }
    if (firstWord == nil) {
        word = [[VOTScrubberMarker allocWithZone:NULL] initWithString:element type:kVOTScrubberMarkerWord];
        [word setRange:whole];
        [word setContext:context];
        [word setElementMarker:elementMarker];
        CFAttributedStringSetAttribute(element, CFRangeMake(0, 1), kVOTScrubberWordStart, word);
        CFAttributedStringSetAttribute(element, CFRangeMake(0, length), kVOTScrubberWordContext, word);
        [word release];
        firstWord = word;
    }
    CFAttributedStringSetAttribute(element, CFRangeMake(0, length), kVOTScrubberWordHead, firstWord);
    CFAttributedStringSetAttribute(element, CFRangeMake(0, length), kVOTScrubberWordTail, word);
    [elementMarker release];
    CFAttributedStringEndEditing(element);
    return element;
}

/* Keeps the window around element (filler thread): 7 more elements on the side it is within 7 of
 * the last fill position, 10 each way when the window holds only this element; then at most 10
 * elements left and 11 right of it are kept and the rest purged. */
- (void)_topOffFromElement:(CFMutableAttributedStringRef)element {
    if (_retainer == NULL) {
        return;
    }
    CFIndex count = CFArrayGetCount(_retainer);
    if (element == NULL || count <= 0) {
        return;
    }
    CFIndex index = CFArrayGetFirstIndexOfValue(_retainer, CFRangeMake(0, count), element);
    int distance = (int)index - _lastFillIndex;
    id context;
    BOOL reverse;
    if (distance < 7) {
        if (distance > -7) {
            if (count != 1) {
                return;
            }
            [self _addContentWithCount:10 context:[_bookEndMarkers.tail context] reverse:NO];
            long added = [self _addContentWithCount:10 context:[_bookEndMarkers.head context] reverse:YES];
            _lastFillIndex = (int)(added + index);
            return;
        }
        context = [_bookEndMarkers.head context];
        reverse = YES;
    } else {
        context = [_bookEndMarkers.tail context];
        reverse = NO;
    }
    if ([self _addContentWithCount:7 context:context reverse:reverse] <= 0) {
        return;
    }
    count = CFArrayGetCount(_retainer);
    index = CFArrayGetFirstIndexOfValue(_retainer, CFRangeMake(0, count), element);
    int left = (index < 11) ? 0 : (int)index - 10;
    int right = (count - index < 12) ? 0 : (int)(count - index) - 11;
    _lastFillIndex = (int)index;
    if (right <= 0 && left <= 0) {
        return;
    }
    NSMutableArray *garbage = [[NSMutableArray allocWithZone:NULL] initWithCapacity:right + left];
    const void *rightElement = NULL;
    const void *leftElement = NULL;
    if (right > 0) {
        CFIndex first = count - right;
        rightElement = CFArrayGetValueAtIndex(_retainer, first);
        CFArrayAppendValue((CFMutableArrayRef)garbage, rightElement);
        for (CFIndex i = first + 1; i < count; i++) {
            CFArrayAppendValue((CFMutableArrayRef)garbage, CFArrayGetValueAtIndex(_retainer, i));
        }
        CFArrayReplaceValues(_retainer, CFRangeMake(first, right), NULL, 0);
        _bookEndMarkers.tail = VOTScrubberGetMarker((CFAttributedStringRef)CFArrayGetValueAtIndex(_retainer, first - 1), 0,
                                                    kVOTScrubberElementContext);
    }
    if (left > 0) {
        _lastFillIndex -= left;
        leftElement = CFArrayGetValueAtIndex(_retainer, left - 1);
        CFArrayAppendValue((CFMutableArrayRef)garbage, leftElement);
        for (int i = 0; i < left - 1; i++) {
            CFArrayAppendValue((CFMutableArrayRef)garbage, CFArrayGetValueAtIndex(_retainer, i));
        }
        CFArrayReplaceValues(_retainer, CFRangeMake(0, left), NULL, 0);
        _bookEndMarkers.head = VOTScrubberGetMarker((CFAttributedStringRef)CFArrayGetValueAtIndex(_retainer, 0), 0,
                                                    kVOTScrubberElementContext);
    }
    [_outputThread performSelector:@selector(_purgeGarbage:leftElement:rightElement:) onTarget:self count:3
                           objects:garbage, (id)leftElement, (id)rightElement];
}

@end

/* VOT2G: VOTTesterHelper (3GS vot 0x1bc48), a plist reader for the test mode. */
@implementation VOTTesterHelper

+ (id)readPlist:(NSString *)name {
    NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"plist"];
    NSData *data = [NSData dataWithContentsOfFile:path];
    NSString *error = nil;
    NSUInteger format;
    id plist = [NSPropertyListSerialization propertyListFromData:data mutabilityOption:0 format:&format
                                                errorDescription:&error];
    if (plist == nil) {
        NSLog(@"Error reading plist from file '%s', error = '%s'", [path UTF8String], [error UTF8String]);
        [error release];
    }
    return plist;
}

@end
