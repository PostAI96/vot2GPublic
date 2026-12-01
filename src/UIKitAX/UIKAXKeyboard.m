#include "UIKAXInternal.h"
#if VOT2G_SECURE_CHARACTER
#include "VOT2GSecureCharacter.h"
#endif

/* The keyboard family: what VoiceOver finds and hears on UIKit's keyboards.
 *   UIKeyboardLayoutStar (the 3.x keyboard) and UIKeyboardLayoutRoman (the older sublayout keyboard)
 *     are accessibility containers whose children are one element per key (UIAccessibilityElementKBKey,
 *     UIAccessibilityElementRomanKBKey), created on demand and cached per layout. While VoiceOver
 *     runs they handle the hand events themselves (touch down / dragged / up) instead of UIKit's
 *     multitouch handling, so a key is typed by the double-tap vot replays, not by exploring.
 *   Posted to vot while typing: UIAccessibilityKeyboardKeySelectedNotification (1012) with the
 *     label of the accent/variant key the finger slides onto; AutoCorrectionMade (1010) with the
 *     corrected word; AutoCorrectionDisplayed (1013) when a correction prompt or candidate bar appears;
 *     KeyboardChanged (1014) with the new input mode; LayoutChanged (1001) when the key plane changes;
 *     ScreenChanged (1000) after a rotation.
 *   The emoji keyboard, the inline candidate bar and the autocorrection prompt get labels and traits.
 * The typed characters themselves are announced by the text views (UITextField / UITextView
 * -keyboardInput:shouldInsertText:isMarkedText:, ValueChanged 1005, in UIKAXText.m). With
 * VOT2G_SECURE_CHARACTER=1, UIKeyboardImpl also sends the iPad's 3.2 secure text entry sound
 * announcement for a secure field (below).
 * Method order follows the 3GS category method lists. */

/* ---- GraphicsServices hand events (both returned by value, as GraphicsServices 3.1.3 does) ---- */
typedef struct {
    uint8_t pathIndex;
    uint8_t pathIdentity;
    uint8_t pathProximity;
    float pathPressure;
    float pathMajorRadius;
    CGPoint pathLocation;
    void *pathWindow;
} UIKAXGSPathInfo; /* {?=CCCff{CGPoint=ff}^v}, 24 bytes */

typedef struct {
    int type; /* 1 down, 2 dragged, 6 up, 8 cancelled (as dispatched below) */
    uint8_t _rest[32];
} UIKAXGSHandInfo; /* 36 bytes */

_Static_assert(sizeof(UIKAXGSPathInfo) == 24, "GS path info is 24 bytes");
_Static_assert(sizeof(UIKAXGSHandInfo) == 36, "GS hand info is 36 bytes");

extern UIKAXGSHandInfo GSEventGetHandInfo(GSEventRef event);
extern UIKAXGSPathInfo GSEventGetPathInfoAtIndex(GSEventRef event, int index);

/* UIKit export: the key of the alternate (numbers) sublayout. */
extern NSString *UIKeyboardLayoutAlternate;

/* ---- UIKeyboardSublayout's key table (3.1.3 layout, 0x68 bytes per key) ----
 * The 3GS reads UIKeyboardSublayout.m_keys directly through UIKit's exported
 * _OBJC_IVAR_$_UIKeyboardSublayout.m_keys (sdk/tbd UIKit.tbd has it; 2G offset 0x70). */
typedef struct {
    CGRect frame;          /* 0x00: the key's frame in the layout */
    CGRect rect1;
    CGRect rect2;
    CGRect rect3;
    CGRect rect4;
    NSString *string;        /* 0x50: unshifted string */
    NSString *shiftedString; /* 0x54: shifted string */
    unsigned int value0;
    unsigned int value1;
    unsigned int type;       /* 0x60: 3 delete, 4 space, 5 return, 6 shift, 7 international / more */
    id object;
} UIKAXRomanKey;

_Static_assert(sizeof(UIKAXRomanKey) == 0x68, "UIKeyboardSublayout key is 0x68 bytes");
_Static_assert(__builtin_offsetof(UIKAXRomanKey, string) == 0x50 && __builtin_offsetof(UIKAXRomanKey, type) == 0x60,
               "UIKeyboardSublayout key layout");

@interface UIKeyboardSublayout : UIView {
@public
    UIKAXRomanKey *m_keys;
}
@end

@interface UIKBKey : NSObject
@end

@interface UIKeyboardInputManager : NSObject
+ (id)activeInstance;
@end

@interface UIKeyboardImpl (UIKAXKeyboardSelectors)
+ (id)sharedInstance;
@end

@interface NSCharacterSet (UIKAXKeyboardSelectors)
+ (id)letterCharacterSet;
- (BOOL)characterIsMember:(unichar)character;
@end

@interface NSNumber (UIKAXKeyboardSelectors)
- (id)initWithUnsignedInteger:(NSUInteger)value;
- (NSUInteger)unsignedIntegerValue;
@end

