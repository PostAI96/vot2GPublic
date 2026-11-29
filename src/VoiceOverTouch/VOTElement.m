/* VOT2G: SCRCUIElement and VOTElement, complete (Milestone 4 subset + Milestone 5 rest).
 *
 * SCRCUIElement wraps an AXUIElement (AXRuntime) and caches attribute values; VOTElement is
 * VoiceOver's view of an element (label, value, traits, frame, children, actions). Both follow the
 * 3GS vot code (SCRCUIElement 0x5be4-0x7610, VOTElement 0x7610-0x96d0), method by method. The
 * attribute and action numbers below are the 3GS ones (the server side is UIAccessibility's
 * UIAInternal.h: kUIAAttr*, kUIAAction*). Deviations from the 3GS are marked VOT2G:. */
#include "VOTInternal.h"

/* AX attribute ids vot reads or writes (system-wide / application / element). */
enum {
    kVOTAttributeApplicationOrientation = 1001,   /* 0x3e9 */
    kVOTAttributeSystemSleeping         = 1002,   /* 0x3ea */
    kVOTAttributeVoiceControlRunning    = 1003,   /* 0x3eb */
    kVOTAttributeCallState              = 1004,   /* 0x3ec */
    kVOTAttributeSystemLocked           = 1005,   /* 0x3ed */
    kVOTAttributeLabel                  = 2001,   /* 0x7d1 */
    kVOTAttributeHint                   = 2002,   /* 0x7d2 */
    kVOTAttributeFrame                  = 2003,   /* 0x7d3 */
    kVOTAttributeTraits                 = 2004,   /* 0x7d4 */
    kVOTAttributeSelectedTextRange      = 2005,   /* 0x7d5 */
    kVOTAttributeValue                  = 2006,   /* 0x7d6 */
    kVOTAttributeCenterPoint            = 2007,   /* 0x7d7 */
    kVOTAttributeLanguage               = 2008,   /* 0x7d8 */
    kVOTAttributeScrollStatus           = 2009,   /* 0x7d9 */
    kVOTAttributeTextOperations         = 2010,   /* 0x7da */
    kVOTParameterNextElements           = 2501,   /* 0x9c5 */
    kVOTParameterPreviousElements       = 2502,   /* 0x9c6 */
    kVOTAttributeFirstElementInApp      = 3000,   /* 0xbb8 */
    kVOTAttributeSummaryElement         = 3001,   /* 0xbb9 */
    kVOTAttributeFirstResponder         = 3002,   /* 0xbba */
    kVOTAttributeBundleIdentifier       = 3003,   /* 0xbbb */
    kVOTAttributeTypingCandidates       = 3004,   /* 0xbbc */
    kVOTAttributeGesturePracticeRegion  = 9000,   /* 0x2328 */
};

/* AX action ids (the 3GS vot sends these numbers; UIAccessibility's kUIAAction* handles them). */
enum {
    kVOTActionServerZoomOut    = 2001,   /* 0x7d1: sent by -zoomInAtLocation: (UIAccessibility's kUIAActionZoomOut) */
    kVOTActionServerZoomIn     = 2002,   /* 0x7d2: sent by -zoomOutAtLocation: (kUIAActionZoomIn) */
    kVOTActionScrollToVisible  = 2003,   /* 0x7d3 */
    kVOTActionIncrement        = 2004,   /* 0x7d4 */
    kVOTActionDecrement        = 2005,   /* 0x7d5 */
    kVOTActionScrollDownPage   = 2006,   /* 0x7d6 */
    kVOTActionScrollUpPage     = 2007,   /* 0x7d7 */
    kVOTActionScrollLeftPage   = 2008,   /* 0x7d8 */
    kVOTActionScrollRightPage  = 2009,   /* 0x7d9 */
    kVOTActionActivate         = 2010,   /* 0x7da */
    kVOTActionStartStopToggle  = 2011,   /* 0x7db */
    kVOTActionTextOperation    = 2012,   /* 0x7dc */
    kVOTActionSetGesture       = 9000,   /* 0x2328 */
};

/* VOTOutputAction variant 0x18: the text comes from web content. */
enum { kVOTElementVariantWebContent = 0x18 };

/* Declarations vot's other headers do not carry. */
@interface NSObject (VOTElementPrivate)
+ (BOOL)isSubclassOfClass:(Class)aClass;
@end
@interface NSValue (VOTElementPrivate)
- (const char *)objCType;
@end
@interface NSNumber (VOTElementPrivate)
- (id)initWithFloat:(float)value;
- (id)initWithLong:(long)value;
- (long long)longLongValue;
@end
@interface NSCharacterSet (VOTElementPrivate)
+ (id)whitespaceCharacterSet;
@end
@interface NSString (VOTElementPrivate)
- (NSString *)stringByTrimmingCharactersInSet:(NSCharacterSet *)set;
@end
@interface NSMutableArray (VOTElementPrivate)
+ (id)arrayWithCapacity:(NSUInteger)capacity;
@end

#define kVOTAXErrorInvalidUIElement (-25202)

static AXUIElementRef sSystemWideAXElement = NULL;
static VOTElement *sSystemWideElement = nil;

@implementation SCRCUIElement

+ (void)initialize {
    if ([SCRCUIElement class] == self && sSystemWideAXElement == NULL) {
        sSystemWideAXElement = AXUIElementCreateSystemWide();
    }
}

+ (AXUIElementRef)systemWideAXUIElement {
    return sSystemWideAXElement;
}

+ (SCRCUIElement *)uiElementWithAXElement:(AXUIElementRef)element {
    return [[[self allocWithZone:NULL] initWithAXElement:element] autorelease];
}

+ (SCRCUIElement *)uiSystemWideApplication {
    return [[[self allocWithZone:NULL] initWithAXElement:[self systemWideAXUIElement]] autorelease];
}

- (id)initWithAXElement:(AXUIElementRef)element {
    self = [super init];
    if (element == NULL) {
        [self release];
        return nil;
    }
    if (self != nil) {
        _axElement = (AXUIElementRef)CFRetain(element);
        if (_axElement == NULL) {
            [self release];
            return nil;
        }
        _isValid = YES;
        [self enableCache];
    }
    return self;
}

- (void)dealloc {
    if (_axElement != NULL) {
        CFRelease(_axElement);
    }
    if (_cachedAttributes != NULL) {
        CFRelease(_cachedAttributes);
    }
    [super dealloc];
}

- (void)_invalidate {
    _isValid = NO;
}

- (void)enableCache {
    _cachedRefCount++;
    [self _createCache];
}

