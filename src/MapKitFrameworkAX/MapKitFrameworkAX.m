#include "MKAXInternal.h"
#include "AXRuntime.h"

/* The armv6 rewrite of MapKitFramework.axbundle (3GS __text 0xf54-0x2340, the whole bundle: 16
 * classes, 8 categories), loaded by UIAccessibilityLoader into any process that has MapKit.framework
 * loaded (Maps).
 *
 * What it covers: the map itself (one "map" element per overlay view plus the annotation pins as its
 * children), pin and current-location labels ("<name>, <address>"), the pin callout as a container
 * (left view, title, subtitle, right view), street view, three-finger page scrolling of the map (the
 * scroll view moves by 1/2.5 of its visible size, clamped to the content, and announces "up" ...),
 * zooming at a point (a synthesized pinch event to MKMapView's -_zoomToNextLevel:event:, then
 * "zoom level N"), and moving the map to bring a focused element into view. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityAnnouncementNotification;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitImage;
extern UIAccessibilityTraits UIAccessibilityTraitMap;
extern UIAccessibilityTraits UIAccessibilityTraitUpdatesFrequently;
extern id UIAccessibilityObjectIvarForKey(const void *key);
extern void UIAccessibilitySetObjectIvarForKey(id value, const void *key);
extern void *accessibilityCreateRawFingerEvent(int handEventType, CGPoint location, uint32_t unused, void *eventRecord);
extern NSString *accessibilityUIKitLocalizedString(NSString *key);
extern CFTypeRef GSEventCreateWithEventRecord(const void *record);
extern void CFRelease(CFTypeRef cf);
extern void free(void *ptr);
extern CGFloat CGRectGetMinX(CGRect rect);
extern CGFloat CGRectGetMinY(CGRect rect);
extern bool CGRectEqualToRect(CGRect rect1, CGRect rect2);
extern bool CGRectIsEmpty(CGRect rect);
extern CGRect CGRectUnion(CGRect r1, CGRect r2);

/* CLLocationCoordinate2D (two doubles; encoded {?=dd} on the 3GS). */
typedef struct {
    double latitude;
    double longitude;
} MKAXCoordinate;

@interface UIView : NSObject
@end

@interface UIAccessibilityElement : NSObject {
    id _storage;
}
- (id)initWithAccessibilityContainer:(id)container;
- (id)accessibilityContainer;
- (void)setAccessibilityFrame:(CGRect)frame;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
@end

@interface NSObject (MKAXAppMessages)
- (CGRect)visibleBounds;
- (CGRect)bounds;
- (CGRect)accessibilityFrame;
- (UIAccessibilityTraits)accessibilityTraits;
- (NSString *)accessibilityHint;
- (NSString *)accessibilityValue;
- (CGRect)convertRect:(CGRect)rect toView:(id)view;
- (id)leftView;
- (id)rightView;
- (void)_zoomToNextLevel:(int)level event:(CFTypeRef)event;
- (float)_accessibilityScrollHeightDistance;
- (float)_accessibilityScrollWidthDistance;
- (id)_accessibilityScrollStatus;
- (void)_accessibilityHandleScrollUpdate;
- (void)_accessibilityScrollToFrame:(CGRect)frame forView:(id)view;
- (void)_accessibilityZoomAtPoint:(CGPoint)point zoomIn:(BOOL)zoomIn;
- (id)_accessibilityChildren;
- (BOOL)isAccessibilityElement;
- (id)accessibilityElementAtIndex:(NSInteger)index;
- (NSInteger)indexOfAccessibilityElement:(id)element;
- (NSInteger)accessibilityElementCount;
- (void)removeAnnotation:(id)annotation;
- (void)addAnnotation:(id)annotation;
- (id)_addViewForAnnotation:(id)annotation;
- (void)addSubview:(id)view;
- (void)_setCalloutView:(id)calloutView;
- (id)objectForKey:(id)key;
@end

