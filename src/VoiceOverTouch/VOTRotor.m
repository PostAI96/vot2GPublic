/* VOT2G: VOTRotor (3GS vot 0x1ae48-0x1b590), the two-finger rotation dial. For the current element
 * and application it works out which rotor types make sense (a bit mask of kVOTRotorType*), picks
 * one, and remembers the last choice in the VoiceOver preferences: "CurrentRotorTypeSimple", or
 * "CurrentRotorTypeWeb" in web content and Safari. Characters and words (0xc) are always offered. */
#include "VOTInternal.h"
#if VOT2G_BRAILLE_SCREEN_INPUT
#include "VOTBrailleScreenInput.h"
#endif

@implementation VOTRotor

- (unsigned int)currentRotorType {
    return _currentRotorType;
}

- (id)init {
    self = [super init];
    if (self != nil) {
        _typeKey = @"CurrentRotorTypeSimple";
    }
    return self;
}

- (void)updateRotorForElement:(VOTElement *)element application:(VOTElement *)application {
    _typeKey = @"CurrentRotorTypeSimple";
    unsigned int mask = [element doesHaveTraits:kAXIncrementalTrait] ? kVOTRotorTypeAdjust : 0;
    /* The type to select regardless of the remembered one (0: use the preference). */
    unsigned int preferred = mask;
    if ([[application typingCandidateElements] count] != 0) {
        mask |= kVOTRotorTypeAutofill;
        preferred = kVOTRotorTypeAutofill;
    }
    mask |= kVOTRotorTypeCharacter | kVOTRotorTypeWord;
    if ([element doesHaveTraits:kAXTextOperationsAvailableTrait] || [element doesHaveTraits:kAXKeyboardKeyTrait]) {
        mask |= kVOTRotorTypeTextOperation;
    }
#if VOT2G_TYPING_MODES
    /* Touch Typing: the typing-mode item, on a keyboard key or on an element with a text cursor, as
     * in the iPad's 3.2 vot. It is never preselected. */
    if ([element doesHaveTraits:kAXKeyboardKeyTrait] || [element doesHaveTraits:kAXHasTextCursorTrait]) {
        mask |= kVOTRotorTypeTypingMode;
    }
#endif
#if VOT2G_BRAILLE_SCREEN_INPUT
    /* Braille Screen Input: in text fields and on the keyboard's keys, as on iOS 8; never preselected
     * (VOTBrailleScreenInput.h). */
    if (VOTBSIRotorOffered([element doesHaveTraits:kAXKeyboardKeyTrait], [element doesHaveTraits:kAXHasTextCursorTrait])) {
        mask |= kVOTRotorTypeBrailleScreenInput;
    }
#endif
    BOOL web = [element doesHaveTraits:kAXWebContentTrait];
    BOOL map = [element doesHaveTraits:kAXMapTrait];
    if (map || web) {
        if (map) {
            preferred = kVOTRotorTypeZoom;
        }
        mask |= kVOTRotorTypeZoom;
    }
    if (web || [application isSafari]) {
        mask |= kVOTRotorTypeHeader | kVOTRotorTypeLink | kVOTRotorTypeFormElement | kVOTRotorTypeVisitedLink |
                kVOTRotorTypeNonVisitedLink | kVOTRotorTypeImage | kVOTRotorTypeStaticText;   /* 0x7f0 */
        _typeKey = @"CurrentRotorTypeWeb";
        if ([element doesHaveTraits:kAXHasTextCursorTrait]) {
            preferred = kVOTRotorTypeCharacter;
        }
    }
    if (_currentRotorMask == mask) {
        return;
    }
    _currentRotorMask = mask;
    if (preferred != 0) {
        _currentRotorType = preferred;
        return;
    }
    VOTConfiguration *configuration = [VOTConfiguration rootConfiguration];
    id saved = [configuration preferenceForKey:_typeKey];
    if (saved != nil) {
        unsigned int type = (unsigned int)[saved integerValue];
        if (type & _currentRotorMask) {
            _currentRotorType = type;
            return;
        }
    }
    saved = [configuration preferenceForKey:@"CurrentRotorTypeSimple"];
    if (saved != nil) {
        unsigned int type = (unsigned int)[saved integerValue];
        if (type & _currentRotorMask) {
            _currentRotorType = type;
            [configuration setPreference:[NSNumber numberWithInteger:_currentRotorType] forKey:_typeKey];
            return;
        }
    }
    unsigned int bit;
    for (bit = 0; bit != kVOTRotorTypeBitCount; bit++) {
        if ((1u << bit) & _currentRotorMask) {
            _currentRotorType = 1u << bit;
            [configuration setPreference:[NSNumber numberWithInteger:_currentRotorType] forKey:_typeKey];
            return;
        }
    }
    _currentRotorType = bit - 9;   /* as on the 3GS (0x1b0de); unreachable, the mask always has 0xc */
}

