/* VOT2G: VOTElementManager (3GS vot 0x14bd8-0x1ae48), the heart of VoiceOver by touch.
 *
 * The workspace hands it VOTEvents (-handleEvent:) and SpringBoard's AX notifications
 * (-handleNotification:withData:); both are re-posted to the manager's own SCRCThread (thread key
 * self), where -_handleEvent: looks the command up in _commands (command number -> target/selector)
 * and runs the handler. The current element lives in the VOTScrubberManager (-scrubberElement),
 * which also reads continuously ("read all") and moves by character, word, element or web
 * attribute. Every element is a VOTElement: a hit test at a screen point (-initWithPosition:) or an
 * application (-initApplicationWithPosition:) through SpringBoard's system-wide AX server.
 *
 * Constants (3GS values, kept): see analysis/m5_notes_vot.md. */
#include "VOTInternal.h"
#if VOT2G_TYPING_MODES || VOT2G_SECURE_CHARACTER
#include "VOTTouchTyping.h"
#endif
#if VOT2G_SECURE_CHARACTER
#include "VOT2GSecureCharacter.h"
#endif
#if VOT2G_TYPING_MODES

/* The typing modes (VOTTouchTyping.h). The names are the iPad's 3.2 vot's; the spoken names come from
 * VOTLocalizedStrings, which the payload fills (scripts/vot2g/payload.py). Both names are in every
 * typing-mode build, so the build is held to the same 3.2 interface whichever modes it has. */
NSString *kVOTTypingModeStandard = @"TypingModeStandard";
NSString *kVOTTypingModeTouchTyping = @"TypingModeTouchTyping";
#define kVOTTypingModePreference @"TypingMode"

/* Which modes this vot has, for scripts/vot2g/payload.py (a C string: no CFString is added). */
__attribute__((used)) static const char kVOT2GTypingModesBuilt[] = "VOT2G typing modes: standard"
#if VOT2G_TOUCH_TYPING
    " touch"
#endif
#if VOT2G_DIRECT_TOUCH_TYPING
    " direct"
#endif
    ;

#if VOT2G_DIRECT_TOUCH_TYPING
/* Direct Touch Typing's name, made from a C string: the iPad has no such CFString. */
static NSString *sVOTTypingModeDirectTouchTyping = nil;
#endif

/* The saved-mode name of a kVOTTouchTypingMode value (nil for one that was not built in). */
static NSString *VOTTypingModeName(int mode) {
    switch (mode) {
        case kVOTTouchTypingModeStandard: return kVOTTypingModeStandard;
#if VOT2G_TOUCH_TYPING
        case kVOTTouchTypingModeTouch: return kVOTTypingModeTouchTyping;
#endif
#if VOT2G_DIRECT_TOUCH_TYPING
        case kVOTTouchTypingModeDirect:
            if (sVOTTypingModeDirectTouchTyping == nil) {
                sVOTTypingModeDirectTouchTyping =
                    [[NSString alloc] initWithUTF8String:kVOTTouchTypingModeNames[kVOTTouchTypingModeDirect]];
            }
            return sVOTTypingModeDirectTouchTyping;
#endif
        default: return nil;
    }
}

/* The kVOTTouchTypingMode value of the current mode name (Standard when it is not a built-in mode). */
static int VOTTypingModeOfName(NSString *name) {
    for (int mode = kVOTTouchTypingModeTouch; mode < kVOTTouchTypingModeCount; mode++) {
        NSString *known = VOTTypingModeName(mode);
        if (known != nil && [name isEqualToString:known]) {
            return mode;
        }
    }
    return kVOTTouchTypingModeStandard;
}
#endif /* VOT2G_TYPING_MODES */

#if VOT2G_CONTROL_KEYS
/* Touch typing and SecureCharacter: the keys that type no character (VOTTouchTyping.h).
 * Foundation's NSFileManager (iPhone OS 2.0), which the rest of vot does not use. */
@interface NSFileManager : NSObject
+ (NSFileManager *)defaultManager;
- (NSArray *)contentsOfDirectoryAtPath:(NSString *)path error:(id *)error;
@end

/* The spoken labels of the control keys (VOTTouchTyping.h), in every language of the accessibility
 * bundles that name them, read once from their Accessibility.strings. C strings only: the paths and
 * keys add no CFStrings to vot. */
static NSArray *VOTTouchTypingControlKeyLabels(void) {
    static NSMutableArray *labels = nil;
    if (labels != nil) {
        return labels;
    }
    labels = [[NSMutableArray alloc] init];
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *root = [NSString stringWithUTF8String:"/System/Library/AccessibilityBundles"];
    NSString *lprojSuffix = [NSString stringWithUTF8String:".lproj"];
    NSString *table = [NSString stringWithUTF8String:"Accessibility.strings"];
    for (int b = 0; kVOTTouchTypingControlKeyBundles[b] != 0; b++) {
        NSString *bundle = [root stringByAppendingPathComponent:[NSString stringWithUTF8String:kVOTTouchTypingControlKeyBundles[b]]];
        for (NSString *lproj in [files contentsOfDirectoryAtPath:bundle error:NULL]) {
            if (![lproj hasSuffix:lprojSuffix]) {
                continue;
            }
            NSDictionary *strings = [NSDictionary dictionaryWithContentsOfFile:
                                     [[bundle stringByAppendingPathComponent:lproj] stringByAppendingPathComponent:table]];
            for (int k = 0; kVOTTouchTypingControlKeyStringKeys[k] != 0; k++) {
                id text = [strings objectForKey:[NSString stringWithUTF8String:kVOTTouchTypingControlKeyStringKeys[k]]];
                if ([text isKindOfClass:[NSString class]] && [text length] != 0 && ![labels containsObject:text]) {
                    [labels addObject:text];
                }
            }
        }
    }
    VOT2GDebugLog(@"VOT2G: touch typing: %u control key labels", (unsigned)[labels count]);
    return labels;
}
#endif /* VOT2G_CONTROL_KEYS */

#if VOT2G_SECURE_CHARACTER
/* SecureCharacter (VOT2GSecureCharacter.h): the announcement UIKit.axbundle sends for a character
 * typed into a secure field (iPhone OS 3.2's kAXAnnouncementTypeSecureTextEntrySound, which 3.1.3's
 * AXRuntime lacks), and the sound vot plays for it. */
#define kVOTAnnouncementTypeSecureTextEntrySound CFSTR(VOT2G_AX_ANNOUNCEMENT_TYPE_SECURE_TEXT_ENTRY_SOUND)
#define kVOTSecureCharacterSound CFSTR(VOT2G_SECURE_CHARACTER_SOUND)
#endif

#if VOT2G_BRAILLE_SCREEN_INPUT
#include "VOTBrailleScreenInput.h"
#endif

#define kVOTDistantPastTime (-3061152000.0)

/* VOTEvent info keys (SCRCIndexMap indexes) */
enum {
    kVOTEventInfoSimulatesPress = 100,   /* NSNumber BOOL: SpringBoard says the touch simulates a press */
    kVOTEventInfoPoint          = 101,   /* NSValue point */
};

/* AX notifications the manager handles (SpringBoard's system-wide server). */
enum {
    kVOTAXScreenChanged         = 1000,
    kVOTAXElementChanged        = 1001,
    kVOTAXScreenLocked          = 1004,
    kVOTAXValueChanged          = 1005,
    kVOTAXAlertReceived         = 1006,
    kVOTAXWebPageLoaded         = 1007,
    kVOTAXAnnouncement          = 1008,
    kVOTAXScrollByPage          = 1009,
    kVOTAXAutoCorrectionMade    = 1010,
    kVOTAXKeyboardKeySelected   = 1012,
    kVOTAXAutoCorrectionDisplay = 1013,
    kVOTAXKeyboardChanged       = 1014,
    kVOTAXElementMoved          = 1016,
};

/* VOTScrubberManager directions and chunk types (-moveInDirection:withChunkType:). */
enum {
    kVOTScrubDirectionPrevious = 1,
    kVOTScrubDirectionNext     = 2,
    kVOTScrubDirectionLeft     = 3,   /* letter/word movement backward */
    kVOTScrubDirectionRight    = 4,
    kVOTScrubChunkLetter       = 0,
    kVOTScrubChunkWord         = 1,
    kVOTScrubChunkElement      = 2,
    kVOTScrubChunkAttribute    = 3,
};

/* -addTextualInformationToRequest:options: */
enum {
    kVOTTextOptionsDefault  = 0,
    kVOTTextOptionsTouch    = 1,
    kVOTTextOptionsActivate = 2,
    kVOTTextOptionsValue    = 4,
};

static NSMutableCharacterSet *sPhoneDigitsSet = nil;


@interface NSLocale : NSObject
- (id)initWithLocaleIdentifier:(NSString *)identifier;
- (id)objectForKey:(id)key;
- (NSString *)displayNameForKey:(id)key value:(id)value;
@end
extern NSString *const NSLocaleIdentifier;

@interface NSCharacterSet (VOTElementManager)
+ (id)decimalDigitCharacterSet;
+ (id)whitespaceCharacterSet;
+ (id)characterSetWithCharactersInString:(NSString *)aString;
@end

@interface NSString (VOTElementManager)
- (NSString *)stringByAppendingFormat:(NSString *)format, ...;
@end

@implementation VOTElementManager

/* ---- small handlers ---- */

- (void)_notificationThreadCancel {
}

- (void)_resetOtherTapInputModes {
    _flags.tapShouldHandleAutofill = NO;
    _flags.tapShouldHandleTextOperation = NO;
}

/* Volume steps of 4%, between 10% and 100%, spoken as a percentage. */
- (void)_handleDecreaseVolume:(VOTEvent *)event {
    (void)event;
    float volume = [[VOTOutputManager outputManager] volume] - 0.04f;
    if (volume < 0.1f) {
        volume = 0.1f;
    }
    [[VOTOutputManager outputManager] setVolume:volume];
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    NSString *string = [[NSString allocWithZone:NULL] initWithFormat:@"%.0f%%", (double)(volume * 100.0f)];
    [request addString:string];
    [string release];
    [request send];
    [request release];
}

- (void)_handleIncreaseVolume:(VOTEvent *)event {
    (void)event;
    float volume = [[VOTOutputManager outputManager] volume] + 0.04f;
    if (volume > 1.0f) {
        volume = 1.0f;
    }
    [[VOTOutputManager outputManager] setVolume:volume];
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    NSString *string = [[NSString allocWithZone:NULL] initWithFormat:@"%.0f%%", (double)(volume * 100.0f)];
    [request addString:string];
    [string release];
    [request send];
    [request release];
}

