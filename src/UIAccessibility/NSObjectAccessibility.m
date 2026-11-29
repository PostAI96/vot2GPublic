#include "UIAInternal.h"

/* The informal accessibility protocol UIAccessibility adds to every object, the per-element
 * storage behind its setters, and the observer pair used by the notification registry.
 * Method order follows the 3GS method lists (analysis/headers_3gs/UIAccessibility.h). */

/* element pointer -> NSMutableDictionary of user-defined attributes */
static CFMutableDictionaryRef sElementStorage = NULL;

static NSString *const kUIAStorageId = @"Id";
static NSString *const kUIAStorageContainer = @"Container";
static NSString *const kUIAStorageLanguage = @"Language";
static NSString *const kUIAStorageIsElement = @"IsElement";
static NSString *const kUIAStorageTraits = @"Traits";
static NSString *const kUIAStorageIsWindow = @"IsWindow";
static NSString *const kUIAStorageCenterPoint = @"CenterPoint";
static NSString *const kUIAStorageFrame = @"Frame";
static NSString *const kUIAStorageHint = @"Hint";
static NSString *const kUIAStorageValue = @"Value";
static NSString *const kUIAStorageLabel = @"Label";

static Class sScrollerClass = Nil;
static Class sScrollViewClass = Nil;
static Class sWebViewClass = Nil;
static CGRect sScreenRect;

id _UIAccessibilityElementStorageForKey(id element, NSString *key) {
    if (element == nil || sElementStorage == NULL || key == nil) {
        return nil;
    }
    NSDictionary *storage = (NSDictionary *)CFDictionaryGetValue(sElementStorage, element);
    return [storage objectForKey:key];
}

void _UIAccessibilityRemoveElementStorage(const void *element) {
    if (sElementStorage != NULL && element != NULL) {
        CFDictionaryRemoveValue(sElementStorage, element);
    }
}

void _UIAccessibilitySetElementStorageForKeyValue(id element, NSString *key, id value) {
    if (sElementStorage == NULL) {
        sElementStorage = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, &kCFTypeDictionaryValueCallBacks);
    }
    if (key == nil || element == nil) {
        return;
    }
    NSMutableDictionary *storage = (NSMutableDictionary *)CFDictionaryGetValue(sElementStorage, element);
    if (storage == nil) {
        storage = [[NSMutableDictionary allocWithZone:NULL] init];
        CFDictionarySetValue(sElementStorage, element, storage);
        [storage release];
    }
    if (value == nil) {
        [storage removeObjectForKey:key];
    } else {
        [storage setObject:value forKey:key];
    }
}

static BOOL _isScrollContainer(id object) {
    return [object isKindOfClass:[UIScroller class]] ||
           [object isKindOfClass:[UIScrollView class]] ||
           [object isKindOfClass:[UIWebDocumentView class]];
}

@implementation NSObject (NSObjectAccessibility)

+ (NSArray *)accessibilityBundles {
    return nil;
}

+ (void)accessibilityInitializeBundle {
}

- (void)_accessibilityScrollDownPage {
    [[self _accessibilityScrollAncestorForSelector:@selector(accessibilityScrollDownPage)] accessibilityScrollDownPage];
}

- (void)_accessibilityScrollUpPage {
    [[self _accessibilityScrollAncestorForSelector:@selector(accessibilityScrollUpPage)] accessibilityScrollUpPage];
}

- (void)_accessibilityScrollRightPage {
    [[self _accessibilityScrollAncestorForSelector:@selector(accessibilityScrollRightPage)] accessibilityScrollRightPage];
}

- (void)_accessibilityScrollLeftPage {
    [[self _accessibilityScrollAncestorForSelector:@selector(accessibilityScrollLeftPage)] accessibilityScrollLeftPage];
}

- (void)_accessibilityScrollToVisible {
    id ancestor = self;
    while (ancestor != nil) {
        if ([ancestor respondsToSelector:@selector(accessibilityScrollToVisible)]) {
            [ancestor performSelector:@selector(accessibilityScrollToVisible)];
            return;
        }
        if (_isScrollContainer(ancestor)) {
            break;
        }
        ancestor = [ancestor accessibilityContainer];
    }
    if (ancestor == nil) {
        return;
    }
    CGRect frame = [self accessibilityFrame];
    id view = [self isKindOfClass:[UIView class]] ? self : nil;
    [ancestor _accessibilityScrollToFrame:frame forView:view];
}

