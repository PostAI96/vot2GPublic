#include "MAPSAXInternal.h"

/* The armv6 rewrite of Maps.axbundle (3GS __text 0x1250-0x2cc0, the whole bundle: 43 classes, 22
 * categories), loaded by UIAccessibilityLoader into Maps.app.
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * application.name ("Maps" in English) instead of UIKit.axbundle's generic bundle-id fallback.
 * The rest covers the map controller (dropped-pin announcements, reverse geocoding of a tapped
 * coordinate, screen and layout changes), the directions mode and step arrows (car / bus / walking,
 * back / forward), directions and route rows, the distance/time view, the search and address text
 * fields (layout changes as their right views change), the history list (search, location,
 * directions and contact entries), the tracking button, the settings (page curl) view hiding the map
 * behind it, and Street View keeping its navigation bar. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityAnnouncementNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern void UIAccessibilitySetObjectIvarForKey(CFTypeRef value, const void *key);
extern id UIAccessibilityObjectIvarForKey(const void *key);
extern id UIApp;

/* WebKit's localized strings (the history row prefixes come from Maps' own WebKit-style strings). */
extern NSString *WebLocalizedString(void *bundle, const char *key);

/* AddressBook (private C API) and AddressBookUI, as the 3GS calls them. */
extern const int kABCAddressProperty;
extern CFStringRef ABCRecordCopyCompositeName(void *record);
extern CFTypeRef ABCRecordCopyValue(void *record, int property);
extern int ABCMultiValueIndexForIdentifier(CFTypeRef multiValue, int identifier);
extern CFStringRef ABCMultiValueGetLabelAtIndex(CFTypeRef multiValue, int index);
extern CFStringRef ABCCopyLocalizedPropertyOrLabel(CFStringRef label);
extern NSString *ABCreateStringWithAddressDictionary(NSDictionary *address, BOOL addCountryName);

/* CLLocationCoordinate2D (an anonymous struct, encoded {?=dd}). */
typedef struct {
    double latitude;
    double longitude;
} MAPSAXCoordinate;

@interface UIResponder : NSObject
@end

@interface UIView : UIResponder
- (UIView *)superview;
@end

@interface UIKeyboard : UIView
+ (id)activeKeyboard;
@end

@interface UITableViewCell : UIView
@end

@interface MKReverseGeocoder : NSObject
- (id)initWithCoordinate:(MAPSAXCoordinate)coordinate;
- (void)setDelegate:(id)delegate;
- (void)start;
@end

@interface NSObject (MAPSAXAppMessages)
- (BOOL)isAccessibilityElement;
- (BOOL)resignFirstResponder;
- (BOOL)becomeFirstResponder;
- (id)accessibilityIdentification;
- (void)setAccessibilityLabel:(id)label;
- (BOOL)viewIsDescendantOfKindOfClass:(Class)aClass;
- (CGFloat)alpha;
- (BOOL)isHidden;
- (id)rightView;
- (id)subLocality;
- (NSDictionary *)addressDictionary;
- (BOOL)isValid;
- (void *)record;
- (int)addressID;
- (void)setNavigationBarHidden:(BOOL)hidden;
- (void)setTrackingEnabled:(BOOL)enabled;
- (void)buttonBarDidChangeSettingsViewEnable:(id)buttonBar;
- (void)_transitionToMapAndSearchMode:(int)mode fromController:(id)controller;
- (void)_dropPinsForSearchResults:(id)results scrollToResults:(BOOL)scroll;
- (void)startButtonClicked;
- (void)directionStepChanged:(id)step;
- (void)removeRightViews;
- (void)showRightViewForEditing;
- (void)showClearButton;
- (void)showRightViewIfEmpty;
- (void)showRightView;
+ (id)standardTextFieldWithFrame:(CGRect)frame;
- (void)layoutToFitSize:(CGSize)size;
- (void)viewDidAppear:(BOOL)animated;
@end