- (void)disableCache {
    if (--_cachedRefCount == 0 && _cachedAttributes != NULL) {
        CFRelease(_cachedAttributes);
        _cachedAttributes = NULL;
    }
}

/* Creates the attribute cache and prefetches the common attributes with ONE multiple-value request:
 * frame (2003), traits (2004), label (2001), center point (2007), language (2008), in that order
 * (3GS 0x6030). The five NSNumbers are built once and kept (the 3GS keeps them in vot's __DATA).
 * VOT2G: the 3GS indexes the answer by the attribute list without checking its length; an answer
 * shorter than the request (an element-valued entry the wrapper dropped) would raise
 * NSRangeException, so the loop is bounded by both counts. */
- (void)_createCache {
    static NSNumber *sFrame, *sLabel, *sTraits, *sCenter, *sLanguage;
    if (_cachedAttributes == NULL) {
        if (sFrame == nil) {
            sFrame = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTAttributeFrame];
            sLabel = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTAttributeLabel];
            sTraits = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTAttributeTraits];
            sCenter = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTAttributeCenterPoint];
            sLanguage = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTAttributeLanguage];
        }
        _cachedAttributes = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, &kCFTypeDictionaryValueCallBacks);
        NSArray *attributes = [[NSArray allocWithZone:NULL] initWithObjects:sFrame, sTraits, sLabel, sCenter, sLanguage, nil];
        NSArray *values = [self valueArrayWithAXAttributes:(CFArrayRef)attributes];
        if ([values count] != 0 && values != nil) {
            NSUInteger count = [attributes count];
            NSUInteger have = [values count];
            for (NSUInteger i = 0; i < count && i < have; i++) {
                id value = [values objectAtIndex:i];
                if (value != nil && AXValueGetType((AXValueRef)value) != kAXValueAXErrorType) {
                    CFDictionarySetValue(_cachedAttributes,
                                         (const void *)(intptr_t)[[attributes objectAtIndex:i] unsignedIntValue],
                                         value);
                }
            }
        }
        [attributes release];
    }
}

- (void *)_cachedValueForAttribute:(int)attribute {
    const void *value = NULL;
    if (_cachedRefCount != 0 &&
        !CFDictionaryGetValueIfPresent(_cachedAttributes, (const void *)(intptr_t)attribute, &value)) {
        value = NULL;
    }
    return (void *)value;
}

- (void)updateCache:(int)attribute {
    if (!_isValid || _axElement == NULL) {
        return;
    }
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, &value) == kAXErrorSuccess && value != NULL) {
        if (_cachedAttributes != NULL) {
            CFDictionarySetValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
        }
        CFRelease(value);
    }
}

- (id)objectWithAXAttribute:(int)attribute {
    CFTypeRef value = NULL;
    if (!_isValid || _axElement == NULL) {
        return nil;
    }
    AXError error = AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, &value);
    if (error == kAXErrorSuccess) {
        [(id)value autorelease];
        if (_cachedAttributes != NULL) {
            CFDictionarySetValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
        }
    } else if (error == kVOTAXErrorInvalidUIElement) {
        [self _invalidate];
    }
    if (value != NULL && CFGetTypeID(value) == CFNullGetTypeID()) {
        value = NULL;
    }
    return (id)value;
}

- (NSNumber *)numberWithAXAttribute:(int)attribute {
    CFTypeRef value = [self _cachedValueForAttribute:attribute];
    if (value == NULL) {
        if (!_isValid || _axElement == NULL) {
            return nil;
        }
        AXError error = AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, &value);
        if (error == kAXErrorSuccess) {
            if (CFGetTypeID(value) != CFNumberGetTypeID()) {
                CFRelease(value);
                return nil;
            }
            if (_cachedAttributes != NULL) {
                CFDictionarySetValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
            }
            [(id)value autorelease];
        } else if (error == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
        if (value == NULL) {
            return nil;
        }
    }
    if (CFGetTypeID(value) == CFNullGetTypeID()) {
        return nil;
    }
    return (NSNumber *)value;
}

/* A cached value, else a fresh CFBoolean or CFNumber (cached); anything else reads as NO. */
- (BOOL)boolWithAXAttribute:(int)attribute {
    CFTypeRef value = [self _cachedValueForAttribute:attribute];
    if (value != NULL) {
        if (CFGetTypeID(value) == CFNullGetTypeID()) {
            return NO;
        }
        return CFBooleanGetValue((CFBooleanRef)value) ? YES : NO;
    }
    BOOL result = NO;   /* VOT2G: the 3GS leaves this unset for other value types */
    if (!_isValid || _axElement == NULL) {
        return NO;
    }
    AXError error = AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, &value);
    if (error == kAXErrorSuccess) {
        if (CFGetTypeID(value) == CFBooleanGetTypeID()) {
            if (_cachedAttributes != NULL) {
                CFDictionaryAddValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
            }
            result = CFBooleanGetValue((CFBooleanRef)value) ? YES : NO;
        } else if (CFGetTypeID(value) == CFNumberGetTypeID()) {
            if (_cachedAttributes != NULL) {
                CFDictionaryAddValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
            }
            result = [(NSNumber *)value boolValue];
        }
        CFRelease(value);
    } else if (error == kVOTAXErrorInvalidUIElement) {
        [self _invalidate];
    }
    return result;
}

/* ---- Milestone 5: the rest of SCRCUIElement ---- */

/* +uiElementAtCoordinate: / +uiApplicationAtCoordinate: ask the system-wide server (SpringBoard) for
 * the element, or the application, under a screen point (3GS 0x7560, 0x75b8). */
+ (id)uiElementAtCoordinate:(CGPoint)point {
    if (sSystemWideAXElement != NULL) {
        AXUIElementRef found = NULL;
        AXError error = AXUIElementCopyElementAtPosition(sSystemWideAXElement, point.x, point.y, &found);
        if (error == kAXErrorSuccess && found != NULL) {
            id element = [SCRCUIElement uiElementWithAXElement:found];
            CFRelease(found);
            return element;
        }
    }
    return nil;
}

+ (id)uiApplicationAtCoordinate:(CGPoint)point {
    id element = nil;
    if (sSystemWideAXElement != NULL) {
        AXUIElementRef found = NULL;
        AXError error = AXUIElementCopyApplicationAtPosition(sSystemWideAXElement, point.x, point.y, &found);
        if (error == kAXErrorSuccess) {
            element = [SCRCUIElement uiElementWithAXElement:found];
        }
        if (found != NULL) {
            CFRelease(found);
        }
    }
    return element;
}

- (AXUIElementRef)_axElementForIsEqual {
    return _axElement;
}