- (void)_handleRotateOrientation:(VOTEvent *)event {
    [VOTSharedWorkspace rotateDeviceOrientation:([event command] == kVOTCommandRotateRight)];
}

/* A scroll view moved a page: its new status ("page 2 of 5"), the wrap sound when unchanged. */
- (void)_handleScrollByPageNotification:(id)status {
    if (![status isKindOfClass:[NSString class]]) {
        return;
    }
    if (![_lastScrollStatus isEqualToString:status]) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/ScrollPage.aiff"];
    } else {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
    }
    [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0 allRequests:YES];
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:status];
    [request setCannotBeInterrupted:YES];
    [request send];
    [request release];
    [[VOTDisplayManager displayManager] setCursorFrameForElement:nil];
    [status retain];
    [_lastScrollStatus release];
    _lastScrollStatus = status;
}

- (void)_handleAutoCorrectionDisplayNotification:(id)data {
    (void)data;
    _autofillElementIndex = NSNotFound;
    [[VOTOutputManager outputManager] playSoundFast:@"Sounds/BubbleAppear.aiff"];
}

/* UIAccessibilityAnnouncementNotification: a sound, "stop speaking", or text to speak. */
- (void)_handleAnnouncement:(id)announcement {
    if (announcement == nil || ![announcement isKindOfClass:[NSString class]]) {
        return;
    }
    if ([announcement isEqualToString:(NSString *)kAXAnnouncementTypeReorderSound]) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/Reorder.aiff"];
    } else if ([announcement isEqualToString:(NSString *)kAXAnnouncementTypeScrollSound]) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/ScrollPage.aiff"];
#if VOT2G_SECURE_CHARACTER
    } else if ([announcement isEqualToString:(NSString *)kVOTAnnouncementTypeSecureTextEntrySound]) {
        /* SecureCharacter: a character typed into or deleted from a secure field (3.2's place). */
        [[VOTOutputManager outputManager] playSoundFast:(NSString *)kVOTSecureCharacterSound];
#endif
    } else if ([announcement isEqualToString:(NSString *)kAXAnnouncementTypeStopSpeech]) {
        [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0];
    } else if ([announcement isAXAttributedString]) {
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        [request addAttributedString:announcement];
        [request send];
        [request release];
    } else {
        [[VOTOutputManager outputManager] speakSimpleString:announcement];
    }
}

- (void)_updateApplication {
    [self _updateApplicationAndSpeak:[NSNumber numberWithBool:YES]];
}

- (void)updateApplicationAndSpeak:(NSNumber *)speak {
    if (speak == nil) {
        speak = [NSNumber numberWithBool:NO];
    }
    [self performSelector:@selector(_updateApplicationAndSpeak:) withThreadKey:self count:1 objects:speak];
}

- (void)updateApplication {
    [self performSelector:@selector(_updateApplicationAndSpeak:) withThreadKey:self count:1
                  objects:[NSNumber numberWithBool:YES]];
}

/* Index of the first differing character; at the end of the old string, its last index. */
- (int)findLocationOfDifferenceInOldString:(NSString *)oldString withNewString:(NSString *)newString {
    int oldLength = (int)[oldString length];
    int index = 0;
    int newLength = (int)[newString length];
    for (;;) {
        if (index >= oldLength) {
            if (index == oldLength) {
                index--;
            }
            return index;
        }
        if (index >= newLength) {
            return index;
        }
        if ([oldString characterAtIndex:index] != [newString characterAtIndex:index]) {
            return index;
        }
        index++;
    }
}

- (void)_updateFirstResponder {
    VOTElement *responder = [_currentApplication firstResponderElement];
    if (![_firstResponderElement isEqual:responder]) {
        [_firstResponderElement release];
        _firstResponderElement = [responder retain];
        NSString *value = [_firstResponderElement value];
        [_elementTypingBuffer setString:(value != nil) ? value : @""];
    }
}

/* Layout changed (AX notification 1001): re-find the element after 0.75 s; speak it unless the
 * notification said "stop speech". */
- (void)_handleElementChangedNotification:(id)data {
    _flags.shouldSpeakNextLayoutChange = ![data isEqual:(id)kAXAnnouncementTypeStopSpeech];
    [_updateLayoutTimer cancel];
    [_updateLayoutTimer dispatchAfterDelay:0.75];
}

- (void)_updateLayout {
    [self _handleLayoutChange:_flags.shouldSpeakNextLayoutChange];
}

/* The finger came up on an element SpringBoard let through ("simulated press", command 3): click
 * and speak it again. Home-screen icons are remembered so the same icon is found after the launch. */
- (BOOL)_handleSimulatedPress:(VOTEvent *)event {
    (void)event;
    VOTOutputManager *outputManager = [VOTOutputManager outputManager];
    VOTElement *element = [_scrubberManager scrubberElement];
    if (![element doesHaveTraits:kAXPlaysSoundTrait]) {
        [outputManager playSoundFast:@"Sounds/Select.aiff"];
    }
    [outputManager stopSpeakingAtBoundary:0];
    if ([element doesHaveTraits:kAXLaunchIconTrait]) {
        [_cachedSpringBoardIcon release];
        _cachedSpringBoardIcon = [[element label] copyWithZone:NULL];
        [[VOTDisplayManager displayManager] setCursorFrameForElement:nil];
        return YES;
    }
    VOTOutputRequest *request;
    BOOL notKey;
    if (![element doesHaveTraits:kAXKeyboardKeyTrait]) {
        request = [[VOTOutputRequest allocWithZone:NULL] init];
        notKey = YES;
        [element updateLabel];
        [element updateValue];
    } else {
        /* typing feedback 0 or 2: speak the key */
        int feedback = [VOTSharedWorkspace typingFeedback];
        if (feedback != 0 && feedback != 2) {
            return YES;
        }
#if VOT2G_SECURE_CHARACTER
        /* SecureCharacter (VOT2G's adaptation, VOT2GSecureCharacter.h): in a secure field a key that
         * types a character is not spoken; UIKit.axbundle's announcement plays the secure character
         * sound for it. Buttons and control keys are still spoken. The first responder is asked
         * afresh: focus may just have moved into the field. */
        if ([[_currentApplication firstResponderElement] doesHaveTraits:kAXSecureTextFieldTrait]) {
            BOOL isButton = [element doesHaveTraits:kAXButtonTrait];
            id label = isButton ? nil : [element label];
            BOOL isControl = label != nil && [VOTTouchTypingControlKeyLabels() containsObject:label];
            if (VOT2GSecureCharacterKeyIsSilent(YES, isButton, isControl)) {
                VOT2GDebugLog(@"VOT2G: secure character: key not spoken in a secure field");
                return YES;
            }
        }
#endif
        request = [[VOTOutputRequest allocWithZone:NULL] init];
        notKey = NO;
    }
    if ([element doesHaveTraits:(kAXOnTrait | kAXOffTrait)]) {
        [NSThread sleepForTimeInterval:1.0];   /* let a switch settle before reading it */
    }
    [element updateTraits];
    if (![element doesHaveTraits:kAXHasTextCursorTrait]) {
        [element addTextualInformationToRequest:request options:kVOTTextOptionsActivate];
    }
    [request send];
    [request release];
    if (!notKey) {
        [element updateLabel];
    }
    _lastScreenNotificationTime = kVOTDistantPastTime;
    return YES;
}

/* Nothing under the finger: after 25 ms of nothing, the "empty space" click. */
- (void)_echoNoElementForEvent:(VOTEvent *)event {
    [[VOTSpringBoardConnection defaultConnection] setSpringBoardEventLocationOffset:CGPointZero];
    double time = [event time];
    if (_timeSpentOnNothing == kVOTDistantPastTime) {
        _timeSpentOnNothing = time;
    } else if (time - _timeSpentOnNothing > 0.025) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/EmptySpace.aiff"];
        [[VOTDisplayManager displayManager] setCursorFrameForElement:nil];
        _timeSpentOnNothing = kVOTDistantPastTime;
    }
    _flags.elementCenterSoundPlaying = NO;
}

- (void)_handleScrollStatus:(VOTEvent *)event {
    (void)event;
    VOTElement *element = [_scrubberManager scrubberElement];
    if (![element doesHaveTraits:kAXScrollableTrait]) {
        element = [self _nearestScrollableElement:element];
    }
    [[VOTOutputManager outputManager] speakSimpleString:[element scrollStatus]];
}

- (void)_handleScrollDownPage:(VOTEvent *)event {
    (void)event;
    VOTElement *element = [_scrubberManager scrubberElement];
    if (![element doesHaveTraits:kAXScrollableTrait]) {
        element = [self _nearestScrollableElement:element];
    }
    [element scrollDownPage];
}

- (void)_handleScrollByPage:(VOTEvent *)event {
    VOTElement *element = [_scrubberManager scrubberElement];
    if (![element doesHaveTraits:kAXScrollableTrait]) {
        element = [self _nearestScrollableElement:element];
    }
    switch ([event command]) {
        case kVOTCommandScrollUpPage:    [element scrollUpPage]; break;
        case kVOTCommandScrollDownPage:  [element scrollDownPage]; break;
        case kVOTCommandScrollLeftPage:  [element scrollLeftPage]; break;
        case kVOTCommandScrollRightPage: [element scrollRightPage]; break;
        default: break;
    }
}

- (void)_handleToggleMute:(VOTEvent *)event {
    (void)event;
    VOTWorkspace *workspace = VOTSharedWorkspace;
    [workspace setVoiceOverMuted:![workspace voiceOverMuted]];
}

/* Double tap: activate the element (or the chosen autofill suggestion or text operation). */
- (void)_handleSimpleTap:(VOTEvent *)event {
    VOTElement *element = [_scrubberManager scrubberElement];
    if (_flags.tapShouldHandleAutofill) {
        [self _handlePerformTapAutofill:event];
    } else if (_flags.tapShouldHandleTextOperation) {
        [self _handlePerformTextOperation:event];
    } else {
        [element performSimpleTap];
    }
}

- (void)_handlePerformTextOperation:(VOTEvent *)event {
    (void)event;
    VOTElement *responder = [self _currentResponder];
    NSArray *operations = [responder textOperations];
    id operation;
    if ((unsigned int)_selectedTextOperation < [operations count] &&
        (operation = [operations objectAtIndex:_selectedTextOperation]) != nil) {
        [responder performTextOperation:operation];
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/Select.aiff"];
    } else {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
    }
}

