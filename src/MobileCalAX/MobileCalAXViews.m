#include "MCALAXInternal.h"

/* Tier B completion (second worker): the 15 safe categories of MobileCal.axbundle (3GS __text
 * 0x1410-0x21fc). Method order inside each category follows the 3GS method lists; numeric constants
 * (toolbar tags 20-22, arrow types 59/60, tile state 5, the 0.5 frame factors) and format strings were
 * taken from the thumb disassembly. */

MCALAX_SAFE_CATEGORY_INTERFACE(MobileCalUIToolbarButtonAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(TwoPartTextLabelAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(PreferencesMultiLineCellAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(PreferencesTwoPartValueCellAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(PreferencesTableDoubleCellAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarMonthDayTileAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarMonthNameViewAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarContentViewAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarMonthControlAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarArrowButtonAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarListViewAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarEventDateEditItemAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarListHeaderCellAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarMonthViewAccessibility)
MCALAX_SAFE_CATEGORY_INTERFACE(CalendarListControllerAccessibility)

@implementation MobileCalUIToolbarButtonAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"UIToolbarButton");
}

@end

@implementation MobileCalUIToolbarButtonAccessibility_super
@end

@implementation TwoPartTextLabelAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"TwoPartTextLabel");
}

@end

@implementation TwoPartTextLabelAccessibility_super
@end

@implementation PreferencesMultiLineCellAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"PreferencesMultiLineCell");
}

@end

@implementation PreferencesMultiLineCellAccessibility_super
@end

@implementation PreferencesTwoPartValueCellAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"PreferencesTwoPartValueCell");
}

@end

@implementation PreferencesTwoPartValueCellAccessibility_super
@end

@implementation PreferencesTableDoubleCellAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"PreferencesTableDoubleCell");
}

@end

@implementation PreferencesTableDoubleCellAccessibility_super
@end

@implementation CalendarMonthDayTileAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarMonthDayTile");
}

@end

@implementation CalendarMonthDayTileAccessibility_super
@end

@implementation CalendarMonthNameViewAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarMonthNameView");
}

@end

@implementation CalendarMonthNameViewAccessibility_super
@end

@implementation CalendarContentViewAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarContentView");
}

@end

@implementation CalendarContentViewAccessibility_super
@end

@implementation CalendarMonthControlAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarMonthControl");
}

@end

@implementation CalendarMonthControlAccessibility_super
@end

@implementation CalendarArrowButtonAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarArrowButton");
}

@end

@implementation CalendarArrowButtonAccessibility_super
@end

@implementation CalendarListViewAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarListView");
}

@end

@implementation CalendarListViewAccessibility_super
@end

@implementation CalendarEventDateEditItemAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarEventDateEditItem");
}

@end

@implementation CalendarEventDateEditItemAccessibility_super
@end

@implementation CalendarListHeaderCellAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarListHeaderCell");
}

@end

@implementation CalendarListHeaderCellAccessibility_super
@end

@implementation CalendarMonthViewAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarMonthView");
}

@end

@implementation CalendarMonthViewAccessibility_super
@end

@implementation CalendarListControllerAccessibility

+ (void)_initializeSafeCategory {
    MCALAX_INSTALL_ON(@"CalendarListController");
}

@end

@implementation CalendarListControllerAccessibility_super
@end

#pragma mark - Toolbar, text cells

@implementation MobileCalUIToolbarButtonAccessibility (SafeCategory)