MAPSAX_SAFE_CATEGORY_INTERFACE(ApplicationAccessibility)

#pragma mark - Application (the app's UIApplication subclass)

@implementation ApplicationAccessibility (SafeCategory)

/* The map controller's button bar has its settings (page curl) view up. */
- (BOOL)accessibilityIsSettingsViewVisible {
    return [[[[self safeValueForKey:@"mapController"] safeValueForKey:@"_buttonBar"]
        safeValueForKey:@"isSettingsViewEnabled"] boolValue];
}

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"application.name");
    MAPSAX_TRACE(@"VOT2G: -[Application accessibilityLabel] (Maps.axbundle) -> %@", label);
    return label;
}

@end

@implementation ApplicationAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"Application");
}

@end

@implementation ApplicationAccessibility_super
@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.Maps.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - UIView (AXMapsGlueCategory)

/* YES when the view or one of its superviews is a kind of aClass. */
@implementation UIView (AXMapsGlueCategory)

- (BOOL)viewIsDescendantOfKindOfClass:(Class)aClass {
    UIView *view = self;
    while (view != nil) {
        if ([view isKindOfClass:aClass]) {
            return YES;
        }
        view = [view superview];
    }
    return NO;
}

@end

#pragma mark - AXMapsGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the app.
 * As on the 3GS, SettingsViewAccessibility is not in the install list, so it is never installed. */
static void _MAPSAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MAPSAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass, and the failover target of Application, MapController and
 * ButtonBar. +accessibilityBundles: AddressBookUI's and MapKit's .axbundles as well (the array
 * stops at the first framework that is not loaded). */
@interface AXMapsGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXMapsGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.MapKit"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MAPSAX_TRACE(@"VOT2G: +[AXMapsGlue accessibilityInitializeBundle] in %@",
                     [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"Application"];
        [_Failover handleFailoversForClassNamed:@"MapController"];
        [_Failover handleFailoversForClassNamed:@"ButtonBar"];
        _MAPSAXInstallSafeCategory(@"UIMapsNavigationButtonAccessibility");
        _MAPSAXInstallSafeCategory(@"MapsMKMapViewAccessibility");
        _MAPSAXInstallSafeCategory(@"ApplicationAccessibility");
        _MAPSAXInstallSafeCategory(@"NotePadAccessibility");
        _MAPSAXInstallSafeCategory(@"UIMapsButtonAccessibility");
        _MAPSAXInstallSafeCategory(@"UIMapsViewAccessibility");
        _MAPSAXInstallSafeCategory(@"TrackingButtonAccessibility");
        _MAPSAXInstallSafeCategory(@"MapControllerAccessibility");
        _MAPSAXInstallSafeCategory(@"UIMapsSegmentAccessibility");
        _MAPSAXInstallSafeCategory(@"DirectionsStartEndTableViewCellAccessibility");
        _MAPSAXInstallSafeCategory(@"RouteStartStepViewAccessibility");
        _MAPSAXInstallSafeCategory(@"DirectionsTableViewCellAccessibility");
        _MAPSAXInstallSafeCategory(@"DirectionsHeaderTableViewCellAccessibility");
        _MAPSAXInstallSafeCategory(@"SearchBarAccessibility");
        _MAPSAXInstallSafeCategory(@"UIMapsTextFieldAccessibility");
        _MAPSAXInstallSafeCategory(@"HistoryItemTableViewCellAccessibility");
        _MAPSAXInstallSafeCategory(@"ButtonBarAccessibility");
        _MAPSAXInstallSafeCategory(@"LabelListViewAccessibility");
        _MAPSAXInstallSafeCategory(@"TransitRouteStepViewAccessibility");
        _MAPSAXInstallSafeCategory(@"StreetViewNavigationControllerAccessibility");
        MAPSAX_TRACE(@"VOT2G: Maps.axbundle initialised: failover %p, app label %@", _Failover,
                     accessibilityLocalizedString(@"application.name"));
    }
}

@end

#pragma mark - Safe category declarations