MKAX_SAFE_CATEGORY_INTERFACE(MKMapViewAccessibility)
MKAX_SAFE_CATEGORY_INTERFACE(MKOverlayViewAccessibility)
MKAX_SAFE_CATEGORY_INTERFACE(MKScrollViewAccessibility)
MKAX_SAFE_CATEGORY_INTERFACE(MKPinAnnotationViewAccessibility)
MKAX_SAFE_CATEGORY_INTERFACE(MKUserLocationViewAccessibility)
MKAX_SAFE_CATEGORY_INTERFACE(MKAnnotationViewAccessibility)
MKAX_SAFE_CATEGORY_INTERFACE(MKStreetViewAccessibility)

/* Private (nm: b): the direction of the last page scroll (1 up, 2 down, 3 left, 4 right), for the
 * scroll announcement. */
static int _ScrollType = 0;

#pragma mark - AXMapKitGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside Maps. */
static void _MKAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MKAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

@interface AXMapKitGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXMapKitGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MKAX_TRACE(@"VOT2G: +[AXMapKitGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _MKAXInstallSafeCategory(@"MKMapViewAccessibility");
        _MKAXInstallSafeCategory(@"MKOverlayViewAccessibility");
        _MKAXInstallSafeCategory(@"MKUserLocationViewAccessibility");
        _MKAXInstallSafeCategory(@"MKPinAnnotationViewAccessibility");
        _MKAXInstallSafeCategory(@"MKAnnotationViewAccessibility");
        _MKAXInstallSafeCategory(@"MKStreetViewAccessibility");
        _MKAXInstallSafeCategory(@"MKScrollViewAccessibility");
    }
}

@end

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MapKitFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - MKMapView and MKPinAnnotationView (empty categories, see MKAXEmptyCategories.c)

@implementation MKMapViewAccessibility

+ (void)_initializeSafeCategory {
    MKAX_INSTALL_ON(@"MKMapView");
}

@end

@implementation MKMapViewAccessibility_super
@end

@implementation MKPinAnnotationViewAccessibility

+ (void)_initializeSafeCategory {
    MKAX_INSTALL_ON(@"MKPinAnnotationView");
}

@end

@implementation MKPinAnnotationViewAccessibility_super
@end

#pragma mark - NSObject (NSObjectMKScrollViewAccessibility)

/* Empty defaults on NSObject (3GS 0x1088-0x10b8): declare MKMapView's methods the scroll category
 * sends. MKMapView's own implementations override them. */
@implementation NSObject (NSObjectMKScrollViewAccessibility)

- (MKAXCoordinate)convertPoint:(CGPoint)point toCoordinateFromView:(id)view {
    (void)point;
    (void)view;
    MKAXCoordinate zero = {0.0, 0.0};
    return zero;
}

- (void)setCenterCoordinate:(MKAXCoordinate)coordinate animated:(BOOL)animated {
    (void)coordinate;
    (void)animated;
}

- (void)_setScrollViewOffset:(CGPoint)offset {
    (void)offset;
}

@end

#pragma mark - MKScrollView (page scrolling)

@implementation MKScrollViewAccessibility (SafeCategory)

- (BOOL)_accessibilityShouldAnimateScroll {
    return YES;
}

/* 40 points lower than the scroll view's own frame (3GS 0x11ac: y + 40). */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    frame.origin.y += 40.0f;
    return frame;
}

- (float)_accessibilityScrollHeightDistance {
    return [self visibleBounds].size.height / 2.5f;
}

- (float)_accessibilityScrollWidthDistance {
    return [self visibleBounds].size.width / 2.5f;
}

- (id)_accessibilityScrollStatus {
    NSString *key;
    switch (_ScrollType) {
    case 1: key = @"up.scroll"; break;
    case 2: key = @"down.scroll"; break;
    case 3: key = @"left.scroll"; break;
    case 4: key = @"right.scroll"; break;
    default: return nil;
    }
    return accessibilityLocalizedString(key);
}

/* Announce the direction, then the scroll sound. */
- (void)_accessibilityHandleScrollUpdate {
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [self _accessibilityScrollStatus]);
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, (void *)kAXAnnouncementTypeScrollSound);
}

/* The four page scrolls (3GS 0x12d8, 0x1960, 0x1a30, 0x1b3c, from the disassembly): the map's
 * scroll offset moves by one scroll distance; up and right clamp at 0, left and down at the content
 * size minus one distance and only scroll when the content is larger than the visible bounds; the
 * map then re-tiles. The unused distance call of the left and down scrolls is kept. */