/* The element only while it is still valid. */
- (AXUIElementRef)axElement {
    return _isValid ? _axElement : NULL;
}

- (void)setAXElement:(AXUIElementRef)element {
    if (_axElement != element) {
        if (_axElement != NULL) {
            CFRelease(_axElement);
        }
        if (element != NULL) {
            CFRetain(element);
        }
        _axElement = element;
    }
}

- (unsigned int)hash {
    if (_axElement == NULL) {
        return [super hash];
    }
    return (unsigned int)CFHash(_axElement);
}

/* Equal when the AXUIElements are the same (pointer or CFEqual); else NSObject's identity test. */
- (BOOL)isEqual:(id)object {
    if (self == object) {
        return YES;
    }
    if (object == nil) {
        return NO;
    }
    if ([object isKindOfClass:[self class]]) {
        AXUIElementRef other = ((SCRCUIElement *)object)->_axElement;
        if (_axElement == other || (other != NULL && _axElement != NULL && CFEqual(_axElement, other))) {
            return YES;
        }
    }
    return [super isEqual:object];
}

/* Statically cached values: an AXValue error becomes kCFNull, an AXUIElement a SCRCUIElement. */
- (void *)modifyStaticCacheValue:(void *)value {
    if (value == NULL || AXValueGetType((AXValueRef)value) == kAXValueAXErrorType) {
        return (void *)kCFNull;
    }
    if (CFGetTypeID(value) == AXUIElementGetTypeID()) {
        return [SCRCUIElement uiElementWithAXElement:(AXUIElementRef)value];
    }
    return value;
}

/* Still answering? An AXUIElementGetPid that fails with kAXErrorInvalidUIElement invalidates it. */
- (BOOL)isValid {
    if (!_isValid) {
        return NO;
    }
    pid_t pid;
    if (_axElement == NULL || AXUIElementGetPid(_axElement, &pid) == kVOTAXErrorInvalidUIElement) {
        [self _invalidate];
        return NO;
    }
    return YES;
}

/* Valid for `application` when both live in the same process and the element at this element's
 * centre point is this element (3GS 0x62bc). */
- (BOOL)isValidForApplication:(id)application {
    pid_t myPid = 0;
    if (application == nil) {   /* VOT2G: the 3GS reads the ivar of nil */
        return NO;
    }
    if (_axElement == NULL || AXUIElementGetPid(_axElement, &myPid) == kVOTAXErrorInvalidUIElement) {
        return NO;
    }
    pid_t otherPid = 0;
    AXUIElementRef otherElement = ((SCRCUIElement *)application)->_axElement;
    if (otherElement == NULL || AXUIElementGetPid(otherElement, &otherPid) == kVOTAXErrorInvalidUIElement ||
        myPid != otherPid) {
        return NO;
    }
    CGRect frame = [self rectWithAXAttribute:kVOTAttributeFrame];
    CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    id hit = [SCRCUIElement uiElementAtCoordinate:center];
    return [hit isEqual:self];
}

- (id)arrayWithAXAttribute:(int)attribute {
    CFTypeRef value = [self _cachedValueForAttribute:attribute];
    if (value == NULL) {
        if (!_isValid || _axElement == NULL) {
            return nil;
        }
        AXError error = AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, &value);
        if (error == kAXErrorSuccess) {
            if (CFGetTypeID(value) != CFArrayGetTypeID()) {
                CFRelease(value);
                return nil;
            }
            if (_cachedAttributes != NULL) {
                CFDictionarySetValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
            }
            [(id)value autorelease];
        } else if (error == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
        if (value == NULL) {
            return nil;
        }
    }
    if (CFGetTypeID(value) == CFNullGetTypeID()) {
        return nil;
    }
    return (id)value;
}

/* A string or an AXAttributedString (AXRuntime's attributed text) comes back; anything else is nil. */
- (id)stringWithAXAttribute:(int)attribute {
    CFTypeRef value = [self _cachedValueForAttribute:attribute];
    if (value != NULL) {
        if (CFGetTypeID(value) != CFStringGetTypeID() && !AXIsAXAttributedString(value)) {
            return nil;
        }
    } else {
        if (!_isValid || _axElement == NULL) {
            return nil;
        }
        AXError error = AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, &value);
        if (error == kAXErrorSuccess) {
            if (CFGetTypeID(value) != CFStringGetTypeID() && !AXIsAXAttributedString(value)) {
                CFRelease(value);
                return nil;
            }
            if (_cachedAttributes != NULL) {
                CFDictionarySetValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
            }
            [(id)value autorelease];
        } else if (error == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
        if (value == NULL) {
            return nil;
        }
    }
    if (CFGetTypeID(value) == CFNullGetTypeID()) {
        return nil;
    }
    return (id)value;
}

/* VOT2G: the 3GS leaves the result variable unset when the value is missing, has the wrong AXValue
 * type or is kCFNull, and returns whatever was on the stack; the results below start from zero. */
- (NSRange)rangeWithAXAttribute:(int)attribute {
    NSRange range = NSMakeRange(0, 0);
    CFTypeRef value = [self _cachedValueForAttribute:attribute];
    if (value == NULL) {
        if (_isValid && _axElement != NULL) {
            AXError error = AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, &value);
            if (error == kAXErrorSuccess) {
                if (AXValueGetType((AXValueRef)value) == kAXValueCFRangeType) {
                    if (_cachedAttributes != NULL) {
                        CFDictionarySetValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
                    }
                    AXValueGetValue((AXValueRef)value, kAXValueCFRangeType, &range);
                }
                CFRelease(value);
            } else if (error == kVOTAXErrorInvalidUIElement) {
                [self _invalidate];
            }
        }
    } else if (CFGetTypeID(value) != CFNullGetTypeID()) {
        AXValueGetValue((AXValueRef)value, kAXValueCFRangeType, &range);
    }
    return range;
}

- (CGRect)rectWithAXAttribute:(int)attribute {
    CGRect rect = CGRectMake(0, 0, 0, 0);
    CFTypeRef value = [self _cachedValueForAttribute:attribute];
    if (value == NULL) {
        if (_isValid && _axElement != NULL) {
            AXError error = AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, &value);
            if (error == kAXErrorSuccess) {
                if (AXValueGetType((AXValueRef)value) == kAXValueCGRectType) {
                    if (_cachedAttributes != NULL) {
                        CFDictionarySetValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
                    }
                    AXValueGetValue((AXValueRef)value, kAXValueCGRectType, &rect);
                }
                CFRelease(value);
            } else if (error == kVOTAXErrorInvalidUIElement) {
                [self _invalidate];
            }
        }
    } else if (CFGetTypeID(value) != CFNullGetTypeID()) {
        AXValueGetValue((AXValueRef)value, kAXValueCGRectType, &rect);
    }
    return rect;
}