- (id)_accessibilityScrollAncestor {
    return [self _accessibilityScrollAncestorForSelector:NULL];
}

- (id)_accessibilityScrollAncestorForSelector:(SEL)selector {
    if (selector != NULL) {
        id ancestor = [self _accessibilityScrollAncestor];
        if ([ancestor respondsToSelector:selector]) {
            return ancestor;
        }
    }
    id node = self;
    while (node != nil &&
           (![node _accessibilityIsScrollAncestor] || (selector != NULL && ![node respondsToSelector:selector]))) {
        node = [node accessibilityContainer];
    }
    return node;
}

- (BOOL)_accessibilityIsScrollable {
    return [self _accessibilityScrollAncestor] != nil;
}

- (BOOL)_accessibilityIsScrollAncestor {
    return NO;
}

- (void)accessibilityPerformAction:(int)action withValue:(id)value {
    switch (action) {
        case kUIAActionZoomOut:
            [self accessibilityZoomOutAtPoint:[value pointValue]];
            break;
        case kUIAActionZoomIn:
            [self accessibilityZoomInAtPoint:[value pointValue]];
            break;
        case kUIAActionScrollToVisible:
            [self _accessibilityScrollToVisible];
            break;
        case kUIAActionIncrement:
            [self accessibilityIncrement];
            break;
        case kUIAActionDecrement:
            [self accessibilityDecrement];
            break;
        case kUIAActionScrollDownPage:
            [self _accessibilityScrollDownPage];
            break;
        case kUIAActionScrollUpPage:
            [self _accessibilityScrollUpPage];
            break;
        case kUIAActionScrollLeftPage: /* 2008: the 3GS code scrolls right here, see _UIAccessibilityStart */
            [self _accessibilityScrollRightPage];
            break;
        case kUIAActionScrollRightPage: /* 2009 */
            [self _accessibilityScrollLeftPage];
            break;
        case kUIAActionActivate:
            [self accessibilityActivate];
            break;
        case kUIAActionStartStopToggle:
            [self accessibilityStartStopToggle];
            break;
        case kUIAActionTextOperation:
            [self _accessibilityTextOperationAction:value];
            break;
        case kUIAActionSetCurrentGesture:
            [self _accessibilitySetCurrentGesture:value];
            break;
        default:
            break;
    }
}

- (void)_accessibilityTextOperationAction:(NSString *)operation {
    if ([operation isEqualToString:(NSString *)kAXTextOperationActionCopy]) {
        [self _accessibilityCopy];
    } else if ([operation isEqualToString:(NSString *)kAXTextOperationActionCut]) {
        [self _accessibilityCut];
    } else if ([operation isEqualToString:(NSString *)kAXTextOperationActionPaste]) {
        [self _accessibilityPaste];
    } else if ([operation isEqualToString:(NSString *)kAXTextOperationActionSelectAll]) {
        [self _accessibilitySelectAll];
    } else if ([operation isEqualToString:(NSString *)kAXTextOperationActionSelect]) {
        [self _accessibilitySelect];
    }
}

- (BOOL)_accessibilityHasTextOperations {
    return [[self _accessibilityTextOperations] count] != 0;
}

- (void)_accessibilitySetCurrentGesture:(id)gesture {
    (void)gesture;
}

- (id)_accessibilityTextViewTextOperationResponder {
    return self;
}

- (NSArray *)_accessibilityTextOperations {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    return (responder == self) ? nil : [responder _accessibilityTextOperations];
}

- (void)_accessibilityCut {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if (responder != self) {
        [responder _accessibilityCut];
    }
}

- (void)_accessibilityCopy {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if (responder != self) {
        [responder _accessibilityCopy];
    }
}

- (void)_accessibilitySelect {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if (responder != self) {
        [responder _accessibilitySelect];
    }
}

- (void)_accessibilitySelectAll {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if (responder != self) {
        [responder _accessibilitySelectAll];
    }
}

- (void)_accessibilityPaste {
    id responder = [self _accessibilityTextViewTextOperationResponder];
    if (responder != self) {
        [responder _accessibilityPaste];
    }
}

- (void)accessibilityStartStopToggle {
}

- (void)accessibilityActivate {
}

