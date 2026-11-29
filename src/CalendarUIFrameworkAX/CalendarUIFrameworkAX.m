#include "CUIAXInternal.h"
#include "AXRuntime.h"

/* The armv6 rewrite of CalendarUIFramework.axbundle (3GS __text 0xc00-0x1680, the whole bundle: 11
 * classes, 6 categories), loaded by UIAccessibilityLoader into any process that has
 * CalendarUI.framework loaded (Calendar; Messages for vCal attachments).
 *
 * What it covers: the day view's banner ("Monday, <date>" with the date as a date token), event
 * blocks in the day view and event rows in the list and month views ("<title>, <time>, all day,
 * <date>, <location>, <calendar>" with clock-time and date tokens), and the event detail title and
 * notes cells. The date and time strings come from CalendarUI.framework's own NSObject
 * accessibility helpers (+_accessibilityStringForDate: and friends, present in the 2G CalendarUI)
 * and Calendar.framework's C API. */

extern UIAccessibilityTraits UIAccessibilityTraitButton;

/* Calendar.framework (3.1.3) types and functions, linked two-level as on the 3GS. */
typedef struct {
    int32_t year;
    int8_t month;
    int8_t day;
    int8_t hour;
    int8_t minute;
    double second;
} CalGregorianDate;
typedef const void *CFTimeZoneRef;
typedef struct CalEventOccurrence *CalEventOccurrenceRef;
typedef const void *CalEventRef;
typedef const void *CalCalendarRef;
extern CalEventRef CalEventOccurrenceGetEvent(CalEventOccurrenceRef occurrence);
extern int CalEventOccurrenceGetDate(CalEventOccurrenceRef occurrence);
extern CalGregorianDate CalAbsoluteTimeGetGregorianDate(double at, CFTimeZoneRef tz);
extern CFStringRef CalStringForDate(CalGregorianDate date, int flags);
extern CalCalendarRef CalEventCopyCalendar(CalEventRef event);
extern CFStringRef CalCalendarCopyTitle(CalCalendarRef calendar);
extern int CalGregorianDateGetDayOfWeek(CalGregorianDate date, CFTimeZoneRef tz);
extern void CFRelease(CFTypeRef cf);

@interface UITableView : NSObject
@end

@interface NSObject (CUIAXAppMessages)
+ (id)_accessibilityStringForDayOfWeek:(int)day;
+ (id)_accessibilityStringForDate:(CalGregorianDate)date;
+ (void)_accessibilityCalDetailStringForEvent:(void *)event occurrenceDate:(int)date
                                 inDateString:(id *)dateString inTimeString:(id *)timeString;
+ (void)_accessibilityCalGetHourDesignatorsForAM:(id *)am andPM:(id *)pm;
- (void)getBytes:(void *)buffer;
- (UIAccessibilityTraits)accessibilityTraits;
- (id)superview;
- (id)delegate;
- (id)indexPathForCell:(id)cell;
- (NSInteger)row;
- (id)initWithString:(NSString *)string;
@end

CUIAX_SAFE_CATEGORY_INTERFACE(CalendarDayBannerNameViewAccessibility)
CUIAX_SAFE_CATEGORY_INTERFACE(CalendarDayOccurrenceViewAccessibility)
CUIAX_SAFE_CATEGORY_INTERFACE(CalendarOccurrenceCellAccessibility)
CUIAX_SAFE_CATEGORY_INTERFACE(CalendarEventDetailTitleCellAccessibility)
CUIAX_SAFE_CATEGORY_INTERFACE(CalendarEventDetailNotesCellAccessibility)

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.CalendarUIFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXCalendarUIGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the host. */
static void _CUIAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        CUIAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass (no +accessibilityBundles: NSObject's default applies). */
@interface AXCalendarUIGlue : NSObject
+ (void)accessibilityInitializeBundle;
@end

@implementation AXCalendarUIGlue

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        CUIAX_TRACE(@"VOT2G: +[AXCalendarUIGlue accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _CUIAXInstallSafeCategory(@"CalendarEventDetailTitleCellAccessibility");
        _CUIAXInstallSafeCategory(@"CalendarDayBannerNameViewAccessibility");
        _CUIAXInstallSafeCategory(@"CalendarDayOccurrenceViewAccessibility");
        _CUIAXInstallSafeCategory(@"CalendarOccurrenceCellAccessibility");
        _CUIAXInstallSafeCategory(@"CalendarEventDetailNotesCellAccessibility");
    }
}

@end

#pragma mark - CalendarDayBannerNameView

@implementation CalendarDayBannerNameViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits];
}

/* "<weekday>, <date>", the date part marked as a date token. The day comes from the view's
 * _accessibilityDay (an NSData holding a CalGregorianDate). */