- (void)accessibilityScrollLeftPage {
    _ScrollType = 3;
    id map = [self safeValueForKey:@"__delegate"];
    CGRect bounds = [self visibleBounds];
    (void)[self _accessibilityScrollHeightDistance];
    CGSize content = [[self safeValueForKey:@"_contentSize"] sizeValue];
    if (content.width > bounds.size.width) {
        float distance = [self _accessibilityScrollWidthDistance];
        float x = (float)CGRectGetMinX(bounds) + distance;
        float limit = content.width - distance;
        [map _setScrollViewOffset:CGPointMake(x <= limit ? x : limit, bounds.origin.y)];
        [map safeValueForKey:@"updateTiling"];
    }
    [self _accessibilityHandleScrollUpdate];
}

- (void)accessibilityScrollUpPage {
    _ScrollType = 1;
    id map = [self safeValueForKey:@"__delegate"];
    CGRect bounds = [self visibleBounds];
    float y = (float)CGRectGetMinY(bounds) - [self _accessibilityScrollHeightDistance];
    [map _setScrollViewOffset:CGPointMake(bounds.origin.x, y < 0.0f ? 0.0f : y)];
    [map safeValueForKey:@"updateTiling"];
    [self _accessibilityHandleScrollUpdate];
}

- (void)accessibilityScrollDownPage {
    _ScrollType = 2;
    id map = [self safeValueForKey:@"__delegate"];
    CGRect bounds = [self visibleBounds];
    (void)[self _accessibilityScrollHeightDistance];
    CGSize content = [[self safeValueForKey:@"_contentSize"] sizeValue];
    if (content.height > bounds.size.height) {
        float distance = [self _accessibilityScrollHeightDistance];
        float y = (float)CGRectGetMinY(bounds) + distance;
        float limit = content.height - distance;
        [map _setScrollViewOffset:CGPointMake(bounds.origin.x, y <= limit ? y : limit)];
        [map safeValueForKey:@"updateTiling"];
    }
    [self _accessibilityHandleScrollUpdate];
}

- (void)accessibilityScrollRightPage {
    _ScrollType = 4;
    id map = [self safeValueForKey:@"__delegate"];
    CGRect bounds = [self visibleBounds];
    float x = (float)CGRectGetMinX(bounds) - [self _accessibilityScrollWidthDistance];
    [map _setScrollViewOffset:CGPointMake(x < 0.0f ? 0.0f : x, bounds.origin.y)];
    [map safeValueForKey:@"updateTiling"];
    [self _accessibilityHandleScrollUpdate];
}

/* Bringing an element into view centres the map on it (without animation) instead of scrolling,
 * unless the element is the map itself (3GS 0x17e8). */
- (void)_accessibilityScrollToFrame:(CGRect)frame forView:(id)view {
    id map = [self safeValueForKey:@"__delegate"];
    if (![map isKindOfClass:NSClassFromString(@"MKMapView")]) {
        [super _accessibilityScrollToFrame:frame forView:view];
        return;
    }
    if (CGRectEqualToRect([map accessibilityFrame], frame)) {
        return;
    }
    if (view != nil) {
        frame = [view convertRect:[view bounds] toView:self];
    }
    CGPoint center = CGPointMake(frame.size.width * 0.5f + frame.origin.x, frame.size.height * 0.5f + frame.origin.y);
    MKAXCoordinate coordinate = [map convertPoint:center toCoordinateFromView:self];
    [map setCenterCoordinate:coordinate animated:NO];
}

@end

@implementation MKScrollViewAccessibility

+ (void)_initializeSafeCategory {
    MKAX_INSTALL_ON(@"MKScrollView");
}

@end

@implementation MKScrollViewAccessibility_super
@end

#pragma mark - MKOverlayView (the map's content view)

@implementation MKOverlayViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityChildren] objectAtIndex:(NSUInteger)index];
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[self _accessibilityChildren] count];
}

- (void)accessibilityZoomOutAtPoint:(CGPoint)point {
    [self _accessibilityZoomAtPoint:point zoomIn:NO];
}

- (void)accessibilityZoomInAtPoint:(CGPoint)point {
    [self _accessibilityZoomAtPoint:point zoomIn:YES];
}