/* The element text operations apply to: the current one, or the text field when on a key. */
- (id)_currentResponder {
    VOTElement *element = [_scrubberManager scrubberElement];
    if ([element doesHaveTraits:kAXKeyboardKeyTrait]) {
        element = [_currentApplication firstResponderElement];
    }
    return element;
}

/* Two-finger double tap: answer or end a call, or the application's start/stop (play/pause). */
- (void)_handleStartStopToggle:(VOTEvent *)event {
    (void)event;
    VOTElement *systemWide = [VOTElement systemWideElement];
    if ([systemWide currentCallState] != 0) {
        [[VOTSpringBoardConnection defaultConnection] toggleCallState];
        return;
    }
    if ([systemWide isSystemLocked]) {
        return;
    }
    [_currentApplication startStopToggle];
}

/* Rotor "adjust value": increment/decrement, then speak the new value (wrap sound when unchanged). */
- (void)_handleAdjustValue:(VOTEvent *)event reverse:(BOOL)reverse {
    (void)event;
    VOTElement *element = [_scrubberManager scrubberElement];
    if (!reverse) {
        [element incrementAction];
    } else {
        [element decrementAction];
    }
    [NSThread sleepForTimeInterval:0.1];
    NSString *oldValue = [[element value] retain];
    [element updateValue];
    if ([oldValue isEqualToString:[element value]]) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
    }
    [oldValue release];
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [element addTextualInformationToRequest:request options:kVOTTextOptionsValue];
    [request send];
    [request release];
}

- (void)_handlePreviousWord:(VOTEvent *)event {
    [self _handleWordMovement:event direction:2];
}

- (void)_handleNextWord:(VOTEvent *)event {
    [self _handleWordMovement:event direction:1];
}

/* Rotor "words": in a text field (or on a key: its text field) move the cursor by a word, else
 * read the element word by word. */
- (void)_handleWordMovement:(VOTEvent *)event direction:(int)direction {
    (void)event;
    VOTElement *element = [_scrubberManager scrubberElement];
    BOOL key = [element doesHaveTraits:kAXKeyboardKeyTrait];
    BOOL cursor = [element doesHaveTraits:kAXHasTextCursorTrait];
    if (!cursor) {
        if (!key) {
            [_scrubberManager moveInDirection:(direction == 1) ? kVOTScrubDirectionRight : kVOTScrubDirectionLeft
                                withChunkType:kVOTScrubChunkWord];
            return;
        }
        element = [_currentApplication firstResponderElement];
    } else if (key) {
        element = [_currentApplication firstResponderElement];
    }
    [self _moveCursorForElement:element direction:direction unit:2];
}

- (void)_handleNextLetter:(VOTEvent *)event {
    [self _handleLetterMovement:event direction:1];
}

- (void)_handlePreviousLetter:(VOTEvent *)event {
    [self _handleLetterMovement:event direction:2];
}

- (void)_handleLetterMovement:(VOTEvent *)event direction:(int)direction {
    (void)event;
    VOTElement *element = [_scrubberManager scrubberElement];
    if ([element doesHaveTraits:kAXKeyboardKeyTrait]) {
        element = [_currentApplication firstResponderElement];
    } else if (![element doesHaveTraits:kAXHasTextCursorTrait]) {
        goto scrub;
    }
    if (element != nil) {
        [self _moveCursorForElement:element direction:direction unit:1];
        return;
    }
scrub:
    [_scrubberManager moveInDirection:(direction == 1) ? kVOTScrubDirectionRight : kVOTScrubDirectionLeft
                        withChunkType:kVOTScrubChunkLetter];
}

- (void)_handleSearchRotorDown:(VOTEvent *)event {
    [self _handleSearchRotorMovement:NO event:event];
}

- (void)_handleSearchRotorUp:(VOTEvent *)event {
    [self _handleSearchRotorMovement:YES event:event];
}

/* One-finger flick up/down: move by the rotor's current unit. */
- (void)_handleSearchRotorMovement:(BOOL)up event:(VOTEvent *)event {
    VOTRotor *rotor = _rotor;
    VOTElement *element = [_scrubberManager scrubberElement];
    int direction = up ? kVOTScrubDirectionPrevious : kVOTScrubDirectionNext;
    [rotor updateRotorForElement:element application:_currentApplication];
    NSString *attribute;
    switch ([_rotor currentRotorType]) {
        case kVOTRotorTypeAdjust:
            [self _handleAdjustValue:event reverse:!up];
            return;
        case kVOTRotorTypeAutofill:
            [self _handleNextAutofill:event reverse:up];
            return;
        case kVOTRotorTypeCharacter:
            if (!up) {
                [self _handleNextLetter:event];
            } else {
                [self _handlePreviousLetter:event];
            }
            return;
        case kVOTRotorTypeWord:
            if (!up) {
                [self _handleNextWord:event];
            } else {
                [self _handlePreviousWord:event];
            }
            return;
        case kVOTRotorTypeTextOperation:
            [self _handleNextTextOperationInDirection:up ? 2 : 1 withEvent:event];
            return;
        case kVOTRotorTypeZoom:
            [self _handleZoomMovement:up ? 4 : 3 event:event];
            return;
#if VOT2G_TYPING_MODES
        case kVOTRotorTypeTypingMode:     /* flick down: the next mode; up: the previous one */
            [self _handleRotorTypingModeMovement:up ? 2 : 1 withEvent:event];
            return;
#endif
#if VOT2G_BRAILLE_SCREEN_INPUT
        case kVOTRotorTypeBrailleScreenInput:   /* the rotor stayed on the item (Home turned it off): on again */
            VOTBSIRequestEnter();
            [_rotor speakRotorType];
            return;
#endif
        case kVOTRotorTypeHeader:         attribute = @"Header"; break;
        case kVOTRotorTypeLink:           attribute = @"Link"; break;
        case kVOTRotorTypeFormElement:    attribute = @"FormElement"; break;
        case kVOTRotorTypeVisitedLink:    attribute = @"VisitedLink"; break;
        case kVOTRotorTypeNonVisitedLink: attribute = @"NonVisitedLink"; break;
        case kVOTRotorTypeImage:          attribute = @"Image"; break;
        case kVOTRotorTypeStaticText:     attribute = @"StaticText"; break;
        default: return;
    }
    [_scrubberManager setScrubberAttribute:attribute];
    [_scrubberManager moveInDirection:direction withChunkType:kVOTScrubChunkAttribute];
    [_scrubberManager setScrubberAttribute:nil];
}

- (void)_handleSearchRotorRight:(VOTEvent *)event {
    [self _handleSearchRotorDirection:1 event:event];
}

- (void)_handleSearchRotorLeft:(VOTEvent *)event {
    [self _handleSearchRotorDirection:2 event:event];
}

/* Two-finger rotation: turn the rotor and say the new type. */
- (void)_handleSearchRotorDirection:(int)direction event:(VOTEvent *)event {
    (void)event;
    [_rotor updateRotorForElement:[_scrubberManager scrubberElement] application:_currentApplication];
    BOOL wrapped = NO;
    if (direction == 2) {
        [_rotor decrement:&wrapped];
    } else if (direction == 1) {
        [_rotor increment:&wrapped];
    }
#if VOT2G_BRAILLE_SCREEN_INPUT
    /* Braille Screen Input comes on when the rotor turns onto its item; the workspace has already
     * turned it off when the rotor turned while it was on (VOTBrailleScreenInput.h). */
    switch (VOTBSIRotorTransition(VOTBSIIsActive(), [_rotor currentRotorType] == kVOTRotorTypeBrailleScreenInput)) {
        case kVOTBSIRotorEnter: VOTBSIRequestEnter(); break;
        case kVOTBSIRotorLeave: VOTBSIRequestLeave(); break;
        default: break;
    }
#endif
    [_rotor speakRotorType];
}

- (void)_handleSearchRotorEcho:(VOTEvent *)event {
    (void)event;
    [_rotor updateRotorForElement:[_scrubberManager scrubberElement] application:_currentApplication];
    [_rotor speakRotorType];
}

- (void)_handleCancelSpeaking:(VOTEvent *)event {
    (void)event;
    [_scrubberManager stopReadAll];
    [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0];
}

- (void)_handlePauseSpeaking:(VOTEvent *)event {
    (void)event;
    [[VOTOutputManager outputManager] pauseSpeakingAtBoundary:0];
}

- (void)_handleContinueSpeaking:(VOTEvent *)event {
    (void)event;
    [[VOTOutputManager outputManager] continueSpeaking];
}

- (void)_handleReadAll:(VOTEvent *)event {
    (void)event;
    [_scrubberManager readAll];
}

/* Flick right/left: the next/previous element; with no element under focus yet, the nearest one
 * from the last finger position ("sonar"). */
- (void)_handleNextElement:(VOTEvent *)event {
    (void)event;
    if (!_flags.focusIsOnElement) {
        [self _setNearestElementMovingForward:YES];
    } else {
        [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0 allRequests:YES];
        [_scrubberManager moveInDirection:kVOTScrubDirectionNext withChunkType:kVOTScrubChunkElement];
    }
    [self _resetOtherTapInputModes];
}

- (void)_handlePreviousElement:(VOTEvent *)event {
    (void)event;
    if (!_flags.focusIsOnElement) {
        [self _setNearestElementMovingForward:NO];
    } else {
        [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0 allRequests:YES];
        [_scrubberManager moveInDirection:kVOTScrubDirectionPrevious withChunkType:kVOTScrubChunkElement];
    }
    [self _resetOtherTapInputModes];
}

- (void)_setNearestElementMovingForward:(BOOL)forward {
    VOTElement *element = [self _sonarElementInForwardDirection:forward limit:-1];
    if (element == nil) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
    } else {
        [self _echoDifferentElement:element forEvent:nil];
        [_scrubberManager reloadScrubber];
        _flags.focusIsOnElement = YES;
    }
}

