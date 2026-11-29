#include "UIAInternal.h"

/* The in-process accessibility server: AXRuntime calls these callbacks (from its MIG server
 * runloop source) when VoiceOver queries this application. Every element is addressed by a 64-bit
 * uid whose low word is a cache id and whose high word is the element pointer. */

enum {
    kUIAErrorIllegalArgument = kAXErrorIllegalArgument,     /* -25201 */
    kUIAErrorInvalidElement = kAXErrorInvalidUIElement,     /* -25202 */
    kUIAErrorCannotComplete = kAXErrorCannotComplete,       /* -25204 */
    kUIAErrorAttributeUnsupported = kAXErrorAttributeUnsupported /* -25205 */
};

static Boolean sAccessibilityStarted = false;

/* element pointer -> cache id (no retain on either side) */
static CFMutableDictionaryRef sElementCache = NULL;
/* VOT2G: the 3GS initial value of this counter lives in __DATA and is not visible in the
 * decompile; starting at 1 guarantees the first cached element never gets id 1, which
 * _elementForAXUIElementUniqueId() would otherwise read as kAXApplicationUID (the application itself). */
static uint32_t sElementCacheUniqueID = 1;

/* notification number -> NSMutableArray of NSAccessibilityObserverElementPair */
static CFMutableDictionaryRef sObserverDictionary = NULL;
static UIAccessibilityNotifications sNextIgnoredNotification = 0;
static Class sTouchesEventClass = Nil;

#pragma mark - Element cache

uint32_t _UIAccessibilityIsInElementCache(const void *element) {
    const void *value = NULL;
    if (element == NULL || sElementCache == NULL ||
        !CFDictionaryGetValueIfPresent(sElementCache, element, &value)) {
        return 0;
    }
    return (uint32_t)(uintptr_t)value;
}

id _elementForAXUIElementUniqueId(uint64_t uid) {
    if ((uint64_t)(uint32_t)uid == kAXApplicationUID) {
        return UIApp;
    }
    id element = (id)(uintptr_t)(uint32_t)(uid >> 32);
    return _UIAccessibilityIsInElementCache(element) != 0 ? element : nil;
}

void _UIAccessibilityRemoveFromElementCache(const void *element) {
    if (sElementCache != NULL && element != NULL) {
        CFDictionaryRemoveValue(sElementCache, element);
    }
}

uint32_t _UIAccessibilityAddToElementCache(const void *element) {
    if (sElementCache == NULL) {
        sElementCache = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    }
    if (element == NULL) {
        return 0;
    }
    sElementCacheUniqueID++;
    CFDictionarySetValue(sElementCache, element, (const void *)(uintptr_t)sElementCacheUniqueID);
    return sElementCacheUniqueID;
}

AXUIElementRef _createAXUIElementWithElement(id element) {
    if (element == nil) {
        return NULL;
    }
    uint32_t cacheId = _UIAccessibilityIsInElementCache(element);
    if (cacheId == 0) {
        cacheId = _UIAccessibilityAddToElementCache(element);
    }
    return _AXUIElementCreateWithID(((uint64_t)(uintptr_t)element << 32) | cacheId);
}

#pragma mark - Server callbacks: unimplemented attribute queries (succeed with no data, as on 3GS)

static AXError _copyAttributeNamesCallback(uint64_t uid, CFArrayRef *names, void *userData) {
    (void)uid; (void)names; (void)userData;
    return kAXErrorSuccess;
}

static AXError _isAttributeSettableCallback(uint64_t uid, uint32_t attribute, CFBooleanRef *settable, void *userData) {
    (void)uid; (void)attribute; (void)settable; (void)userData;
    return kAXErrorSuccess;
}

static AXError _getAttributeValueCountCallback(uint64_t uid, uint32_t attribute, CFIndex *count, void *userData) {
    (void)uid; (void)attribute; (void)count; (void)userData;
    return kAXErrorSuccess;
}

static AXError _copyAttributeValuesCallback(uint64_t uid, uint32_t attribute, CFIndex index, CFIndex maxValues, CFArrayRef *values, void *userData) {
    (void)uid; (void)attribute; (void)index; (void)maxValues; (void)values; (void)userData;
    return kAXErrorSuccess;
}

static AXError _copyActionNamesCallback(uint64_t uid, CFArrayRef *names, void *userData) {
    (void)uid; (void)names; (void)userData;
    return kAXErrorSuccess;
}

