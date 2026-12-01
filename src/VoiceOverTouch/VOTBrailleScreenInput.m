/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G: Braille Screen Input inside vot, the adapter between VoiceOver and the core in bsi/
 * (docs/bsi-design.md, milestone 2). Built only with VOT2G_BRAILLE_SCREEN_INPUT=1; the decisions it
 * makes are in VOTBrailleScreenInput.h, where the host test checks them.
 *
 * Plain C functions and file-scope state only: no class, method, ivar, export or CFString is added
 * to vot, so scripts/m5/check_vot.sh still holds vot to the 3GS's interface. The core is compiled
 * hidden (VOTBSICoreEngine.c, VOTBSICoreUEB1.c), for the same reason.
 *
 * Threads: SpringBoard's touch records reach -[VOTWorkspace _handleGSEventWithData:] on vot's main
 * thread, and everything here runs there, except VOTBSIRequestEnter / VOTBSIRequestLeave (the rotor,
 * on the element manager's thread: they only leave a request that the main thread takes with the next
 * touch record) and VOTBSIConsumeDeleteEcho (the element manager's echo of a deletion). */
#include "VOTInternal.h"
#if VOT2G_BRAILLE_SCREEN_INPUT
#include "VOTBrailleScreenInput.h"

@interface NSCharacterSet (VOTBrailleScreenInput)
+ (id)whitespaceCharacterSet;
@end

typedef struct {
    uint32_t numer, denom;
} VOTBSITimebaseInfo;
extern uint64_t mach_absolute_time(void);
extern int mach_timebase_info(VOTBSITimebaseInfo *info);

/* For scripts/m5/check_vot.sh and scripts/vot2g/components/braillescreeninput.sh (a C string: no
 * CFString is added). */
__attribute__((used)) static const char kVOT2GBrailleScreenInputBuilt[] = "VOT2G braille screen input: milestone 2";

enum {
    kVOTBSIGSEventFlagSimulatesPress = 1 << 25,  /* the record is a press vot itself asked for (a key it typed) */
    kVOTBSIHandInfoOffset = 0x34,
    kVOTBSIMaxKeys = 96,
    kVOTBSIScanCount = 80,                      /* elements asked for on each side of the first key found */
    kVOTBSIFewestKeys = 20,                     /* fewer keys than this in VoiceOver's order: hit tests too */
};
#define kVOTBSITapSettleSeconds 0.08            /* a key tap reaches the app before its keys are read again */
/* SecureCharacter (VOT2G_SECURE_CHARACTER, from vot2g-securecharacter; 0 where it is not merged) makes vot
 * say nothing for any change to a secure field, so no deletion echo comes there (VOTBSIDeleteEchoesToQuiet). */
#if defined(VOT2G_SECURE_CHARACTER) && VOT2G_SECURE_CHARACTER
#define kVOTBSISecureCharacterBuilt 1
#else
#define kVOTBSISecureCharacterBuilt 0
#endif
#define kVOTBSIPlaneSwitchSeconds 0.2           /* waiting for the keyboard to show the other key plane */

static bsi_engine sVOTBSIEngine;
static bsi_mode sVOTBSIMode = BSI_MODE_SCREEN_AWAY;
static int sVOTBSIActive;
static volatile int sVOTBSIRequest;             /* 1 turn on, 2 turn off: left by another thread */
static VOTBSIGate sVOTBSIGate;
static int sVOTBSIPreviousTouches;             /* fingers on the screen in the touch record before this one */
static VOTBSIScrub sVOTBSIScrub;
static VOTBSIPinch sVOTBSIPinch;
static int sVOTBSIPinchEnded;                  /* this touch record ended a pinch: off once VoiceOver's
                                                * gesture code has seen it too (VOTBSIGestureFrameDone) */
static VOTBSIMirror sVOTBSIMirror;
static VOTBSIEchoGuard sVOTBSIEcho;
static VOTBSITimebaseInfo sVOTBSITimebase;
static CFRunLoopTimerRef sVOTBSITimer;

/* The keys of the keyboard's current key plane, as last read (kept until the layout changes). */
static VOTBSIKey sVOTBSIKeys[kVOTBSIMaxKeys];
static CGPoint sVOTBSIKeyCentres[kVOTBSIMaxKeys];
static SCRCUIElement *sVOTBSIKeyElements[kVOTBSIMaxKeys];
static size_t sVOTBSIKeyCount;
static int sVOTBSIKeysValid;
static double sVOTBSILastTap;
static int sVOTBSISecure;                       /* the event being handled is in a secure field */

/* ---- time ---- */

static void VOTBSITimebaseInit(void) {
    if (sVOTBSITimebase.denom == 0) {
        mach_timebase_info(&sVOTBSITimebase);
        if (sVOTBSITimebase.denom == 0 || sVOTBSITimebase.numer == 0) {
            sVOTBSITimebase.numer = 1;
            sVOTBSITimebase.denom = 1;
        }
    }
}

static uint32_t VOTBSINowMs(void) {
    VOTBSITimebaseInit();
    return VOTBSITicksToMs(mach_absolute_time(), sVOTBSITimebase.numer, sVOTBSITimebase.denom);
}

/* ---- speech ---- */

static void VOTBSISpeak(NSString *string) {
    if (string != nil && [string length] != 0) {
        [[VOTOutputManager outputManager] speakSimpleString:string];
    }
}

static void VOTBSISpeakUTF8(const char *text) {
    if (text != NULL && text[0] != 0) {
        VOTBSISpeak([NSString stringWithUTF8String:text]);
    }
}

/* A letter or digit is said as itself; anything else by VoiceOver's own name for it (the
 * VOTOutputPunctuation table, as VoiceOver names a deleted space), else as itself. */
static NSString *VOTBSICharacterString(uint32_t codepoint, const char *utf8) {
    if (VOTBSIIsAsciiLetter(codepoint) || (codepoint >= '0' && codepoint <= '9')) {
        return [NSString stringWithUTF8String:utf8];
    }
    NSString *name = VOTLocalizedStringForCharacter(codepoint, @"UnicodeHex.", @"VOTOutputPunctuation");
    return (name != nil) ? name : [NSString stringWithUTF8String:utf8];
}

NSString *VOTBSIRotorName(void) {
    static NSString *name = nil;
    if (name == nil) {
        name = [[NSString alloc] initWithUTF8String:kVOTBSIRotorEnglishName];
    }
    return name;
}

NSString *VOTBSIRotorStringKey(void) {
    static NSString *key = nil;
    if (key == nil) {
        key = [[NSString alloc] initWithUTF8String:kVOTBSIRotorStringKey];
    }
    return key;
}

/* ---- the calibration, in vot's preferences ---- */

static NSString *VOTBSICalibrationKey(void) {
    static NSString *key = nil;
    if (key == nil) {
        key = [[NSString alloc] initWithUTF8String:kVOTBSICalibrationPreference];
    }
    return key;
}

static void VOTBSILoadCalibration(void) {
    id saved = [[VOTConfiguration rootConfiguration] preferenceForKey:VOTBSICalibrationKey()];
    if (![saved isKindOfClass:[NSArray class]] || [saved count] != kVOTBSICalibrationWords) {
        return;
    }
    int32_t words[kVOTBSICalibrationWords];
    for (NSUInteger i = 0; i < kVOTBSICalibrationWords; i++) {
        id number = [saved objectAtIndex:i];
        if (![number isKindOfClass:[NSNumber class]]) {
            return;
        }
        words[i] = (int32_t)[number intValue];
    }
    bsi_calibration calibration;
    if (VOTBSICalibrationDecode(words, kVOTBSICalibrationWords, sVOTBSIMode, &calibration) &&
        bsi_set_calibration(&sVOTBSIEngine, &calibration)) {
        VOT2GDebugLog(@"VOT2G: braille screen input: calibration loaded");
    }
}

static void VOTBSISaveCalibration(void) {
    bsi_calibration calibration;
    if (!bsi_get_calibration(&sVOTBSIEngine, &calibration)) {
        return;
    }
    int32_t words[kVOTBSICalibrationWords];
    VOTBSICalibrationEncode(&calibration, sVOTBSIMode, words);
    NSMutableArray *saved = [NSMutableArray arrayWithCapacity:kVOTBSICalibrationWords];
    for (int i = 0; i < kVOTBSICalibrationWords; i++) {
        [saved addObject:[NSNumber numberWithInt:words[i]]];
    }
    [[VOTConfiguration rootConfiguration] setPreference:saved forKey:VOTBSICalibrationKey()];
}

/* ---- the keyboard ---- */

/* Adds label -> role; a label that already means another role means neither (Thai, for one, gives
 * shift and the Next return key the same name), so such a key is never tapped. */
static void VOTBSIAddKeyRoleLabel(NSMutableDictionary *labels, id text, int role) {
    if (![text isKindOfClass:[NSString class]] || [text length] == 0) {
        return;
    }
    NSNumber *had = [labels objectForKey:text];
    if (had == nil) {
        [labels setObject:[NSNumber numberWithInt:role] forKey:text];
    } else if ([had intValue] != role) {
        [labels setObject:[NSNumber numberWithInt:kVOTBSIKeyOther] forKey:text];
    }
}

/* The spoken label of each control key (VOTBrailleScreenInput.h, kVOTBSIKeyRoleStrings) with its role:
 * in the language UIKit.axbundle speaks now (the system's, which the app's keyboard uses too), then
 * the English ones it lacks; read once. C strings only: no CFString is added. */
static NSDictionary *VOTBSIKeyRoleLabels(void) {
    static NSMutableDictionary *labels = nil;
    if (labels != nil) {
        return labels;
    }
    labels = [[NSMutableDictionary alloc] init];
    NSString *path = [NSString stringWithUTF8String:"/System/Library/AccessibilityBundles/UIKit.axbundle"];
    NSBundle *bundle = [NSBundle bundleWithPath:path];
    NSString *table = [NSString stringWithUTF8String:"Accessibility"];
    for (int k = 0; kVOTBSIKeyRoleStrings[k].key != NULL; k++) {
        NSString *key = [NSString stringWithUTF8String:kVOTBSIKeyRoleStrings[k].key];
        NSString *text = [bundle localizedStringForKey:key value:key table:table];
        if (text != nil && ![text isEqualToString:key]) {
            VOTBSIAddKeyRoleLabel(labels, text, kVOTBSIKeyRoleStrings[k].role);
        }
    }
    NSDictionary *english = [NSDictionary dictionaryWithContentsOfFile:
                             [path stringByAppendingPathComponent:[NSString stringWithUTF8String:"English.lproj/Accessibility.strings"]]];
    for (int k = 0; kVOTBSIKeyRoleStrings[k].key != NULL; k++) {
        id text = [english objectForKey:[NSString stringWithUTF8String:kVOTBSIKeyRoleStrings[k].key]];
        if ([text isKindOfClass:[NSString class]] && [labels objectForKey:text] == nil) {
            VOTBSIAddKeyRoleLabel(labels, text, kVOTBSIKeyRoleStrings[k].role);
        }
    }
    VOT2GDebugLog(@"VOT2G: braille screen input: %u control key labels", (unsigned)[labels count]);
    return labels;
}

/* A key's role from its label: a control key's label, or one character. */
static uint8_t VOTBSIRoleForLabel(id label, uint32_t *codepoint) {
    *codepoint = 0;
    if (![label isKindOfClass:[NSString class]] || [label length] == 0) {
        return kVOTBSIKeyNone;
    }
    NSNumber *role = [VOTBSIKeyRoleLabels() objectForKey:label];
    if (role != nil) {
        return (uint8_t)[role intValue];
    }
    NSUInteger length = [label length];
    unichar first = [label characterAtIndex:0];
    if (length == 1) {
        *codepoint = first;
        return kVOTBSIKeyChar;
    }
    if (length == 2 && first >= 0xD800 && first < 0xDC00) {
        unichar second = [label characterAtIndex:1];
        if (second >= 0xDC00 && second < 0xE000) {
            *codepoint = 0x10000u + (((uint32_t)first - 0xD800u) << 10) + ((uint32_t)second - 0xDC00u);
            return kVOTBSIKeyChar;
        }
    }
    return kVOTBSIKeyOther;
}

static void VOTBSIForgetKeys(void) {
    for (size_t i = 0; i < sVOTBSIKeyCount; i++) {
        [sVOTBSIKeyElements[i] release];
        sVOTBSIKeyElements[i] = nil;
    }
    sVOTBSIKeyCount = 0;
    sVOTBSIKeysValid = 0;
}

static BOOL VOTBSIIsKey(SCRCUIElement *uiElement) {
    VOTElement *element = [[VOTElement allocWithZone:NULL] initWithUIElement:uiElement];
    BOOL key = [element doesHaveTraits:kAXKeyboardKeyTrait];
    [element release];
    return key;
}

/* One key of the keyboard: the first key under a few points near each edge of the screen (the
 * keyboard's bottom row, whichever way the app is turned); *edge says which edge (0 bottom, 1 right,
 * 2 left, 3 top). Hit tests go to SpringBoard's system-wide server; VoiceOver's own current element is
 * not asked for, since that would wait on the element manager's thread, which itself sometimes waits on
 * this one. */
static SCRCUIElement *VOTBSIFindFirstKey(int *edge) {
    float w = VOTMainScreenSize.width, h = VOTMainScreenSize.height;
    const CGPoint probes[] = {
        { w * 0.5f, h - 30.0f }, { w * 0.5f, h - 80.0f }, { w - 30.0f, h * 0.5f }, { 30.0f, h * 0.5f },
        { w * 0.5f, 30.0f }, { w - 80.0f, h * 0.5f }, { 80.0f, h * 0.5f }, { w * 0.5f, 80.0f },
    };
    const int edges[] = { 0, 0, 1, 2, 3, 1, 2, 3 };
    for (size_t i = 0; i < sizeof(probes) / sizeof(probes[0]); i++) {
        SCRCUIElement *uiElement = [SCRCUIElement uiElementAtCoordinate:probes[i]];
        if (uiElement != nil && VOTBSIIsKey(uiElement)) {
            *edge = edges[i];
            return uiElement;
        }
    }
    return nil;
}

/* Adds one element to the key plane when it is a keyboard key not already there. Its label, frame and
 * traits came with it in one request (SCRCUIElement's cache). */
static void VOTBSIAddKey(SCRCUIElement *uiElement) {
    if (uiElement == nil || sVOTBSIKeyCount == kVOTBSIMaxKeys) {
        return;
    }
    for (size_t i = 0; i < sVOTBSIKeyCount; i++) {
        if ([sVOTBSIKeyElements[i] isEqual:uiElement]) {
            return;
        }
    }
    VOTElement *element = [[VOTElement allocWithZone:NULL] initWithUIElement:uiElement];
    if ([element doesHaveTraits:kAXKeyboardKeyTrait]) {
        uint32_t codepoint;
        uint8_t role = VOTBSIRoleForLabel([element label], &codepoint);
        CGRect frame = [element frame];
        if (role != kVOTBSIKeyNone && frame.size.width > 0.0f && frame.size.height > 0.0f) {
            sVOTBSIKeys[sVOTBSIKeyCount].role = role;
            sVOTBSIKeys[sVOTBSIKeyCount].codepoint = codepoint;
            sVOTBSIKeyCentres[sVOTBSIKeyCount] = CGPointMake(frame.origin.x + frame.size.width * 0.5f,
                                                            frame.origin.y + frame.size.height * 0.5f);
            sVOTBSIKeyElements[sVOTBSIKeyCount] = [uiElement retain];
            sVOTBSIKeyCount++;
        }
    }
    [element release];
}

/* Reads the current key plane: the first key found, and the elements before and after it in
 * VoiceOver's order that are keyboard keys. Should that give fewer keys than a keyboard has, a grid of
 * hit tests over the keyboard's band along that edge (216 points deep in portrait, 162 in landscape,
 * four rows, every 16 points along it) adds the rest. */
static BOOL VOTBSIReadKeys(void) {
    VOTBSIForgetKeys();
    int edge = 0;
    SCRCUIElement *first = VOTBSIFindFirstKey(&edge);
    if (first == nil) {
        VOT2GDebugLog(@"VOT2G: braille screen input: no keyboard key found");
        return NO;
    }
    NSArray *before = [first previousElementsWithCount:kVOTBSIScanCount];
    NSArray *after = [first nextElementsWithCount:kVOTBSIScanCount];
    VOTBSIAddKey(first);
    for (SCRCUIElement *uiElement in before) {
        VOTBSIAddKey(uiElement);
    }
    for (SCRCUIElement *uiElement in after) {
        VOTBSIAddKey(uiElement);
    }
    size_t traversed = sVOTBSIKeyCount;
    if (sVOTBSIKeyCount < kVOTBSIFewestKeys) {
        float w = VOTMainScreenSize.width, h = VOTMainScreenSize.height;
        float depth = (edge == 0 || edge == 3) ? 216.0f : 162.0f;
        float length = (edge == 0 || edge == 3) ? w : h;
        for (int row = 0; row < 4; row++) {
            float across = depth * (float)(2 * row + 1) / 8.0f;
            for (float along = 8.0f; along < length; along += 16.0f) {
                CGPoint p;
                switch (edge) {
                    case 0: p = CGPointMake(along, h - across); break;
                    case 1: p = CGPointMake(w - across, along); break;
                    case 2: p = CGPointMake(across, along); break;
                    default: p = CGPointMake(along, across); break;
                }
                VOTBSIAddKey([SCRCUIElement uiElementAtCoordinate:p]);
            }
        }
    }
    sVOTBSIKeysValid = sVOTBSIKeyCount != 0;
    VOT2GDebugLog(@"VOT2G: braille screen input: %u keys on the keyboard (%u in VoiceOver's order, edge %d)",
                  (unsigned)sVOTBSIKeyCount, (unsigned)traversed, edge);
    return sVOTBSIKeysValid;
}

/* What the key plane holds, to tell when a plane key has taken effect. */
static uint32_t VOTBSIKeysSignature(void) {
    uint32_t hash = 2166136261u;
    for (size_t i = 0; i < sVOTBSIKeyCount; i++) {
        hash = (hash ^ sVOTBSIKeys[i].role) * 16777619u;
        hash = (hash ^ sVOTBSIKeys[i].codepoint) * 16777619u;
    }
    return hash;
}

static void VOTBSISettle(void) {
    double since = CFAbsoluteTimeGetCurrent() - sVOTBSILastTap;
    if (since >= 0.0 && since < kVOTBSITapSettleSeconds) {
        [NSThread sleepForTimeInterval:kVOTBSITapSettleSeconds - since];
    }
}

/* A key, as VoiceOver's double tap types one (SpringBoard presses at the point). In a secure field the
 * debug trace leaves out which key it was. */
static void VOTBSITapKey(size_t key) {
    if (sVOTBSISecure) {
        VOT2GDebugLog(@"VOT2G: braille screen input: tap a key in a secure field");
    } else {
        VOT2GDebugLog(@"VOT2G: braille screen input: tap key %u (role %u, U+%04x) at (%.0f, %.0f)", (unsigned)key,
                      (unsigned)sVOTBSIKeys[key].role, (unsigned)sVOTBSIKeys[key].codepoint,
                      (double)sVOTBSIKeyCentres[key].x, (double)sVOTBSIKeyCentres[key].y);
    }
    [[VOTSpringBoardConnection defaultConnection] performSimpleTapAtPoint:sVOTBSIKeyCentres[key]];
    sVOTBSILastTap = CFAbsoluteTimeGetCurrent();
}

/* Before tapping a key read earlier, is it still that key? 0 yes; 1 the same letter in the other case
 * (shift changed by itself, as at the start of a sentence); 2 something else (read the keys again). */
static int VOTBSICheckKey(size_t key) {
    VOTBSISettle();
    SCRCUIElement *uiElement = sVOTBSIKeyElements[key];
    [uiElement updateCache:2001];   /* the label, fresh */
    uint32_t codepoint;
    uint8_t role = VOTBSIRoleForLabel([uiElement stringWithAXAttribute:2001], &codepoint);
    if (role != sVOTBSIKeys[key].role) {
        return 2;
    }
    if (role != kVOTBSIKeyChar || codepoint == sVOTBSIKeys[key].codepoint) {
        return 0;
    }
    if (VOTBSIIsAsciiLetter(codepoint) && VOTBSIAsciiLower(codepoint) == VOTBSIAsciiLower(sVOTBSIKeys[key].codepoint)) {
        return 1;
    }
    return 2;
}

/* Every letter key the other way round (the keyboard shifted or unshifted by itself). */
static void VOTBSIFlipLetterCase(void) {
    for (size_t i = 0; i < sVOTBSIKeyCount; i++) {
        uint32_t c = sVOTBSIKeys[i].codepoint;
        if (sVOTBSIKeys[i].role == kVOTBSIKeyChar && VOTBSIIsAsciiLetter(c)) {
            sVOTBSIKeys[i].codepoint = (c >= 'a') ? c - 32u : c + 32u;
        }
    }
}

/* Types want (a character, or kVOTBSIWantSpace / NewLine / Return / Delete) with the keyboard's keys:
 * 1 typed (*role: the role of the key that typed it), 0 not found on the key planes tried, -1 no
 * keyboard at all. */
static int VOTBSITypeWithKeys(uint32_t want, uint8_t *role) {
    unsigned tried = 0;
    *role = kVOTBSIKeyNone;
    for (int step = 0; step < 8; step++) {
        if (!sVOTBSIKeysValid && !VOTBSIReadKeys()) {
            [NSThread sleepForTimeInterval:kVOTBSIPlaneSwitchSeconds];   /* once more: a plane may be changing */
            if (!VOTBSIReadKeys()) {
                return -1;
            }
        }
        VOTBSIPlan plan = VOTBSIPlanKey(sVOTBSIKeys, sVOTBSIKeyCount, want, tried);
        if (plan.action == kVOTBSIPlanFail) {
            VOT2GDebugLog(@"VOT2G: braille screen input: U+%04x is on none of the key planes tried (0x%x)",
                          (unsigned)want, tried);
            return 0;
        }
        int check = VOTBSICheckKey((size_t)plan.key);
        if (check == 2) {
            VOTBSIForgetKeys();
            continue;
        }
        if (check == 1) {
            VOTBSIFlipLetterCase();
            continue;
        }
        if (plan.action == kVOTBSIPlanSwitch) {
            uint32_t before = VOTBSIKeysSignature();
            VOTBSITapKey((size_t)plan.key);
            tried |= plan.tried;
            for (int wait = 0; wait < 3; wait++) {
                [NSThread sleepForTimeInterval:kVOTBSIPlaneSwitchSeconds];
                if (VOTBSIReadKeys() && VOTBSIKeysSignature() != before) {
                    break;
                }
            }
            continue;
        }
        if (plan.action == kVOTBSIPlanShiftTap) {
            VOTBSITapKey((size_t)plan.shift);
        }
        *role = sVOTBSIKeys[plan.key].role;
        VOTBSITapKey((size_t)plan.key);
        return 1;
    }
    return 0;
}

void VOTBSILeave(void);

/* No keyboard on the screen at all: Braille Screen Input goes off, so VoiceOver's gestures work again. */
static void VOTBSINoKeyboard(void) {
    VOTBSILeave();
    VOTBSISpeak([[NSString stringWithUTF8String:"no keyboard, "] stringByAppendingString:
                 [VOTBSIRotorName() stringByAppendingString:[NSString stringWithUTF8String:" off"]]]);
}

/* 1 typed (*role: the key's role, when role is not NULL), 0 not (the boundary sound), -1 no keyboard
 * (Braille Screen Input has gone off). */
static int VOTBSITypeKey(uint32_t want, uint8_t *role) {
    uint8_t tapped = kVOTBSIKeyNone;
    if (role != NULL) {
        *role = kVOTBSIKeyNone;
    }
    if (!sVOTBSIActive) {
        return -1;
    }
    int typed = VOTBSITypeWithKeys(want, &tapped);
    if (typed < 0) {
        VOTBSINoKeyboard();
    } else if (typed == 0) {
        [[VOTOutputManager outputManager] playSoundFast:@"Sounds/WrapBoundary.aiff"];
    } else if (role != NULL) {
        *role = tapped;
    }
    return typed;
}

static void VOTBSIType(uint32_t want) {
    (void)VOTBSITypeKey(want, NULL);
}

/* A new line or a return: the return key (VOTBSIPlanKey says which one may type which), then what the
 * core remembers follows what the key did (VOTBSILineOutcome). */
static void VOTBSITypeLine(uint32_t want) {
    uint8_t role;
    int typed = VOTBSITypeKey(want, &role);
    switch (VOTBSILineOutcome(typed, role)) {
        case kVOTBSILineKept:
            VOTBSIMirrorPush(&sVOTBSIMirror, '\n');
            break;
        case kVOTBSILineForgetText:
            bsi_reset_text(&sVOTBSIEngine);
            VOTBSIMirrorReset(&sVOTBSIMirror);
            VOT2GDebugLog(@"VOT2G: braille screen input: the return key did the field's action; text forgotten");
            break;
        default:
            bsi_untype_last(&sVOTBSIEngine);
            break;
    }
}

/* The element being typed into: the application's first responder, asked afresh (the cached one can be
 * out of date when focus has just moved). */
static VOTElement *VOTBSIFieldElement(void) {
    CGPoint centre = CGPointMake(VOTMainScreenSize.width * 0.5f, VOTMainScreenSize.height * 0.5f);
    VOTElement *application = [[[VOTElement allocWithZone:NULL] initApplicationWithPosition:centre] autorelease];
    return [application firstResponderElement];
}

/* A secure (password) field: the secure text field trait, as SecureCharacter's vot side tests it. */
static int VOTBSIFieldIsSecure(void) {
    return [VOTBSIFieldElement() doesHaveTraits:kAXSecureTextFieldTrait] ? 1 : 0;
}

/* The text field being typed into: its text and where the insertion point is. */
static BOOL VOTBSIReadField(NSString **text, NSUInteger *cursor) {
    VOTElement *field = VOTBSIFieldElement();
    [field updateValue];
    id value = [field value];
    if (![value isKindOfClass:[NSString class]]) {
        return NO;
    }
    NSRange selection = [field selectedTextRange];
    if (selection.location == (NSUInteger)NSNotFound || selection.location > [value length]) {
        return NO;
    }
    *text = value;
    *cursor = selection.location;
    return YES;
}

/* Delete word: what the core remembers it typed, and, when that ran out, the rest of the word from
 * the text field. Said as the text it takes back; in a secure field nothing is said, and the field's
 * text, which it does not give, is not read (VOTBSIDeleteWordReadsField). */
static void VOTBSIDeleteWord(const bsi_event *ev, int secure) {
    uint32_t taken[kVOTBSIMirrorSize];
    size_t count = ev->count > 0 ? (size_t)ev->count : 0;
    size_t had = VOTBSIMirrorPop(&sVOTBSIMirror, count, taken, kVOTBSIMirrorSize);
    int word = 0;
    NSMutableString *said = [NSMutableString stringWithString:@""];
    for (size_t i = 0; i < had && i < kVOTBSIMirrorSize; i++) {
        char utf8[8];
        word |= taken[i] != ' ' && taken[i] != '\n';
        VOTBSIUTF8(taken[i], utf8, sizeof(utf8));
        [said appendString:[NSString stringWithUTF8String:utf8]];
    }
    size_t extra = 0;
    NSString *text = nil;
    NSUInteger cursor = 0;
    if (VOTBSIDeleteWordReadsField(ev, secure) && VOTBSIReadField(&text, &cursor)) {
        uint16_t units[256];
        NSUInteger from = cursor > 256 ? cursor - 256 : 0;
        for (NSUInteger i = from; i < cursor; i++) {
            units[i - from] = [text characterAtIndex:i];
        }
        extra = VOTBSIFieldWordRest(units, cursor - from, cursor - from, count, word);
        if (extra != 0 && cursor >= count + extra) {
            [said insertString:[text substringWithRange:NSMakeRange(cursor - count - extra, extra)] atIndex:0];
        }
    }
    VOT2GDebugLog(@"VOT2G: braille screen input: delete word, %u remembered + %u from the field",
                  (unsigned)count, (unsigned)extra);
    if (!secure) {
        VOTBSISpeak([said stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]);
    }
    int quiet = VOTBSIWordEchoesToQuiet((int)(count + extra), secure, kVOTBSISecureCharacterBuilt);
    if (quiet > 0) {
        VOTBSIEchoExpect(&sVOTBSIEcho, quiet, VOTBSINowMs());
    }
    for (size_t i = 0; i < count + extra; i++) {
        VOTBSIType(kVOTBSIWantDelete);
    }
}

/* ---- the core's events ---- */

static void VOTBSIHandleEvent(const bsi_event *ev) {
    char text[96];
    uint32_t codepoint;
    /* Only for the events a secure field silences is the field asked (one accessibility request). */
    sVOTBSISecure = VOTBSISecureFieldSilences(ev) ? VOTBSIFieldIsSecure() : 0;
    int speech = VOTBSISpeechForEventInField(ev, sVOTBSISecure, text, sizeof(text), &codepoint);
    if (sVOTBSISecure) {   /* the debug trace keeps what was typed out too */
        VOT2GDebugLog(@"VOT2G: braille screen input: event %d in a secure field, nothing said", (int)ev->type);
    } else {
        VOT2GDebugLog(@"VOT2G: braille screen input: event %d dots 0x%02x fingers %u flags 0x%x U+%04x count %d what %u "
                      @"indicator %u reason %u", (int)ev->type, (unsigned)ev->dots, (unsigned)ev->fingers,
                      (unsigned)ev->flags, (unsigned)ev->codepoint, (int)ev->count, (unsigned)ev->what,
                      (unsigned)ev->indicator, (unsigned)ev->reason);
    }
    if (speech == kVOTBSISpeakCharacter) {
        VOTBSISpeak(VOTBSICharacterString(codepoint, text));
    } else if (speech == kVOTBSISpeakText) {
        VOTBSISpeakUTF8(text);
    }
    switch (ev->type) {
        case BSI_EV_CALIBRATED:
            VOTBSISaveCalibration();
            break;
        case BSI_EV_CHAR:
            VOTBSIMirrorPush(&sVOTBSIMirror, ev->codepoint);
            VOTBSIType(ev->codepoint);
            break;
        case BSI_EV_SPACE:
            VOTBSIMirrorPush(&sVOTBSIMirror, ' ');
            VOTBSIType(kVOTBSIWantSpace);
            break;
        case BSI_EV_NEW_LINE:
            VOTBSITypeLine(kVOTBSIWantNewLine);
            break;
        case BSI_EV_RETURN:
            VOTBSITypeLine(kVOTBSIWantReturn);
            break;
        case BSI_EV_DELETE:
            if (ev->count > 0) {
                int quiet = VOTBSIDeleteEchoesToQuiet(ev, sVOTBSISecure, kVOTBSISecureCharacterBuilt);
                VOTBSIMirrorPop(&sVOTBSIMirror, (size_t)ev->count, NULL, 0);
                if (quiet > 0) {
                    VOTBSIEchoExpect(&sVOTBSIEcho, quiet, VOTBSINowMs());
                }
                for (int i = 0; i < ev->count; i++) {
                    VOTBSIType(kVOTBSIWantDelete);
                }
            }
            break;
        case BSI_EV_DELETE_WORD:
            VOTBSIDeleteWord(ev, sVOTBSISecure);
            break;
        default:
            break;
    }
    sVOTBSISecure = 0;
}

/* 1 when one of the events was the core throwing away two fingers that went different ways (a pinch's
 * shape, VOTBSIPinchDiscarded). */
static int VOTBSIDrain(void) {
    bsi_event ev;
    int discarded = 0;
    while (sVOTBSIActive && bsi_next_event(&sVOTBSIEngine, &ev)) {
        discarded |= VOTBSIPinchDiscarded(&ev);
        VOTBSIHandleEvent(&ev);
    }
    return discarded;
}

/* A held three-finger tap (dots 1-2-3, 4-5-6, or a calibration's first tap) is typed when the pair
 * window ends, even with no further touch: a run loop timer on vot's main thread. */
static void VOTBSITimerFired(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    (void)info;
    void *pool = NSPushAutoreleasePool(NULL);
    if (sVOTBSIActive) {
        bsi_tick(&sVOTBSIEngine, VOTBSINowMs());
        (void)VOTBSIDrain();
    }
    NSPopAutoreleasePool(pool);
}

static void VOTBSIScheduleTick(void) {
    uint32_t deadline;
    if (!sVOTBSIActive || !bsi_next_deadline(&sVOTBSIEngine, &deadline)) {
        return;
    }
    int32_t wait = (int32_t)(deadline - VOTBSINowMs());
    if (wait < 0) {
        wait = 0;
    }
    CFAbsoluteTime fire = CFAbsoluteTimeGetCurrent() + (double)wait / 1000.0;
    if (sVOTBSITimer == NULL) {
        /* repeating far apart, so that it can be set again after it fires */
        sVOTBSITimer = CFRunLoopTimerCreate(kCFAllocatorDefault, fire, 1.0e7, 0, 0, VOTBSITimerFired, NULL);
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), sVOTBSITimer, kCFRunLoopDefaultMode);
    } else {
        CFRunLoopTimerSetNextFireDate(sVOTBSITimer, fire);
    }
}