- (id)_accessibilityResponderElement {
    return nil;
}

- (BOOL)_accessibilityServesAsFirstResponder {
    return NO;
}

- (NSRange)_accessibilitySelectedTextRange {
    return NSMakeRange(NSNotFound, 0);
}

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    (void)range;
}

- (void)_accessibilityScrollToFrame:(CGRect)frame forView:(id)view {
    (void)frame;
    (void)view;
}

- (void)accessibilityZoomOutAtPoint:(CGPoint)point {
    (void)point;
}

- (void)accessibilityZoomInAtPoint:(CGPoint)point {
    (void)point;
}

- (void)accessibilityDecrement {
}

- (void)accessibilityIncrement {
}

- (BOOL)_accessibilityIsFrameOutOfBounds {
    if (sScreenRect.size.width == 0.0f) {
        sScreenRect.origin = CGPointZero;
        sScreenRect.size = GSMainScreenSize();
    }
    CGRect frame = [self accessibilityFrame];
    if (CGRectIsEmpty(frame)) {
        return YES;
    }
    CGRect visible = frame;
    id scrollParent = [self _accessibilityScrollParent];
    if (scrollParent != nil) {
        switch ([UIApp statusBarOrientation]) {
            case 1:
            case 2:
                if (CGRectGetMaxX(frame) < 2.0f || sScreenRect.size.width - 2.0f < CGRectGetMinX(frame)) {
                    return YES;
                }
                break;
            case 3:
            case 4:
                if (CGRectGetMaxY(frame) < 2.0f || sScreenRect.size.height - 2.0f < CGRectGetMinY(frame)) {
                    return YES;
                }
                break;
            default:
                break;
        }
        visible = [scrollParent accessibilityFrame];
    }
    CGRect onScreen = CGRectIntersection(sScreenRect, visible);
    return (onScreen.size.width < 1.0f || onScreen.size.height < 1.0f) ? YES : NO;
}

- (id)_accessibilityScrollParent {
    if (sScrollerClass == Nil) {
        sScrollerClass = [UIScroller class];
        sScrollViewClass = [UIScrollView class];
        sWebViewClass = [UIWebDocumentView class];
    }
    id node = self;
    while (node != nil && ![node isKindOfClass:sScrollerClass] && ![node isKindOfClass:sScrollViewClass] &&
           ![node isKindOfClass:sWebViewClass]) {
        node = [node accessibilityContainer];
    }
    return node;
}

- (BOOL)_accessibilityHasOrderedChildren {
    if ([self accessibilityElementCount] == NSNotFound) {
        return NO;
    }
    return [self isAccessibilityElement] ? NO : YES;
}

- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    GSEventRef gsEvent = [event _gsEvent];
    CGPoint windowPoint = CGPointMake(0.0f, 0.0f);
    if (gsEvent != NULL) {
        windowPoint = GSEventGetLocationInWindow(gsEvent);
    }
    if ([self isKindOfClass:[UIView class]] && [self _accessibilityIsFrameOutOfBounds]) {
        return nil;
    }
    if ([self isAccessibilityElement] && CGRectContainsPoint([self accessibilityFrame], windowPoint)) {
        return self;
    }

    id hit = [self _accessibilityHitTestSupplementaryViews:[self _accessibilitySupplementaryHeaderViews] point:point withEvent:event];
    if (hit != nil) {
        return hit;
    }
    NSInteger count = [self accessibilityElementCount];
    for (NSInteger i = 0; i != count; i++) {
        id child = [self accessibilityElementAtIndex:i];
        if (child == nil) {
            break;
        }
        if (CGRectContainsPoint([child accessibilityFrame], windowPoint)) {
            id found = child;
            if (![child isAccessibilityElement]) {
                found = [child accessibilityHitTest:point];
                if (found == nil) {
                    found = [child _accessibilityHitTest:point withEvent:event];
                }
            }
            if (found != nil) {
                return found;
            }
            break;
        }
    }
    return [self _accessibilityHitTestSupplementaryViews:[self _accessibilitySupplementaryFooterViews] point:point withEvent:event];
}