- (void)_handleIdle:(VOTEvent *)event {
#if VOT2G_TYPING_MODES
    /* Touch typing: the finger lifted, so type the key VoiceOver last spoke if the finger left it
     * within reach (VOTTouchTypingShouldTypeOnLift). The idle event carries the lift point and
     * the simulates-press flag (-[VOTWorkspace _processIdle]). */
    int typingMode = VOTTypingModeOfName(_typingMode);
    if (typingMode != kVOTTouchTypingModeStandard) {
        BOOL simulatesPress = [[event objectForIndex:kVOTEventInfoSimulatesPress] boolValue];
        VOTElement *key = simulatesPress ? nil : [_scrubberManager scrubberElement];
        if (key != nil) {
            float penumbra = [self keyboardKeyPenumbra:key];
            BOOL isKey = [key doesHaveTraits:kAXKeyboardKeyTrait];
            BOOL isButton = isKey && [key doesHaveTraits:kAXButtonTrait];
            /* VOT2G: in Touch typing, shift, delete, return and the other keys that type no character
             * stay double-tap keys (the iPad marks them as buttons in its UIKit.axbundle); Direct
             * Touch Typing types them on lift too (VOTTouchTyping.h). */
            BOOL isControl = NO;
            id label = nil;
#if VOT2G_TOUCH_TYPING
            if (typingMode == kVOTTouchTypingModeTouch && isKey && !isButton) {
                label = [key label];
                isControl = label != nil && [VOTTouchTypingControlKeyLabels() containsObject:label];
            }
#endif
            /* The key's frame is asked for only when it can count, as on the iPad. */
            if (isKey && !isButton && !isControl &&
                VOTTouchTypingShouldTypeOnLift(typingMode, simulatesPress, isKey, isButton, isControl, [key frame],
                                               penumbra, [event touchPoint])) {
                [key performSimpleTap];
            } else if (isControl) {
                VOT2GDebugLog(@"VOT2G: touch typing: \"%@\" is a control key, not typed on lift", label);
            }
        }
    }
#else
    (void)event;
#endif
    _flags.lastEventWasIdle = YES;
    _flags.usePenumbraForKeyboardKeys = NO;
    [_scrubberManager reloadScrubberAfterDelay:0.25];
}

/* SpringBoard's AX notifications, re-posted to the manager's thread; the cancel masks let a newer
 * notification of the same kind replace a queued one. */
- (void)handleNotification:(int)notification withData:(id)data {
    SEL selector;
    unsigned long cancelMask;
    VOT2GDebugLog(@"VOT2G: AX notification %d (data %@)", notification, data);   /* VOT2G (M5): flag-gated trace */
    switch (notification) {
        case kVOTAXScreenChanged:
            [self performSelector:@selector(_notificationThreadCancel) withThreadKey:self waitTime:kSCRCThreadNoWait
                       cancelMask:0x400 count:0 objects:nil, nil];
            [self performSelector:@selector(_handleScreenChange:sound:) withThreadKey:self waitTime:kSCRCThreadNoWait
                       cancelMask:0x100 count:2 objects:data, nil];
            return;
        case kVOTAXElementChanged:
            selector = @selector(_handleElementChangedNotification:); cancelMask = 0x400; break;
        case kVOTAXScreenLocked:
            [self performSelector:@selector(_handleScreenLock) withThreadKey:self waitTime:kSCRCThreadNoWait
                       cancelMask:0 count:0 objects:nil];
            return;
        case kVOTAXValueChanged:
            selector = @selector(_handleValueChangedNotification:); cancelMask = 0; break;
        case kVOTAXAlertReceived:
            selector = @selector(_handleAlertReceived:); cancelMask = 0x800; break;
        case kVOTAXWebPageLoaded:
            selector = @selector(_handleWebPageLoaded:); cancelMask = 0x4000; break;
        case kVOTAXAnnouncement:
            selector = @selector(_handleAnnouncement:); cancelMask = 0; break;
        case kVOTAXScrollByPage:
            selector = @selector(_handleScrollByPageNotification:); cancelMask = 0x200; break;
        case kVOTAXAutoCorrectionMade:
            selector = @selector(_handleAutoCorrectionMadeNotification:); cancelMask = 0x1000; break;
        case kVOTAXKeyboardKeySelected:
            selector = @selector(_handleKeyboardKeySelectedNotification:); cancelMask = 0x8000; break;
        case kVOTAXAutoCorrectionDisplay:
            selector = @selector(_handleAutoCorrectionDisplayNotification:); cancelMask = 0x1000; break;
        case kVOTAXKeyboardChanged:
            selector = @selector(_handleKeyboardChangedNotification:); cancelMask = 0; break;
        case kVOTAXElementMoved:
            selector = @selector(_handleElementMoved:); cancelMask = 0; break;
        default:
            return;
    }
    [self performSelector:selector withThreadKey:self waitTime:kSCRCThreadNoWait cancelMask:cancelMask count:1
                  objects:data];
}

- (void)handleHomeButtonPress {
    [self performSelector:@selector(_handleHomeButtonPress) withThreadKey:self count:0 objects:nil];
}

- (void)stopReadAll {
    [_scrubberManager stopReadAll];
}

/* Asked from other threads: read on the manager's thread. */
- (id)currentElement {
    return [_scrubberManager valueForKeyPath:@"scrubberElement" forThreadKey:self];
}

- (void)_handleEvent:(VOTEvent *)event {
    SCRCTargetSelector *handler = [_commands objectForIndex:(unsigned long)[event command]];
    id target = [handler target];
    SEL selector = [handler selector];
    ((void (*)(id, SEL, id))(void *)objc_msgSend)(target, selector, event);
    if ([event isTouchEvent]) {
        [_updateApplicationTimer cancel];
    }
}

- (void)dealloc {
    [_updateApplicationTimer invalidate];
    [_updateApplicationTimer release];
    [_updateLayoutTimer invalidate];
    [_updateLayoutTimer release];
    [_cachedSpringBoardIcon release];
    [_rotor release];
    [_commands release];
    [_scrubberManager release];
    [_firstResponderElement release];
    [_lastScrollStatus release];
#if VOT2G_TYPING_MODES
    [_availableTypingModes release];
    [_typingMode release];
#endif
    [super dealloc];
}

#define VOT_COMMAND(number, sel) \
    [_commands setObject:[SCRCTargetSelector targetSelectorWithTarget:self selector:@selector(sel)] forIndex:(number)]

- (id)init {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _flags.playsSoundForElementCenter =
        [[[VOTConfiguration rootConfiguration] preferenceForKey:@"PlaysSoundForElementCenter"] boolValue];
    _lastScreenChange = kVOTDistantPastTime;
    _lastAlertTime = kVOTDistantPastTime;
    _timeSpentOnNothing = kVOTDistantPastTime;
    _lastScreenNotificationTime = kVOTDistantPastTime;
    _scrubberManager = [[VOTScrubberManager allocWithZone:NULL] initWithThreadKey:self];
    _elementTypingBuffer = [[NSMutableString allocWithZone:NULL] init];
    _updateApplicationTimer = [[SCRCTargetSelectorTimer allocWithZone:NULL] initWithTarget:self
                                                                                  selector:@selector(_updateApplication)
                                                                                 threadKey:self];
    _updateLayoutTimer = [[SCRCTargetSelectorTimer allocWithZone:NULL] initWithTarget:self
                                                                             selector:@selector(_updateLayout)
                                                                            threadKey:self];
#if VOT2G_TYPING_MODES
    /* Typing modes: the ones the rotor cycles through (Standard and those built in), and the one
     * saved last time; Standard when none is saved or the saved one is not built in (the preference
     * itself is left alone). */
    {
        int modes[kVOTTouchTypingModeCount];
        int count = VOTTouchTypingAvailableModes(VOT2G_TOUCH_TYPING, VOT2G_DIRECT_TOUCH_TYPING, modes);
        NSMutableArray *available = [[NSMutableArray allocWithZone:NULL] init];
        for (int i = 0; i < count; i++) {
            [available addObject:VOTTypingModeName(modes[i])];
        }
        _availableTypingModes = available;
    }
    _typingMode = [[VOTConfiguration rootConfiguration] preferenceForKey:kVOTTypingModePreference];
    if (_typingMode == nil || [_availableTypingModes indexOfObject:_typingMode] == NSNotFound) {
        _typingMode = kVOTTypingModeStandard;
    }
    [_typingMode retain];
#endif
    _commands = [[SCRCIndexMap allocWithZone:NULL] init];
    _rotor = [[VOTRotor allocWithZone:NULL] init];
    /* command number -> handler, in the 3GS order */
    VOT_COMMAND(kVOTCommandTracking,            _handleTracking:);
    VOT_COMMAND(kVOTCommandIdle,                _handleIdle:);
    VOT_COMMAND(kVOTCommandSimulatedPress,      _handleSimulatedPress:);
    VOT_COMMAND(kVOTCommandPreviousElement,     _handlePreviousElement:);
    VOT_COMMAND(kVOTCommandNextElement,         _handleNextElement:);
    VOT_COMMAND(kVOTCommandIncreaseVolume,      _handleIncreaseVolume:);
    VOT_COMMAND(kVOTCommandDecreaseVolume,      _handleDecreaseVolume:);
    VOT_COMMAND(kVOTCommandRotateLeft,          _handleRotateOrientation:);
    VOT_COMMAND(kVOTCommandRotateRight,         _handleRotateOrientation:);
    VOT_COMMAND(kVOTCommandCancelSpeaking,      _handleCancelSpeaking:);
    VOT_COMMAND(kVOTCommandPauseSpeaking,       _handlePauseSpeaking:);
    VOT_COMMAND(kVOTCommandContinueSpeaking,    _handleContinueSpeaking:);
    VOT_COMMAND(kVOTCommandReadAll,             _handleReadAll:);
    VOT_COMMAND(kVOTCommandReadFromTop,         _handleReadFromTop:);
    VOT_COMMAND(kVOTCommandPerformTapAutofill,  _handlePerformTapAutofill:);
    VOT_COMMAND(kVOTCommandRotorUp,             _handleSearchRotorUp:);
    VOT_COMMAND(kVOTCommandRotorDown,           _handleSearchRotorDown:);
    VOT_COMMAND(kVOTCommandRotorLeft,           _handleSearchRotorLeft:);
    VOT_COMMAND(kVOTCommandRotorRight,          _handleSearchRotorRight:);
    VOT_COMMAND(kVOTCommandRotorEcho,           _handleSearchRotorEcho:);
    VOT_COMMAND(kVOTCommandSimpleTap,           _handleSimpleTap:);
    VOT_COMMAND(kVOTCommandStartStopToggle,     _handleStartStopToggle:);
    VOT_COMMAND(kVOTCommandScrollLeftPage,      _handleScrollByPage:);
    VOT_COMMAND(kVOTCommandScrollRightPage,     _handleScrollByPage:);
    VOT_COMMAND(kVOTCommandScrollUpPage,        _handleScrollByPage:);
    VOT_COMMAND(kVOTCommandScrollDownPage,      _handleScrollByPage:);
    VOT_COMMAND(kVOTCommandScrollStatus,        _handleScrollStatus:);
    VOT_COMMAND(kVOTCommandSelectionRight,      _handleUserSelection:);
    VOT_COMMAND(kVOTCommandSelectionLeft,       _handleUserSelection:);
    VOT_COMMAND(kVOTCommandToggleMute,          _handleToggleMute:);
    VOT_COMMAND(kVOTCommandToggleScreenCurtain, _handleToggleScreenCurtain:);
    return self;
}