static AXError _copyActionDescriptionCallback(uint64_t uid, uint32_t action, CFStringRef *description, void *userData) {
    (void)uid; (void)action; (void)description; (void)userData;
    return kAXErrorSuccess;
}

static AXError _copyParameterizedAttributeNamesCallback(uint64_t uid, CFArrayRef *names, void *userData) {
    (void)uid; (void)names; (void)userData;
    return kAXErrorSuccess;
}

#pragma mark - Element tree flattening (next / previous elements)

static void _addAXElementsToArrayFromObject(CFMutableArrayRef array, id container, CFIndex *count, CFIndex maxCount, id startElement, int direction);

static void _appendElementAtIndex(CFMutableArrayRef array, id container, NSInteger index, CFIndex *count, CFIndex maxCount, int direction) {
    id child = [container accessibilityElementAtIndex:index];
    if ([child isAccessibilityElement]) {
        AXUIElementRef ax = _createAXUIElementWithElement(child);
        if (ax != NULL) {
            CFArrayAppendValue(array, ax);
            CFRelease(ax);
            (*count)++;
        }
    } else {
        NSInteger childCount = [child accessibilityElementCount];
        if (childCount != NSNotFound && childCount != 0) {
            _addAXElementsToArrayFromObject(array, child, count, maxCount, nil, direction);
        }
    }
}

static void _appendChildrenToArrayStartingAtIndex(CFMutableArrayRef array, NSInteger index, NSInteger childCount, CFIndex *count, CFIndex maxCount, int direction, id container) {
    if (direction == kUIAParamNextElements) {
        for (; index < childCount; index++) {
            if (*count >= maxCount) {
                return;
            }
            _appendElementAtIndex(array, container, index, count, maxCount, direction);
        }
    } else {
        for (; index >= 0; index--) {
            if (*count >= maxCount) {
                return;
            }
            _appendElementAtIndex(array, container, index, count, maxCount, direction);
        }
    }
}

static void _addAXElementsToArrayFromObject(CFMutableArrayRef array, id container, CFIndex *count, CFIndex maxCount, id startElement, int direction) {
    if (*count >= maxCount) {
        return;
    }

    for (id p = startElement; p != nil; p = [p accessibilityContainer]) {
        if (p != container) {
            continue;
        }
        /* startElement lies inside container: resume after it at every ancestor level. */
        NSMutableArray *path = [[NSMutableArray alloc] init];
        [path addObject:startElement];
        id node = [startElement accessibilityContainer];
        while (node != container && node != nil) {
            id parent = [node accessibilityContainer];
            if ([parent accessibilityElementCount] == NSNotFound) {
                break;
            }
            [path addObject:node];
            node = parent;
        }

        for (id element in path) {
            id parent = [element accessibilityContainer];
            NSInteger childCount = [parent accessibilityElementCount];
            if (childCount == NSNotFound) {
                continue;
            }
            NSInteger index = [parent indexOfAccessibilityElement:element];
            if (index == NSNotFound) {
                NSLog(@"**** Accessibility: Could not find a valid index for %@ in -[%@ indexOfAccessibilityElement:]", element, [parent class]);
                for (index = 0; index != childCount; index++) {
                    if ([[parent accessibilityElementAtIndex:index] isEqual:element]) {
                        break;
                    }
                }
            }
            if (index == NSNotFound || index == childCount) {
                NSLog(@"**** Accessibility: Could not find where %@ starts. Was it's parent [%@] set correctly or did it disappear?", element, parent);
                index = (direction != kUIAParamNextElements) ? childCount - 1 : 0;
            } else {
                index = (direction != kUIAParamNextElements) ? index - 1 : index + 1;
            }
            if (index >= 0 && index < childCount) {
                _appendChildrenToArrayStartingAtIndex(array, index, childCount, count, maxCount, direction, parent);
            }
        }
        [path release];
        return;
    }

    NSInteger childCount = [container accessibilityElementCount];
    NSInteger start = (direction == kUIAParamNextElements) ? 0 : childCount - 1;
    _appendChildrenToArrayStartingAtIndex(array, start, childCount, count, maxCount, direction, container);
}