- (CGPoint)pointWithAXAttribute:(int)attribute {
    CGPoint point = CGPointMake(0, 0);
    CFTypeRef value = [self _cachedValueForAttribute:attribute];
    if (value == NULL) {
        if (_isValid && _axElement != NULL) {
            AXError error = AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, &value);
            if (error == kAXErrorSuccess) {
                if (AXValueGetType((AXValueRef)value) == kAXValueCGPointType) {
                    if (_cachedAttributes != NULL) {
                        CFDictionarySetValue(_cachedAttributes, (const void *)(intptr_t)attribute, value);
                    }
                    AXValueGetValue((AXValueRef)value, kAXValueCGPointType, &point);
                }
                CFRelease(value);
            } else if (error == kVOTAXErrorInvalidUIElement) {
                [self _invalidate];
            }
        }
    } else if (CFGetTypeID(value) != CFNullGetTypeID()) {
        AXValueGetValue((AXValueRef)value, kAXValueCGPointType, &point);
    }
    return point;
}

/* A parameterized attribute (e.g. 2500 label for range); autoreleased, never cached. */
- (id)objectWithAXAttribute:(int)attribute parameter:(void *)parameter {
    CFTypeRef result = NULL;
    if (_isValid && _axElement != NULL) {
        AXError error = AXUIElementCopyParameterizedAttributeValue(_axElement, (uint32_t)attribute,
                                                                   (CFTypeRef)parameter, &result);
        if (error == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
    }
    return [(id)result autorelease];
}

/* Parameterized attributes 2501 (next) and 2502 (previous) take an NSNumber count and answer an
 * array of AXUIElements; each becomes a SCRCUIElement (3GS 0x6b24). */
- (id)_elementsWithParameter:(int)parameter andCount:(unsigned long)count {
    if (_isValid && _axElement != NULL) {
        CFArrayRef result = NULL;
        NSNumber *number = [NSNumber numberWithUnsignedInt:(unsigned int)count];
        AXError error = AXUIElementCopyParameterizedAttributeValue(_axElement, (uint32_t)parameter,
                                                                   (CFTypeRef)number, (CFTypeRef *)&result);
        if (error == kAXErrorSuccess) {
            if (result != NULL) {
                NSMutableArray *elements = [NSMutableArray arrayWithCapacity:count];
                CFIndex n = CFArrayGetCount(result);
                for (CFIndex i = 0; i < n; i++) {
                    [elements addObject:[SCRCUIElement uiElementWithAXElement:
                                         (AXUIElementRef)CFArrayGetValueAtIndex(result, i)]];
                }
                CFRelease(result);
                return elements;
            }
        } else if (error == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
            return nil;
        }
    }
    return nil;
}

- (id)previousElementsWithCount:(unsigned long)count {
    return [self _elementsWithParameter:kVOTParameterPreviousElements andCount:count];
}

- (id)nextElementsWithCount:(unsigned long)count {
    return [self _elementsWithParameter:kVOTParameterNextElements andCount:count];
}

/* An attribute whose value is an array of AXUIElements, as a mutable array of SCRCUIElements. */
- (id)uiElementsWithAttribute:(int)attribute {
    if (_isValid && _axElement != NULL) {
        id value = nil;
        AXError error = AXUIElementCopyAttributeValue(_axElement, (uint32_t)attribute, (CFTypeRef *)&value);
        if (error == kAXErrorSuccess) {
            if (value != nil) {
                if ([value isKindOfClass:[NSArray class]]) {
                    NSMutableArray *elements = [NSMutableArray array];
                    CFIndex n = CFArrayGetCount((CFArrayRef)value);
                    for (CFIndex i = 0; i < n; i++) {
                        [elements addObject:[SCRCUIElement uiElementWithAXElement:
                                             (AXUIElementRef)CFArrayGetValueAtIndex((CFArrayRef)value, i)]];
                    }
                    CFRelease((CFTypeRef)value);
                    return elements;
                }
                CFRelease((CFTypeRef)value);   /* VOT2G: the 3GS leaks a non-array value here */
            }
        } else if (error == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
            return nil;
        }
    }
    return nil;
}

/* One AXUIElementCopyMultipleAttributeValues (options 0) for the attribute ids in `attributes`;
 * AXUIElement values become SCRCUIElements, the rest stay as they came (3GS 0x6d44). */
- (id)valueArrayWithAXAttributes:(CFArrayRef)attributes {
    CFMutableArrayRef result = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    if (_isValid && _axElement != NULL) {
        CFArrayRef values = NULL;
        AXError error = AXUIElementCopyMultipleAttributeValues(_axElement, attributes, 0, &values);
        if (error == kAXErrorSuccess && values != NULL) {
            CFIndex n = CFArrayGetCount(values);
            for (CFIndex i = 0; i != n; i++) {
                const void *item = CFArrayGetValueAtIndex(values, i);
                if (item != NULL) {
                    if (CFGetTypeID(item) == AXUIElementGetTypeID()) {
                        item = [SCRCUIElement uiElementWithAXElement:(AXUIElementRef)item];
                    }
                    if (item != NULL) {
                        CFArrayAppendValue(result, item);
                    }
                }
            }
        } else if (error == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
        if (values != NULL) {
            CFRelease(values);
        }
    }
    return [(id)result autorelease];
}

/* An NSValue holding a CGRect, CGPoint, CGSize or NSRange becomes the AXValue of that type; any
 * other NSValue (an NSNumber is one) is sent as nil, exactly as the 3GS does. */
- (BOOL)performAXAction:(int)action withValue:(id)value {
    if (!_isValid || _axElement == NULL) {
        return NO;
    }
    if ([value isKindOfClass:[NSValue class]]) {
        const char *type = [value objCType];
        id converted = nil;
        if (strcmp(type, "{CGRect={CGPoint=ff}{CGSize=ff}}") == 0) {
            CGRect rect = [value rectValue];
            converted = (id)AXValueCreate(kAXValueCGRectType, &rect);
        } else if (strcmp(type, "{CGPoint=ff}") == 0) {
            CGPoint point = [value pointValue];
            converted = (id)AXValueCreate(kAXValueCGPointType, &point);
        } else if (strcmp(type, "{CGSize=ff}") == 0) {
            CGSize size = [value sizeValue];
            converted = (id)AXValueCreate(kAXValueCGSizeType, &size);
        } else if (strcmp(type, "{_NSRange=II}") == 0) {
            NSRange range = [value rangeValue];
            converted = (id)AXValueCreate(kAXValueCFRangeType, &range);
        }
        value = [converted autorelease];
    }
    AXError error = AXUIElementPerformActionWithValue(_axElement, (uint32_t)action, (CFTypeRef)value);
    if (error != kAXErrorSuccess) {
        if (error == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
        return NO;
    }
    return YES;
}

- (BOOL)performAXAction:(int)action {
    if (_isValid && _axElement != NULL) {
        AXError error = AXUIElementPerformAction(_axElement, (uint32_t)action);
        if (error == kAXErrorSuccess) {
            return YES;
        }
        if (error == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
    }
    return NO;
}

/* ---- the setAXAttribute:with... family: AXUIElementSetAttributeValue, invalidating on -25202 ---- */

- (void)setAXAttribute:(int)attribute withObject:(id)object {
    if (_isValid && _axElement != NULL &&
        AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, (CFTypeRef)object) == kVOTAXErrorInvalidUIElement) {
        [self _invalidate];
    }
}

- (void)setAXAttribute:(int)attribute withArray:(id)array {
    if (_isValid && _axElement != NULL &&
        AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, (CFTypeRef)array) == kVOTAXErrorInvalidUIElement) {
        [self _invalidate];
    }
}

/* An array of SCRCUIElements is sent as an array of their AXUIElements; anything else raises. */
- (void)setAXAttribute:(int)attribute withUIElementArray:(id)elements {
    if (_isValid && _axElement != NULL) {
        if ([elements count] != 0 &&
            ![[[elements objectAtIndex:0] class] isSubclassOfClass:[SCRCUIElement class]]) {
            [NSException raise:@"SCRCUIElementException"
                        format:@"Passed in SCRCUIElement must be a (subclass of) SCRCUIElement."];
            return;
        }
        NSMutableArray *axElements = [[NSMutableArray allocWithZone:NULL] initWithCapacity:[elements count]];
        NSEnumerator *enumerator = [elements objectEnumerator];
        id element;
        while ((element = [enumerator nextObject]) != nil) {
            AXUIElementRef ax = [element axElement];
            if (ax != NULL) {
                [axElements addObject:(id)ax];
            }
        }
        if (AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, (CFTypeRef)axElements) ==
            kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
        [axElements release];
    }
}

- (void)setAXAttribute:(int)attribute withUIElement:(id)element {
    if (_isValid && _axElement != NULL) {
        if (![[element class] isSubclassOfClass:[SCRCUIElement class]]) {
            [NSException raise:@"SCRCUIElementException"
                        format:@"Passed in SCRCUIElement must be a (subclass of) SCRCUIElement."];
        } else if (AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, (CFTypeRef)[element axElement]) ==
                   kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
    }
}

- (void)setAXAttribute:(int)attribute withRange:(NSRange)range {
    if (_isValid && _axElement != NULL) {
        AXValueRef value = AXValueCreate(kAXValueCFRangeType, &range);
        if (AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, value) == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
        CFRelease(value);
    }
}

- (void)setAXAttribute:(int)attribute withSize:(CGSize)size {
    if (_isValid && _axElement != NULL) {
        AXValueRef value = AXValueCreate(kAXValueCGSizeType, &size);
        if (AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, value) == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
        CFRelease(value);
    }
}

- (void)setAXAttribute:(int)attribute withPoint:(CGPoint)point {
    if (_isValid && _axElement != NULL) {
        AXValueRef value = AXValueCreate(kAXValueCGPointType, &point);
        if (AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, value) == kVOTAXErrorInvalidUIElement) {
            [self _invalidate];
        }
        CFRelease(value);
    }
}

/* The 3GS does not invalidate on an error here (nor look at it). */
- (void)setAXAttribute:(int)attribute withNumber:(id)number {
    if (_isValid && _axElement != NULL) {
        AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, (CFTypeRef)number);
    }
}