@interface NSObject (UIKAXKeyboardSelectors)
/* UIKit keyboard internals (all present in the 2G UIKit) */
- (id)initWithFrame:(CGRect)frame;
- (BOOL)handleHandEvent:(GSEventRef)event;
- (void)touchDown:(GSEventRef)event withPathInfo:(UIKAXGSPathInfo *)pathInfo;
- (void)touchDragged:(GSEventRef)event withPathInfo:(UIKAXGSPathInfo *)pathInfo;
- (void)touchUp:(GSEventRef)event withPathInfo:(UIKAXGSPathInfo *)pathInfo;
- (void)showKeyboardTypeForKey:(id)key;
- (void)setKeyplaneName:(id)name;
- (BOOL)canHandleKeyHitTest;
- (int)keyHitTest:(CGPoint)point touchStage:(int)stage atTime:(double)time withPathInfo:(UIKAXGSPathInfo *)pathInfo
       forceShift:(BOOL)forceShift;
- (unsigned int)keyHitTest:(CGPoint)point;
- (id)keyHitTestWithoutCharging:(CGPoint)point;
- (BOOL)isShifted;
- (id)textInputTraits;
- (int)returnKeyType;
- (id)displayString;
- (id)variantDisplayString;
- (id)name;
- (BOOL)disabled;
- (BOOL)hidden;
- (id)word;
- (id)inputString;
- (void)acceptWord:(id)word firstDelete:(unsigned int)firstDelete addString:(id)string;
- (void)updateAutocorrectPrompt:(id)prompt;
- (void)setInputModeToNextInPreferredList;
#if VOT2G_SECURE_CHARACTER
- (BOOL)callShouldDelete;
- (BOOL)callShouldInsertText:(id)text;
- (BOOL)isSecureTextEntry;
#endif
- (void)updateLayoutForInterfaceOrientation:(int)orientation;
- (void)_showBackground;
- (void)setCandidates:(id)candidates type:(int)type inlineText:(id)text inlineRect:(CGRect)rect maxX:(float)maxX
               layout:(BOOL)layout;
- (id)initWithFrame:(CGRect)frame candidates:(id)candidates type:(int)type maxScreenWidth:(float)width;
- (void)setSelectedIndex:(int)index;
- (void)scrollViewDidEndScrollingAnimation:(id)scrollView;
- (void)pageChanged;
- (void)setCategory:(id)category;
- (NSInteger)currentPage;
- (void)setCurrentPage:(NSInteger)page;
- (CGPoint)convertWindowToDevice:(CGPoint)point;
+ (id)imageNamed:(NSString *)name;
/* this bundle */
- (id)accessibilityUserDefinedLabel;
- (id)_accessibilityInternalData;
- (id)_accessibilityKeys;
- (id)_accessibilityChildren;
- (void)_accessibilityMovePage:(BOOL)forward;
- (void)_accessibilityDelayedPost;
@end

/* ---- the key elements ---- */

@interface UIAccessibilityElementRomanKBKey : UIAccessibilityElement {
    UIKAXRomanKey *_key;
}
- (id)initWithAccessibilityContainer:(id)container key:(UIKAXRomanKey *)key;
@end

@interface UIAccessibilityElementKBKey : UIAccessibilityElement {
    UIKBKey *_key;
}
- (id)initWithAccessibilityContainer:(id)container key:(id)key;
@end

UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardLayoutRomanAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardLayoutStarAccessibility)

@interface UIKeyboardLayoutRomanAccessibility (SafeCategory)
- (id)_accessibilityCreateElementForKey:(UIKAXRomanKey *)key;
@end

