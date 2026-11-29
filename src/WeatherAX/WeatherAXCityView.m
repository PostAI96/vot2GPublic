#include "WXAXInternal.h"

/* Tier B completion (second worker): the rest of Weather.axbundle (3GS __text 0x1554-0x28a8, 0x2908,
 * 0x2c2c-0x3068): the city page (CityView), the weather-state table, the °F/°C switch, the Yahoo /
 * info / logo buttons and the page switcher (TabController). Method order inside each category
 * follows the 3GS method lists; format strings were taken from the thumb disassembly where Ghidra
 * dropped them ("%@, %@, %@" city summary, "%@ %@, %@ %@" day row, "%@, %@" update date and time).
 *
 * The city page is one container of 12 elements (view ids 1-12): 1 city summary, 2 the big icon,
 * 3 the current temperature, 4-9 the six forecast days, 10 the Yahoo button, 11 the update status,
 * 12 the info button. They are built once per page and cached as an object ivar keyed by the view. */

@interface NSObject (WXAXCityMessages)
- (id)_temperatureInUserUnits:(id)temperature isCelsius:(BOOL)isCelsius;
- (id)_weekdayNameForDayOfWeek:(unsigned int)day;
- (void)setActiveCity:(id)city reflowViews:(BOOL)reflow;
- (CGRect)frame;
@end

WXAX_SAFE_CATEGORY_INTERFACE(CityViewAccessibility)

@implementation CityViewAccessibility

+ (void)_initializeSafeCategory {
    WXAX_INSTALL_ON(@"CityView");
}

@end

@implementation CityViewAccessibility_super
@end

/* Celsius preference of the app (Preferences is the app's own class). */
static BOOL WXAXPreferencesCelsius(void) {
    return [[[NSClassFromString(@"Preferences") safeValueForKey:@"sharedPreferences"] safeValueForKey:@"isCelsius"] boolValue];
}

@implementation CityViewAccessibility (SafeCategory)

- (UIAccessibilityTraits)_accessibilityTraitsForCityViewId:(int)viewId {
    id button;
    if (viewId == 10) {
        button = [self safeValueForKey:@"yahooButton"];
    } else if (viewId == 12) {
        button = [self safeValueForKey:@"infoButton"];
    } else {
        return UIAccessibilityTraitNone;
    }
    return [button accessibilityTraits];
}

/* Fixed layout rectangles of the 3GS city page, moved by the page's frame minus the page scroller's
 * offset; the Yahoo and info buttons use their own frames. */
- (CGRect)_accessibilityFrameForCityViewId:(int)viewId {
    CGFloat x = 15.0f, y, width, height;
    switch (viewId) {
        case 1: y = 130.0f; width = 120.0f; height = 55.0f; break;
        case 2: x = 100.0f; y = 45.0f; width = 120.0f; height = 75.0f; break;
        case 3: x = 190.0f; y = 110.0f; width = 105.0f; height = 70.0f; break;
        case 4: y = 180.0f; width = 295.0f; height = 40.0f; break;
        case 5: y = 220.0f; width = 295.0f; height = 40.0f; break;
        case 6: y = 260.0f; width = 295.0f; height = 37.0f; break;
        case 7: y = 297.0f; width = 295.0f; height = 37.0f; break;
        case 8: y = 334.0f; width = 295.0f; height = 37.0f; break;
        case 9: y = 371.0f; width = 295.0f; height = 37.0f; break;
        case 10: return [[self safeValueForKey:@"yahooButton"] accessibilityFrame];
        case 11: x = 80.0f; y = 415.0f; width = 170.0f; height = 20.0f; break;
        case 12: return [[self safeValueForKey:@"infoButton"] accessibilityFrame];
        default:
            x = CGRectZero.origin.x;
            y = CGRectZero.origin.y;
            width = CGRectZero.size.width;
            height = CGRectZero.size.height;
            break;
    }
    CGRect viewFrame = [self frame];
    CGPoint offset = [[[[UIApp safeValueForKey:@"controller"] safeValueForKey:@"tabController"]
        safeValueForKey:@"tabScrollLayer"] offset];
    CGRect frame;
    frame.origin.x = x + (viewFrame.origin.x - offset.x);
    frame.origin.y = y + (viewFrame.origin.y - offset.y);
    frame.size.width = width;
    frame.size.height = height;
    return frame;
}