static CFMutableArrayRef _createAXUIElementsFromUIElements(CFArrayRef elements, int direction, CFIndex maxCount, id startElement) {
    if (elements == NULL) {
        return NULL;
    }
    CFIndex total = CFArrayGetCount(elements);
    CFMutableArrayRef result = CFArrayCreateMutable(kCFAllocatorDefault, maxCount, &kCFTypeArrayCallBacks);
    CFIndex added = 0;
    for (CFIndex i = 0; i < total && added < maxCount; i++) {
        id element = (id)CFArrayGetValueAtIndex(elements, i);
        NSInteger childCount = [element accessibilityElementCount];
        if (childCount == NSNotFound || childCount == 0 || [element isAccessibilityElement]) {
            AXUIElementRef ax = _createAXUIElementWithElement(element);
            if (ax != NULL) {
                CFArrayAppendValue(result, ax);
                CFRelease(ax);
                added++;
            }
        } else {
            _addAXElementsToArrayFromObject(result, element, &added, maxCount, startElement, direction);
        }
    }
    return result;
}

#pragma mark - Value conversion across the AX boundary

static id _convertOutgoingValue(uint32_t attribute, id value) {
    if (value == nil) {
        return nil;
    }
    if (attribute >= kUIAAttrElementFirst && attribute <= kUIAAttrElementLast) {
        if (![value isKindOfClass:[NSObject class]]) {
            return nil;
        }
        NSArray *single = [[NSArray alloc] initWithObjects:value, nil];
        NSArray *converted = (NSArray *)_createAXUIElementsFromUIElements((CFArrayRef)single, kUIAParamNextElements, 1, nil);
        id result = nil;
        if ([converted count] != 0) {
            result = [[[converted objectAtIndex:0] retain] autorelease];
        }
        [single release];
        [converted release];
        return result;
    }
    if (attribute == kUIAAttrSelectedTextRange) {
        NSRange range = [value rangeValue];
        return [(id)AXValueCreate(kAXValueCFRangeType, &range) autorelease];
    }
    if (attribute == kUIAAttrCenterPoint) {
        CGPoint point = [value pointValue];
        return [(id)AXValueCreate(kAXValueCGPointType, &point) autorelease];
    }
    if (attribute == kUIAAttrElementArray) {
        if (![value isKindOfClass:[NSArray class]]) {
            return nil;
        }
        return [(id)_createAXUIElementsFromUIElements((CFArrayRef)value, kUIAParamNextElements, (CFIndex)[value count], nil) autorelease];
    }
    if (attribute == kUIAAttrFrame || attribute == kUIAAttrGesturePracticeRegion) {
        CGRect rect = [value rectValue];
        return [(id)AXValueCreate(kAXValueCGRectType, &rect) autorelease];
    }
    return value;
}

static id _convertIncomingValue(id value) {
    if (value == nil) {
        return nil;
    }
    if ([value isKindOfClass:[NSString self]] || [value isKindOfClass:[NSNumber self]] ||
        [value isKindOfClass:[NSValue self]] || [value isKindOfClass:[NSArray self]]) {
        return value;
    }
    if (CFGetTypeID((CFTypeRef)value) != AXValueGetTypeID()) {
        return nil;
    }
    AXValueRef axValue = (AXValueRef)value;
    switch (AXValueGetType(axValue)) {
        case kAXValueCGPointType: {
            CGPoint point;
            if (AXValueGetValue(axValue, kAXValueCGPointType, &point)) {
                return [NSValue valueWithPoint:point];
            }
            break;
        }
        case kAXValueCGSizeType: {
            CGSize size;
            if (AXValueGetValue(axValue, kAXValueCGSizeType, &size)) {
                return [NSValue valueWithSize:size];
            }
            break;
        }
        case kAXValueCGRectType: {
            CGRect rect;
            if (AXValueGetValue(axValue, kAXValueCGRectType, &rect)) {
                return [NSValue valueWithRect:rect];
            }
            break;
        }
        case kAXValueCFRangeType: {
            CFRange range;
            if (AXValueGetValue(axValue, kAXValueCFRangeType, &range) && range.location >= 0 && range.length >= 0) {
                return [NSValue valueWithRange:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length)];
            }
            break;
        }
        default:
            break;
    }
    return nil;
}

#pragma mark - Server callbacks: attributes and actions
/* VOT2G: the 3GS callbacks returned early on their error paths without popping the autorelease
 * pool they pushed; every path here pops it. Error codes and results are unchanged. */