@interface UIKeyboardLayoutStarAccessibility (SafeCategory)
- (id)_accessibilityCreateElementForKey:(id)key;
@end
UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardImplAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardCandidateInlineAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(KBCandidateCellAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(InlineCandidateCellAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIInlineCandidateTextViewAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIAutocorrectInlinePromptAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardEmojiCategoriesControlAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardLayoutEmojiAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardEmojiAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardEmojiViewAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardEmojiImagesAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIKeyboardEmojiScrollViewAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(EmojiScrollViewAccessibility)

/* Dispatches a hand event to the layout's own touch methods, as the 3GS does while accessibility
 * is enabled: down -> touchDown:, dragged -> touchDragged:, up and cancelled -> touchUp:. */
static BOOL UIKAXHandleHandEvent(id layout, GSEventRef event) {
    UIKAXGSHandInfo hand = GSEventGetHandInfo(event);
    UIKAXGSPathInfo path = GSEventGetPathInfoAtIndex(event, 0);
    switch (hand.type) {
    case 1:
        [layout touchDown:event withPathInfo:&path];
        break;
    case 2:
        [layout touchDragged:event withPathInfo:&path];
        break;
    case 6:
    case 8:
        [layout touchUp:event withPathInfo:&path];
        break;
    default:
        break;
    }
    return YES;
}

/* ---- UIAccessibilityElementRomanKBKey: one key of a UIKeyboardLayoutRoman sublayout ---- */

@implementation UIAccessibilityElementRomanKBKey

/* Keyboard key that plays a click; the shift key is "selected" while the keyboard is shifted. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitKeyboardKey | UIAccessibilityTraitPlaysSound;
    if ([[UIKeyboardImpl sharedInstance] isShifted] && _key != NULL && _key->type == 6) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

- (id)initWithAccessibilityContainer:(id)container key:(UIKAXRomanKey *)key {
    self = [super initWithAccessibilityContainer:container];
    if (self != nil) {
        _key = key;
    }
    return self;
}

/* Return (by the text field's return key type), shift, space and delete keys speak their
 * localized names; other keys their (shifted) string. 3GS quirk kept: "$" and "__yen__" are swapped
 * before the currency placeholders are mapped, so a "$" key speaks "¥" and "__yen__" speaks "$". */
- (NSString *)accessibilityLabel {
    if (_key == NULL) {
        return nil;
    }
    unsigned int type = _key->type;
    id traits = [[UIKeyboardImpl sharedInstance] textInputTraits];
    NSString *key;
    if (type == 5) {
        switch ([traits returnKeyType]) {
        case 0: key = @"keyboard.return.key.default"; break;
        case 1: key = @"keyboard.return.key.go"; break;
        case 2: key = @"keyboard.return.key.google"; break;
        case 3: key = @"keyboard.return.key.join"; break;
        case 4: key = @"keyboard.return.key.next"; break;
        case 5: key = @"keyboard.return.key.route"; break;
        case 6: key = @"keyboard.return.key.search"; break;
        case 7: key = @"keyboard.return.key.send"; break;
        case 8: key = @"keyboard.return.key.yahoo"; break;
        case 9: key = @"keyboard.return.key.done"; break;
        case 10: key = @"keyboard.return.key.emergency"; break;
        default: return nil;
        }
    } else if (type == 6) {
        key = @"shift.key";
    } else if (type == 4) {
        key = @"spacebar.key";
    } else if (type == 3) {
        key = @"delete.key";
    } else {
        NSString *string = [[UIKeyboardImpl sharedInstance] isShifted] ? _key->shiftedString : _key->string;
        NSString *label;
        if ([string isEqualToString:@"$"]) {
            label = @"__yen__";
        } else if ([string isEqualToString:@"__yen__"]) {
            label = @"$";
        } else {
            label = string;
        }
        if ([label isEqualToString:@"__euro__"]) {
            return @"€";
        }
        if ([label isEqualToString:@"__yen__"]) {
            return @"¥";
        }
        if ([label isEqualToString:@"__pound__"]) {
            return @"£";
        }
        if ([label isEqualToString:@"__bullet__"]) {
            return @"•";
        }
        return label;
    }
    return accessibilityLocalizedString(key);
}

/* The key's frame in screen coordinates. */
- (CGRect)accessibilityFrame {
    if (_key == NULL) {
        return [super accessibilityFrame];
    }
    id layout = [self accessibilityContainer];
    id window = [layout window];
    CGRect frame = [layout convertRect:_key->frame toView:window];
    return [window convertRect:frame toWindow:nil];
}

@end

/* ---- UIKeyboardLayoutRoman ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardLayoutRomanAccessibility, @"UIKeyboardLayoutRoman")

@implementation UIKeyboardLayoutRomanAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

/* Key `index` of the active sublayout, created once and cached in the internal data by index. */
- (id)accessibilityElementAtIndex:(NSInteger)index {
    id cache = [(id)self _accessibilityInternalData];
    UIKeyboardSublayout *sublayout = [self safeValueForKey:@"m_activeSublayout"];
    UIKAXRomanKey *keys = sublayout->m_keys;
    if (keys == NULL) {
        return nil;
    }
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithUnsignedInteger:(NSUInteger)index];
    id element = [cache objectForKey:number];
    if (element == nil) {
        element = [self _accessibilityCreateElementForKey:&keys[index]];
        [cache setObject:element forKey:number];
        [element release];
    }
    [number release];
    return element;
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[[self safeValueForKey:@"m_activeSublayout"] safeValueForKey:@"m_keysCount"] unsignedIntValue];
}