- (NSString *)accessibilityLabel {
    CalGregorianDate day;
    [[self safeValueForKey:@"_accessibilityDay"] getBytes:&day];
    id weekday = [NSObject _accessibilityStringForDayOfWeek:CalGregorianDateGetDayOfWeek(day, NULL)];
    NSUInteger weekdayLength = [weekday length];
    id date = [NSObject _accessibilityStringForDate:day];
    NSUInteger dateLength = [date length];
    NSString *text = [NSString stringWithFormat:@"%@, %@", weekday, date];
    AXAttributedString *label = [[[AXAttributedString allocWithZone:NULL] initWithString:text] autorelease];
    [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDate
              withRange:NSMakeRange(weekdayLength + 2, dateLength)];
    return (NSString *)label;
}

@end

@implementation CalendarDayBannerNameViewAccessibility

+ (void)_initializeSafeCategory {
    CUIAX_INSTALL_ON(@"CalendarDayBannerNameView");
}

@end

@implementation CalendarDayBannerNameViewAccessibility_super
@end

#pragma mark - CalendarDayOccurrenceView (an event block in the day view)

@implementation CalendarDayOccurrenceViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "<title>. <location>. <time>. " (each part only when non-empty; the time from CalendarUI's
 * +_accessibilityCalDetailStringForEvent:..., the date string it returns is not used). */
- (NSString *)accessibilityLabel {
    id title = [self safeValueForKey:@"_title"];
    id location = [self safeValueForKey:@"_location"];
    CalEventOccurrenceRef occurrence = NULL;
    [[self safeValueForKey:@"_accessibilityCalEventOccurrence"] getBytes:&occurrence];
    id dateString = nil;
    id timeString = nil;
    if (occurrence != NULL) {
        CalEventRef event = CalEventOccurrenceGetEvent(occurrence);
        if (event != NULL) {
            [NSObject _accessibilityCalDetailStringForEvent:(void *)event
                                             occurrenceDate:CalEventOccurrenceGetDate(occurrence)
                                               inDateString:&dateString inTimeString:&timeString];
        }
    }
    NSMutableString *label = [NSMutableString string];
    if ([title length] != 0) {
        [label appendFormat:@"%@. ", title];
    }
    if ([location length] != 0) {
        [label appendFormat:@"%@. ", location];
    }
    if ([timeString length] != 0) {
        [label appendFormat:@"%@. ", timeString];
    }
    return label;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitButton;
}

@end

@implementation CalendarDayOccurrenceViewAccessibility

+ (void)_initializeSafeCategory {
    CUIAX_INSTALL_ON(@"CalendarDayOccurrenceView");
}

@end

@implementation CalendarDayOccurrenceViewAccessibility_super
@end

#pragma mark - NSObject (ZOTNSObjectCalendarModel)

/* Empty defaults on NSObject (3GS 0xfec): declare the calendar model's occurrence lookups. */
@implementation NSObject (ZOTNSObjectCalendarModel)

- (int)occurrenceIndexFromIndexPath:(id)indexPath {
    (void)indexPath;
    return 0;
}

- (CalEventOccurrenceRef)cachedOccurrenceAtIndex:(int)index {
    (void)index;
    return NULL;
}

@end

#pragma mark - CalendarOccurrenceCell (an event row in the list and month views)

@implementation CalendarOccurrenceCellAccessibility (SafeCategory)

/* "<title>, <time>, <all day><date>, <location>, <calendar>" (3GS 0x1010, read against the
 * disassembly): the time with its AM/PM designator placed and spaced as the locale wants (CalendarUI's
 * hour-designator helpers) unless 24-hour, marked as a clock-time token; the occurrence date (from
 * the list controller's model or the month view's selected-day occurrences) marked as a date token;
 * the calendar's title last. */