/* ---- notifications and the rest ---- */

/* The element moved or resized (AX notification 1016): move the cursor with it. */
- (void)_handleElementMoved:(AXUIElementRef)element {
    (void)element;
    VOTElement *current = [_scrubberManager scrubberElement];
    [current updateFrame];
    [[VOTDisplayManager displayManager] setCursorFrame:[current frame]];
}

/* Rotor "autofill": step through the keyboard's typing candidates (wrapping), speak and frame one. */
- (BOOL)_handleNextAutofill:(VOTEvent *)event reverse:(BOOL)reverse {
    (void)event;
    NSArray *candidates = [_currentApplication typingCandidateElements];
    int count = (int)[candidates count];
    if (count == 0) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
        _autofillElementIndex = NSNotFound;
        return NO;
    }
    if (_autofillElementIndex == NSNotFound) {
        _autofillElementIndex = 0;
    } else if (!reverse) {
        _autofillElementIndex++;
        if (_autofillElementIndex >= count) {
            _autofillElementIndex = 0;
        }
    } else {
        _autofillElementIndex--;
        if (_autofillElementIndex < 0) {
            _autofillElementIndex = count - 1;
        }
    }
    VOTElement *candidate = [VOTElement elementWithUIElement:[candidates objectAtIndex:_autofillElementIndex]];
    [[VOTDisplayManager displayManager] setCursorFrame:[candidate frame]];
    NSString *label = [candidate label];
    if (label != nil) {
        [[VOTOutputManager outputManager] speakSimpleString:label];
    }
    _flags.tapShouldHandleAutofill = YES;
    return YES;
}

/* Double tap while an autofill candidate is chosen: accept it. */
- (void)_handlePerformTapAutofill:(VOTEvent *)event {
    (void)event;
    [self _resetOtherTapInputModes];
    NSArray *candidates = [_currentApplication typingCandidateElements];
    int count = (int)[candidates count];
    if (count != 0) {
        if (_autofillElementIndex < 0 || _autofillElementIndex >= count) {
            _autofillElementIndex = 0;
        }
        VOTElement *candidate = [VOTElement elementWithUIElement:[candidates objectAtIndex:_autofillElementIndex]];
        unsigned long long traits = [candidate traits];
        [[VOTOutputManager outputManager] playSoundFast:(traits & kAXSelectionDismissesItemTrait) ? @"Sounds/BubbleDisappear.aiff"
                                                                                              : @"Sounds/Select.aiff"];
        [candidate performSimpleTap];
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        [candidate addTextualInformationToRequest:request options:kVOTTextOptionsDefault];
        [request setCannotBeInterrupted:YES];
        [request send];
        [request release];
        [[VOTDisplayManager displayManager] setCursorFrame:[[_scrubberManager scrubberElement] frame]];
    }
    _autofillElementIndex = NSNotFound;
}

/* Rotor "zoom" (maps): 3 zooms in, 4 out, at the flick's point. */
- (void)_handleZoomMovement:(int)direction event:(VOTEvent *)event {
    VOTElement *element = [_scrubberManager scrubberElement];
    CGPoint point = [[event objectForIndex:kVOTEventInfoPoint] pointValue];
    if (direction == 3) {
        [element zoomInAtLocation:point];
    } else if (direction == 4) {
        [element zoomOutAtLocation:point];
    }
}

/* Makes element current; entering a gesture-practice region switches practice mode on. */
- (void)_setCurrentElement:(VOTElement *)element {
    if ([element doesHaveTraits:kAXTextEntryTrait] || [element doesHaveTraits:kAXKeyboardKeyTrait]) {
        [self _updateFirstResponder];
    }
    VOTCommandHelper *helper = [VOTCommandHelper commandHelper];
    VOTElement *practiceElement;
    if ([element doesHaveTraits:kAXGesturePracticeRegionTrait]) {
        [helper setHelpEnabled:YES];
        [helper setPracticeRegion:[element gesturePracticeRegion]];
        practiceElement = element;
    } else {
        if (![helper helpEnabled]) {
            goto done;
        }
        [helper setHelpEnabled:NO];
        [helper setPracticeRegion:CGRectZero];
        practiceElement = nil;
    }
    [helper setPracticeElement:practiceElement];
done:
    [_scrubberManager setScrubberElement:element];
}

/* From the workspace (any thread): in practice mode a gesture is named instead of performed,
 * except idle and touches outside the practice region. */
- (void)handleEvent:(VOTEvent *)event {
    VOTCommandHelper *helper = [VOTCommandHelper commandHelper];
    if ([helper helpEnabled] && [event command] != kVOTCommandIdle &&
        (![event isTouchEvent] || CGRectContainsPoint([helper practiceRegion], [event touchPoint]))) {
        [helper processHelpForEvent:event];
        return;
    }
    [self performSelector:@selector(_handleEvent:) withThreadKey:self count:1 objects:event];
}

- (void)_handleAutoCorrectionMadeNotification:(id)data {
    if ([data length] != 0) {
        NSString *format = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"autocorrection.text", nil);
        [[VOTOutputManager outputManager] speakSimpleString:[NSString stringWithFormat:format, data]];
    }
}

- (void)_handleWebPageLoaded:(id)data {
    (void)data;
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request setCannotBeInterrupted:YES];
    [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"webpage.loaded", nil)];
    [request send];
    [request release];
    [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WebPageLoaded.aiff"];
    VOTElement *element = [[_scrubberManager scrubberElement] retain];
    [_scrubberManager forceReload];
    [self _setCurrentElement:element];
    [element release];
}

- (void)_handleKeyboardKeySelectedNotification:(id)data {
    if (data == nil) {
        [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0];
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
        return;
    }
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:data];
    [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"element.selected.text", nil)];
    [request send];
    [request release];
}

/* A new keyboard (input mode, e.g. "fr_FR"): its language's name, spoken in that language. */
- (void)_handleKeyboardChangedNotification:(id)data {
    if (data == nil) {
        return;
    }
    NSString *mode = [[data copyWithZone:NULL] autorelease];
    NSRange dash = [mode rangeOfString:@"-"];
    if (dash.location != NSNotFound) {
        mode = [mode substringToIndex:dash.location];
    }
    NSString *language = [mode stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
    NSLocale *locale = [[NSLocale allocWithZone:NULL] initWithLocaleIdentifier:language];
    NSString *name = [locale displayNameForKey:NSLocaleIdentifier value:[locale objectForKey:NSLocaleIdentifier]];
    [locale release];
    if (name == nil) {
        name = data;
        language = nil;
    }
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:name withLanguage:language];
    [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"new.keyboard", nil)];
    [request send];
    [request release];
    [self _handleLayoutChange:NO];
}

- (void)_handleScreenLock {
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"screen.locked.message", nil)];
    [request send];
    [request release];
    [[VOTDisplayManager displayManager] setCursorFrameForElement:nil];
    [self _setCurrentElement:nil];
    [_scrubberManager forceReload];
}

- (void)_echoStatusBarStatus:(VOTElement *)element {
    BOOL statusBar = [element doesHaveTraits:kAXStatusBarElementTrait];
    if (!statusBar) {
        _flags.inStatusBar = statusBar;
    } else if (!_flags.inStatusBar) {
        _flags.inStatusBar = YES;
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"entered.status.bar", nil)];
        [request setCannotBeInterrupted:YES];
        [request send];
        [request release];
    } else {
        _flags.inStatusBar = YES;
    }
}

/* Three-finger triple tap: SpringBoard blanks the screen (VoiceOver keeps working). */
- (void)_handleToggleScreenCurtain:(VOTEvent *)event {
    (void)event;
    BOOL on = ![[[VOTConfiguration rootConfiguration] preferenceForKey:@"ScreenCurtain"] boolValue];
    [[VOTSpringBoardConnection defaultConnection] setScreenCurtainEnabled:on];
    [[VOTOutputManager outputManager] speakSimpleString:
        VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, on ? @"screen.curtain.on" : @"screen.curtain.off", nil)];
    [[VOTConfiguration rootConfiguration] setPreference:[NSNumber numberWithBool:on] forKey:@"ScreenCurtain"];
}

/* Rotor "text operations": step through copy/cut/paste/select/select all (wrapping); a double tap
 * then performs it. */
- (void)_handleNextTextOperationInDirection:(int)direction withEvent:(VOTEvent *)event {
    (void)event;
    NSArray *operations = [[self _currentResponder] textOperations];
    _selectedTextOperation += (direction == 2) ? -1 : 1;
    int count = (int)[operations count];
    if (_selectedTextOperation < 0) {
        _selectedTextOperation = count - 1;
        if (count < 1 || _selectedTextOperation >= count) {
            return;
        }
    } else if (_selectedTextOperation >= count) {
        _selectedTextOperation = 0;
        if (count < 1 || _selectedTextOperation >= count) {
            return;
        }
    }
    NSString *operation = [operations objectAtIndex:_selectedTextOperation];
    NSString *key;
    if ([operation isEqualToString:(NSString *)kAXTextOperationActionCopy]) {
        key = @"text.operation.copy";
    } else if ([operation isEqualToString:(NSString *)kAXTextOperationActionCut]) {
        key = @"text.operation.cut";
    } else if ([operation isEqualToString:(NSString *)kAXTextOperationActionPaste]) {
        key = @"text.operation.paste";
    } else if ([operation isEqualToString:(NSString *)kAXTextOperationActionSelect]) {
        key = @"text.operation.select";
    } else if ([operation isEqualToString:(NSString *)kAXTextOperationActionSelectAll]) {
        key = @"text.operation.selectAll";
    } else {
        key = nil;
    }
    NSString *string = (key != nil) ? VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, key, nil) : nil;
    [[VOTOutputManager outputManager] speakSimpleString:string];
    _flags.tapShouldHandleTextOperation = YES;
}

/* Home button (via the workspace): outside SpringBoard and Voice Control, say so and treat it as a
 * screen change. */