MAPSAX_SAFE_CATEGORY_INTERFACE(MapsMKMapViewAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(NotePadAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(UIMapsNavigationButtonAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(UIMapsButtonAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(UIMapsViewAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(MapControllerAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(UIMapsSegmentAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(RouteStartStepViewAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(DirectionsStartEndTableViewCellAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(DirectionsHeaderTableViewCellAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(DirectionsTableViewCellAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(SettingsViewAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(UIMapsTextFieldAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(SearchBarAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(HistoryItemTableViewCellAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(ButtonBarAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(TrackingButtonAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(LabelListViewAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(TransitRouteStepViewAccessibility)
MAPSAX_SAFE_CATEGORY_INTERFACE(StreetViewNavigationControllerAccessibility)

#pragma mark - MKMapView, NotePad, buttons and views

/* MapsMKMapViewAccessibility (SafeCategory) is empty on the 3GS (MAPSAXEmptyCategories.c). */
@implementation MapsMKMapViewAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"MKMapView");
}

@end

@implementation MapsMKMapViewAccessibility_super
@end

static BOOL _MAPSAXSettingsViewVisible(void) {
    return [[UIApp safeValueForKey:@"accessibilityIsSettingsViewVisible"] boolValue];
}

/* The map's note pad is hidden from VoiceOver while the settings (page curl) view is up. */
@implementation NotePadAccessibility (SafeCategory)

- (BOOL)_accessibilityIgnoresMouseEvents {
    return _MAPSAXSettingsViewVisible();
}

- (BOOL)isAccessibilityElement {
    if (_MAPSAXSettingsViewVisible()) {
        return NO;
    }
    return [super isAccessibilityElement];
}

@end

@implementation NotePadAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"NotePad");
}

@end

@implementation NotePadAccessibility_super
@end

@implementation UIMapsNavigationButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"swapDirectionsButton"]) {
        return accessibilityLocalizedString(@"swap.start.end");
    }
    return [super accessibilityLabel];
}

@end

@implementation UIMapsNavigationButtonAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"UINavigationButton");
}

@end

@implementation UIMapsNavigationButtonAccessibility_super
@end

@implementation UIMapsButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"settingsButton"]) {
        return accessibilityLocalizedString(@"settings.button");
    }
    return [super accessibilityLabel];
}

@end

@implementation UIMapsButtonAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"UIButton");
}

@end

@implementation UIMapsButtonAccessibility_super
@end

/* The directions' distance and time view is one element: "<distance>, <time>" format. */
@implementation UIMapsViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    if ([[self accessibilityIdentification] isEqualToString:@"distanceTimeView"]) {
        return YES;
    }
    return [super isAccessibilityElement];
}

- (NSString *)accessibilityLabel {
    if (![[self accessibilityIdentification] isEqualToString:@"distanceTimeView"]) {
        return [super accessibilityLabel];
    }
    NSArray *subviews = [self safeValueForKey:@"subviews"];
    if ([subviews count] > 1) {
        id first = [[subviews objectAtIndex:0] accessibilityLabel];
        id second = [[subviews objectAtIndex:1] accessibilityLabel];
        if (first != nil && second != nil) {
            return [NSString stringWithFormat:accessibilityLocalizedString(@"distance.time.format"), first, second];
        }
    }
    return nil;
}

@end

@implementation UIMapsViewAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"UIView");
}

@end

@implementation UIMapsViewAccessibility_super
@end

#pragma mark - MapController

@implementation MapControllerAccessibility (SafeCategory)

- (void)reverseGeocoder:(id)geocoder didFailWithError:(id)error {
}

- (void)setTrackingEnabled:(BOOL)enabled {
    [super setTrackingEnabled:enabled];
}

- (void)buttonBarDidChangeSettingsViewEnable:(id)buttonBar {
    [super buttonBarDidChangeSettingsViewEnable:buttonBar];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)_transitionToMapAndSearchMode:(int)mode fromController:(id)controller {
    [super _transitionToMapAndSearchMode:mode fromController:controller];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* Reverse-geocode a coordinate; the geocoder and, when found, its "address" are kept in the
 * controller's AX dictionary. VOT2G: the 3GS returned whatever -release left in r0 (the method is
 * typed id); this returns nil. */
- (id)_accessibilityPerformSearchForCoordinate:(MAPSAXCoordinate)coordinate {
    MKReverseGeocoder *geocoder = [[MKReverseGeocoder alloc] initWithCoordinate:coordinate];
    [geocoder setDelegate:self];
    [geocoder start];
    NSMutableDictionary *storage = UIAccessibilityObjectIvarForKey(self);
    if (storage == nil) {
        storage = [[NSMutableDictionary allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(storage, self);
        [storage release];
    }
    [storage setObject:geocoder forKey:@"reverseDecoder"];
    [geocoder release];
    return nil;
}

/* "<sub-locality> <address>". */
- (void)reverseGeocoder:(id)geocoder didFindPlacemark:(id)placemark {
    NSMutableString *address = [NSMutableString string];
    id subLocality = [placemark subLocality];
    if ([subLocality length] != 0) {
        [address appendString:subLocality];
    }
    NSString *street = ABCreateStringWithAddressDictionary([placemark addressDictionary], YES);
    if ([street length] != 0) {
        if ([address length] != 0) {
            [address appendString:@" "];
        }
        [address appendString:street];
    }
    if ([address length] != 0) {
        [UIAccessibilityObjectIvarForKey(self) setObject:address forKey:@"address"];
    }
}

/* "<n> pin(s) dropped" after a search. */
- (void)_dropPinsForSearchResults:(id)results scrollToResults:(BOOL)scroll {
    [super _dropPinsForSearchResults:results scrollToResults:scroll];
    id list = [results safeValueForKey:@"results"];
    if ([list isKindOfClass:[NSArray class]]) {
        int count = (int)[list count];
        if (count > 0) {
            NSString *key = count == 1 ? @"dropped.pins.announcement.singular" : @"dropped.pins.announcement.plural";
            UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                            [NSString stringWithFormat:accessibilityLocalizedString(key), count]);
        }
    }
}

@end

@implementation MapControllerAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"MapController");
}