- (id)_accessibilityHitTestSupplementaryViews:(NSArray *)views point:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *fromView = [self isKindOfClass:[UIView class]] ? (UIView *)self : nil;
    for (UIView *view in views) {
        CGPoint local = [view convertPoint:point fromView:fromView];
        id hit = [view _accessibilityHitTest:local withEvent:event];
        if (hit != nil && [hit isAccessibilityElement]) {
            return hit;
        }
    }
    return nil;
}

- (id)accessibilityHitTest:(CGPoint)point {
    (void)point;
    return nil;
}

- (NSArray *)_accessibilitySupplementaryFooterViews {
    return nil;
}

- (NSArray *)_accessibilitySupplementaryHeaderViews {
    return nil;
}

- (id)accessibilityAttributeValue:(int)attribute forParameter:(id)parameter {
    if (attribute == kUIAParamNextElements) {
        return [self _accessibilityNextElementsWithCount:[parameter unsignedIntValue]];
    }
    if (attribute == kUIAParamPreviousElements) {
        return [self _accessibilityPreviousElementsWithCount:[parameter unsignedIntValue]];
    }
    if (attribute == kUIAParamLabelForRange) {
        NSRange range = [parameter rangeValue];
        return [self accessibilityLabelForRange:&range];
    }
    return nil;
}

- (void)_accessibilitySetValue:(id)value forAttribute:(int)attribute {
    if (attribute == kUIAAttrSelectedTextRange) {
        [self _accessibilitySetSelectedTextRange:[value rangeValue]];
    }
}

- (id)accessibilityAttributeValue:(int)attribute {
    switch (attribute) {
        case kUIAAttrLabel:
            return [self accessibilityLabel];
        case kUIAAttrHint:
            return [self accessibilityHint];
        case kUIAAttrFrame:
            return [NSValue valueWithRect:[self accessibilityFrame]];
        case kUIAAttrTraits: {
            UIAccessibilityTraits traits = [self accessibilityTraits];
            if ([self _accessibilityIsScrollable]) {
                traits |= UIAccessibilityTraitScrollable;
            }
            if ([self _accessibilityHasTextOperations]) {
                traits |= UIAccessibilityTraitTextOperationsAvailable;
            }
            return [NSNumber numberWithUnsignedLongLong:traits];
        }
        case kUIAAttrSelectedTextRange:
            return [NSValue valueWithRange:[self _accessibilitySelectedTextRange]];
        case kUIAAttrValue:
            return [self accessibilityValue];
        case kUIAAttrCenterPoint:
            return [NSValue valueWithPoint:[self accessibilityCenterPoint]];
        case kUIAAttrLanguage:
            return [self accessibilityLanguage];
        case kUIAAttrScrollStatus:
            return [self _accessibilityScrollStatus];
        case kUIAAttrTextOperations:
            return [self _accessibilityTextOperations];
        case kUIAAttrGesturePracticeRegion:
            return [NSValue valueWithRect:[self _accessibilityGesturePracticeRegion]];
        default:
            return nil;
    }
}

- (void)_accessibilityUnregister {
    _UIAccessibilityRemoveElementStorage(self);
    _UIAccessibilityRemoveFromElementCache(self);
}

- (id)_accessibilityScrollStatus {
    return [[self _accessibilityScrollAncestor] _accessibilityScrollStatus];
}

- (CGRect)_accessibilityGesturePracticeRegion {
    return CGRectZero;
}

- (CGPoint)accessibilityCenterPoint {
    id center = [self accessibilityUserDefinedCenterPoint];
    if (center != nil) {
        return [center pointValue];
    }
    CGRect frame = [self accessibilityFrame];
    return CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
}

- (id)accessibilityLabelForRange:(NSRange *)range {
    NSString *label = [self accessibilityLabel];
    if (label != nil && range != NULL) {
        NSRange whole = NSMakeRange(0, (NSUInteger)CFStringGetLength((CFStringRef)label));
        NSRange part = NSIntersectionRange(*range, whole);
        label = (part.length == 0) ? nil : [label substringWithRange:part];
    }
    return label;
}

- (void)setAccessibilityLanguage:(NSString *)language {
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageLanguage, language);
}

- (void)accessibilitySetIdentification:(id)identification {
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageId, identification);
}

- (void)setAccessibilityContainer:(id)container {
    /* A non-retaining reference: the NSData's byte pointer is the container itself. */
    NSData *ref = nil;
    if (container != nil) {
        ref = [NSData dataWithBytesNoCopy:(void *)container length:4 freeWhenDone:NO];
    }
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageContainer, ref);
}

