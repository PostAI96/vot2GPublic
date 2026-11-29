#include "UIAInternal.h"

/* Safe category installed on UIKit's UIAccessibilityElement by _UIAccessibilityStart(), plus the
 * UITableViewCell stub and the raw finger-event builder the .axbundles use to synthesize touches. */

@implementation UIAccessibilityElementSuperCategory

+ (void)_initializeSafeCategory {
    [self installCategoryOnClassNamed:@"UIAccessibilityElement"];
}

@end

@implementation UIAccessibilityElementSuperCategory_super
@end

@implementation UIAccessibilityElementSuperCategory (SuperCategory)

- (void)accessibilityZoomOutAtPoint:(CGPoint)point {
    [[self accessibilityContainer] accessibilityZoomOutAtPoint:point];
}

- (void)accessibilityZoomInAtPoint:(CGPoint)point {
    [[self accessibilityContainer] accessibilityZoomInAtPoint:point];
}

- (NSString *)description {
    return [NSString stringWithFormat:@"%@ [%x] %@ %@", [self class], (unsigned int)(uintptr_t)self,
            [self accessibilityLabel], NSStringFromCGRect([self accessibilityFrame])];
}

- (id)_accessibilityPreviousElementsWithCount:(unsigned long)count {
    return [[self _accessibilityParentView] _accessibilityPreviousElementsWithCount:count];
}

- (id)_accessibilityNextElementsWithCount:(unsigned long)count {
    return [[self _accessibilityParentView] _accessibilityNextElementsWithCount:count];
}

- (id)_accessibilityParentView {
    Class viewClass = [UIView class];
    id node = self;
    do {
        if ([node isKindOfClass:viewClass]) {
            return node;
        }
        node = [node accessibilityContainer];
    } while (node != nil);
    return nil;
}

- (void)dealloc {
    [self _accessibilityUnregister];
    [super dealloc];
}

- (id)initWithAccessibilityContainer:(id)container {
    self = [super init];
    if (self != nil) {
        if (container == nil) {
            [self release];
            NSLog(@"ERROR: UIAccessibilityElement initialized with nil container");
            return nil;
        }
        [self setAccessibilityContainer:container];
        [self setIsAccessibilityElement:YES];
        _UIAccessibilityAddToElementCache(self);
    }
    return self;
}

- (id)init {
    [NSException raise:@"Use initWithParent:" format:@"Use initWithParent:"];
    return nil;
}

@end

@implementation UITableViewCell (UIAccessibility)

- (id)accessibilityTableViewCellText {
    return nil;
}

@end

/* 0x70-byte GSEventRecord for a kGSEventHand (3001) event: the 0x34-byte header followed by
 * 0x3c bytes of hand info. Offsets are those the 3GS function writes. */
enum {
    kUIAFingerRecordSize = 0x70,
    kUIAFingerInfoSize = 0x3c,
    kUIAOffType = 0x00,
    kUIAOffWindowLocationX = 0x10,
    kUIAOffWindowLocationY = 0x14,
    kUIAOffTimestamp = 0x1c,
    kUIAOffInfoSize = 0x30,
    kUIAOffHandType = 0x34,
    kUIAOffDeltaX = 0x38,
    kUIAOffPathCount = 0x3a,
    kUIAOffPathIndex = 0x55,
    kUIAOffPathIdentity = 0x58,
    kUIAOffPathProximity = 0x59,
    kUIAOffPathPressure = 0x5a,
    kUIAOffPathMajorRadius = 0x5c,
    kUIAOffPathLocationX = 0x64,
    kUIAOffPathLocationY = 0x68,
    kUIAOffPathWindow = 0x6c
};

static inline void _put8(uint8_t *record, unsigned off, uint8_t v) { record[off] = v; }
static inline void _put16(uint8_t *record, unsigned off, uint16_t v) { memcpy(record + off, &v, sizeof(v)); }
static inline void _put32(uint8_t *record, unsigned off, uint32_t v) { memcpy(record + off, &v, sizeof(v)); }
static inline void _putFloat(uint8_t *record, unsigned off, float v) { memcpy(record + off, &v, sizeof(v)); }

void *accessibilityCreateRawFingerEvent(int handEventType, CGPoint location, uint32_t unused, void *eventRecord) {
    (void)unused;
    uint8_t fresh[kUIAFingerRecordSize];
    uint8_t *record = (uint8_t *)eventRecord;

    if (record == NULL) {
        memset(fresh, 0, sizeof(fresh));
        _put32(fresh, kUIAOffType, kGSEventHand);
        _putFloat(fresh, kUIAOffWindowLocationX, location.x);
        _putFloat(fresh, kUIAOffWindowLocationY, location.y);
        uint64_t timestamp = GSCurrentEventTimestamp();
        memcpy(fresh + kUIAOffTimestamp, &timestamp, sizeof(timestamp));
        _put32(fresh, kUIAOffInfoSize, kUIAFingerInfoSize);
        _put16(fresh, kUIAOffDeltaX, 1);
        _put8(fresh, kUIAOffPathIndex, 1);
        _put8(fresh, kUIAOffPathIdentity, 4);
        _put8(fresh, kUIAOffPathProximity, 2);
        _putFloat(fresh, kUIAOffPathLocationX, location.x);
        _putFloat(fresh, kUIAOffPathLocationY, location.y);
        GSEventRef probe = GSEventCreateWithEventRecord(fresh);
        _put32(fresh, kUIAOffPathWindow, (uint32_t)(uintptr_t)GSEventGetWindow(probe));
        CFRelease(probe);
        record = fresh;
    }

    if (handEventType == 1 || handEventType == 2) { /* finger down / dragged */
        _put16(record, kUIAOffPathCount, 1);
        _putFloat(record, kUIAOffPathMajorRadius, 5.0f);
        _put8(record, kUIAOffPathPressure, 2);
    } else {
        _put8(record, kUIAOffPathPressure, 0);
        _putFloat(record, kUIAOffPathMajorRadius, 0.0f);
        _put16(record, kUIAOffPathCount, 0);
    }
    _put32(record, kUIAOffHandType, (uint32_t)handEventType);

    void *copy = malloc(kUIAFingerRecordSize);
    memcpy(copy, record, kUIAFingerRecordSize);
    return copy;
}