@end

@implementation MapControllerAccessibility_super
@end

#pragma mark - Directions

/* The directions mode control (car, bus, walking) and the step arrows (back, forward). */
@implementation UIMapsSegmentAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    id control = [self safeValueForKey:@"superview"];
    id identification = [control accessibilityIdentification];
    if ([identification isEqualToString:@"directionsModeControl"]) {
        NSArray *segments = [control safeValueForKey:@"_segments"];
        if ([segments count] == 3) {
            if ([segments objectAtIndex:0] == self) {
                return accessibilityLocalizedString(@"car.directions");
            }
            if ([segments objectAtIndex:1] == self) {
                return accessibilityLocalizedString(@"bus.directions");
            }
            if ([segments objectAtIndex:2] == self) {
                return accessibilityLocalizedString(@"walking.directions");
            }
        }
    } else if ([identification isEqualToString:@"arrowsButton"]) {
        NSArray *segments = [control safeValueForKey:@"_segments"];
        if ([segments count] == 2) {
            if ([segments objectAtIndex:0] == self) {
                return accessibilityLocalizedString(@"back.direction");
            }
            if ([segments objectAtIndex:1] == self) {
                return accessibilityLocalizedString(@"forward.direction");
            }
        }
    }
    return [super accessibilityLabel];
}

@end

@implementation UIMapsSegmentAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"UISegment");
}

@end

@implementation UIMapsSegmentAccessibility_super
@end

@implementation RouteStartStepViewAccessibility (SafeCategory)