static AXError _performActionCallback(uint64_t uid, uint32_t action, void *userData) {
    (void)userData;
    void *pool = NSPushAutoreleasePool(NULL);
    AXError err = kUIAErrorInvalidElement;
    id element = _elementForAXUIElementUniqueId(uid);
    if (element != nil) {
        [element accessibilityPerformAction:(int)action withValue:nil];
        err = kAXErrorSuccess;
    }
    NSPopAutoreleasePool(pool);
    return err;
}

static AXError _copyMultipleAttributeValuesCallback(uint64_t uid, CFArrayRef attributes, uint32_t options, CFArrayRef *values, void *userData) {
    (void)options; (void)userData;
    void *pool = NSPushAutoreleasePool(NULL);
    if (attributes != NULL) {
        id element = _elementForAXUIElementUniqueId(uid);
        CFIndex count = (element != nil) ? CFArrayGetCount(attributes) : 0;
        if (element != nil && count != 0) {
            CFMutableArrayRef result = CFArrayCreateMutable(kCFAllocatorDefault, count, &kCFTypeArrayCallBacks);
            for (CFIndex i = 0; i < count; i++) {
                uint32_t attribute = [(id)CFArrayGetValueAtIndex(attributes, i) unsignedIntValue];
                id value = _convertOutgoingValue(attribute, [element accessibilityAttributeValue:(int)attribute]);
                if (value == nil) {
                    AXError unsupported = kUIAErrorAttributeUnsupported;
                    AXValueRef errorValue = AXValueCreate(kAXValueAXErrorType, &unsupported);
                    CFArraySetValueAtIndex(result, i, errorValue);
                    CFRelease(errorValue);
                } else {
                    CFArraySetValueAtIndex(result, i, value);
                }
            }
            *values = result;
        }
    }
    NSPopAutoreleasePool(pool);
    return kAXErrorSuccess;
}

static AXError _copyAttributeValueCallback(uint64_t uid, uint32_t attribute, CFTypeRef *value, void *userData) {
    (void)userData;
    void *pool = NSPushAutoreleasePool(NULL);
    AXError err;
    if (value == NULL) {
        err = kUIAErrorIllegalArgument;
    } else {
        id element = _elementForAXUIElementUniqueId(uid);
        if (element == nil) {
            err = kUIAErrorInvalidElement;
        } else {
            id result = _convertOutgoingValue(attribute, [element accessibilityAttributeValue:(int)attribute]);
            *value = (result != nil) ? CFRetain((CFTypeRef)result) : NULL;
            err = kAXErrorSuccess;
        }
    }
    NSPopAutoreleasePool(pool);
    return err;
}

static AXError _copyParameterizedAttributeValueCallback(uint64_t uid, uint32_t attribute, CFTypeRef parameter, CFTypeRef *result, void *userData) {
    (void)userData;
    void *pool = NSPushAutoreleasePool(NULL);
    AXError err = kUIAErrorIllegalArgument;
    if (result != NULL) {
        *result = NULL;
        id converted = _convertIncomingValue((id)parameter);
        if (converted != nil) {
            id element = _elementForAXUIElementUniqueId(uid);
            if (element == nil) {
                err = kUIAErrorInvalidElement;
            } else {
                id value = [element accessibilityAttributeValue:(int)attribute forParameter:converted];
                if (value != nil && (attribute == kUIAParamNextElements || attribute == kUIAParamPreviousElements)) {
                    CFIndex maxCount = (CFIndex)[(id)parameter unsignedIntValue];
                    value = [(id)_createAXUIElementsFromUIElements((CFArrayRef)value, (int)attribute, maxCount, element) autorelease];
                }
                if (value != nil) {
                    *result = CFRetain((CFTypeRef)value);
                }
                err = kAXErrorSuccess;
            }
        }
    }
    NSPopAutoreleasePool(pool);
    return err;
}

static AXError _performActionWithValueCallback(uint64_t uid, uint32_t action, CFTypeRef value, void *userData) {
    (void)userData;
    void *pool = NSPushAutoreleasePool(NULL);
    AXError err = kUIAErrorInvalidElement;
    id element = _elementForAXUIElementUniqueId(uid);
    if (element != nil) {
        [element accessibilityPerformAction:(int)action withValue:_convertIncomingValue((id)value)];
        err = kAXErrorSuccess;
    }
    NSPopAutoreleasePool(pool);
    return err;
}