/* +1: the caller stores it in the cache and releases it. */
- (id)_accessibilityCreateElementForKey:(UIKAXRomanKey *)key {
    return [[UIAccessibilityElementRomanKBKey allocWithZone:NULL] initWithAccessibilityContainer:self key:key];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* The per-layout cache of key elements (key number -> element). */
- (id)_accessibilityInternalData {
    id data = UIAccessibilityObjectIvarForKey(self);
    if (data == nil) {
        data = [[NSMutableDictionary allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(data, self);
        [data release];
    }
    return data;
}

- (BOOL)handleHandEvent:(GSEventRef)event {
    if (!_UIAccessibilityIsEnabled()) {
        return [super handleHandEvent:event];
    }
    return UIKAXHandleHandEvent(self, event);
}

/* A new sublayout (letters / numbers / symbols): forget the cached key elements. */
- (void)showKeyboardTypeForKey:(id)key {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    [super showKeyboardTypeForKey:key];
}

/* The key under the point, found with the keyboard's own hit test (with touch stage 2 and the
 * current event time when UIKeyboardImpl can hit-test keys). The international / more key (type 7)
 * resolves to whichever of its three image views is showing, labelled once here. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (![(id)self pointInside:point withEvent:event]) {
        return nil;
    }
    id keyboard = [UIKeyboardImpl sharedInstance];
    UIKeyboardSublayout *sublayout = [self safeValueForKey:@"m_activeSublayout"];
    int index;
    if ([keyboard canHandleKeyHitTest] && [sublayout pointInside:point withEvent:nil]) {
        UIKAXGSPathInfo path = GSEventGetPathInfoAtIndex([event _gsEvent], 0);
        uint64_t timestamp = GSCurrentEventTimestamp();
        BOOL shift = [[self safeValueForKey:@"m_shift"] boolValue];
        index = [keyboard keyHitTest:point touchStage:2 atTime:(double)timestamp withPathInfo:&path forceShift:shift];
    } else {
        index = (int)[(id)self keyHitTest:point];
    }
    UIKAXRomanKey *keys = sublayout->m_keys;
    if (index == 0x7fffffff || keys == NULL || index == -1) {
        return nil;
    }
    UIKAXRomanKey *key = &keys[index];
    if (key->type == 7) {
        id moreView = [sublayout safeValueForKey:@"m_intlMoreImageView"];
        id switchView = [sublayout safeValueForKey:@"m_intlSwitchImageView"];
        id nonIntlMoreView = [sublayout safeValueForKey:@"m_nonIntlMoreImageView"];
        id sublayoutKey = [self safeValueForKey:@"activeSublayoutKey"];
        if ([moreView alpha] > 0.0f && ![moreView isHidden] &&
            [moreView pointInside:[moreView convertPoint:point fromView:(UIView *)self] withEvent:event]) {
            if ([moreView accessibilityUserDefinedLabel] == nil) {
                [moreView setIsAccessibilityElement:YES];
                [moreView setAccessibilityTraits:UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey];
                NSString *labelKey = @"more.numbers.key";
                if ([sublayoutKey isEqualToString:UIKeyboardLayoutAlternate] &&
                    [(id)self isKindOfClass:NSClassFromString(@"UIKeyboardLayoutHandwritingTraditional")]) {
                    labelKey = @"more.handwriting.key";
                }
                [moreView setAccessibilityLabel:accessibilityLocalizedString(labelKey)];
            }
            return moreView;
        }
        if ([switchView alpha] > 0.0f && ![switchView isHidden] &&
            [switchView pointInside:[switchView convertPoint:point fromView:(UIView *)self] withEvent:event]) {
            if ([switchView accessibilityUserDefinedLabel] == nil) {
                [switchView setIsAccessibilityElement:YES];
                [switchView setAccessibilityTraits:UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey];
                [switchView setAccessibilityLabel:accessibilityLocalizedString(@"next.international.keyboard.key")];
            }
            return switchView;
        }
        if ([nonIntlMoreView alpha] > 0.0f && ![nonIntlMoreView isHidden] &&
            [nonIntlMoreView pointInside:[nonIntlMoreView convertPoint:point fromView:(UIView *)self] withEvent:event]) {
            if ([nonIntlMoreView accessibilityUserDefinedLabel] == nil) {
                [nonIntlMoreView setIsAccessibilityElement:YES];
                [nonIntlMoreView setAccessibilityTraits:UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey];
                [nonIntlMoreView setAccessibilityLabel:accessibilityLocalizedString(@"more.numbers.key")];
            }
            return nonIntlMoreView;
        }
    }
    id cache = [(id)self _accessibilityInternalData];
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithUnsignedInteger:(NSUInteger)index];
    id element = [cache objectForKey:number];
    if (element == nil) {
        element = [self _accessibilityCreateElementForKey:key];
        [cache setObject:element forKey:number];
        [element release];
    }
    [number release];
    return element;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    id cache = [(id)self _accessibilityInternalData];
    for (id number in cache) {
        if ([cache objectForKey:number] == element) {
            return (NSInteger)[number unsignedIntegerValue];
        }
    }
    return 0x7fffffff;
}

@end

/* ---- UIAccessibilityElementKBKey: one UIKBKey of a UIKeyboardLayoutStar key plane ---- */

@implementation UIAccessibilityElementKBKey

/* Keyboard key that plays a click; not enabled when disabled; a spacer when hidden; the shift key is
 * "selected" while shifted, unless it currently shows a "more" key plane type. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitKeyboardKey | UIAccessibilityTraitPlaysSound;
    if ([_key disabled]) {
        traits |= UIAccessibilityTraitNotEnabled;
    }
    if ([_key hidden]) {
        traits |= UIAccessibilityTraitSpacer;
    }
    if ([[[_key displayString] lowercaseString] isEqualToString:@"shift"] &&
        [[[self accessibilityContainer] safeValueForKey:@"displayTypeHintForShiftKey"] intValue] == 0 &&
        [[UIKeyboardImpl sharedInstance] isShifted]) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

- (BOOL)isAccessibilityElement {
    return [_key hidden] ? NO : YES;
}

- (void)dealloc {
    [_key release];
    [super dealloc];
}

- (id)initWithAccessibilityContainer:(id)container key:(id)key {
    self = [super initWithAccessibilityContainer:container];
    if (self != nil) {
        _key = [key retain];
    }
    return self;
}

/* Number pad keys ("2/ABC") hint their letters, spelled with dashes ("A-B-C"). */
- (NSString *)accessibilityHint {
    NSString *display = [_key displayString];
    if (![[_key name] hasPrefix:@"NumberPad"]) {
        return nil;
    }
    NSRange slash = [display rangeOfString:@"/"];
    if (slash.location == 0x7fffffff) {
        return nil;
    }
    NSString *letters = [display substringFromIndex:slash.location];
    id letterSet = [NSCharacterSet letterCharacterSet];
    NSMutableString *hint = [NSMutableString string];
    NSInteger length = (NSInteger)[letters length];
    for (NSInteger i = 0; i < length; i++) {
        unichar character = [letters characterAtIndex:(NSUInteger)i];
        if ([letterSet characterIsMember:character]) {
            [hint appendFormat:@"%C", character];
            if (i < length - 1) {
                [hint appendString:@"-"];
            }
        }
    }
    return hint;
}

/* What vot speaks for a key: localized names for delete, international, more (by the key plane it
 * leads to), shift (likewise), space and return; otherwise the key's string, upper case while
 * shifted, and only the digit of a number pad key. A key without a display string speaks its variant
 * display string. */
- (NSString *)accessibilityLabel {
    if (_key == nil) {
        return nil;
    }
    NSString *display = [_key displayString];
    if (display == nil) {
        return [_key variantDisplayString];
    }
    NSString *lower = [display lowercaseString];
    if ([lower isEqualToString:@"delete"]) {
        return accessibilityLocalizedString(@"delete.key");
    }
    if ([lower isEqualToString:@"international"]) {
        return accessibilityLocalizedString(@"next.international.keyboard.key");
    }
    if ([lower isEqualToString:@"more"]) {
        NSString *key = nil;
        switch ([[[self accessibilityContainer] safeValueForKey:@"displayTypeHintForMoreKey"] intValue]) {
        case 1: key = @"more.letters.key"; break;
        case 2: key = @"more.numbers.key"; break;
        case 3: key = @"more.symbols.key"; break;
        case 4: key = @"more.phone.key"; break;
        case 5: key = @"more.glyph.key"; break;
        }
        if (key != nil) {
            NSString *label = accessibilityLocalizedString(key);
            if (label != nil) {
                return label;
            }
        }
        return accessibilityLocalizedString(@"more.key");
    }
    if ([lower isEqualToString:@"shift"]) {
        NSString *key = nil;
        int hint = [[[self accessibilityContainer] safeValueForKey:@"displayTypeHintForShiftKey"] intValue];
        if (hint == 2) {
            key = @"more.numbers.key";
        } else if (hint == 3) {
            key = @"more.symbols.key";
        } else if (hint == 1) {
            key = @"more.letters.key";
        }
        if (key != nil) {
            NSString *label = accessibilityLocalizedString(key);
            if (label != nil) {
                return label;
            }
        }
        return accessibilityLocalizedString(@"shift.key");
    }
    if ([lower isEqualToString:@"space"]) {
        return accessibilityLocalizedString(@"spacebar.key");
    }
    if ([lower isEqualToString:@"return"]) {
        return accessibilityLocalizedString(@"keyboard.return.key.default");
    }
    (void)[[[self accessibilityContainer] safeValueForKey:@"shift"] boolValue]; /* read and unused on the 3GS */
    NSString *label = [[UIKeyboardImpl sharedInstance] isShifted] ? [display uppercaseString] : [display lowercaseString];
    if (![[_key name] hasPrefix:@"NumberPad"]) {
        return label;
    }
    NSRange slash = [label rangeOfString:@"/"];
    if (slash.location == 0x7fffffff) {
        return label;
    }
    return [label substringToIndex:slash.location];
}

/* The key's frame (layout coordinates, offset by the layout's own origin) converted to the window
 * (the key window when the keyboard lives in the text effects window), then to device coordinates. */
- (CGRect)accessibilityFrame {
    if (_key == nil) {
        return [super accessibilityFrame];
    }
    id layout = [self accessibilityContainer];
    CGRect keyFrame = [(id)_key frame];
    CGRect layoutFrame = [layout frame];
    id window = [layout window];
    if ([window isKindOfClass:[UITextEffectsWindow class]]) {
        window = [UIApp keyWindow];
    }
    keyFrame.origin.y = keyFrame.origin.y + layoutFrame.origin.y;
    keyFrame.origin.x = keyFrame.origin.x + layoutFrame.origin.x;
    CGRect frame = [layout convertRect:keyFrame toView:window];
    frame.origin = [window convertWindowToDevice:frame.origin];
    return frame;
}

@end

/* ---- UIKeyboardLayoutStar (the 3.x keyboard) ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardLayoutStarAccessibility, @"UIKeyboardLayoutStar")

@implementation UIKeyboardLayoutStarAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    id cache = [(id)self _accessibilityInternalData];
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithUnsignedInteger:(NSUInteger)index];
    id element = [cache objectForKey:number];
    if (element == nil) {
        element = [self _accessibilityCreateElementForKey:[[(id)self _accessibilityKeys] objectAtIndex:(NSUInteger)index]];
        [cache setObject:element forKey:number];
        [element release];
    }
    [number release];
    return element;
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[(id)self _accessibilityKeys] count];
}

/* The key under the point (UIKit's hit test without charging the key), or the layout itself. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (![(id)self pointInside:point withEvent:event]) {
        return nil;
    }
    id key = [(id)self keyHitTestWithoutCharging:point];
    if (key == nil) {
        return self;
    }
    NSUInteger index = [[(id)self _accessibilityKeys] indexOfObject:key];
    id cache = [(id)self _accessibilityInternalData];
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithUnsignedInteger:index];
    id element = [cache objectForKey:number];
    if (element == nil) {
        element = [self _accessibilityCreateElementForKey:key];
        [cache setObject:element forKey:number];
        [element release];
    }
    [number release];
    return element;
}

- (id)_accessibilityKeys {
    return [[self safeValueForKey:@"keyplane"] safeValueForKey:@"keysOrderedByPosition"];
}

/* +1: the caller stores it in the cache (or posts its label) and releases it. */
- (id)_accessibilityCreateElementForKey:(id)key {
    return [[UIAccessibilityElementKBKey allocWithZone:NULL] initWithAccessibilityContainer:self key:key];
}

/* While accessibility is on, a finger sliding across a key's accent popup (the variant keys)
 * announces each variant it lands on: KeyboardKeySelected (1012) with the variant key's label. */
- (void)touchDragged:(GSEventRef)event withPathInfo:(UIKAXGSPathInfo *)pathInfo {
    if (!_UIAccessibilityIsEnabled()) {
        [super touchDragged:event withPathInfo:pathInfo];
        return;
    }
    id activeKey = [self safeValueForKey:@"activeKey"];
    NSInteger previousHint = [[activeKey safeValueForKey:@"displayTypeHint"] integerValue];
    [super touchDragged:event withPathInfo:pathInfo];
    NSInteger hint = [[activeKey safeValueForKey:@"displayTypeHint"] integerValue];
    if (previousHint == hint) {
        return;
    }
    NSArray *variants = [activeKey safeValueForKey:@"variantKeys"];
    if (hint < 0 || (NSUInteger)hint >= [variants count]) {
        return;
    }
    id element = [self _accessibilityCreateElementForKey:[variants objectAtIndex:(NSUInteger)hint]];
    UIAccessibilityPostNotification(UIAccessibilityKeyboardKeySelectedNotification, [element accessibilityLabel]);
    [element release];
}

/* A new key plane: forget the cached key elements and post LayoutChanged (1001). Switching between
 * small and capital letters (shift) keeps the cache and posts nothing. */
- (void)setKeyplaneName:(id)name {
    id current = [self safeValueForKey:@"keyplaneName"];
    if ([name isEqualToString:current]) {
        [super setKeyplaneName:name];
        return;
    }
    if ([current isEqualToString:@"capital-letters"] && [name isEqualToString:@"small-letters"]) {
        [super setKeyplaneName:name];
        return;
    }
    if ([name isEqualToString:@"capital-letters"] && [current isEqualToString:@"small-letters"]) {
        [super setKeyplaneName:name];
        return;
    }
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super setKeyplaneName:name];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (id)_accessibilityInternalData {
    id data = UIAccessibilityObjectIvarForKey(self);
    if (data == nil) {
        data = [[NSMutableDictionary allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(data, self);
        [data release];
    }
    return data;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

- (BOOL)handleHandEvent:(GSEventRef)event {
    if (!_UIAccessibilityIsEnabled()) {
        return [super handleHandEvent:event];
    }
    return UIKAXHandleHandEvent(self, event);
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    id cache = [(id)self _accessibilityInternalData];
    for (id number in cache) {
        if ([cache objectForKey:number] == element) {
            return (NSInteger)[number unsignedIntegerValue];
        }
    }
    return 0x7fffffff;
}

@end

/* ---- UIKeyboardImpl: autocorrection, input mode and rotation announcements ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardImplAccessibility, @"UIKeyboardImpl")

@implementation UIKeyboardImplAccessibility (SafeCategory)

/* After a rotation the keyboard layout is rebuilt: drop its cached key elements, post ScreenChanged. */
- (void)updateLayoutForInterfaceOrientation:(int)orientation {
    [super updateLayoutForInterfaceOrientation:orientation];
    UIAccessibilitySetObjectIvarForKey(NULL, [self safeValueForKey:@"m_layout"]);
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

/* An accepted word that differs from what was typed is an autocorrection: AutoCorrectionMade (1010)
 * with the accepted word. */
- (void)acceptWord:(id)word firstDelete:(unsigned int)firstDelete addString:(id)string {
    [super acceptWord:word firstDelete:firstDelete addString:string];
    if (![[[UIKeyboardInputManager activeInstance] inputString] isEqualToString:[word word]]) {
        UIAccessibilityPostNotification(UIAccessibilityAutoCorrectionMadeNotification, [word safeValueForKey:@"word"]);
    }
}

/* A correction prompt different from the typed string: AutoCorrectionDisplayed (1013), no argument. */
- (void)updateAutocorrectPrompt:(id)prompt {
    [super updateAutocorrectPrompt:prompt];
    if (prompt != nil &&
        ![prompt isEqualToString:[[self safeValueForKey:@"m_inputManager"] safeValueForKey:@"inputString"]]) {
        UIAccessibilityPostNotification(UIAccessibilityAutoCorrectionDisplayedNotification, NULL);
    }
}

/* The globe key: KeyboardChanged (1014) with the input mode now chosen. */
- (void)setInputModeToNextInPreferredList {
    [super setInputModeToNextInPreferredList];
    UIAccessibilityPostNotification(UIAccessibilityKeyboardChangedNotification, [self safeValueForKey:@"inputModeLastChosen"]);
}

#if VOT2G_SECURE_CHARACTER
/* SecureCharacter (VOT2G_SECURE_CHARACTER=1; VOT2GSecureCharacter.h): two methods of the iPad's 3.2
 * bundle, which the 3GS's 3.1.3 one lacks. UIKit's keyboard calls them for every insertion and deletion
 * it makes (-addInputString:fromVariantKey:, -deleteFromInput); they ask the text view. When the text
 * view accepts and the keyboard's input traits are secure, vot is sent the secure text entry sound
 * announcement, so it plays the secure character sound instead of speaking. Unlike 3.2, they do not
 * post ValueChanged: VOT2G keeps 3.1.3's posts in the text views (UIKAXText.m), which the original
 * methods have just reached. */
- (BOOL)callShouldDelete {
    BOOL accepted = [super callShouldDelete];
    if (accepted && [[self textInputTraits] isSecureTextEntry]) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        (void *)CFSTR(VOT2G_AX_ANNOUNCEMENT_TYPE_SECURE_TEXT_ENTRY_SOUND));
    }
    return accepted;
}

- (BOOL)callShouldInsertText:(id)text {
    BOOL accepted = [super callShouldInsertText:text];
    if (accepted && [[self textInputTraits] isSecureTextEntry]) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        (void *)CFSTR(VOT2G_AX_ANNOUNCEMENT_TYPE_SECURE_TEXT_ENTRY_SOUND));
    }
    return accepted;
}
#endif

@end

/* ---- the inline candidate bar (Chinese / Japanese input) and its cells ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardCandidateInlineAccessibility, @"UIKeyboardCandidateInline")

@implementation UIKeyboardCandidateInlineAccessibility (SafeCategory)

- (void)_showBackground {
    [super _showBackground];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)setCandidates:(id)candidates type:(int)type inlineText:(id)text inlineRect:(CGRect)rect maxX:(float)maxX
               layout:(BOOL)layout {
    [super setCandidates:candidates type:type inlineText:text inlineRect:rect maxX:maxX layout:layout];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (id)initWithFrame:(CGRect)frame {
    id bar = [super initWithFrame:frame];
    id closeButton = [bar safeValueForKey:@"_closeButton"];
    [closeButton setAccessibilityLabel:accessibilityLocalizedString(@"close.button")];
    [closeButton setIsAccessibilityElement:YES];
    [closeButton setAccessibilityTraits:UIAccessibilityTraitButton];
    return bar;
}

@end

UIKAX_DEFINE_SAFE_CATEGORY(KBCandidateCellAccessibility, @"KBCandidateCell")

@implementation KBCandidateCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"_candidate"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

/* A cell scrolled partly off the left edge is clipped to x = 0. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    if (frame.origin.x < 0.0f) {
        frame.size.width = frame.size.width + frame.origin.x;
        frame.origin.x = 0.0f;
    }
    return frame;
}

@end

UIKAX_DEFINE_SAFE_CATEGORY(InlineCandidateCellAccessibility, @"InlineCandidateCell")

@implementation InlineCandidateCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"_candidate"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitButton;
}

@end

UIKAX_DEFINE_SAFE_CATEGORY(UIInlineCandidateTextViewAccessibility, @"UIInlineCandidateTextView")

@implementation UIInlineCandidateTextViewAccessibility (SafeCategory)

/* A new inline candidate view: AutoCorrectionDisplayed (1013), no argument. */
- (id)initWithFrame:(CGRect)frame candidates:(id)candidates type:(int)type maxScreenWidth:(float)width {
    id view = [super initWithFrame:frame candidates:candidates type:type maxScreenWidth:width];
    UIAccessibilityPostNotification(UIAccessibilityAutoCorrectionDisplayedNotification, NULL);
    return view;
}

@end

/* ---- the autocorrection prompt (the suggested word under the text) ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIAutocorrectInlinePromptAccessibility, @"UIAutocorrectInlinePrompt")

@implementation UIAutocorrectInlinePromptAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"m_correction"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitButton;
}

@end

/* ---- the emoji keyboard ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardEmojiCategoriesControlAccessibility, @"UIKeyboardEmojiCategoriesControl")

@implementation UIKeyboardEmojiCategoriesControlAccessibility (SafeCategory)

/* The selected category segment is "selected"; all are clicking keyboard keys. */
- (void)setSelectedIndex:(int)index {
    [super setSelectedIndex:index];
    int i = 0;
    for (id segment in [self safeValueForKey:@"_segmentViews"]) {
        UIAccessibilityTraits traits = (i == index)
            ? (UIAccessibilityTraitSelected | UIAccessibilityTraitKeyboardKey | UIAccessibilityTraitPlaysSound)
            : (UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey);
        [segment setAccessibilityTraits:traits];
        i++;
    }
}

@end

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardLayoutEmojiAccessibility, @"UIKeyboardLayoutEmoji")

@implementation UIKeyboardLayoutEmojiAccessibility (SafeCategory)

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[(id)self _accessibilityChildren] objectAtIndex:(NSUInteger)index];
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[(id)self _accessibilityChildren] indexOfObject:element];
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[(id)self _accessibilityChildren] count];
}