/* "<travel time>, <distance>". */
- (NSString *)accessibilityLabel {
    id travelTime = [[self safeValueForKey:@"_travelTimeLabel"] accessibilityLabel];
    id distance = [[self safeValueForKey:@"_distanceLabel"] accessibilityLabel];
    if (travelTime == nil) {
        travelTime = @"";
    }
    if (distance == nil) {
        distance = @"";
    }
    return [NSString stringWithFormat:@"%@, %@", travelTime, distance];
}

/* Inside a table cell the cell speaks for it. */
- (BOOL)isAccessibilityElement {
    return ![self viewIsDescendantOfKindOfClass:[UITableViewCell class]];
}

@end

@implementation RouteStartStepViewAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"RouteStartStepView");
}

@end

@implementation RouteStartStepViewAccessibility_super
@end

@implementation DirectionsStartEndTableViewCellAccessibility (SafeCategory)

- (id)accessibilityTableViewCellText {
    return [[self safeValueForKey:@"_overviewLabel"] accessibilityLabel];
}

@end

@implementation DirectionsStartEndTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"DirectionsStartEndTableViewCell");
}

@end

@implementation DirectionsStartEndTableViewCellAccessibility_super
@end

@implementation DirectionsHeaderTableViewCellAccessibility (SafeCategory)

- (id)accessibilityTableViewCellText {
    return [NSString stringWithFormat:@"%@. %@", [[self safeValueForKey:@"_overviewLabel"] accessibilityLabel],
                                      [[self safeValueForKey:@"_descriptionLabel"] accessibilityLabel]];
}

@end

@implementation DirectionsHeaderTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"DirectionsHeaderTableViewCell");
}

@end

@implementation DirectionsHeaderTableViewCellAccessibility_super
@end

@implementation DirectionsTableViewCellAccessibility (SafeCategory)

/* "<step number>. <step text>". */
- (id)accessibilityTableViewCellText {
    return [NSString stringWithFormat:@"%@. %@", [[self safeValueForKey:@"_stepIndexLabel"] accessibilityLabel],
                                      [[self safeValueForKey:@"_labelListView"] accessibilityLabel]];
}

@end

@implementation DirectionsTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"DirectionsTableViewCell");
}

@end

@implementation DirectionsTableViewCellAccessibility_super
@end

@implementation SettingsViewAccessibility (SafeCategory)

- (BOOL)_accessibilityIgnoresMouseEvents {
    return !_MAPSAXSettingsViewVisible();
}

@end

@implementation SettingsViewAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"SettingsView");
}

@end

@implementation SettingsViewAccessibility_super
@end

#pragma mark - Text fields and search bar

/* The view's subviews that are visible (or not hidden) accessibility elements. */
static NSMutableArray *_accessibilitySubviews(id view) {
    NSMutableArray *visible = [NSMutableArray array];
    for (id subview in [view safeValueForKey:@"subviews"]) {
        if (([subview alpha] > 0.0f || ![subview isHidden]) && [subview isAccessibilityElement]) {
            [visible addObject:subview];
        }
    }
    return visible;
}

static BOOL _accessibilitySubviewsAreEqual(NSArray *before, NSArray *after) {
    int count = (int)[before count];
    if ((NSUInteger)count != [after count]) {
        return NO;
    }
    for (int index = 0; index < count; index++) {
        if ([before objectAtIndex:index] != [after objectAtIndex:index]) {
            return NO;
        }
    }
    return YES;
}

/* When a text field's visible subviews change (its right view or clear button comes and goes),
 * drop its cached AX data and post a layout change. */