static AXError _setAttributeValueCallback(uint64_t uid, uint32_t attribute, CFTypeRef value, void *userData) {
    (void)userData;
    void *pool = NSPushAutoreleasePool(NULL);
    AXError err = kUIAErrorInvalidElement;
    id element = _elementForAXUIElementUniqueId(uid);
    if (element != nil) {
        [element _accessibilitySetValue:_convertIncomingValue((id)value) forAttribute:(int)attribute];
        err = kAXErrorSuccess;
    }
    NSPopAutoreleasePool(pool);
    return err;
}

#pragma mark - Server callbacks: observers and hit testing

static void _observerClientDiedCallback(AXObserverCookieRef cookie, void *userData) {
    (void)userData;
    _UIAccessibilityRemoveObserverFromAllNotifications(cookie);
}

static AXError _handleObserverCallback(Boolean add, uint64_t uid, AXObserverCookieRef cookie, uint32_t notification) {
    void *pool = NSPushAutoreleasePool(NULL);
    AXError err = kUIAErrorInvalidElement;
    id element = _elementForAXUIElementUniqueId(uid);
    if (element != nil) {
        if (add) {
            _UIAccessibilityAddObserver(cookie, element, notification);
        } else {
            _UIAccessibilityRemoveObserver(cookie, element, notification);
        }
        err = kAXErrorSuccess;
    }
    NSPopAutoreleasePool(pool);
    return err;
}

static AXError _removeObserverCallback(uint64_t uid, AXObserverCookieRef cookie, uint32_t notification, void *userData) {
    (void)userData;
    void *pool = NSPushAutoreleasePool(NULL);
    AXError err = _handleObserverCallback(false, uid, cookie, notification);
    NSPopAutoreleasePool(pool);
    return err;
}

static AXError _addObserverCallback(uint64_t uid, AXObserverCookieRef cookie, uint32_t notification, void *userData) {
    (void)userData;
    void *pool = NSPushAutoreleasePool(NULL);
    AXError err = _handleObserverCallback(true, uid, cookie, notification);
    NSPopAutoreleasePool(pool);
    return err;
}

static AXError _copyElementAtPositionCallback(uint64_t uid, float x, float y, AXUIElementRef *element, void *userData) {
    (void)uid; (void)userData;
    void *pool = NSPushAutoreleasePool(NULL);
    if (sTouchesEventClass == Nil) {
        sTouchesEventClass = NSClassFromString(@"UITouchesEvent");
    }

    VO2GGSEventRecord record;
    memset(&record, 0, sizeof(record));
    record.type = kGSEventLeftMouseDown;
    record.location = CGPointMake(x, y);
    record.windowLocation = CGPointMake(x, y);

    AXError err = kUIAErrorCannotComplete;
    GSEventRef event = GSEventCreateWithEventRecord(&record);
    if (event != NULL) {
        CGPoint point = GSEventGetLocationInWindow(event);
        id touches = [[sTouchesEventClass allocWithZone:NULL] _initWithEvent:event touches:nil];
        id hit = [(id)GSEventGetWindow(event) _accessibilityHitTest:point withEvent:touches];
        BOOL isElement = [hit isAccessibilityElement];
        CFRelease(event);
        [touches release];
        err = kUIAErrorInvalidElement;
        if (isElement && hit != nil) {
            AXUIElementRef ax = _createAXUIElementWithElement(hit);
            if (ax != NULL) {
                *element = ax;
                err = kAXErrorSuccess;
            }
        }
    }
    NSPopAutoreleasePool(pool);
    return err;
}

CGPoint _UIAccessibilityScreenPointForEvent(UIEvent *event) {
    GSEventRef gsEvent = [event _gsEvent];
    if (gsEvent == NULL) {
        return CGPointMake(0.0f, 0.0f);
    }
    return _GSEventGetGSEventRecord(gsEvent)->location;
}

#pragma mark - Start / stop

void _UIAccessibilityStop(void) {
    if (sAccessibilityStarted) {
        sAccessibilityStarted = false;
        AXError err = _AXUIElementUnregisterServer();
        if (err != kAXErrorSuccess) {
            NSLog(@"AXERROR[%d]: unable to stop accessibility server", (int)err);
        }
    }
}