- (void)setAXAttribute:(int)attribute withFloat:(float)value {
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithFloat:value];
    [self setAXAttribute:attribute withNumber:number];
    [number release];
}

- (void)setAXAttribute:(int)attribute withLong:(long)value {
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithLong:value];
    [self setAXAttribute:attribute withNumber:number];
    [number release];
}

- (void)setAXAttribute:(int)attribute withString:(id)string {
    if (_isValid && _axElement != NULL &&
        AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, (CFTypeRef)string) == kVOTAXErrorInvalidUIElement) {
        [self _invalidate];
    }
}

- (void)setAXAttribute:(int)attribute withBOOL:(BOOL)value {
    if (_isValid && _axElement != NULL &&
        AXUIElementSetAttributeValue(_axElement, (uint32_t)attribute, value ? kCFBooleanTrue : kCFBooleanFalse) ==
        kVOTAXErrorInvalidUIElement) {
        [self _invalidate];
    }
}

@end

@implementation VOTElement

+ (VOTElement *)systemWideElement {
    if (sSystemWideElement == nil) {
        sSystemWideElement = [[self allocWithZone:NULL] initWithUIElement:[SCRCUIElement uiSystemWideApplication]];
    }
    return sSystemWideElement;
}

- (id)initWithUIElement:(SCRCUIElement *)uiElement {
    self = [super init];
    if (self != nil) {
        if (uiElement == nil) {
            [self release];
            return nil;
        }
        _uiElement = [uiElement retain];
    }
    return self;
}

- (void)dealloc {
    [_uiElement release];
    [super dealloc];
}

- (BOOL)isSystemSleeping {
    [_uiElement updateCache:kVOTAttributeSystemSleeping];
    return [_uiElement boolWithAXAttribute:kVOTAttributeSystemSleeping];
}

- (int)applicationOrientation {
    [_uiElement updateCache:kVOTAttributeApplicationOrientation];
    return (int)[[_uiElement numberWithAXAttribute:kVOTAttributeApplicationOrientation] integerValue];
}

/* ---- Milestone 5: the rest of VOTElement ---- */

/* The CGRect corners the 3GS reads through CGRectGet{Min,Mid,Max}{X,Y} (standardised). */
static float VOTRectMinX(CGRect r) { return r.size.width < 0 ? r.origin.x + r.size.width : r.origin.x; }
static float VOTRectMaxX(CGRect r) { return r.size.width < 0 ? r.origin.x : r.origin.x + r.size.width; }
static float VOTRectMinY(CGRect r) { return r.size.height < 0 ? r.origin.y + r.size.height : r.origin.y; }
static float VOTRectMaxY(CGRect r) { return r.size.height < 0 ? r.origin.y : r.origin.y + r.size.height; }