- (CGPoint)_accessibilityCenterPointForCityViewId:(int)viewId {
    if (viewId == 12) {
        return [[self safeValueForKey:@"infoButton"] accessibilityCenterPoint];
    }
    return CGPointZero;
}

/* The city name with its high and low temperatures, the big icon's weather, the current
 * temperature, the forecast days, the buttons' own labels and the update status (an
 * AXAttributedString whose date and time carry the date token). */
- (id)_accessibilityLabelForCityViewId:(int)viewId {
    switch (viewId) {
        case 1: {
            id city = [self safeValueForKey:@"city"];
            id forecasts = [city safeValueForKey:@"dayForecasts"];
            if ([forecasts count] == 0) {
                return nil;
            }
            id today = [forecasts objectAtIndex:0];
            BOOL dataCelsius = [[city safeValueForKey:@"isDataCelsius"] boolValue];
            BOOL celsius = WXAXPreferencesCelsius();
            id high = [self _formatTemperature:[self _temperatureInUserUnits:[today safeValueForKey:@"high"] isCelsius:dataCelsius]
                                       celsius:celsius];
            NSString *highText = [NSString stringWithFormat:accessibilityLocalizedString(@"high.temp"), high];
            id low = [self _formatTemperature:[self _temperatureInUserUnits:[today safeValueForKey:@"low"] isCelsius:dataCelsius]
                                      celsius:celsius];
            NSString *lowText = [NSString stringWithFormat:accessibilityLocalizedString(@"low.temp"), low];
            id name = [[self safeValueForKey:@"city"] safeValueForKey:@"name"];
            return [NSString stringWithFormat:@"%@, %@, %@", name, highText, lowText];
        }
        case 2: {
            int index = [[self safeValueForKey:@"bigIconIndex"] intValue];
            NSData *icons = [self safeValueForKey:@"_accessibilityBigWeatherIcons"];
            NSString *const *table = NULL;
            if (icons != nil) {
                table = (NSString *const *)[icons bytes];
            }
            NSString *state;
            if (index < 0 || index > _AXMaxIconIndex || table == NULL) {
                state = @"";
            } else {
                NSString *key = table[index * 2];
                NSString *night = table[index * 2 + 1];
                if ([key isEqualToString:@"moon"] && night != nil) {
                    key = night;
                }
                state = accessibilityWeatherStateForKey(key);
                if (state == nil) {
                    state = @"";
                }
            }
            return [NSString stringWithFormat:accessibilityLocalizedString(@"big.icon.text"), state];
        }
        case 3: {
            id city = [self safeValueForKey:@"city"];
            id temperature = [city safeValueForKey:@"temperature"];
            BOOL celsius = WXAXPreferencesCelsius();
            BOOL dataCelsius = [[city safeValueForKey:@"isDataCelsius"] boolValue];
            id userTemperature = [self _temperatureInUserUnits:temperature isCelsius:dataCelsius];
            NSString *format = accessibilityLocalizedString(@"big.temperature.text");
            return [NSString stringWithFormat:format, [self _formatTemperature:userTemperature celsius:celsius]];
        }
        case 4:
        case 5:
        case 6:
        case 7:
        case 8:
        case 9:
            return [self _accessibilityDayText:viewId];
        case 10:
            return [[self safeValueForKey:@"yahooButton"] accessibilityLabel];
        case 11: {
            static CFLocaleRef locale = NULL;
            static CFDateFormatterRef dateFormatter = NULL;
            static CFDateFormatterRef timeFormatter = NULL;
            id city = [self safeValueForKey:@"city"];
            unsigned int status = [[city safeValueForKey:@"lastUpdateStatus"] unsignedIntValue];
            unsigned int age = [[city safeValueForKey:@"weatherDataAge"] unsignedIntValue];
            BOOL updating = [[city safeValueForKey:@"isUpdatingOrNoData"] boolValue];
            id updateTime = [city safeValueForKey:@"updateTime"];
            if (locale == NULL) {
                locale = CFLocaleCopyCurrent();
                dateFormatter = CFDateFormatterCreate(NULL, locale, 1, 0); /* short date, no time */
                timeFormatter = CFDateFormatterCreate(NULL, locale, 0, 1); /* no date, short time */
            }
            if (updateTime == nil) {
                updateTime = [NSDate date];
            }
            NSString *dateText = (NSString *)CFDateFormatterCreateStringWithDate(NULL, dateFormatter, (CFTypeRef)updateTime);
            NSString *timeText = (NSString *)CFDateFormatterCreateStringWithDate(NULL, timeFormatter, (CFTypeRef)updateTime);
            NSString *dateTime = [NSString stringWithFormat:@"%@, %@", dateText, timeText];
            NSString *text;
            if (status == 0) {
                if (!updating && age == 0) {
                    text = [NSString stringWithFormat:accessibilityLocalizedString(@"status.update.updated"), dateTime, timeText];
                } else {
                    text = accessibilityLocalizedString(@"status.update.updating");
                }
            } else if (age == 1) {
                text = [NSString stringWithFormat:accessibilityLocalizedString(@"status.update.failed.with.date"), dateTime,
                                                  timeText];
            } else {
                text = accessibilityLocalizedString(@"status.update.failed");
            }
            AXAttributedString *label = [AXAttributedString axAttributedStringWithString:text];
            NSRange range = [text rangeOfString:dateText];
            if (range.location != NSNotFound) {
                [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDate withRange:range];
            }
            range = [text rangeOfString:timeText];
            if (range.location != NSNotFound) {
                [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDate withRange:range];
            }
            [dateText release];
            [timeText release];
            return label;
        }
        case 12:
            return [[self safeValueForKey:@"infoButton"] accessibilityLabel];
        default:
            return nil;
    }
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitSummaryElement;
}