/* ---- on and off ---- */

static void VOTBSIEnter(float tapSpeed, int screenWasClear) {
    bsi_config config;
    VOTBSIConfigure(&config, tapSpeed);
    sVOTBSIMode = config.mode;
    bsi_init(&sVOTBSIEngine, &config);
    VOTBSILoadCalibration();
    VOTBSIGateStart(&sVOTBSIGate, screenWasClear);
    VOTBSIScrubReset(&sVOTBSIScrub);
    VOTBSIPinchReset(&sVOTBSIPinch);
    sVOTBSIPinchEnded = 0;
    VOTBSIMirrorReset(&sVOTBSIMirror);
    VOTBSIForgetKeys();
    if (!VOTBSIReadKeys()) {
        VOTBSISpeak([NSString stringWithUTF8String:"no keyboard"]);
        return;
    }
    sVOTBSIActive = 1;
    VOT2GDebugLog(@"VOT2G: braille screen input on (pair window %u ms, calibrated %d)", (unsigned)config.pair_window_ms,
                  (int)sVOTBSIEngine.cal.valid);
}

void VOTBSILeave(void) {
    if (!sVOTBSIActive) {
        return;
    }
    bsi_touch_cancel_all(&sVOTBSIEngine, VOTBSINowMs());
    sVOTBSIActive = 0;
    VOTBSIPinchReset(&sVOTBSIPinch);
    sVOTBSIPinchEnded = 0;
    VOTBSIForgetKeys();
    VOT2GDebugLog(@"VOT2G: braille screen input off");
}