+ (id)elementWithUIElement:(id)uiElement {
    return [[[self allocWithZone:NULL] initWithUIElement:uiElement] autorelease];
}

/* An application element at a screen point (the one under the finger); nil when none. */
- (id)initApplicationWithPosition:(CGPoint)position {
    self = [super init];
    if (self != nil) {
        _uiElement = [[SCRCUIElement uiApplicationAtCoordinate:position] retain];
        if (_uiElement == nil) {
            [self release];
            return nil;
        }
    }
    return self;
}

/* The element at a screen point; nil when there is none. */
- (id)initWithPosition:(CGPoint)position {
    self = [super init];
    if (self != nil) {
        _uiElement = [[SCRCUIElement uiElementAtCoordinate:position] retain];
        if (_uiElement == nil) {
            [self release];
            return nil;
        }
    }
    return self;
}

- (id)uiElement {
    return _uiElement;
}

- (id)description {
    return [NSString stringWithFormat:@"VOTElement %x { %@ }", self, _uiElement];
}

/* ---- system-wide / application state (attributes 1001-1005) ---- */

- (int)currentCallState {
    [_uiElement updateCache:kVOTAttributeCallState];
    return (int)[[_uiElement numberWithAXAttribute:kVOTAttributeCallState] intValue];
}

- (BOOL)isVoiceControlRunning {
    [_uiElement updateCache:kVOTAttributeVoiceControlRunning];
    return [_uiElement boolWithAXAttribute:kVOTAttributeVoiceControlRunning];
}

- (BOOL)isSystemLocked {
    [_uiElement updateCache:kVOTAttributeSystemLocked];
    return [_uiElement boolWithAXAttribute:kVOTAttributeSystemLocked];
}

/* ---- application attributes (3000-3004) ---- */

- (id)typingCandidateElements {
    return [_uiElement uiElementsWithAttribute:kVOTAttributeTypingCandidates];
}

- (id)bundleIdentifier {
    return [_uiElement stringWithAXAttribute:kVOTAttributeBundleIdentifier];
}

- (BOOL)isSafari {
    return [[self bundleIdentifier] isEqualToString:@"com.apple.mobilesafari"];
}

- (BOOL)isMobilePhone {
    return [[self bundleIdentifier] isEqualToString:@"com.apple.mobilephone"];
}

- (BOOL)isSpringBoard {
    return [[self bundleIdentifier] isEqualToString:@"com.apple.springboard"];
}

- (id)summaryElement {
    id element = [SCRCUIElement uiElementWithAXElement:(AXUIElementRef)[_uiElement objectWithAXAttribute:kVOTAttributeSummaryElement]];
    return [[[VOTElement allocWithZone:NULL] initWithUIElement:element] autorelease];
}

- (id)firstElementInApplication {
    id element = [SCRCUIElement uiElementWithAXElement:(AXUIElementRef)[_uiElement objectWithAXAttribute:kVOTAttributeFirstElementInApp]];
    return [[[VOTElement allocWithZone:NULL] initWithUIElement:element] autorelease];
}

- (id)firstResponderElement {
    id element = [SCRCUIElement uiElementWithAXElement:(AXUIElementRef)[_uiElement objectWithAXAttribute:kVOTAttributeFirstResponder]];
    return [[[VOTElement allocWithZone:NULL] initWithUIElement:element] autorelease];
}

/* ---- actions (2001-2012, 9000) ---- */

- (void)startStopToggle {
    [_uiElement performAXAction:kVOTActionStartStopToggle];
}

- (void)scrollLeftPage {
    [_uiElement performAXAction:kVOTActionScrollLeftPage];
}

- (void)scrollRightPage {
    [_uiElement performAXAction:kVOTActionScrollRightPage];
}

- (void)scrollDownPage {
    [_uiElement performAXAction:kVOTActionScrollDownPage];
}

- (void)scrollUpPage {
    [_uiElement performAXAction:kVOTActionScrollUpPage];
}

- (void)performTextOperation:(id)operation {
    [_uiElement performAXAction:kVOTActionTextOperation withValue:operation];
}

/* The 3GS names these by gesture: "zoom out" (pinch) sends 2002 and "zoom in" sends 2001, and
 * UIAccessibility answers 2001 with accessibilityZoomOutAtPoint: and 2002 with ...ZoomInAtPoint:. */
- (void)zoomOutAtLocation:(CGPoint)location {
    [_uiElement performAXAction:kVOTActionServerZoomIn withValue:[NSValue valueWithPoint:location]];
}

- (void)zoomInAtLocation:(CGPoint)location {
    [_uiElement performAXAction:kVOTActionServerZoomOut withValue:[NSValue valueWithPoint:location]];
}

- (void)decrementAction {
    [_uiElement performAXAction:kVOTActionDecrement];
}

- (void)incrementAction {
    [_uiElement performAXAction:kVOTActionIncrement];
}

/* Tells the practice element which gesture (action 9000) the user made: an array of strings. */
- (void)setGesturePracticeInfo:(id)info {
    [_uiElement performAXAction:kVOTActionSetGesture withValue:info];
}

- (void)scrollToElement {
    [_uiElement performAXAction:kVOTActionScrollToVisible];
    [self updateFrame];
}

/* ---- attribute accessors ---- */

- (id)scrollStatus {
    [_uiElement updateCache:kVOTAttributeScrollStatus];
    return [_uiElement stringWithAXAttribute:kVOTAttributeScrollStatus];
}

- (id)textOperations {
    return [_uiElement objectWithAXAttribute:kVOTAttributeTextOperations];
}

- (void)setSelectedTextRange:(NSRange)range {
    [_uiElement setAXAttribute:kVOTAttributeSelectedTextRange withRange:range];
}

- (NSRange)selectedTextRange {
    [_uiElement updateCache:kVOTAttributeSelectedTextRange];
    return [_uiElement rangeWithAXAttribute:kVOTAttributeSelectedTextRange];
}

- (unsigned long long)traits {
    return [[_uiElement numberWithAXAttribute:kVOTAttributeTraits] unsignedLongLongValue];
}

- (BOOL)doesHaveTraits:(unsigned long long)traits {
    return (traits & [self traits]) != 0;
}

- (void)updateTraits {
    [_uiElement updateCache:kVOTAttributeTraits];
}

- (void)updateValue {
    [_uiElement updateCache:kVOTAttributeValue];
}

- (void)updateCenterPoint {
    [_uiElement updateCache:kVOTAttributeCenterPoint];
}

- (void)updateLabel {
    [_uiElement updateCache:kVOTAttributeLabel];
}

- (void)updateFrame {
    [_uiElement updateCache:kVOTAttributeCenterPoint];
    [_uiElement updateCache:kVOTAttributeFrame];
}