/* The emoji of the current page, the delete key, the category segments, the globe key; built once
 * and cached until the page or category changes (UIKeyboardEmojiScrollView clears it). */
- (id)_accessibilityChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children != nil) {
        return children;
    }
    children = [[NSMutableArray allocWithZone:NULL] init];
    UIAccessibilitySetObjectIvarForKey(children, self);
    [children release];
    id emojiView = [self safeValueForKey:@"_emojiView"];
    NSArray *pages = [emojiView safeValueForKey:@"_pages"];
    NSUInteger page = (NSUInteger)[[emojiView safeValueForKey:@"_currentPage"] integerValue];
    if (page < [pages count]) {
        for (id emoji in [[pages objectAtIndex:page] safeValueForKey:@"_emojiViews"]) {
            [children addObject:emoji];
        }
    }
    [children addObject:[self safeValueForKey:@"_deleteButton"]];
    for (id segment in [[self safeValueForKey:@"_categoriesView"] safeValueForKey:@"_segmentViews"]) {
        [segment setIsAccessibilityElement:YES];
        if (([segment accessibilityTraits] & UIAccessibilityTraitSelected) == 0) {
            [segment setAccessibilityTraits:UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey];
        }
        [children addObject:segment];
    }
    [children addObject:[self safeValueForKey:@"_globeButton"]];
    return children;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