- (void)_handleHomeButtonPress {
    if (![_currentApplication isSpringBoard] && ![[VOTElement systemWideElement] isVoiceControlRunning]) {
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"home.button.pressed", nil)];
        [request setCannotBeInterrupted:YES];
        [request send];
        [request release];
        [self _handleScreenChange:nil sound:nil];
    }
    [[VOTDisplayManager displayManager] setCursorFrameForElement:nil];
}

/* Screen changed (AX notification 1000): the application is re-read 0.75 s later; the screen-change
 * sound at most every 2.5 s. Within 1.25 s of an alert that put focus on its first element, ignored. */
- (void)_handleScreenChange:(id)data sound:(NSString *)sound {
    (void)data;
    double now = CFAbsoluteTimeGetCurrent();
    [_updateLayoutTimer cancel];
    if (now - _lastAlertTime < 1.25 &&
        [[_scrubberManager scrubberElement] isEqual:[_currentApplication firstElementInApplication]]) {
        return;
    }
    if ([VOTSharedWorkspace tapAndHoldMode]) {
        return;
    }
    [[VOTDisplayManager displayManager] setCursorFrameForElement:nil];
    [_updateApplicationTimer cancel];
    [_updateApplicationTimer dispatchAfterDelay:0.75];
    if (!(now - _lastScreenNotificationTime < 2.5)) {
        _lastScreenNotificationTime = CFAbsoluteTimeGetCurrent();
        [[VOTOutputManager outputManager] playSoundFast:(sound != nil) ? sound : @"Sounds/ScreenChange.aiff"];
    }
}

/* The layout changed: re-find the element at the current element's centre (or the nearest one
 * above), speak it if it differs and speak is set, and make it current. */
- (void)_handleLayoutChange:(BOOL)speak {
    if ([VOTSharedWorkspace AXInspectorEnabled]) {
        [[VOTSpringBoardConnection defaultConnection] setAXInspectorInfo:nil];
        return;
    }
    VOTElement *current = [_scrubberManager scrubberElement];
    VOTElement *element = [[[VOTElement allocWithZone:NULL] initWithPosition:[current centerPoint]] autorelease];
    if ([element doesHaveTraits:kAXStatusBarElementTrait]) {
        element = nil;
    } else if (element == nil) {
        element = [self _sonarElementInForwardDirection:NO limit:20];
    }
    NSString *newText = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@", [element label], [element value]];
    NSString *oldText = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@", [current label], [current value]];
    if (speak && element != nil && ![newText isEqual:oldText]) {
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        [element addTextualInformationToRequest:request options:kVOTTextOptionsDefault];
        [request send];
        [request release];
    }
    [newText release];
    [oldText release];
    [_scrubberManager forceReload];
    if (element != nil) {
        [self _setCurrentElement:element];
    }
    [[VOTDisplayManager displayManager] setCursorFrameForElement:element];
    _lastScreenChange = CFAbsoluteTimeGetCurrent();
}

/* The home-screen icon last activated, if element (or one of the 20 after it) has its label. */
- (id)_cachedSpringBoardIcon:(VOTElement *)element {
    if ([[element label] isEqualToString:_cachedSpringBoardIcon]) {
        return element;
    }
    for (VOTElement *candidate in (NSArray *)[element elementsInDirection:0 withCount:20]) {
        if ([[candidate label] isEqualToString:_cachedSpringBoardIcon]) {
            return candidate;
        }
    }
    return nil;
}

/* The first scrollable element among the 10 before element, then the 10 after it. */
- (id)_nearestScrollableElement:(VOTElement *)element {
    for (VOTElement *candidate in (NSArray *)[element elementsInDirection:0 withCount:10]) {
        if ([candidate doesHaveTraits:kAXScrollableTrait]) {
            return candidate;
        }
    }
    for (VOTElement *candidate in (NSArray *)[element elementsInDirection:1 withCount:10]) {
        if ([candidate doesHaveTraits:kAXScrollableTrait]) {
            return candidate;
        }
    }
    return nil;
}

/* Two-finger flick up: read everything from the first element (in Safari, the page's first). */
- (void)_handleReadFromTop:(VOTEvent *)event {
    (void)event;
    VOTElement *first = [_currentApplication firstElementInApplication];
    VOTElement *start = first;
    if ([_currentApplication isSafari] && first != nil && ![first doesHaveTraits:kAXWebContentTrait]) {
        for (VOTElement *candidate in (NSArray *)[first elementsInDirection:0 withCount:10]) {
            start = candidate;
            if ([candidate doesHaveTraits:kAXWebContentTrait]) {
                goto found;
            }
        }
        start = first;
    }
found:
    [[VOTDisplayManager displayManager] setCursorFrameForElement:start];
    [_scrubberManager setScrubberElement:start];
    [_scrubberManager cancelReloadScrubber];
    [_scrubberManager readAll];
}

/* A finger on the screen (command 2): hit-test its point and speak the element under it. On a
 * keyboard, a key stays current while the finger is within 5/6 of the key's width (at most 33
 * points) of its centre ("penumbra"); elsewhere the current element stays while the finger is in
 * its frame over no other element. Spacers count as nothing. */
- (void)_handleTracking:(VOTEvent *)event {
    CGPoint point = [event touchPoint];
    CFAbsoluteTimeGetCurrent();
    VOTElement *element = [[VOTElement allocWithZone:NULL] initWithPosition:point];
    _fingerLocation = point;
    [self _resetOtherTapInputModes];
    if ([VOTSharedWorkspace AXInspectorEnabled]) {
        id info = (element != nil && ![element doesHaveTraits:kAXSpacerTrait]) ? [element axInspectorInfo] : nil;
        [[VOTSpringBoardConnection defaultConnection] setAXInspectorInfo:info];
        [_scrubberManager setScrubberElement:element];
        [element release];
        return;
    }
    if ([element doesHaveTraits:kAXSpacerTrait]) {
        [element release];
        element = nil;
    }
    VOTElement *current = [_scrubberManager scrubberElement];
    BOOL same = ((element == nil && current == nil) || [current isEqual:element]) ? YES : NO;
    BOOL kept = NO;
    if (_flags.usePenumbraForKeyboardKeys && (element == nil || !same) &&
        [current doesHaveTraits:kAXKeyboardKeyTrait]) {
        CGPoint center = [current centerPoint];
        float distance = SCRCMathGetDistanceBetweenPoints(center, point);
#if VOT2G_TYPING_MODES
        float limit = [self keyboardKeyPenumbra:current];   /* the same 5/6-of-the-width, 33-point rule */
#else
        CGRect frame = [current frame];
        float limit = frame.size.width / -6.0f + frame.size.width;
        if (limit > 33.0f) {
            limit = 33.0f;
        }
#endif
        if (limit > distance) {
            [element release];
            element = [current retain];
            _flags.focusIsOnElement = (element != nil);
            same = YES;
            kept = YES;
        }
    }
    if (!kept) {
        _flags.focusIsOnElement = (element != nil);
        if (element == nil && !same && CGRectContainsPoint([current frame], point)) {
            [element release];
            element = [current retain];
            same = YES;
        }
    }
    if (element == nil) {
        [self _echoNoElementForEvent:event];
        [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0];
    } else {
        if (same && !_flags.lastEventWasIdle) {
            [self _echoSameElement:element forEvent:event];
        } else {
            [self _echoDifferentElement:element forEvent:event];
            _timeSpentOnNothing = kVOTDistantPastTime;
        }
        if (![_lastValidElement isEqual:element]) {
            [_lastValidElement release];
            _lastValidElement = [element retain];
        }
        [_scrubberManager setScrubberElement:_lastValidElement];
    }
    _flags.lastEventWasIdle = NO;
    [element release];
}

/* Still on the same element: track whether the finger rests within 15 points of its centre,
 * slowly (velocity < 0.3), on anything but static text ("element centre"). */
- (void)_echoSameElement:(VOTElement *)element forEvent:(VOTEvent *)event {
    if (!_flags.playsSoundForElementCenter) {
        return;
    }
    CGPoint point = [event touchPoint];
    CGRect frame = [element frame];
    int dx = (int)(CGRectGetMidX(frame) - point.x);
    if (dx < 0) {
        dx = -dx;
    }
    if (!((float)dx > 15.0f)) {
        int dy = (int)(CGRectGetMidY(frame) - point.y);
        if (dy < 0) {
            dy = -dy;
        }
        if (!((float)dy > 15.0f) && [event touchVelocity] < 0.3f && ![element doesHaveTraits:kAXStaticTextTrait]) {
            if (_flags.elementCenterSoundPlaying) {
                return;
            }
            _flags.elementCenterSoundPlaying = YES;
            return;
        }
    }
    _flags.elementCenterSoundPlaying = NO;
}

/* A new element under the finger (or reached by sonar): the border click, make it current, frame
 * it and speak it (unless the touch simulates a press), and follow its application. */
- (void)_echoDifferentElement:(VOTElement *)element forEvent:(VOTEvent *)event {
    [_updateApplicationTimer cancel];
    [_scrubberManager cancelReloadScrubber];
    [[VOTOutputManager outputManager] playSoundFast:@"Sounds/ElementBorder.aiff"];
    if (SCRCLogMaskFleizach) {
        NSLog(@"new element: %@", element);
    }
    if (VOT2GDebugEnabled()) {
        VOT2GDebugLog(@"VOT2G: new element %@ label \"%@\"", element, [element label]);
    }
    [self _setCurrentElement:element];
    [[VOTDisplayManager displayManager] setCursorFrameForElement:element];
    if (![[event objectForIndex:kVOTEventInfoSimulatesPress] boolValue]) {
        [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0 allRequests:YES];
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        [element addTextualInformationToRequest:request options:kVOTTextOptionsTouch];
        [request send];
        [request release];
    }
    VOTElement *application = [[VOTElement allocWithZone:NULL] initApplicationWithPosition:[element centerPoint]];
    if (![application isEqual:_currentApplication]) {
        [_currentApplication release];
        _currentApplication = [application retain];
    }
    [application release];
    if ([element doesHaveTraits:kAXKeyboardKeyTrait]) {
        _flags.usePenumbraForKeyboardKeys = YES;
    }
    _flags.elementCenterSoundPlaying = NO;
}

/* Re-reads the frontmost application (the one at the screen's centre): speaks its name and summary
 * when it changed, then puts focus on its first element (or under the resting finger) and speaks
 * that. Not while the system sleeps or Voice Control runs; not during a call in Phone. */