- (void)setIsAccessibilityWindow:(BOOL)isWindow {
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithBool:isWindow];
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageIsWindow, number);
    [number release];
}

- (void)setIsAccessibilityElement:(BOOL)isElement {
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithBool:isElement];
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageIsElement, number);
    [number release];
}

- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits {
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithUnsignedLongLong:traits];
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageTraits, number);
    [number release];
}

- (void)setAccessibilityFrame:(CGRect)frame {
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageFrame, [NSValue valueWithRect:frame]);
}

- (void)setAccessibilityCenterPoint:(CGPoint)point {
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageCenterPoint, [NSValue valueWithPoint:point]);
}

- (void)setAccessibilityHint:(NSString *)hint {
    id copy = [hint copyWithZone:NULL];
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageHint, copy);
    [copy release];
}

- (void)setAccessibilityValue:(NSString *)value {
    id copy = [value copyWithZone:NULL];
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageValue, copy);
    [copy release];
}

- (void)setAccessibilityLabel:(NSString *)label {
    id copy = [label copyWithZone:NULL];
    _UIAccessibilitySetElementStorageForKeyValue(self, kUIAStorageLabel, copy);
    [copy release];
}

- (id)accessibilityIdentification {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageId);
}

- (NSString *)accessibilityLanguage {
    return [self accessibilityUserDefinedLanguage];
}

- (id)accessibilityContainer {
    NSData *ref = _UIAccessibilityElementStorageForKey(self, kUIAStorageContainer);
    return (ref != nil) ? (id)[ref bytes] : nil;
}

- (BOOL)isAccessibilityElement {
    return [[self isAccessibilityUserDefinedElement] boolValue];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
}

- (CGRect)accessibilityFrame {
    CGRect frame = CGRectZero;
    id value = [self accessibilityUserDefinedFrame];
    if (value != nil) {
        frame = [value rectValue];
    }
    return frame;
}

- (NSString *)accessibilityHint {
    return [self accessibilityUserDefinedHint];
}

- (NSString *)accessibilityValue {
    return [self accessibilityUserDefinedValue];
}

- (NSString *)accessibilityLabel {
    return [self accessibilityUserDefinedLabel];
}

- (id)accessibilityUserDefinedLanguage {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageLanguage);
}

- (id)isAccessibilityUserDefinedElement {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageIsElement);
}

- (id)accessibilityUserDefinedTraits {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageTraits);
}

- (id)isAccessibilityUserDefinedWindow {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageIsWindow);
}

- (id)accessibilityUserDefinedCenterPoint {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageCenterPoint);
}

- (id)accessibilityUserDefinedFrame {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageFrame);
}

- (id)accessibilityUserDefinedHint {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageHint);
}

- (id)accessibilityUserDefinedValue {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageValue);
}

- (id)accessibilityUserDefinedLabel {
    return _UIAccessibilityElementStorageForKey(self, kUIAStorageLabel);
}

@end

@implementation NSObject (UIAccessibilityLocationProtocol)

- (id)_accessibilityPreviousElementsWithCount:(unsigned long)count {
    (void)count;
    return nil;
}

- (id)_accessibilityNextElementsWithCount:(unsigned long)count {
    (void)count;
    return nil;
}

@end

@implementation UIApplication (UIAccessibilityInitialization)

- (BOOL)_accessibilityIsSystemWideServer {
    return NO;
}

@end

@implementation NSAccessibilityObserverElementPair

- (NSString *)description {
    return [NSString stringWithFormat:@"Pair (%@) : (%x)", _observer, (unsigned int)(uintptr_t)_element];
}

- (BOOL)isEqual:(id)object {
    NSAccessibilityObserverElementPair *other = (NSAccessibilityObserverElementPair *)object;
    return (other->_element == _element && [other->_observer isEqual:_observer]) ? YES : NO;
}

- (id)element {
    return _element;
}

- (id)observer {
    return _observer;
}

- (void)dealloc {
    [_observer release];
    [super dealloc];
}

- (id)initWithObserver:(id)observer andElement:(id)element {
    self = [super init];
    if (self != nil) {
        _observer = [observer retain];
        _element = element;
    }
    return self;
}

@end