void _UIAccessibilityStart(Boolean systemWideServer) {
    if (sAccessibilityStarted) {
        return;
    }
    sAccessibilityStarted = true;
    UIAccessibilityInstallSafeCategory(@"UIAccessibilityElementSuperCategory");

    AXUIElementServerCallbacks callbacks;
    memset(&callbacks, 0, sizeof(callbacks));
    callbacks.copyAttributeNames = _copyAttributeNamesCallback;
    callbacks.copyAttributeValue = _copyAttributeValueCallback;
    callbacks.isAttributeSettable = _isAttributeSettableCallback;
    callbacks.setAttributeValue = _setAttributeValueCallback;
    callbacks.copyActionNames = _copyActionNamesCallback;
    callbacks.copyActionDescription = _copyActionDescriptionCallback;
    callbacks.performAction = _performActionCallback;
    callbacks.performActionWithValue = _performActionWithValueCallback;
    callbacks.copyElementAtPosition = _copyElementAtPositionCallback;
    callbacks.addNotification = _addObserverCallback;
    callbacks.removeNotification = _removeObserverCallback;
    callbacks.observerDeadName = _observerClientDiedCallback;
    callbacks.getAttributeValueCount = _getAttributeValueCountCallback;
    callbacks.copyAttributeValues = _copyAttributeValuesCallback;
    callbacks.copyParameterizedAttributeNames = _copyParameterizedAttributeNamesCallback;
    callbacks.copyParameterizedAttributeValue = _copyParameterizedAttributeValueCallback;
    callbacks.copyMultipleAttributeValues = _copyMultipleAttributeValuesCallback;

    AXError err = systemWideServer
        ? _AXUIElementRegisterSystemWideServerWithRunLoop(&callbacks, NULL, CFRunLoopGetCurrent())
        : _AXUIElementRegisterServerWithRunLoop(&callbacks, NULL, CFRunLoopGetCurrent());
    if (err != kAXErrorSuccess) {
        NSLog(@"AXERROR[%d]: unable to start accessibility server", (int)err);
    }

    kUIAccessibilityGSEventFlagEventFallThru = 0x1000000;

    UIAccessibilityScreenChangedNotification = kUIAScreenChanged;
    UIAccessibilityLayoutChangedNotification = kUIALayoutChanged;
    UIAccessibilityGSEventReceivedNotification = kUIAGSEventReceived;
    UIAccessibilityScreenLockedNotification = kUIAScreenLocked;
    UIAccessibilityAlertNotification = kUIAAlert;
    UIAccessibilityWebPageLoadedNotification = kUIAWebPageLoaded;
    UIAccessibilityAnnouncementNotification = kUIAAnnouncement;
    UIAccessibilityElementScrolledByPageNotification = kUIAElementScrolledByPage;
    UIAccessibilityValueChangedNotification = kUIAValueChanged;
    UIAccessibilityAutoCorrectionMadeNotification = kUIAAutoCorrectionMade;
    UIAccessibilityKeyboardKeySelectedNotification = kUIAKeyboardKeySelected;
    UIAccessibilityAutoCorrectionDisplayedNotification = kUIAAutoCorrectionDisplayed;
    UIAccessibilityKeyboardChangedNotification = kUIAKeyboardChanged;
    UIAccessibilitySpringBoardReturnNotification = kUIASpringBoardReturn;
    UIAccessibilityElementMovedNotification = kUIAElementMoved;

    /* UIKit's public traits, then the private ones this framework exports. */
    UIAccessibilityTraitButton = kAXButtonTrait;
    UIAccessibilityTraitLink = kAXLinkTrait;
    UIAccessibilityTraitHeader = kAXHeaderTrait;
    UIAccessibilityTraitWebContent = kAXWebContentTrait;
    UIAccessibilityTraitTextEntry = kAXTextEntryTrait;
    UIAccessibilityTraitImage = kAXImageTrait;
    UIAccessibilityTraitSelected = kAXSelectedTrait;
    UIAccessibilityTraitPlaysSound = kAXPlaysSoundTrait;
    UIAccessibilityTraitKeyboardKey = kAXKeyboardKeyTrait;
    UIAccessibilityTraitStaticText = kAXStaticTextTrait;
    UIAccessibilityTraitSummaryElement = kAXSummaryElementTrait;
    UIAccessibilityTraitNotEnabled = kAXNotEnabledTrait;
    UIAccessibilityTraitPickerElement = kAXPickerElementTrait;
    UIAccessibilityTraitUpdatesFrequently = kAXUpdatesFrequentlyTrait;
    UIAccessibilityTraitIncremental = kAXIncrementalTrait;
    UIAccessibilityTraitHasTextCursor = kAXHasTextCursorTrait;
    UIAccessibilityTraitLaunchIcon = kAXLaunchIconTrait;
    UIAccessibilityTraitSearchField = kAXSearchFieldTrait;
    UIAccessibilityTraitStatusBarElement = kAXStatusBarElementTrait;
    UIAccessibilityTraitSecureTextField = kAXSecureTextFieldTrait;
    UIAccessibilityTraitUsesAutoCorrection = kAXUsesAutoCorrectionTrait;
    UIAccessibilityTraitUsesAutoCapitalization = kAXUsesAutoCapitalizationTrait;
    UIAccessibilityTraitPageControl = kAXPageControlTrait;
    UIAccessibilityTraitHighlighted = kAXHighlightedTrait;
    UIAccessibilityTraitOn = kAXOnTrait;
    UIAccessibilityTraitOff = kAXOffTrait;
    UIAccessibilityTraitSelectionDismissesItem = kAXSelectionDismissesItemTrait;
    UIAccessibilityTraitVisited = kAXVisitedTrait;
    UIAccessibilityTraitScrollable = kAXScrollableTrait;
    UIAccessibilityTraitSpacer = kAXSpacerTrait;
    UIAccessibilityTraitTableIndex = kAXTableIndexTrait;
    UIAccessibilityTraitMap = kAXMapTrait;
    UIAccessibilityTraitTextOperationsAvailable = kAXTextOperationsAvailableTrait;
    UIAccessibilityTraitDraggable = kAXDraggableTrait;
    UIAccessibilityTraitGesturePracticeRegion = kAXGesturePracticeRegionTrait;
    UIAccessibilityTraitPopupButton = kAXPopupButtonTrait;

    UIAccessibilityScrollToVisibleAction = kUIAActionScrollToVisible;
    UIAccessibilityIncrementAction = kUIAActionIncrement;
    UIAccessibilityDecrementAction = kUIAActionDecrement;
    UIAccessibilityScrollUpPageAction = kUIAActionScrollUpPage;
    UIAccessibilityScrollDownPageAction = kUIAActionScrollDownPage;
    /* As on 3GS: the exported Right/Left page action numbers are the opposite pairing of the
     * selectors -accessibilityPerformAction:withValue: maps them to. */
    UIAccessibilityScrollRightPageAction = kUIAActionScrollRightPage;
    UIAccessibilityScrollLeftPageAction = kUIAActionScrollLeftPage;
    UIAccessibilityActivateAction = kUIAActionActivate;
    UIAccessibilityStartStopToggleAction = kUIAActionStartStopToggle;

    _UIAccessibilitySetBroadcastCallback(_UIAccessibilityBroadcastNotificationFunction);
}