- (void)updateCache {
    [self updateFrame];
    [self updateLabel];
    [self updateValue];
    [self updateTraits];
}

- (BOOL)isEqual:(id)object {
    return [_uiElement isEqual:[object uiElement]];
}

- (BOOL)isValidForApplication:(id)application {
    return [_uiElement isValidForApplication:[application uiElement]];
}

- (id)hint {
    return [_uiElement stringWithAXAttribute:kVOTAttributeHint];
}

/* Label and value are refetched first when the element says it changes often. */
- (id)label {
    if ([self doesHaveTraits:kAXUpdatesFrequentlyTrait]) {
        [self updateLabel];
    }
    return [_uiElement stringWithAXAttribute:kVOTAttributeLabel];
}

- (id)value {
    if ([self doesHaveTraits:kAXUpdatesFrequentlyTrait]) {
        [self updateValue];
    }
    return [_uiElement stringWithAXAttribute:kVOTAttributeValue];
}

- (id)language {
    return [_uiElement stringWithAXAttribute:kVOTAttributeLanguage];
}

- (CGRect)gesturePracticeRegion {
    return [_uiElement rectWithAXAttribute:kVOTAttributeGesturePracticeRegion];
}

- (CGRect)frame {
    return [_uiElement rectWithAXAttribute:kVOTAttributeFrame];
}

- (CGPoint)centerPoint {
    return [_uiElement pointWithAXAttribute:kVOTAttributeCenterPoint];
}

/* The next (direction 0) or previous (1) `count` elements, wrapped as VOTElements; other
 * directions give an empty array. */
- (id)elementsInDirection:(int)direction withCount:(unsigned long)count {
    NSArray *uiElements;
    if (direction == 0) {
        uiElements = [_uiElement nextElementsWithCount:count];
    } else if (direction == 1) {
        uiElements = [_uiElement previousElementsWithCount:count];
    } else {
        uiElements = nil;
    }
    NSMutableArray *elements = [NSMutableArray arrayWithCapacity:[uiElements count]];
    for (id uiElement in uiElements) {
        VOTElement *element = [[VOTElement allocWithZone:NULL] initWithUIElement:uiElement];
        [elements addObject:element];
        [element release];
    }
    return elements;
}

/* Where to tap for a "frame location": 1 and 2 are the two ends of the element's frame along the
 * device's up-down (or, in landscape, left-right) axis; others give CGPointZero (3GS 0x96d0). */
- (CGPoint)_elementFrameLocation:(int)location {
    CGPoint point = CGPointZero;
    CGRect frame = [self frame];
    int orientation = [VOTSharedWorkspace deviceOrientation];
    float midX = CGRectGetMidX(frame), midY = CGRectGetMidY(frame);
    switch (orientation) {
        case 3:
            if (location == 2) { point = CGPointMake(VOTRectMaxX(frame), midY); }
            else if (location == 1) { point = CGPointMake(VOTRectMinX(frame), midY); }
            break;
        case 4:
            if (location == 2) { point = CGPointMake(VOTRectMinX(frame), midY); }
            else if (location == 1) { point = CGPointMake(VOTRectMaxX(frame), midY); }
            break;
        case 2:
            if (location == 2) { point = CGPointMake(midX, VOTRectMaxY(frame)); }
            else if (location == 1) { point = CGPointMake(midX, VOTRectMinY(frame)); }
            break;
        default:
            if (location == 2) { point = CGPointMake(midX, VOTRectMinY(frame)); }
            else if (location == 1) { point = CGPointMake(midX, VOTRectMaxY(frame)); }
            break;
    }
    return point;
}

/* Double-tap on an element: find a screen point that really lands on this element (its centre,
 * else the two frame ends), tap there through SpringBoard unless the element is an editing text
 * field, and for text fields move the insertion point to the end, or to the start on a second
 * tap, announcing which (3GS 0x89f0). */
- (void)performSimpleTap {
    [self updateCenterPoint];
    CGPoint center = [self centerPoint];
    CGPoint tapPoint = center;
    VOTElement *probe = [[[VOTElement allocWithZone:NULL] initWithPosition:center] autorelease];
    if (![probe isEqual:self]) {
        tapPoint = [self _elementFrameLocation:2];
        probe = [[[VOTElement allocWithZone:NULL] initWithPosition:tapPoint] autorelease];
        if (![probe isEqual:self]) {
            tapPoint = [self _elementFrameLocation:1];
            probe = [[[VOTElement allocWithZone:NULL] initWithPosition:tapPoint] autorelease];
            if (![probe isEqual:self]) {
                tapPoint = center;
                if (center.x > VOTMainScreenSize.width || center.x < 0 ||
                    center.y > VOTMainScreenSize.height || center.y < 0) {
                    [_uiElement performAXAction:kVOTActionActivate];
                }
            }
        }
    }
    BOOL hasCursor = [self doesHaveTraits:kAXHasTextCursorTrait];
    if (!hasCursor) {
        [[VOTSpringBoardConnection defaultConnection] performSimpleTapAtPoint:tapPoint];
    }
    if ([self doesHaveTraits:kAXTextEntryTrait]) {
        VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
        NSString *value = [self value];
        NSRange selection = [self selectedTextRange];
        NSString *announcement;
        if (selection.location == 0 || !hasCursor) {
            [self setSelectedTextRange:NSMakeRange([value length], 0)];
            announcement = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"cursor.at.end", nil);
        } else {
            [self setSelectedTextRange:NSMakeRange(0, 0)];
            announcement = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"cursor.at.start", nil);
        }
        [request addString:announcement];
        [request send];
        [request release];
    }
}

/* ---- speaking an element: label, value, traits, hint ---- */

- (void)_applyAttributesFromText:(id)text toRequest:(id)request {
    [request addAttributedString:text];
}

- (void)_applyValueToRequest:(id)request {
    NSString *language = [self language];
    NSString *value = [self value];
    if ([value length] != 0 && ![self doesHaveTraits:kAXHeaderTrait]) {
        if (![value isAXAttributedString]) {
            [request addString:value withLanguage:language];
        } else {
            [self _applyAttributesFromText:value toRequest:request];
        }
    }
}