- (id)accessibilityTableViewCellText {
    id title = [self safeValueForKey:@"_title"];
    id location = [self safeValueForKey:@"_location"];
    id timeString = [self safeValueForKey:@"_timeString"];
    int designator = [[self safeValueForKey:@"designator"] intValue];
    int isAllDay = [[self safeValueForKey:@"isAllDay"] intValue];
    id dateString = nil;
    id calendarTitle = nil;
    id table = [self superview];
    if ([table isKindOfClass:[UITableView class]]) {
        id delegate = [table delegate];
        id indexPath = [table indexPathForCell:self];
        CalEventOccurrenceRef occurrence = NULL;
        BOOL found = NO;
        if ([delegate isKindOfClass:NSClassFromString(@"CalendarListController")]) {
            id model = [delegate safeValueForKey:@"_model"];
            int index = [model occurrenceIndexFromIndexPath:indexPath];
            if (index != 0x7fffffff) {
                occurrence = [model cachedOccurrenceAtIndex:index];
                found = YES;
            }
        } else if ([delegate isKindOfClass:NSClassFromString(@"CalendarMonthView")]) {
            NSInteger row = [indexPath row];
            occurrence = (CalEventOccurrenceRef)[[delegate safeValueForKey:@"_selectedDayOccurrences"] objectAtIndex:(NSUInteger)row];
            found = YES;
        }
        CalEventRef event = (found && occurrence != NULL) ? CalEventOccurrenceGetEvent(occurrence) : NULL;
        if (event != NULL) {
            int date = CalEventOccurrenceGetDate(occurrence);
            dateString = date > 1 ? (id)CalStringForDate(CalAbsoluteTimeGetGregorianDate((double)date, NULL), 0) : nil;
            CalCalendarRef calendar = CalEventCopyCalendar(event);
            if (calendar != NULL) {
                calendarTitle = (id)CalCalendarCopyTitle(calendar);
                CFRelease(calendar);
            }
        }
    }
    NSMutableString *text = [NSMutableString string];
    if ([title length] != 0) {
        [text appendFormat:@"%@, ", title];
    }
    NSUInteger timeStart = 0x7fffffff;
    NSUInteger timeLength = 0;
    if ([timeString length] != 0) {
        timeStart = [text length];
        if ([[NSObject safeValueForKey:@"_accessibilityCalShow24Hours"] boolValue]) {
            [text appendFormat:@"%@, ", timeString];
        } else {
            id designatorString = nil;
            if (designator == 1) {
                [NSObject _accessibilityCalGetHourDesignatorsForAM:&designatorString andPM:NULL];
            } else if (designator == 2) {
                [NSObject _accessibilityCalGetHourDesignatorsForAM:NULL andPM:&designatorString];
            } else {
                [NSObject _accessibilityCalGetHourDesignatorsForAM:NULL andPM:NULL];
            }
            BOOL space = [[NSObject safeValueForKey:@"_accessibilityCalSpaceBetweenDesignatorsAndHour"] boolValue];
            BOOL before = [[NSObject safeValueForKey:@"_accessibilityCalHourDesignatorsAreBeforeHour"] boolValue];
            if (designatorString == nil) {
                [text appendFormat:@"%@, ", timeString];
            } else if (before) {
                [text appendFormat:@"%@%@%@", designatorString, space ? @" " : @"", timeString];
            } else {
                [text appendFormat:@"%@%@%@", timeString, space ? @" " : @"", designatorString];
            }
        }
        timeLength = [text length] - timeStart;
    }
    if (isAllDay != 0) {
        [text appendString:accessibilityLocalizedString(@"all.day.event")];
    }
    NSUInteger dateStart = 0x7fffffff;
    NSUInteger dateLength = 0;
    if ([dateString length] != 0) {
        dateStart = [text length];
        [text appendFormat:@"%@, ", dateString];
        dateLength = [text length] - dateStart;
    }
    if ([location length] != 0) {
        [text appendFormat:@"%@, ", location];
    }
    if ([calendarTitle length] != 0) {
        [text appendFormat:@"%@", calendarTitle];
    }
    AXAttributedString *attributed = [AXAttributedString axAttributedStringWithString:text];
    if (dateStart != 0x7fffffff) {
        [attributed setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDate
                       withRange:NSMakeRange(dateStart, dateLength)];
    }
    if (timeStart != 0x7fffffff) {
        [attributed setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenClockTime
                       withRange:NSMakeRange(timeStart, timeLength)];
    }
    [calendarTitle release];
    return attributed;
}

@end

@implementation CalendarOccurrenceCellAccessibility

+ (void)_initializeSafeCategory {
    CUIAX_INSTALL_ON(@"CalendarOccurrenceCell");
}

@end

@implementation CalendarOccurrenceCellAccessibility_super
@end

#pragma mark - CalendarEventDetailTitleCell and CalendarEventDetailNotesCell

@implementation CalendarEventDetailTitleCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* calendar.event.detail with title, location, date and time ("" for a missing one). */
- (NSString *)accessibilityLabel {
    id title = [[self safeValueForKey:@"titleView"] accessibilityLabel];
    if (title == nil) {
        title = @"";
    }
    id location = [[self safeValueForKey:@"locationView"] accessibilityLabel];
    if (location == nil) {
        location = @"";
    }
    id date = [[self safeValueForKey:@"dateView"] accessibilityLabel];
    if (date == nil) {
        date = @"";
    }
    id time = [[self safeValueForKey:@"timeView"] accessibilityLabel];
    if (time == nil) {
        time = @"";
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(@"calendar.event.detail"), title, location, date, time];
}

@end

@implementation CalendarEventDetailTitleCellAccessibility

+ (void)_initializeSafeCategory {
    CUIAX_INSTALL_ON(@"CalendarEventDetailTitleCell");
}

@end

@implementation CalendarEventDetailTitleCellAccessibility_super
@end

@implementation CalendarEventDetailNotesCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "<Notes>. <the notes>. " (each part only when non-empty). */
- (NSString *)accessibilityLabel {
    id heading = [[self safeValueForKey:@"_notesTitleView"] accessibilityLabel];
    id notes = [[self safeValueForKey:@"_notesView"] accessibilityLabel];
    NSMutableString *label = [NSMutableString string];
    if ([heading length] != 0) {
        [label appendFormat:@"%@. ", heading];
    }
    if ([notes length] != 0) {
        [label appendFormat:@"%@. ", notes];
    }
    return label;
}

@end

@implementation CalendarEventDetailNotesCellAccessibility

+ (void)_initializeSafeCategory {
    CUIAX_INSTALL_ON(@"CalendarEventDetailNotesCell");
}

@end

@implementation CalendarEventDetailNotesCellAccessibility_super
@end