static void _MAPSAXTextFieldSubviewsChanged(id textField, NSArray *before) {
    if (!_accessibilitySubviewsAreEqual(before, _accessibilitySubviews(textField))) {
        UIAccessibilitySetObjectIvarForKey(NULL, textField);
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

@implementation UIMapsTextFieldAccessibility (SafeCategory)

- (void)removeRightViews {
    NSArray *before = _accessibilitySubviews(self);
    [super removeRightViews];
    [self safeValueForKey:@"layoutIfNeeded"];
    _MAPSAXTextFieldSubviewsChanged(self, before);
}

- (void)showRightViewForEditing {
    NSArray *before = _accessibilitySubviews(self);
    [super showRightViewForEditing];
    [self safeValueForKey:@"layoutIfNeeded"];
    _MAPSAXTextFieldSubviewsChanged(self, before);
}

- (void)showClearButton {
    NSArray *before = _accessibilitySubviews(self);
    [super showClearButton];
    [self safeValueForKey:@"layoutIfNeeded"];
    _MAPSAXTextFieldSubviewsChanged(self, before);
}

- (void)showRightViewIfEmpty {
    NSArray *before = _accessibilitySubviews(self);
    [super showRightViewIfEmpty];
    [self safeValueForKey:@"layoutIfNeeded"];
    _MAPSAXTextFieldSubviewsChanged(self, before);
}

- (void)showRightView {
    NSArray *before = _accessibilitySubviews(self);
    [super showRightView];
    [self safeValueForKey:@"layoutIfNeeded"];
    _MAPSAXTextFieldSubviewsChanged(self, before);
}

- (BOOL)resignFirstResponder {
    NSArray *before = _accessibilitySubviews(self);
    BOOL result = [super resignFirstResponder];
    _MAPSAXTextFieldSubviewsChanged(self, before);
    return result;
}

- (BOOL)becomeFirstResponder {
    NSArray *before = _accessibilitySubviews(self);
    BOOL result = [super becomeFirstResponder];
    _MAPSAXTextFieldSubviewsChanged(self, before);
    return result;
}

/* The address fields' right view is the contacts (address book) button. */
+ (id)standardTextFieldWithFrame:(CGRect)frame {
    id textField = [super standardTextFieldWithFrame:frame];
    [[textField rightView] setAccessibilityLabel:accessibilityLocalizedString(@"addressbook.button")];
    return textField;
}

@end

@implementation UIMapsTextFieldAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"UITextField");
}

@end

@implementation UIMapsTextFieldAccessibility_super
@end

@implementation SearchBarAccessibility (SafeCategory)

- (void)startButtonClicked {
    [super startButtonClicked];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)directionStepChanged:(id)step {
    [super directionStepChanged:step];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation SearchBarAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"SearchBar");
}

@end

@implementation SearchBarAccessibility_super
@end

#pragma mark - History list

@implementation HistoryItemTableViewCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* A history row: "Search:" / "Location:" with the query and location, "Start: <a>, End: <b>" for
 * directions, or "Contact:" with the name and address label. The prefixes are WebKit-style
 * localized C-string keys, as on the 3GS. Other types have no label. */
- (NSString *)accessibilityLabel {
    id item = [[self safeValueForKey:@"historyContent"] safeValueForKey:@"_item"];
    int type = [[item safeValueForKey:@"type"] intValue];
    if (type != 0 && type != 2) {
        if (type != 1) {
            return nil;
        }
        NSString *start = WebLocalizedString(NULL, "Start:");
        NSString *end = WebLocalizedString(NULL, "End:");
        id from = [[item safeValueForKey:@"startSearchResult"] safeValueForKey:@"singleLineAddress"];
        id to = [[item safeValueForKey:@"endSearchResult"] safeValueForKey:@"singleLineAddress"];
        return [NSString stringWithFormat:@"%@ %@, %@ %@", start, from, end, to];
    }
    NSString *prefix;
    id first;
    id second;
    if (type == 0) {
        prefix = WebLocalizedString(NULL, [[item safeValueForKey:@"requestType"] intValue] == 2 ? "Search:" : "Location:");
        BOOL multipleLocations = [[item safeValueForKey:@"hasMultipleLocations"] boolValue];
        first = [item safeValueForKey:@"displayQuery"];
        second = [item safeValueForKey:@"location"];
        if (multipleLocations) {
            /* "%@, ..." with a real ellipsis (UTF-8 e2 80 a6). */
            second = [NSString stringWithFormat:WebLocalizedString(NULL, "%@, \xe2\x80\xa6"), second];
        }
    } else {
        prefix = WebLocalizedString(NULL, "Contact:");
        if (![item isValid]) {
            return nil;
        }
        void *record = [item record];
        first = [(id)ABCRecordCopyCompositeName(record) autorelease];
        second = nil;
        CFTypeRef addresses = ABCRecordCopyValue(record, kABCAddressProperty);
        if (addresses != NULL) {
            int index = ABCMultiValueIndexForIdentifier(addresses, [item addressID]);
            if (index >= 0) {
                CFStringRef label = ABCMultiValueGetLabelAtIndex(addresses, index);
                if (label != NULL) {
                    second = [(id)ABCCopyLocalizedPropertyOrLabel(label) autorelease];
                }
            }
            CFRelease(addresses);
        }
    }
    if (first == nil) {
        first = @"";
    }
    if (second == nil) {
        second = @"";
    }
    return [NSString stringWithFormat:@"%@, %@", prefix, [NSString stringWithFormat:@"%@, %@", first, second]];
}