/* Off by a gesture of its own (the pinch, or the scrub): the rotor does not move, so this is said. */
static void VOTBSILeaveSaying(void) {
    if (!sVOTBSIActive) {
        return;
    }
    VOTBSILeave();
    VOTBSISpeak([VOTBSIRotorName() stringByAppendingString:[NSString stringWithUTF8String:" off"]]);
}

/* -[VOTWorkspace _processGestureEvent:] after VoiceOver's gesture factory has seen a touch record that
 * Braille Screen Input took: notes the factory's own pinch (VOTBSIPinchFrame, check 4), and ends Braille
 * Screen Input when that record ended a pinch. Leaving here, not in VOTBSITakeTouches, keeps the whole
 * pinch, its lift included, away from VoiceOver's own gestures. */
void VOTBSIGestureFrameDone(BOOL factoryPinching) {
    if (!sVOTBSIActive) {
        sVOTBSIPinchEnded = 0;
        return;
    }
    if (factoryPinching) {
        VOTBSIPinchNoteFactory(&sVOTBSIPinch);
    }
    if (sVOTBSIPinchEnded) {
        sVOTBSIPinchEnded = 0;
        VOT2GDebugLog(@"VOT2G: braille screen input: pinch, off");
        VOTBSILeaveSaying();
    }
}