#pragma mark - Observer registry

void _UIAccessibilityIgnoreNextNotification(UIAccessibilityNotifications notification) {
    sNextIgnoredNotification = notification;
}

/* VOT2G: the 3GS loops below removed matches but still advanced the index, skipping the entry
 * that slid into the removed slot; these revisit that slot so every match is removed. */
void _UIAccessibilityRemoveFromNotificationCache(const void *element) {
    if (sObserverDictionary == NULL) {
        return;
    }
    CFIndex count = CFDictionaryGetCount(sObserverDictionary);
    const void **lists = (const void **)malloc((size_t)count * sizeof(void *));
    if (lists == NULL) {
        return;
    }
    CFDictionaryGetKeysAndValues(sObserverDictionary, NULL, lists);
    for (CFIndex i = 0; i < count; i++) {
        NSMutableArray *pairs = (NSMutableArray *)lists[i];
        NSInteger n = (NSInteger)[pairs count];
        for (NSInteger j = 0; j < n; j++) {
            if ([[pairs objectAtIndex:(NSUInteger)j] element] == (id)element) {
                [pairs removeObjectAtIndex:(NSUInteger)j];
                n--;
                j--;
            }
        }
    }
    free(lists);
}

void _UIAccessibilityRemoveObserverFromAllNotifications(AXObserverCookieRef observer) {
    if (sObserverDictionary == NULL) {
        return;
    }
    CFIndex count = CFDictionaryGetCount(sObserverDictionary);
    const void **lists = (const void **)malloc((size_t)count * sizeof(void *));
    if (lists == NULL) {
        return;
    }
    CFDictionaryGetKeysAndValues(sObserverDictionary, NULL, lists);
    for (CFIndex i = 0; i < count; i++) {
        NSMutableArray *pairs = (NSMutableArray *)lists[i];
        NSInteger n = (NSInteger)[pairs count];
        for (NSInteger j = 0; j < n; j++) {
            if ([[[pairs objectAtIndex:(NSUInteger)j] observer] isEqual:(id)observer]) {
                [pairs removeObjectAtIndex:(NSUInteger)j];
                n--;
                j--;
            }
        }
    }
    free(lists);
}