/* A synthesized hand event (type 6) at the point goes to the MKMapView three superviews up with
 * -_zoomToNextLevel:event: (level 0 to zoom in, 1 to zoom out; 3GS 0x13ec), then "zoom level <n>"
 * (UIKit.axbundle's zoom.level string) is announced. */
- (void)_accessibilityZoomAtPoint:(CGPoint)point zoomIn:(BOOL)zoomIn {
    id map = [[[self safeValueForKey:@"superview"] safeValueForKey:@"superview"] safeValueForKey:@"superview"];
    void *record = accessibilityCreateRawFingerEvent(6, point, 0, NULL);
    CFTypeRef event = GSEventCreateWithEventRecord(record);
    free(record);
    int level = (unsigned int)(signed char)zoomIn > 1 ? 0 : 1 - zoomIn;
    MKAX_TRACE(@"VOT2G: map zoom %s at (%.0f, %.0f)", zoomIn ? "in" : "out", (double)point.x, (double)point.y);
    [map _zoomToNextLevel:level event:event];
    CFRelease(event);
    int zoomLevel = [[map safeValueForKey:@"_roundedZoomLevel"] intValue];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                    [NSString stringWithFormat:accessibilityUIKitLocalizedString(@"zoom.level"), zoomLevel]);
}

/* Any annotation or subview change drops the cached children. */
- (void)removeAnnotation:(id)annotation {
    [super removeAnnotation:annotation];
    UIAccessibilitySetObjectIvarForKey(nil, self);
}

- (void)addAnnotation:(id)annotation {
    [super addAnnotation:annotation];
    UIAccessibilitySetObjectIvarForKey(nil, self);
}

- (id)_addViewForAnnotation:(id)annotation {
    id view = [super _addViewForAnnotation:annotation];
    UIAccessibilitySetObjectIvarForKey(nil, self);
    return view;
}

- (void)addSubview:(id)view {
    [super addSubview:view];
    UIAccessibilitySetObjectIvarForKey(nil, self);
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

/* The annotation views, then one "map" element with the MKMapView's frame (the map view is the
 * nearest MKMapView superview, or the overlay itself). Cached per overlay. */
- (id)_accessibilityChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        id map = self;
        for (id view = [self safeValueForKey:@"superview"]; view != nil; view = [view safeValueForKey:@"superview"]) {
            if ([view isKindOfClass:NSClassFromString(@"MKMapView")]) {
                map = view;
                break;
            }
        }
        id annotations = [[self safeValueForKey:@"_internal"] safeValueForKey:@"annotationsToViews"];
        for (id annotation in annotations) {
            [children addObject:[annotations objectForKey:annotation]];
        }
        UIAccessibilityElement *element = [[UIAccessibilityElement alloc] initWithAccessibilityContainer:self];
        [element setAccessibilityFrame:[map accessibilityFrame]];
        [element setAccessibilityTraits:UIAccessibilityTraitMap];
        [children addObject:element];
        [element release];
    }
    return children;
}

@end

@implementation MKOverlayViewAccessibility

+ (void)_initializeSafeCategory {
    MKAX_INSTALL_ON(@"MKOverlayView");
}

@end

@implementation MKOverlayViewAccessibility_super
@end

#pragma mark - MKUserLocationView and MKAnnotationView (pins)

@implementation MKUserLocationViewAccessibility

+ (void)_initializeSafeCategory {
    MKAX_INSTALL_ON(@"MKUserLocationView");
}

@end

@implementation MKUserLocationViewAccessibility_super
@end

@implementation MKUserLocationViewAccessibility (SafeCategory)

/* "<name>, <address>, " of the search result the location pin shows. */
- (NSString *)accessibilityLabel {
    id result = [self safeValueForKey:@"_searchResult"];
    NSMutableString *label = [NSMutableString string];
    id name = [result safeValueForKey:@"name"];
    if (name != nil) {
        [label appendFormat:@"%@, ", name];
    }
    id address = [result safeValueForKey:@"singleLineAddress"];
    if (address != nil) {
        [label appendFormat:@"%@, ", address];
    }
    return label;
}

@end

@implementation MKAnnotationViewAccessibility (SafeCategory)