- (void)_updateApplicationAndSpeak:(NSNumber *)speak {
    VOTWorkspace *workspace = VOTSharedWorkspace;
    if ([workspace AXInspectorEnabled]) {
        [[VOTSpringBoardConnection defaultConnection] setAXInspectorInfo:nil];
        return;
    }
    if ([[VOTElement systemWideElement] isSystemSleeping]) {
        [self _setCurrentElement:nil];
        [_updateApplicationTimer cancel];
        [[VOTDisplayManager displayManager] setCursorFrameForElement:nil];
        return;
    }
    if ([[VOTElement systemWideElement] isVoiceControlRunning]) {
        [[VOTOutputManager outputManager] stopSpeakingAtBoundary:0];
        return;
    }
    CGSize screen = GSMainScreenSize();
    VOTElement *application = [[VOTElement allocWithZone:NULL]
        initApplicationWithPosition:CGPointMake(0.5f * screen.width, 0.5f * screen.height)];
    BOOL oneFinger = ([workspace fingerCount] == 1);
    VOTOutputRequest *request = nil;
    if ([speak boolValue]) {
        request = [[VOTOutputRequest allocWithZone:NULL] init];
    }
    NSString *applicationLabel = nil;
    VOTElement *summary = nil;
    BOOL spokeSummary = NO;
    if (![_currentApplication isEqual:application]) {
        [_currentApplication release];
        _currentApplication = [application retain];
        applicationLabel = [[_currentApplication label] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        summary = [_currentApplication summaryElement];
        if ([applicationLabel length] != 0) {
            [request addString:applicationLabel];
            if (summary != nil) {
                [summary addTextualInformationToRequest:request options:kVOTTextOptionsDefault];
                spokeSummary = YES;
            }
        }
        [VOTSharedWorkspace resetOrientation];
    }
    VOTElement *first = [application firstElementInApplication];
    if (VOT2GDebugEnabled()) {
        VOT2GDebugLog(@"VOT2G: application \"%@\" (changed %d), first element \"%@\", speak %d", [application label],
                      (int)(_currentApplication == application), [first label], (int)[speak boolValue]);
    }
    if (SCRCLogMaskFleizach) {
        NSLog(@"new element from first: %@", first);
        if (SCRCLogMaskFleizach) {
            double since = CFAbsoluteTimeGetCurrent() - _lastScreenChange;
            NSLog(@"new %@ -- %d -- %f [%f %f]", first, (int)oneFinger, since, CFAbsoluteTimeGetCurrent(), _lastScreenChange);
        }
    }
    if (oneFinger) {
        first = [[[VOTElement allocWithZone:NULL] initWithPosition:[VOTSharedWorkspace fingerPosition]] autorelease];
    } else {
        if ([first doesHaveTraits:kAXLaunchIconTrait]) {
            VOTElement *icon = [self _cachedSpringBoardIcon:first];
            if (icon != nil) {
                first = icon;
            }
        }
        BOOL wasCurrent = [first isEqual:[_scrubberManager scrubberElement]];
        [first scrollToElement];
        [self _setCurrentElement:first];
        if ((!spokeSummary || ![first isEqual:summary]) &&
            (!wasCurrent || CFAbsoluteTimeGetCurrent() - _lastScreenChange > 2.5) &&
            ![[first label] isEqual:applicationLabel]) {
            [first addTextualInformationToRequest:request options:kVOTTextOptionsTouch];
        }
    }
    int callState = [[VOTElement systemWideElement] currentCallState];
    BOOL quiet;
    if (callState == 2) {
        quiet = [VOTSharedWorkspace isRingerSwitchSilent];
    } else if (callState == 1) {
        quiet = [application isSpringBoard] || [application isMobilePhone];
    } else {
        quiet = NO;
    }
    if (!quiet) {
        [request send];
    }
    [request release];
    if ([[first label] length] != 0 || [first traits] != 0) {
        [[VOTDisplayManager displayManager] setCursorFrameForElement:first];
    }
    [_scrubberManager forceReload];
    [_scrubberManager setScrubberElement:first];
    [_scrubberManager reloadScrubber];
    [application release];
    [_elementTypingBuffer setString:@""];
    _lastScreenChange = CFAbsoluteTimeGetCurrent();
    _flags.focusIsOnElement = YES;
}

/* Deleting in a phone-number field: the digit (or # * +) that went, from the digits alone. */
- (id)_handleValueChangeForPhoneDeletionWithOldString:(NSString *)oldString newString:(NSString *)newString {
    if (sPhoneDigitsSet == nil) {
        sPhoneDigitsSet = [[NSCharacterSet decimalDigitCharacterSet] mutableCopyWithZone:NULL];
        [sPhoneDigitsSet formUnionWithCharacterSet:[NSCharacterSet characterSetWithCharactersInString:@"#*+"]];
    }
    NSMutableString *oldDigits = [NSMutableString string];
    int length = (int)[oldString length];
    for (int i = 0; i < length; i++) {
        unichar c = [oldString characterAtIndex:i];
        if ([sPhoneDigitsSet characterIsMember:c]) {
            [oldDigits appendFormat:@"%C", c];
        }
    }
    NSMutableString *newDigits = [NSMutableString string];
    length = (int)[newString length];
    for (int i = 0; i < length; i++) {
        unichar c = [newString characterAtIndex:i];
        if ([sPhoneDigitsSet characterIsMember:c]) {
            [newDigits appendFormat:@"%C", c];
        }
    }
    int location;
    if ([oldDigits length] != 0 && [newDigits length] != 0) {
        location = [self findLocationOfDifferenceInOldString:oldDigits withNewString:newDigits];
    } else {
        [oldDigits length];
        location = 0;
    }
    /* VOT2G: the 3GS takes substringWithRange:(0, 1) of an empty string here when the old value held
     * no digit, which raises NSRangeException on the manager's thread (nothing catches it). */
    if ((NSUInteger)location + 1 > [oldDigits length]) {
        return @"";
    }
    return [oldDigits substringWithRange:NSMakeRange(location, 1)];
}

/* Rotor "characters"/"words" in a text field: move the insertion point (unit 1 character, 2 word)
 * and speak what it passed; the wrap sound at either end. */
- (void)_moveCursorForElement:(VOTElement *)element direction:(int)direction unit:(int)unit {
    NSRange selection = [element selectedTextRange];
    unsigned int start = selection.location;
    NSString *value = [element value];
    int length = (int)[value length];
    int location;
    NSString *passed = nil;
    if (unit == 1) {
        location = (direction != 1) ? (int)start - 1 : (int)start + 1;
        if (location < 0) {
            goto speak;
        }
    } else if (unit == 2) {
        NSRange word = [value wordFromPosition:(int)start inDirection:direction];
        location = (int)word.location;
        if (direction == 1) {
            location = (int)(word.length + word.location);
        }
        if (location < 0) {
            goto speak;
        }
    } else {
        location = 0;
    }
    if (location <= length) {
        unsigned int from = ((unsigned int)location < start) ? (unsigned int)location : start;
        int count = location - (int)start;
        if (count < 0) {
            count = -count;
        }
        if ((int)(count + from) <= length) {
            passed = [value substringWithRange:NSMakeRange(from, count)];
        }
    }
speak:
    if ([passed length] == 0) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
        return;
    }
    [element setSelectedTextRange:NSMakeRange(location, 0)];
    [[VOTOutputManager outputManager] playSoundFast:@"Sounds/InsertionPoint.aiff"];
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:passed];
    [request send];
    [request release];
}

/* Pinch out (29) / in (30) in a text field: grow or shrink the selection by a character, or by a
 * word with the word rotor, and speak what was selected or unselected. */
- (void)_handleUserSelection:(VOTEvent *)event {
    VOTElement *responder = [self _currentResponder];
    if (![responder doesHaveTraits:kAXHasTextCursorTrait]) {
        return;
    }
    unsigned int rotorType = [_rotor currentRotorType];
    NSRange old = [responder selectedTextRange];
    int oldLocation = (int)old.location;
    int oldLength = (int)old.length;
    int location = oldLocation;
    int length = oldLength;
    BOOL startedEmpty = (oldLength == 0);
    if (startedEmpty) {
        _selectedTextStartLocation = oldLocation;
    }
    NSString *value = [responder value];
    BOOL right = ([event command] == kVOTCommandSelectionRight);
    if (rotorType == kVOTRotorTypeWord) {
        int position = (location < _selectedTextStartLocation) ? location : oldLength + oldLocation;
        if (right) {
            NSRange word = [value wordFromPosition:position inDirection:1];
            if (location < _selectedTextStartLocation && location == oldLocation) {
                location = oldLength + oldLocation;
            } else {
                length = (int)(word.length + word.location) - location;
            }
        } else {
            NSRange word = [value wordFromPosition:position inDirection:2];
            if (position > 0) {
                if ((unsigned int)location <= word.location) {
                    length = (int)word.location - location;
                } else if (oldLength > 0) {
                    length = 0;
                    location = _selectedTextStartLocation;
                }
            }
        }
    } else if (location < _selectedTextStartLocation) {
        if (right) {
            location = location + 1;
            length = oldLength - 1;
        } else {
            location = location - 1;
            length = oldLength + 1;
        }
    } else if (location > _selectedTextStartLocation) {
        length = right ? oldLength + 1 : oldLength - 1;
    } else if (oldLength == 0) {
        if (startedEmpty && right) {
            length = 1;
        }
    } else if (startedEmpty) {
        length = 1;
    } else {
        length = right ? oldLength + 1 : oldLength - 1;
    }

    if (oldLength == length || location < 0 || (unsigned int)(location + length) > [value length]) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
        return;
    }
    [responder setSelectedTextRange:NSMakeRange(location, length)];
    [[VOTOutputManager outputManager] playSoundFast:@"Sounds/InsertionPoint.aiff"];
    if (length <= 0 && oldLength == 0) {
        return;
    }
    unsigned int at;
    int count;
    BOOL selected;
    if ((unsigned int)location < (unsigned int)oldLocation) {
        count = oldLocation - location;
        at = location;
        selected = YES;
    } else if ((unsigned int)location > (unsigned int)oldLocation) {
        count = location - oldLocation;
        at = oldLocation;
        selected = NO;
    } else {
        unsigned int newEnd = location + length;
        unsigned int oldEnd = oldLocation + oldLength;
        if (newEnd > oldEnd) {
            count = length - oldLength;
            at = oldEnd;
            selected = YES;
        } else if (newEnd < oldEnd) {
            count = oldLength - length;
            at = newEnd;
            selected = NO;
        } else {
            [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
            return;
        }
    }
    if (count == 0) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
        return;
    }
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request addString:[value substringWithRange:NSMakeRange(at, count)]];
    [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable,
                                                        selected ? @"element.selected.text" : @"element.unselected.text", nil)];
    [request send];
    [request release];
}