@end

@implementation HistoryItemTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"HistoryItemTableViewCell");
}

@end

@implementation HistoryItemTableViewCellAccessibility_super
@end

#pragma mark - Button bar, tracking, labels, transit, Street View

@implementation ButtonBarAccessibility (SafeCategory)

/* The bottom button bar is hidden from VoiceOver while an on-screen keyboard covers it. */
- (BOOL)_accessibilityIgnoresMouseEvents {
    id keyboard = [UIKeyboard activeKeyboard];
    if (keyboard == nil || [keyboard superview] == nil) {
        return NO;
    }
    return ![[keyboard safeValueForKey:@"_accessibilityIsFrameOutOfBounds"] boolValue];
}

@end

@implementation ButtonBarAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"ButtonBar");
}

@end

@implementation ButtonBarAccessibility_super
@end

@implementation TrackingButtonAccessibility (SafeCategory)

/* Named by what the next press does. */
- (NSString *)accessibilityLabel {
    int state = [[self safeValueForKey:@"nextButtonState"] intValue];
    NSString *key;
    if (state == 0) {
        key = @"disable.tracking";
    } else if ((unsigned int)(state - 1) < 2) {
        key = @"start.tracking";
    } else if (state == 3) {
        key = @"tracking.with.heading";
    } else {
        return nil;
    }
    return accessibilityLocalizedString(key);
}

@end

@implementation TrackingButtonAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"TrackingButton");
}

@end

@implementation TrackingButtonAccessibility_super
@end

@implementation LabelListViewAccessibility (SafeCategory)

/* "<label>, " for each non-empty label. */
- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    for (id part in [self safeValueForKey:@"_labels"]) {
        id text = [part accessibilityLabel];
        if ([text length] != 0) {
            [label appendFormat:@"%@, ", text];
        }
    }
    return label;
}

@end

@implementation LabelListViewAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"LabelListView");
}

@end

@implementation LabelListViewAccessibility_super
@end

@implementation TransitRouteStepViewAccessibility (SafeCategory)

- (void)layoutToFitSize:(CGSize)size {
    [super layoutToFitSize:size];
    [[self safeValueForKey:@"_routeTimeButton"] setAccessibilityLabel:accessibilityLocalizedString(@"route.times.button")];
}

@end

@implementation TransitRouteStepViewAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"TransitRouteStepView");
}

@end

@implementation TransitRouteStepViewAccessibility_super
@end

@implementation StreetViewNavigationControllerAccessibility (SafeCategory)

/* Street View keeps its navigation bar (its Done button) for VoiceOver. */
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self setNavigationBarHidden:NO];
}

@end

@implementation StreetViewNavigationControllerAccessibility

+ (void)_initializeSafeCategory {
    MAPSAX_INSTALL_ON(@"StreetViewNavigationController");
}

@end

@implementation StreetViewNavigationControllerAccessibility_super
@end