- (void)_applyLabelToRequest:(id)request {
    NSString *language = [self language];
    NSString *label = [self label];
    if ([label isAXAttributedString]) {
        [self _applyAttributesFromText:label toRequest:request];
    } else {
        label = [label stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([label length] != 0) {
            [request addString:label withLanguage:language];
        }
    }
}

/* options: bit 0 add hints, bit 1 leave out the word "button", bit 2 value only. */
- (void)addTextualInformationToRequest:(id)request options:(int)options {
    if ((options & 4) == 0) {
        [self _applyLabelToRequest:request];
        [self _applyValueToRequest:request];
        [self _applyTraitsToRequest:request options:options];
    } else {
        [self _applyValueToRequest:request];
    }
    if ((options & 1) != 0 && [VOTSharedWorkspace hintsEnabled]) {
        NSString *hint = [self hint];
        if ([hint length] != 0) {
            NSString *text = [[NSString allocWithZone:NULL] initWithFormat:@" %@ %@", @"....HINT....", hint];
            [request addString:text];
            [text release];
        }
        NSString *instructions = [self instructions];
        if ([instructions length] != 0) {
            NSString *text = [[NSString allocWithZone:NULL] initWithFormat:@" %@ %@",
                              [hint length] == 0 ? @"....HINT...." : @",", instructions];
            [request addString:text];
            [text release];
        }
    }
    if ([self doesHaveTraits:kAXWebContentTrait]) {
        for (id action in [request outputActions]) {
            [action setObject:(id)kCFBooleanTrue forVariant:kVOTElementVariantWebContent];
        }
    }
}

- (void)_applyTraitsToRequest:(id)request options:(int)options {
    for (NSString *trait in [self arrayOfTraitsAsStrings]) {
        if ((options & 2) == 0 ||
            ![trait isEqualToString:VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"button.element.text", @"button")]) {
            [request addString:trait];
        }
    }
}

/* The spoken words for each trait the element has, in the 3GS order; nil while the AX inspector is on. */
- (id)arrayOfTraitsAsStrings {
    if ([VOTSharedWorkspace AXInspectorEnabled]) {
        return nil;
    }
    NSMutableArray *strings = [[NSMutableArray allocWithZone:NULL] init];
    unsigned long long traits = [self traits];
    NSString *table = kVOTLocalizedStringsTable;
#define VOT_TRAIT(trait, key, fallback) \
    if ((traits & (trait)) != 0) { [strings addObject:VOTLocalizedStringForOptionalKey(table, key, fallback)]; }
    VOT_TRAIT(kAXSelectedTrait, @"element.selected.text", @"selected")
    VOT_TRAIT(kAXNotEnabledTrait, @"element.disabled.text", @"dimmed")
    VOT_TRAIT(kAXHighlightedTrait, @"element.highlighted.text", @"highlighted")
    VOT_TRAIT(kAXButtonTrait, @"button.element.text", @"button")
    VOT_TRAIT(kAXPopupButtonTrait, @"popup.button.element.text", @"popup")
    VOT_TRAIT(kAXOnTrait, @"element.on.text", @"on")
    VOT_TRAIT(kAXOffTrait, @"element.off.text", @"off")
    if ((traits & kAXHeaderTrait) != 0) {
        NSString *format = VOTLocalizedStringForOptionalKey(table, @"element.header.text", @"heading");
        [strings addObject:[NSString stringWithFormat:format, [[self value] intValue]]];
    }
    VOT_TRAIT(kAXVisitedTrait, @"element.visited.text", @"visited")
    VOT_TRAIT(kAXLinkTrait, @"element.link.text", @"link")
    VOT_TRAIT(kAXPickerElementTrait, @"picker.element.text", @"picker")
    VOT_TRAIT(kAXIncrementalTrait, @"incrementable.element.text", @"adjustable")
    VOT_TRAIT(kAXImageTrait, @"image.element.text", @"image")
    VOT_TRAIT(kAXSearchFieldTrait, @"element.status.search.field", @"search")
    VOT_TRAIT(kAXTextEntryTrait, @"element.textentry.text", @"text field")
    VOT_TRAIT(kAXHasTextCursorTrait, @"element.textcursor.text", @"is editing")
    VOT_TRAIT(kAXSecureTextFieldTrait, @"element.securetextfield.text", @"secure")
    VOT_TRAIT(kAXUsesAutoCorrectionTrait, @"element.usesautocorrection.text", @"auto correct")
    VOT_TRAIT(kAXUsesAutoCapitalizationTrait, @"element.usesautocapitalization.text", @"auto cap")
    VOT_TRAIT(kAXStatusBarElementTrait, @"element.status.bar.item", @"status bar item")
    VOT_TRAIT(kAXMapTrait, @"element.map.item", @"map")
    VOT_TRAIT(kAXDraggableTrait, @"element.draggable.item", @"draggable")
#undef VOT_TRAIT
    return [strings autorelease];
}

/* The usage instruction ("double-tap to ...") for the first matching trait group, from
 * VOTElementInstructions.strings; nil when none applies. */
- (id)instructions {
    unsigned long long traits = [self traits];
    NSString *key;
    if ((traits & (kAXOnTrait | kAXOffTrait)) != 0) {
        key = @"switch.instructions";
    } else if ((traits & kAXLaunchIconTrait) != 0) {
        key = @"application.icon.instructions";
    } else if ((traits & kAXTextEntryTrait) != 0 && (traits & kAXStaticTextTrait) == 0 &&
               (traits & kAXHasTextCursorTrait) == 0) {
        key = @"textview.instructions";
    } else if ((traits & kAXPickerElementTrait) != 0) {
        key = @"picker.instructions";
    } else if ((traits & kAXIncrementalTrait) != 0) {
        key = @"slider.instructions";
    } else if ((traits & kAXTableIndexTrait) != 0) {
        key = @"table.index.instructions";
    } else if ((traits & kAXDraggableTrait) != 0) {
        key = @"draggable.instructions";
    } else if ((traits & kAXPopupButtonTrait) != 0) {
        key = @"popupbutton.instructions";
    } else {
        return nil;
    }
    return VOTLocalizedStringForOptionalKey(kVOTLocalizedInstructionsTable, key, key);
}

/* Label, Value, Hint, Frame and Traits as strings, for the AX inspector. */
- (id)axInspectorInfo {
    NSMutableDictionary *info = [[NSMutableDictionary allocWithZone:NULL] init];
    NSString *label = [self label];
    NSString *hint = [self hint];
    NSString *value = [self value];
    CGRect frame = [self frame];
    unsigned long long traits = [self traits];
    if (label != nil) {
        [info setObject:label forKey:@"Label"];
    }
    if (value != nil) {
        [info setObject:value forKey:@"Value"];
    }
    if (hint != nil) {
        [info setObject:hint forKey:@"Hint"];
    }
    [info setObject:NSStringFromCGRect(frame) forKey:@"Frame"];
    [info setObject:[NSNumber numberWithUnsignedLongLong:traits] forKey:@"Traits"];
    return [info autorelease];
}

@end