/* "<weekday> <weather>, high <t> low <t>" for forecast row viewId (4-9 = days 0-5); nil while the
 * day's icon has no entry in the app's small-icon table. */
- (id)_accessibilityDayText:(int)viewId {
    id city = [self safeValueForKey:@"city"];
    id forecasts = [city safeValueForKey:@"dayForecasts"];
    if ([forecasts count] == 0) {
        return nil;
    }
    id day = [forecasts objectAtIndex:viewId - 4];
    (void)[[[self safeValueForKey:@"city"] safeValueForKey:@"isDataCelsius"] boolValue]; /* read twice on the 3GS */
    BOOL dataCelsius = [[city safeValueForKey:@"isDataCelsius"] boolValue];
    BOOL celsius = WXAXPreferencesCelsius();
    id high = [self _formatTemperature:[self _temperatureInUserUnits:[day safeValueForKey:@"high"] isCelsius:dataCelsius]
                               celsius:celsius];
    NSString *highText = [NSString stringWithFormat:accessibilityLocalizedString(@"high.temp"), high];
    id low = [self _formatTemperature:[self _temperatureInUserUnits:[day safeValueForKey:@"low"] isCelsius:dataCelsius]
                              celsius:celsius];
    NSString *lowText = [NSString stringWithFormat:accessibilityLocalizedString(@"low.temp"), low];
    int icon = [[day safeValueForKey:@"icon"] intValue];
    NSData *icons = [self safeValueForKey:@"_accessibilitySmallWeatherIcons"];
    NSString *const *table = NULL;
    if (icons != nil) {
        table = (NSString *const *)[icons bytes];
    }
    if (icon < 0 || icon > _AXMaxIconIndex || table == NULL) {
        (void)[self _weekdayNameForDayOfWeek:[[day safeValueForKey:@"dayOfWeek"] unsignedIntValue]];
        return nil;
    }
    NSString *state = accessibilityWeatherStateForKey(table[icon]);
    id weekday = [self _weekdayNameForDayOfWeek:[[day safeValueForKey:@"dayOfWeek"] unsignedIntValue]];
    if (state != nil && weekday != nil && highText != nil && lowText != nil) {
        return [NSString stringWithFormat:@"%@ %@, %@ %@", weekday, state, highText, lowText];
    }
    return nil;
}

/* "<n> degree(s) Fahrenheit|Celsius". The 3GS also makes an unused empty mutable string. */
- (id)_formatTemperature:(id)temperature celsius:(BOOL)celsius {
    int value = [temperature intValue];
    (void)[NSMutableString string];
    NSString *key;
    if (!celsius) {
        key = (value == 1) ? @"fahrenheit.singular" : @"fahrenheit.plural";
    } else {
        key = (value == 1) ? @"celsius.singular" : @"celsius.plural";
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(key), temperature];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityChildren] objectAtIndex:index];
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityChildren] indexOfObject:element];
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[self _accessibilityChildren] count];
}