- (id)initWithFrame:(CGRect)frame {
    id layout = [super initWithFrame:frame];
    id deleteButton = [layout safeValueForKey:@"_deleteButton"];
    [deleteButton setIsAccessibilityElement:YES];
    [deleteButton setAccessibilityLabel:accessibilityLocalizedString(@"delete.key")];
    [deleteButton setAccessibilityTraits:UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey];
    id globeButton = [layout safeValueForKey:@"_globeButton"];
    [globeButton setIsAccessibilityElement:YES];
    [globeButton setAccessibilityLabel:accessibilityLocalizedString(@"next.international.keyboard.key")];
    [globeButton setAccessibilityTraits:UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey];
    return layout;
}

@end

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardEmojiAccessibility, @"UIKeyboardEmoji")

@implementation UIKeyboardEmojiAccessibility (SafeCategory)

/* The emoji character itself (vot speaks its name). */
- (NSString *)accessibilityLabel {
    return [NSString stringWithFormat:@"%C", [[self safeValueForKey:@"unicodeCharacter"] intValue]];
}

@end

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardEmojiViewAccessibility, @"UIKeyboardEmojiView")

@implementation UIKeyboardEmojiViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitPlaysSound | UIAccessibilityTraitKeyboardKey;
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_emoji"] accessibilityLabel];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardEmojiImagesAccessibility, @"UIKeyboardEmojiImages")