BOOL VOTBSIIsActive(void) {
    return sVOTBSIActive ? YES : NO;
}

void VOTBSIRequestEnter(void) {
    sVOTBSIRequest = 1;
}

void VOTBSIRequestLeave(void) {
    sVOTBSIRequest = 2;
}

static void VOTBSITakeRequest(float tapSpeed, int screenWasClear) {
    int request = sVOTBSIRequest;
    if (request == 0) {
        return;
    }
    sVOTBSIRequest = 0;
    if (request == 1 && !sVOTBSIActive) {
        VOTBSIEnter(tapSpeed, screenWasClear);
    } else if (request == 2) {
        VOTBSILeave();
    }
}

int VOTBSITakeTouches(const VOTGSEventRecord *record, float tapSpeed) {
    if (sVOTBSIPinchEnded) {
        /* the record that ended a pinch never reached VOTBSIGestureFrameDone */
        sVOTBSIPinchEnded = 0;
        VOTBSILeaveSaying();
    }
    if (((unsigned int)record->flags & kVOTBSIGSEventFlagSimulatesPress) != 0) {
        /* a press vot itself made (a key it typed, or a double tap), coming back from SpringBoard */
        VOTBSITakeRequest(tapSpeed, sVOTBSIPreviousTouches == 0);
        return sVOTBSIActive ? kVOTBSITouchesDropped : kVOTBSITouchesVoiceOver;
    }
    VOTBSIPath paths[BSI_MAX_TOUCHES];
    size_t n = 0;
    int handType = -1;
    if (record->infoSize >= 0x24) {
        const VOTGSHandInfo *hand = (const VOTGSHandInfo *)((const char *)record + kVOTBSIHandInfoOffset);
        handType = hand->type;
        for (unsigned int i = 0; i < hand->pathCount && n < BSI_MAX_TOUCHES &&
                                 0x24 + (i + 1) * sizeof(VOTGSPathInfo) <= record->infoSize; i++) {
            paths[n].index = hand->paths[i].pathIndex;
            paths[n].proximity = hand->paths[i].pathProximity;
            paths[n].x = hand->paths[i].pathLocation.x;
            paths[n].y = hand->paths[i].pathLocation.y;
            n++;
        }
    }
    bsi_touch touches[BSI_MAX_TOUCHES];
    int count = VOTBSIFrameFromPaths(handType, paths, n, touches, BSI_MAX_TOUCHES);
    int screenWasClear = sVOTBSIPreviousTouches == 0;
    if (count >= 0) {
        sVOTBSIPreviousTouches = count;
    }
    VOTBSITakeRequest(tapSpeed, screenWasClear);
    if (!sVOTBSIActive) {
        return kVOTBSITouchesVoiceOver;
    }
    if (count < 0) {
        return kVOTBSITouchesTaken;
    }
    VOTBSITimebaseInit();
    uint32_t t = VOTBSIEventTimeMs(record->timestamp, mach_absolute_time(), sVOTBSITimebase.numer,
                                   sVOTBSITimebase.denom);
    if ((kVOTBSIExitGesture & kVOTBSIExitTwoFingerScrub) != 0 &&
        VOTBSIScrubFrame(&sVOTBSIScrub, t, touches, (size_t)count)) {
        VOTBSILeaveSaying();
        return kVOTBSITouchesTaken;
    }
    if (!VOTBSIGateFrame(&sVOTBSIGate, (size_t)count)) {
        return kVOTBSITouchesTaken;
    }
    /* The pinch (VOTBrailleScreenInput.h): its own checks see the frame before the core does, and the
     * core's verdict on the same frame confirms it. */
    int pinch = (kVOTBSIExitGesture & kVOTBSIExitPinch) != 0 && VOTBSIPinchFrame(&sVOTBSIPinch, touches, (size_t)count);
    bsi_feed_frame(&sVOTBSIEngine, t, touches, (size_t)count);
    if (VOTBSIDrain() && pinch && sVOTBSIActive) {
        sVOTBSIPinchEnded = 1;
    }
    VOTBSIScheduleTick();
    return kVOTBSITouchesTaken;
}

void VOTBSIAXNotification(int notification) {
    switch (VOTBSINotificationAction(notification)) {
        case kVOTBSINotificationLeave:
            VOTBSILeave();
            break;
        case kVOTBSINotificationForgetKeys:
            VOTBSIForgetKeys();
            break;
        default:
            break;
    }
}

BOOL VOTBSIConsumeDeleteEcho(void) {
    return VOTBSIEchoConsume(&sVOTBSIEcho, VOTBSINowMs()) ? YES : NO;
}

#endif /* VOT2G_BRAILLE_SCREEN_INPUT */