/* The 12 elements of the page (nil, and the cache dropped, while the page is not the active city). */
- (id)_accessibilityChildren {
    if ([self _accessibilityIsHidden]) {
        UIAccessibilitySetObjectIvarForKey(nil, self);
        return nil;
    }
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        for (int viewId = 1; viewId <= 12; viewId++) {
            UIAccessibilityElement *element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [element setAccessibilityLabel:[self _accessibilityLabelForCityViewId:viewId]];
            [element setAccessibilityFrame:[self _accessibilityFrameForCityViewId:viewId]];
            [element setAccessibilityTraits:[self _accessibilityTraitsForCityViewId:viewId]];
            if (viewId == 12) {
                [element setAccessibilityCenterPoint:[self _accessibilityCenterPointForCityViewId:12]];
            }
            [children addObject:element];
            [element release];
        }
    }
    return children;
}

- (void)accessibilityScrollToVisible {
}

/* Hidden while another city is the active page. */
- (BOOL)_accessibilityIsHidden {
    id active = [[[UIApp safeValueForKey:@"controller"] safeValueForKey:@"tabController"] safeValueForKey:@"activeCity"];
    return ![[self safeValueForKey:@"city"] isEqual:active];
}

- (void)_updateWeatherDisplayForCity:(id)city {
    [super _updateWeatherDisplayForCity:city];
    UIAccessibilitySetObjectIvarForKey(nil, self);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* Three-finger swipes move to the next / previous city and announce "Showing city n of m". */
- (void)accessibilityScrollLeftPage {
    id controller = [[UIApp safeValueForKey:@"controller"] safeValueForKey:@"tabController"];
    id cities = [controller safeValueForKey:@"_cities"];
    NSUInteger index = [cities indexOfObject:[controller safeValueForKey:@"_activeCity"]];
    if (index + 1 < [cities count]) {
        [controller setActiveCity:[cities objectAtIndex:index + 1] reflowViews:YES];
        [controller safeValueForKey:@"_setScrollPointToActiveCity"];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

- (void)accessibilityScrollDownPage {
}

- (void)accessibilityScrollRightPage {
    id controller = [[UIApp safeValueForKey:@"controller"] safeValueForKey:@"tabController"];
    id cities = [controller safeValueForKey:@"_cities"];
    NSUInteger index = [cities indexOfObject:[controller safeValueForKey:@"_activeCity"]];
    if ((int)index - 1 >= 0) {
        [controller setActiveCity:[cities objectAtIndex:index - 1] reflowViews:YES];
        [controller safeValueForKey:@"_setScrollPointToActiveCity"];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
    UIAccessibilityPostNotification(UIAccessibilityElementScrolledByPageNotification, [self _accessibilityScrollStatus]);
}

- (void)accessibilityScrollUpPage {
}

- (id)_accessibilityScrollStatus {
    id controller = [[UIApp safeValueForKey:@"controller"] safeValueForKey:@"tabController"];
    id cities = [controller safeValueForKey:@"_cities"];
    NSUInteger index = [cities indexOfObject:[controller safeValueForKey:@"_activeCity"]];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"city.scroll.summary"), (int)index + 1, [cities count]];
}

- (BOOL)_accessibilityIsScrollAncestor {
    return YES;
}

@end

#pragma mark - _accessibilityWeatherStateForKey

/* Exported (symbol _accessibilityWeatherStateForKey), as on the 3GS: the app's icon key -> the
 * Accessibility.strings key of its description (several icons share one), localized; "" when absent. */
NSString *accessibilityWeatherStateForKey(NSString *key) {
    static NSDictionary *WeatherKeys = nil;
    if (WeatherKeys == nil) {
        WeatherKeys = [[NSDictionary allocWithZone:NULL] initWithObjectsAndKeys:
            @"lightning", @"lightning", @"snowrain", @"snowrain", @"cloudrain", @"cloudrain", @"hail", @"hail",
            @"rain", @"rain", @"flurries", @"flurries", @"snow", @"snow", @"sun", @"sun", @"fog", @"fog",
            @"wind", @"wind", @"ice", @"ice", @"clouds", @"clouds", @"suncloud", @"suncloud", @"sunrain", @"sunrain",
            @"snowrain", @"rain&snow", @"partlycloudy", @"partlycloudy", @"partlycloudy", @"partlycomboclouds",
            @"clear", @"moon", @"cloudrain", @"rain&clouds", nil];
    }
    NSString *state = accessibilityLocalizedString([WeatherKeys objectForKey:key]);
    if (state == nil) {
        state = @"";
    }
    return state;
}