/* Text changed in the first responder (AX notification 1005, the data is the change type):
 * deletions speak the deleted text; with word typing feedback, finishing a word speaks it; a
 * paste speaks the pasted text and "pasted". */
- (void)_handleValueChangedNotification:(id)changeType {
    VOTElement *previousResponder = _firstResponderElement;
    [self _updateFirstResponder];
    VOTElement *responder = _firstResponderElement;
#if VOT2G_SECURE_CHARACTER
    /* SecureCharacter, as the iPad's 3.2 vot: nothing is spoken for a change to a secure field (the
     * secure character sound comes as an announcement), and its typing buffer is left alone. */
    if (VOT2GSecureCharacterIgnoresValueChange([responder doesHaveTraits:kAXSecureTextFieldTrait])) {
        return;
    }
#endif
    [responder updateValue];
    NSString *value = [responder value];
    if (value == nil) {
        value = @"";
    }
    NSString *speak = @"";
    unsigned int oldLength = [_elementTypingBuffer length];
    unsigned int newLength = [value length];
    int delta = (int)oldLength - (int)newLength;
    BOOL isDelete = [changeType isEqualToString:(NSString *)kAXValueChangeTypeDelete];
    if (oldLength > newLength || isDelete) {
        unsigned int location;
        if (!isDelete) {
            location = (unsigned int)[self findLocationOfDifferenceInOldString:_elementTypingBuffer withNewString:value];
        } else if ([value isAXAttributedString] &&
                   [[[value attributesAtIndex:0 effectiveRange:NULL] objectForKey:(id)UIAccessibilityTokenPhoneContext] boolValue]) {
            speak = [self _handleValueChangeForPhoneDeletionWithOldString:_elementTypingBuffer newString:value];
            location = 0;
        } else {
            location = [responder selectedTextRange].location;
        }
        if (location < oldLength && [speak length] == 0) {
            if (oldLength == newLength) {
                delta = 1;
            }
            if ((unsigned int)(delta + (int)location) <= [_elementTypingBuffer length]) {
                speak = [_elementTypingBuffer substringWithRange:NSMakeRange(location, delta)];
            }
        }
        if ([speak isEqualToString:@" "]) {
            speak = VOTLocalizedStringForCharacter(0x20, @"UnicodeHex.", @"VOTOutputPunctuation");
        }
#if VOT2G_BRAILLE_SCREEN_INPUT
        /* Braille Screen Input already said what this deletion took back. */
        if ([speak length] != 0 && VOTBSIConsumeDeleteEcho()) {
            speak = @"";
        }
#endif
    } else if (oldLength < newLength || [changeType isEqualToString:(NSString *)kAXValueChangeTypeInsert]) {
        unsigned int difference = (unsigned int)[self findLocationOfDifferenceInOldString:value withNewString:_elementTypingBuffer];
        unsigned int inserted = newLength - oldLength;
        NSCharacterSet *breaks = [NSCharacterSet wordBreakCharacterSet];
        unsigned int index;
        if (inserted < 2) {
            if (newLength > difference) {
                index = difference;
            } else {
                index = newLength - 1;
            }
        } else {
            for (index = difference; index < newLength; index++) {
                if ([breaks characterIsMember:[value characterAtIndex:index]]) {
                    goto atBreak;
                }
            }
            index = newLength - 1;
        }
    atBreak:
        if ([breaks characterIsMember:[value characterAtIndex:index]] && (delta < 0 ? -delta : delta) == 1) {
            /* a word break typed: the word before it, with word feedback (1 or 2) */
            int wordStart;
            BOOL inWord = NO;
            for (wordStart = (int)index; wordStart >= 0; wordStart--) {
                if (![breaks characterIsMember:[value characterAtIndex:wordStart]]) {
                    inWord = YES;
                } else if (inWord) {
                    break;
                }
            }
            if (wordStart < 0) {
                wordStart = 0;
            }
            int feedback = [VOTSharedWorkspace typingFeedback];
            if ((unsigned int)(feedback - 1) <= 1) {
                NSString *word = [value substringWithRange:NSMakeRange(wordStart, index - wordStart)];
                unsigned int wordLength = [word length];
                for (unsigned int i = 0; i != wordLength; i++) {
                    if (![breaks characterIsMember:[word characterAtIndex:i]]) {
                        speak = word;
                        break;
                    }
                }
            }
        } else if (_flags.tapShouldHandleTextOperation && difference + inserted <= [value length]) {
            NSString *pasted = [value substringWithRange:NSMakeRange(difference, inserted)];
            speak = [pasted stringByAppendingFormat:@", %@",
                     VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"paste.operation.succeeded", nil)];
        }
    } else {
        [_elementTypingBuffer isEqualToString:value];   /* as on the 3GS: the result is not used */
    }

    VOT2GDebugLog(@"VOT2G: value changed (%@): %u -> %u characters, speak \"%@\"", changeType, oldLength, newLength, speak);
    if (previousResponder != nil && [_elementTypingBuffer isEqualToString:value] && [value length] == 0) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
    }
    [_elementTypingBuffer setString:value];
    if ([speak length] != 0) {
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        if (![value isAXAttributedString]) {
            [request addString:speak];
        } else {
            AXAttributedString *attributed = [value copyWithZone:NULL];
            [attributed replaceString:speak];
            [request addAttributedString:attributed];
            [attributed release];
        }
        [request setDoesNotInterrupt:YES];
        [request send];
        [request release];
    }
}

/* "Sonar": from the last finger position, probe every 10 points along the row (right when
 * forward, left otherwise), then the next row 20 points down (or up), for the first element that
 * is neither the status bar nor a spacer. limit > 0 caps the number of empty probes. */
/* VOT2G: the steps as tables in __const: written as "forward ? x + 10 : x - 10", clang puts a
 * {10, -10} pair inline in __text, which arm_insn_check cannot tell from code. Same arithmetic. */
static const float kVOTSonarStepX[2] = { -10.0f, 10.0f };
static const float kVOTSonarStepY[2] = { -20.0f, 20.0f };

- (id)_sonarElementInForwardDirection:(BOOL)forward limit:(int)limit {
    float x = _fingerLocation.x;
    float y = _fingerLocation.y;
    CFAbsoluteTimeGetCurrent();
    int probes = 0;
    for (;;) {
        if (forward ? !(VOTMainScreenSize.height >= y) : !(y >= 0.0f)) {
            return nil;
        }
        VOTElement *element = nil;
        while (forward ? (VOTMainScreenSize.width >= x) : (x >= 0.0f)) {
            element = [[[VOTElement allocWithZone:NULL] initWithPosition:CGPointMake(x, y)] autorelease];
            if ([element doesHaveTraits:kAXStatusBarElementTrait] || [element doesHaveTraits:kAXSpacerTrait]) {
                element = nil;
                break;
            }
            if (element != nil) {
                break;
            }
            x += kVOTSonarStepX[forward ? 1 : 0];
            probes++;
        }
        x = forward ? 0.0f : VOTMainScreenSize.width;
        if (element != nil) {
            return element;
        }
        if (limit > 0 && probes > limit) {
            return nil;
        }
        y += kVOTSonarStepY[forward ? 1 : 0];
    }
}

/* An alert appeared (AX notification 1006): the alert sound and "Alert", its text if given, then
 * focus on the alert's first element. */
- (void)_handleAlertReceived:(id)text {
    [_updateApplicationTimer cancel];
    if (text != nil && ![text isKindOfClass:[NSString class]]) {
        return;
    }
    [[VOTOutputManager outputManager] playSoundFast:@"Sounds/Alert.aiff"];
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    [request setCannotBeInterrupted:YES];
    [request addString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"alert.message", nil)];
    if (text != nil) {
        [request addString:text];
    }
    [request send];
    [request release];
    [NSThread sleepForTimeInterval:0.25];
    CGSize screen = GSMainScreenSize();
    VOTElement *application = [[VOTElement allocWithZone:NULL]
        initApplicationWithPosition:CGPointMake(0.5f * screen.width, 0.5f * screen.height)];
    VOTElement *first = [application firstElementInApplication];
    if (![[_scrubberManager scrubberElement] isEqual:first]) {
        [self _setCurrentElement:first];
        [_scrubberManager forceReload];
        [_scrubberManager setScrubberElement:first];
        if (text == nil) {
            VOTOutputRequest *firstRequest = [[VOTOutputRequest allocWithZone:NULL] init];
            [first addTextualInformationToRequest:firstRequest options:kVOTTextOptionsDefault];
            [firstRequest send];
            [firstRequest release];
        }
        [NSThread sleepForTimeInterval:0.5];
        [[VOTDisplayManager displayManager] setCursorFrameForElement:first];
    }
    [application release];
    _lastAlertTime = CFAbsoluteTimeGetCurrent();
}

#if VOT2G_TYPING_MODES
/* Touch Typing (after the 3GS methods, so the method list keeps the 3GS order). How far from a keyboard key a finger still counts as on it (VOTTouchTypingKeyPenumbra). */
- (float)keyboardKeyPenumbra:(VOTElement *)element {
    return VOTTouchTypingKeyPenumbra([element frame].size.width);
}

/* Touch Typing: the rotor's typing-mode item moved (direction 1: next, 2: previous; both wrap).
 * Switch the mode, speak its name and save it in vot's preferences. */
- (void)_handleRotorTypingModeMovement:(int)direction withEvent:(VOTEvent *)event {
    (void)event;
    NSUInteger found = [_availableTypingModes indexOfObject:_typingMode];
    int index = VOTTouchTypingNextModeIndex((int)[_availableTypingModes count],
                                            found == NSNotFound ? -1 : (int)found, direction);
    NSString *mode = [[_availableTypingModes objectAtIndex:(NSUInteger)index] retain];
    [_typingMode release];
    _typingMode = mode;
    NSString *fallback = nil;
#if VOT2G_DIRECT_TOUCH_TYPING
    /* Direct Touch Typing falls back to its English name when the strings table lacks it. */
    if (VOTTypingModeOfName(_typingMode) == kVOTTouchTypingModeDirect) {
        fallback = [NSString stringWithUTF8String:kVOTTouchTypingDirectModeEnglishName];
    }
#endif
    [[VOTOutputManager outputManager]
        speakSimpleString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, _typingMode, fallback)];
    [[VOTConfiguration rootConfiguration] setPreference:_typingMode forKey:kVOTTypingModePreference];
}

#endif

@end