@implementation UIKeyboardEmojiImagesAccessibility (SafeCategory)

/* Category images get the category's name as their label. */
+ (id)imageNamed:(NSString *)name {
    id image = [super imageNamed:name];
    NSString *key;
    if ([name rangeOfString:@"emoji-category-recents"].location != 0x7fffffff) {
        key = @"emoji.category.recents";
    } else if ([name rangeOfString:@"emoji-category-people"].location != 0x7fffffff) {
        key = @"emoji.category.people";
    } else if ([name rangeOfString:@"emoji-category-nature"].location != 0x7fffffff) {
        key = @"emoji.category.nature";
    } else if ([name rangeOfString:@"emoji-category-object"].location != 0x7fffffff) {
        key = @"emoji.category.object";
    } else if ([name rangeOfString:@"emoji-category-places"].location != 0x7fffffff) {
        key = @"emoji.category.places";
    } else if ([name rangeOfString:@"emoji-category-symbols"].location != 0x7fffffff) {
        key = @"emoji.category.symbols";
    } else {
        return image;
    }
    [image setAccessibilityLabel:accessibilityLocalizedString(key)];
    return image;
}

@end

UIKAX_DEFINE_SAFE_CATEGORY(UIKeyboardEmojiScrollViewAccessibility, @"UIKeyboardEmojiScrollView")