void _UIAccessibilityRemoveObserver(AXObserverCookieRef observer, const void *element, uint32_t notification) {
    if (sObserverDictionary == NULL) {
        return;
    }
    NSMutableArray *pairs = (NSMutableArray *)CFDictionaryGetValue(sObserverDictionary, (const void *)(uintptr_t)notification);
    if (pairs != nil) {
        NSAccessibilityObserverElementPair *pair = [[NSAccessibilityObserverElementPair allocWithZone:NULL] initWithObserver:(id)observer andElement:(id)element];
        [pairs removeObject:pair];
        [pair release];
    }
}

void _UIAccessibilityAddObserver(AXObserverCookieRef observer, const void *element, uint32_t notification) {
    NSMutableArray *pairs = nil;
    if (sObserverDictionary == NULL) {
        sObserverDictionary = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, &kCFTypeDictionaryValueCallBacks);
    }
    if (sObserverDictionary != NULL) {
        pairs = (NSMutableArray *)CFDictionaryGetValue(sObserverDictionary, (const void *)(uintptr_t)notification);
        if (pairs == nil) {
            pairs = [[NSMutableArray allocWithZone:NULL] init];
            CFDictionarySetValue(sObserverDictionary, (const void *)(uintptr_t)notification, pairs);
            [pairs release];
        }
    }
    NSAccessibilityObserverElementPair *pair = [[NSAccessibilityObserverElementPair allocWithZone:NULL] initWithObserver:(id)observer andElement:(id)element];
    if (![pairs containsObject:pair]) {
        [pairs addObject:pair];
    }
    [pair release];
}

void UIAccessibilityPostNotificationForObservedElement(id element, id observedElement, uint32_t notification, CFTypeRef data) {
    if (sObserverDictionary == NULL) {
        return;
    }
    if (element == nil) {
        element = UIApp;
    }
    NSMutableArray *pairs = (NSMutableArray *)CFDictionaryGetValue(sObserverDictionary, (const void *)(uintptr_t)notification);
    if (observedElement == nil) {
        observedElement = element;
    }
    if (pairs == nil) {
        return;
    }
    AXUIElementRef axElement = _createAXUIElementWithElement(element);
    AXUIElementRef axObserved;
    if (observedElement == element && axElement != NULL) {
        axObserved = (AXUIElementRef)CFRetain(axElement);
    } else {
        axObserved = _createAXUIElementWithElement(observedElement);
    }
    NSInteger n = (NSInteger)[pairs count];
    for (NSInteger i = 0; i < n; i++) {
        NSAccessibilityObserverElementPair *pair = [pairs objectAtIndex:(NSUInteger)i];
        if ([pair element] == element) {
            _AXUIElementPostNotificationForObservedElement((AXObserverCookieRef)[pair observer], notification, axObserved, axElement, data);
        }
    }
    /* VOT2G: guarded; the 3GS code released both unconditionally (a nil element would crash). */
    if (axElement != NULL) {
        CFRelease(axElement);
    }
    if (axObserved != NULL) {
        CFRelease(axObserved);
    }
}

void _UIAccessibilityBroadcastNotificationFunction(UIAccessibilityNotifications notification, void *argument) {
    if (notification == sNextIgnoredNotification) {
        sNextIgnoredNotification = 0;
        return;
    }
    if (![UIApp isSuspended] || [UIApp _accessibilityIsSystemWideServer]) {
        if (notification == UIAccessibilityElementMovedNotification) {
            /* VOT2G: the 3GS code broadcast this AXUIElement and never released it. */
            AXUIElementRef ax = _createAXUIElementWithElement((id)argument);
            _AXUIElementBroadcastNotification(notification, ax);
            if (ax != NULL) {
                CFRelease(ax);
            }
            return;
        }
        _AXUIElementBroadcastNotification(notification, (CFTypeRef)argument);
    }
}