/* "<title>, <address>" of the pin's search result. */
- (NSString *)accessibilityLabel {
    id result = [self safeValueForKey:@"_searchResult"];
    NSMutableString *label = [NSMutableString string];
    id title = [result safeValueForKey:@"displayTitle"];
    if ([title length] != 0) {
        [label appendFormat:@"%@, ", title];
    }
    id address = [result safeValueForKey:@"singleLineAddress"];
    if ([address length] != 0) {
        [label appendFormat:@"%@", address];
    }
    return label;
}

/* A pin is an element only while it has no callout; with its callout up it is a container. */
- (BOOL)isAccessibilityElement {
    return [self safeValueForKey:@"_calloutView"] == nil;
}

- (NSString *)accessibilityHint {
    return accessibilityLocalizedString(@"map.pin.hint");
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    if (![self isAccessibilityElement]) {
        return [[self _accessibilityChildren] objectAtIndex:(NSUInteger)index];
    }
    return [super accessibilityElementAtIndex:index];
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    if (![self isAccessibilityElement]) {
        return (NSInteger)[[self _accessibilityChildren] indexOfObject:element];
    }
    return [super indexOfAccessibilityElement:element];
}

- (NSInteger)accessibilityElementCount {
    if (![self isAccessibilityElement]) {
        return (NSInteger)[[self _accessibilityChildren] count];
    }
    return [super accessibilityElementCount];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

- (void)_setCalloutView:(id)calloutView {
    [super _setCalloutView:calloutView];
    UIAccessibilitySetObjectIvarForKey(nil, self);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* The callout's left view, non-empty title and subtitle, and right view. Cached per pin. */
- (id)_accessibilityChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        id callout = [self safeValueForKey:@"_calloutView"];
        id left = [callout leftView];
        if (left != nil) {
            [children addObject:left];
        }
        id title = [callout safeValueForKey:@"_title"];
        if (title != nil && !CGRectIsEmpty([title accessibilityFrame])) {
            [children addObject:title];
        }
        id subtitle = [callout safeValueForKey:@"_subtitle"];
        if (subtitle != nil && !CGRectIsEmpty([subtitle accessibilityFrame])) {
            [children addObject:subtitle];
        }
        id right = [callout rightView];
        if (right != nil) {
            [children addObject:right];
        }
    }
    return children;
}

/* With the callout up, the pin's frame includes it. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    if (![self isAccessibilityElement]) {
        frame = CGRectUnion(frame, [[self safeValueForKey:@"_calloutView"] accessibilityFrame]);
    }
    return frame;
}

@end

@implementation MKAnnotationViewAccessibility

+ (void)_initializeSafeCategory {
    MKAX_INSTALL_ON(@"MKAnnotationView");
}

@end

@implementation MKAnnotationViewAccessibility_super
@end

#pragma mark - MKStreetView

@implementation MKStreetViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitImage;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"street.view.label");
}

@end

@implementation MKStreetViewAccessibility

+ (void)_initializeSafeCategory {
    MKAX_INSTALL_ON(@"MKStreetView");
}

@end

@implementation MKStreetViewAccessibility_super
@end

#pragma mark - MapAccessibilityMockView

/* An element standing in for a view (it forwards label, value, hint and frame, and adds the
 * updates-frequently trait). The 3GS bundle defines it but nothing in the bundle creates one. */
@interface MapAccessibilityMockView : UIAccessibilityElement {
    UIView *_view;
}
@property (nonatomic, retain) UIView *view;
@end

@implementation MapAccessibilityMockView

@synthesize view = _view;

- (NSString *)accessibilityHint {
    return [_view accessibilityHint];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [_view accessibilityTraits] | UIAccessibilityTraitUpdatesFrequently;
}

- (NSString *)accessibilityValue {
    return [_view accessibilityValue];
}

- (NSString *)accessibilityLabel {
    return [_view accessibilityLabel];
}

/* The view's frame, or the container's when the view's is empty. */
- (CGRect)accessibilityFrame {
    CGRect frame = [_view accessibilityFrame];
    if (CGRectIsEmpty(frame)) {
        frame = [[self accessibilityContainer] accessibilityFrame];
    }
    return frame;
}

- (void)dealloc {
    [_view release];
    [super dealloc];
}

@end