/* Calendar's toolbar buttons by tag: 20 "Today", 21 "Switch", 22 "Invite". */
- (NSString *)accessibilityLabel {
    unsigned int tag = [[self safeValueForKey:@"tag"] unsignedIntValue];
    NSString *key;
    if (tag == 20) {
        key = @"today.button";
    } else if (tag == 21) {
        key = @"switch.view.button";
    } else if (tag == 22) {
        key = @"invite.button";
    } else {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(key);
}

@end

@implementation TwoPartTextLabelAccessibility (SafeCategory)

/* "<first part>. <second part>"; the first part alone when there is no second. */
- (NSString *)accessibilityLabel {
    NSString *label = [super accessibilityLabel];
    id second = [self safeValueForKey:@"_secondTextPart"];
    if (second == nil && label != nil) {
        return label;
    }
    if (second != nil && label != nil) {
        return [NSString stringWithFormat:@"%@. %@", label, second];
    }
    return nil;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (id)accessibilityValue {
    return nil;
}

@end

@implementation PreferencesMultiLineCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"value"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (id)accessibilityValue {
    return nil;
}

@end

@implementation PreferencesTwoPartValueCellAccessibility (SafeCategory)

/* "<title>, <value>"; either alone when the other is missing. */
- (NSString *)accessibilityLabel {
    id value = [[self safeValueForKey:@"valueTextLabel"] accessibilityLabel];
    id title = [self safeValueForKey:@"title"];
    if (title != nil && value != nil) {
        return [NSString stringWithFormat:accessibilityLocalizedString(@"table.value.cell.title"), title, value];
    }
    if (title != nil) {
        return title;
    }
    if (value != nil) {
        return value;
    }
    return [super accessibilityLabel];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (id)accessibilityValue {
    return nil;
}

@end

@implementation PreferencesTableDoubleCellAccessibility (SafeCategory)

- (id)accessibilityValue {
    return nil;
}

/* Two titled values ("Starts, 9:00 and Ends, 10:00"), or "<value>. <value>" when untitled. */
- (NSString *)accessibilityLabel {
    id title = [self safeValueForKey:@"title"];
    id title2 = [self safeValueForKey:@"title2"];
    id value = [[self safeValueForKey:@"_valueTextLabel"] accessibilityLabel];
    id value2 = [[self safeValueForKey:@"_valueLabel2"] accessibilityLabel];
    if (title == nil && title2 == nil && value != nil && value2 != nil) {
        return [NSString stringWithFormat:@"%@. %@", value, value2];
    }
    if (title != nil && title2 != nil && value2 != nil && value != nil) {
        return [NSString stringWithFormat:accessibilityLocalizedString(@"double.table.cell.value"), title, value, title2, value2];
    }
    return [super accessibilityLabel];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

#pragma mark - Month view

@implementation CalendarMonthDayTileAccessibility (SafeCategory)

/* A button; selected in states 3 and 4 (today / the selected day). */
- (UIAccessibilityTraits)accessibilityTraits {
    unsigned int state = [[self safeValueForKey:@"state"] unsignedIntValue];
    UIAccessibilityTraits traits = UIAccessibilityTraitButton;
    if (state - 3U < 2) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

/* "<weekday>, <month> <day>[, has events]". The month view's date (a CFGregorianDate in an NSData)
 * gives year and month; a tile in state 5 belongs to the previous month (day > 17) or the next
 * (day < 15). */
- (NSString *)accessibilityLabel {
    id dateData = [[[[self safeValueForKey:@"superview"] safeValueForKey:@"superview"] safeValueForKey:@"superview"]
        safeValueForKey:@"_accessibilityDateAsData"];
    MCALAXGregorianDate date = {0, 0, 0, 0, 0, 0.0};
    [dateData getBytes:&date];
    unsigned int day = [[self safeValueForKey:@"dayNumber"] unsignedIntValue];
    int month = date.month;
    if ([[self safeValueForKey:@"state"] intValue] == 5) {
        if ((int)day > 17) {
            month = (month == 1) ? 12 : month - 1;
        } else if ((int)day < 15) {
            month = (month == 12) ? 1 : month + 1;
        }
    }
    NSDateComponents *components = [[NSDateComponents alloc] init];
    [components setDay:(NSInteger)day];
    [components setMonth:month];
    [components setYear:date.year];
    id when = [[NSCalendar currentCalendar] dateFromComponents:components];
    [components release];
    NSDateFormatter *formatter = [[NSDateFormatter allocWithZone:NULL] init];
    [formatter setDateFormat:@"EEEE, MMMM"];
    NSString *label = [[formatter stringFromDate:when] stringByAppendingFormat:@" %d", day];
    [formatter release];
    if ([[self safeValueForKey:@"marked"] boolValue]) {
        label = [label stringByAppendingFormat:@", %@", accessibilityLocalizedString(@"has.events")];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation CalendarMonthNameViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"name"];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation CalendarContentViewAccessibility (SafeCategory)

/* Switching List / Day / Month is a new screen. */
- (void)segmentedControl:(id)control selectedSegmentChanged:(int)segment {
    NSUInteger before = [[self safeValueForKey:@"_currentViewType"] unsignedIntegerValue];
    [super segmentedControl:control selectedSegmentChanged:segment];
    NSUInteger after = [[self safeValueForKey:@"_currentViewType"] unsignedIntegerValue];
    if (before != after) {
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
}

- (void)setCurrentView:(id)view {
    [super setCurrentView:view];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation CalendarMonthControlAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

@implementation CalendarArrowButtonAccessibility (SafeCategory)

/* The arrow's own frame, given the height of its bar (30 in the month control, the banner's height in
 * the day banner) and re-centred vertically. */
- (CGRect)accessibilityFrame {
    (void)[[self safeValueForKey:@"arrowType"] intValue];
    CGRect frame = [super accessibilityFrame];
    CGFloat y = frame.origin.y;
    CGFloat height = frame.size.height;
    id superview = [self safeValueForKey:@"superview"];
    CGFloat newHeight;
    if ([superview isKindOfClass:NSClassFromString(@"CalendarMonthControl")]) {
        newHeight = 30.0f;
    } else if ([superview isKindOfClass:NSClassFromString(@"CalendarDayBanner")]) {
        newHeight = [superview accessibilityFrame].size.height;
    } else {
        newHeight = height;
    }
    frame.size.height = newHeight;
    frame.origin.y = (y + height * 0.5f) + newHeight * -0.5f;
    return frame;
}

/* Arrow type 59 is "previous", 60 "next"; month or day by the bar the arrow sits in. */
- (NSString *)accessibilityLabel {
    int type = [[self safeValueForKey:@"arrowType"] intValue];
    NSString *key = nil;
    if (type == 59) {
        if ([[self safeValueForKey:@"superview"] isKindOfClass:NSClassFromString(@"CalendarMonthControl")]) {
            key = @"previous.month.arrow.button";
        } else if ([[self safeValueForKey:@"superview"] isKindOfClass:NSClassFromString(@"CalendarDayBanner")]) {
            key = @"previous.day.arrow.button";
        }
    } else if (type != 60) {
        return nil;
    }
    if (key == nil) {
        if ([[self safeValueForKey:@"superview"] isKindOfClass:NSClassFromString(@"CalendarMonthControl")]) {
            key = @"next.month.arrow.button";
        } else if ([[self safeValueForKey:@"superview"] isKindOfClass:NSClassFromString(@"CalendarDayBanner")]) {
            key = @"next.day.arrow.button";
        } else {
            return nil;
        }
    }
    return accessibilityLocalizedString(key);
}

- (void)_notifyArrowDown {
    [super _notifyArrowDown];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

#pragma mark - List view, event editing

@implementation CalendarListViewAccessibility (SafeCategory)

/* The list itself is never the hit element. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(id)event {
    id hit = [super _accessibilityHitTest:point withEvent:event];
    if (hit == self) {
        hit = nil;
    }
    return hit;
}

@end

@implementation CalendarEventDateEditItemAccessibility (SafeCategory)

- (id)cellForSubitemAtIndex:(int)index givenEditModel:(id)model {
    return [super cellForSubitemAtIndex:index givenEditModel:model];
}

@end

@implementation CalendarListHeaderCellAccessibility (SafeCategory)

/* "<weekday>, <month> <day>" of the header's date. */
- (NSString *)accessibilityLabel {
    double when = [[self safeValueForKey:@"_date"] doubleValue];
    CFTypeRef timeZone = CalCopyTimeZone();
    MCALAXGregorianDate date = CalAbsoluteTimeGetGregorianDate(when, timeZone);
    CFRelease(timeZone);
    NSDateComponents *components = [[NSDateComponents alloc] init];
    [components setDay:date.day];
    [components setMonth:date.month];
    [components setYear:date.year];
    id day = [[NSCalendar currentCalendar] dateFromComponents:components];
    [components release];
    NSDateFormatter *formatter = [[NSDateFormatter allocWithZone:NULL] init];
    [formatter setDateFormat:@"EEEE, MMMM d"];
    NSString *label = [formatter stringFromDate:day];
    [formatter release];
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

/* An empty month / list reads the app's own "No Events" text. */
@implementation CalendarMonthViewAccessibility (SafeCategory)

- (void)_updateOccurrenceTable {
    [super _updateOccurrenceTable];
    id table = [self safeValueForKey:@"_occurrenceTable"];
    id subviews = [table safeValueForKey:@"subviews"];
    id noEvents = [self safeValueForKey:@"_noEventsView"];
    id label = [subviews containsObject:noEvents] ? [noEvents accessibilityLabel] : nil;
    [table setAccessibilityLabel:label];
}

@end

@implementation CalendarListControllerAccessibility (SafeCategory)

- (void)_reloadDataAndCheckBottom {
    [super _reloadDataAndCheckBottom];
    id list = [self safeValueForKey:@"_calendarListView"];
    id subviews = [list safeValueForKey:@"subviews"];
    id noElements = [self safeValueForKey:@"_noElementsView"];
    id label = [subviews containsObject:noElements] ? [noElements accessibilityLabel] : nil;
    [list setAccessibilityLabel:label];
}

@end