@implementation UIKeyboardEmojiScrollViewAccessibility (SafeCategory)

/* Page or category changes drop the emoji layout's cached children and post LayoutChanged (1001)
 * half a second later. */
- (void)scrollViewDidEndScrollingAnimation:(id)scrollView {
    [super scrollViewDidEndScrollingAnimation:scrollView];
    UIAccessibilitySetObjectIvarForKey(NULL, [self safeValueForKey:@"superview"]);
    [(id)self performSelector:@selector(_accessibilityDelayedPost) withObject:nil afterDelay:0.5];
}

- (void)pageChanged {
    [super pageChanged];
    UIAccessibilitySetObjectIvarForKey(NULL, [self safeValueForKey:@"superview"]);
    [(id)self performSelector:@selector(_accessibilityDelayedPost) withObject:nil afterDelay:0.5];
}

- (void)setCategory:(id)category {
    [super setCategory:category];
    UIAccessibilitySetObjectIvarForKey(NULL, [self safeValueForKey:@"superview"]);
    [(id)self performSelector:@selector(_accessibilityDelayedPost) withObject:nil afterDelay:0.5];
}

- (void)_accessibilityDelayedPost {
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

UIKAX_DEFINE_SAFE_CATEGORY(EmojiScrollViewAccessibility, @"EmojiScrollView")

@implementation EmojiScrollViewAccessibility (SafeCategory)

- (void)accessibilityScrollLeftPage {
    [(id)self _accessibilityMovePage:NO];
}

- (void)accessibilityScrollRightPage {
    [(id)self _accessibilityMovePage:YES];
}

/* Three-finger flicks turn emoji pages through the page control, then announce
 * "page n of m" (scroll.page.summary) with ElementScrolledByPage (1009). */
- (void)_accessibilityMovePage:(BOOL)forward {
    id emojiView = [self safeValueForKey:@"superview"];
    id pageControl = [emojiView safeValueForKey:@"_pageControl"];
    NSInteger page = [pageControl currentPage];
    page = forward ? page + 1 : page - 1;
    NSInteger count = (NSInteger)[[emojiView safeValueForKey:@"_pages"] count];
    if (page < 0) {
        page = 0;
    } else if (page >= count) {
        page = page - 1;
    }
    [pageControl setCurrentPage:page];
    [emojiView safeValueForKey:@"pageChanged"];
    NSString *summary = [NSString stringWithFormat:accessibilityLocalizedString(@"scroll.page.summary"), page + 1, count];
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, summary);
}

- (BOOL)_accessibilityIsScrollAncestor {
    return YES;
}

- (BOOL)_accessibilityShouldAnimateScroll {
    return NO;
}

@end