- (void)speakRotorType {
    NSString *key;
    switch (_currentRotorType) {
        case kVOTRotorTypeAdjust:         key = @"search.rotor.adjust"; break;
        case kVOTRotorTypeAutofill:       key = @"search.rotor.autofill"; break;
        case kVOTRotorTypeCharacter:      key = @"search.rotor.character"; break;
        case kVOTRotorTypeWord:           key = @"search.rotor.word"; break;
        case kVOTRotorTypeHeader:         key = @"search.rotor.header"; break;
        case kVOTRotorTypeLink:           key = @"search.rotor.link"; break;
        case kVOTRotorTypeFormElement:    key = @"search.rotor.formelement"; break;
        case kVOTRotorTypeVisitedLink:    key = @"search.rotor.visitedlink"; break;
        case kVOTRotorTypeNonVisitedLink: key = @"search.rotor.nonvisitedlink"; break;
        case kVOTRotorTypeImage:          key = @"search.rotor.image"; break;
        case kVOTRotorTypeStaticText:     key = @"search.rotor.statictext"; break;
        case kVOTRotorTypeTextOperation:  key = @"search.rotor.text.operation"; break;
        case kVOTRotorTypeZoom:           key = @"search.rotor.zoom"; break;
#if VOT2G_TYPING_MODES
        case kVOTRotorTypeTypingMode:     key = @"search.rotor.typing.mode"; break;
#endif
#if VOT2G_BRAILLE_SCREEN_INPUT
        case kVOTRotorTypeBrailleScreenInput: key = VOTBSIRotorStringKey(); break;
#endif
        default: return;
    }
    NSString *string = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, key, nil);
#if VOT2G_BRAILLE_SCREEN_INPUT
    if (string == nil && _currentRotorType == kVOTRotorTypeBrailleScreenInput) {
        string = VOTBSIRotorName();   /* VOT2G's English name, while no table translates it */
    }
#endif
    if (string != nil) {
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        [request addString:string];
        [request send];
        [request release];
    }
}

/* Moves to the previous available type; below the first one it wraps to the last (*wrapped = YES). */
- (void)decrement:(BOOL *)wrapped {
    *wrapped = NO;
    int bit = (int)(long long)log2((double)_currentRotorType);
    for (;;) {
        bit--;
        if (bit < 0) {
            break;
        }
        if ((1u << bit) & _currentRotorMask) {
            _currentRotorType = 1u << bit;
            [[VOTConfiguration rootConfiguration] setPreference:[NSNumber numberWithInteger:_currentRotorType] forKey:_typeKey];
            return;
        }
    }
    *wrapped = YES;
    for (bit = kVOTRotorTypeBitCount - 1; ; bit--) {
        if ((1u << bit) & _currentRotorMask) {
            _currentRotorType = 1u << bit;
            [[VOTConfiguration rootConfiguration] setPreference:[NSNumber numberWithInteger:_currentRotorType] forKey:_typeKey];
            return;
        }
        if (bit == 0) {
            return;
        }
    }
}

/* Moves to the next available type; past the last one it wraps to the first (*wrapped = YES). */
- (void)increment:(BOOL *)wrapped {
    *wrapped = NO;
    int bit = (int)(long long)log2((double)_currentRotorType);
    for (;;) {
        bit++;
        if (bit > kVOTRotorTypeBitCount - 1) {
            break;
        }
        if ((1u << bit) & _currentRotorMask) {
            _currentRotorType = 1u << bit;
            [[VOTConfiguration rootConfiguration] setPreference:[NSNumber numberWithInteger:_currentRotorType] forKey:_typeKey];
            return;
        }
    }
    *wrapped = YES;
    for (bit = 0; bit != kVOTRotorTypeBitCount; bit++) {
        if ((1u << bit) & _currentRotorMask) {
            _currentRotorType = 1u << bit;
            [[VOTConfiguration rootConfiguration] setPreference:[NSNumber numberWithInteger:_currentRotorType] forKey:_typeKey];
            return;
        }
    }
}

@end
