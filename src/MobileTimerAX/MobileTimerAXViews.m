#include "MTAXInternal.h"
#include "AXRuntime.h"

/* MobileTimer.axbundle, the rest of the 3GS bundle (__text 0x17ac-0x2404): the time reformatter
 * ("1:05:30" -> "1 hour, 5 minutes, 30 seconds"), the world clock, alarm, stopwatch lap and timer
 * views, the stopwatch / timer start and stop sounds and layout changes, and the empty-list label. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitUpdatesFrequently;
typedef uint32_t SystemSoundID;
extern int32_t AudioServicesCreateSystemSoundID(CFURLRef inFileURL, SystemSoundID *outSystemSoundID);
extern void AudioServicesPlaySystemSound(SystemSoundID inSystemSoundID);

@interface NSObject (MTAXViewMessages)
- (NSArray *)componentsSeparatedByString:(NSString *)separator;
- (id)componentsJoinedByString:(NSString *)separator;
- (id)reverseObjectEnumerator;
- (NSArray *)allObjects;
- (double)doubleValue;
- (BOOL)isOn;
- (id)accessibilityIdentification;
- (void)accessibilitySetIdentification:(id)identification;
- (UIAccessibilityTraits)accessibilityTraits;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityLabel:(id)label;
- (void)setIsAccessibilityElement:(BOOL)isElement;
- (id)_accessibilityFormatTime:(double)time showHours:(BOOL *)showHours showSubseconds:(BOOL)showSubseconds;
- (id)initWithFrame:(CGRect)frame timeLabelFrame:(CGRect)timeLabelFrame currentLapTimeLabelFrame:(CGRect)lapFrame;
- (void)loadView;
- (void)setMode:(int)mode;
- (void)_stopTimer;
- (void)_startTimer;
+ (id)fileURLWithPath:(NSString *)path;
@end

MTAX_SAFE_CATEGORY_INTERFACE(TimeViewAccessibility)
MTAX_SAFE_CATEGORY_INTERFACE(WorldClockCellAccessibility)
MTAX_SAFE_CATEGORY_INTERFACE(AlarmCellAccessibility)
MTAX_SAFE_CATEGORY_INTERFACE(LapTableCellAccessibility)
MTAX_SAFE_CATEGORY_INTERFACE(DigitalClockLabelAccessibility)
MTAX_SAFE_CATEGORY_INTERFACE(StopwatchTimeViewAccessibility)
MTAX_SAFE_CATEGORY_INTERFACE(MobileTimerUILabelAccessiblity)
MTAX_SAFE_CATEGORY_INTERFACE(TableViewControllerAccessibility)
MTAX_SAFE_CATEGORY_INTERFACE(TimerTimeViewAccessibility)
MTAX_SAFE_CATEGORY_INTERFACE(LapControlAccessibility)
MTAX_SAFE_CATEGORY_INTERFACE(TimerViewControllerAccessibility)

#pragma mark - accessibilityReformatTime

/* Exported (symbol _accessibilityReformatTime): "h:mm:ss" (or "m:ss", "ss.ss") spoken as
 * "<h> hours, <m> minutes, <s> seconds". The ":" parts are taken from the right: seconds (singular
 * when |(int)(s - 1)| < 0.0001, that is 1 <= s < 2), then minutes and hours when positive, each
 * through its *.format.singular / .plural string; joined right-to-left order reversed with ", "
 * (3GS 0x17ac, read against the disassembly). */
NSString *accessibilityReformatTime(NSString *time) {
    NSArray *parts = [time componentsSeparatedByString:@":"];
    NSMutableArray *spoken = [[NSMutableArray allocWithZone:NULL] init];
    int position = 0;
    for (int index = (int)[parts count] - 1; index >= 0; index--, position++) {
        id part = [parts objectAtIndex:index];
        NSString *key = nil;
        if (position == 0) {
            int whole = (int)([part doubleValue] - 1.0);
            if (whole < 0) {
                whole = -whole;
            }
            key = (double)whole < 0.0001 ? @"seconds.format.singular" : @"seconds.format.plural";
        } else if (position == 1) {
            if ([part intValue] > 0) {
                key = [part intValue] == 1 ? @"minutes.format.singular" : @"minutes.format.plural";
            }
        } else if (position == 2) {
            if ([part intValue] > 0) {
                key = [part intValue] == 1 ? @"hours.format.singular" : @"hours.format.plural";
            }
        }
        if (key != nil) {
            NSString *format = accessibilityLocalizedString(key);
            if (format != nil) {
                [spoken addObject:[NSString stringWithFormat:format, part]];
            }
        }
    }
    id result = [[[spoken reverseObjectEnumerator] allObjects] componentsJoinedByString:@", "];
    [spoken release];
    return result;
}

#pragma mark - TimeView

@implementation TimeViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitUpdatesFrequently;
}

- (NSString *)accessibilityLabel {
    return accessibilityReformatTime([[self safeValueForKey:@"_timeLabel"] accessibilityLabel]);
}

@end

@implementation TimeViewAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"TimeView");
}

@end

@implementation TimeViewAccessibility_super
@end

#pragma mark - WorldClockCell

@implementation WorldClockCellAccessibility (SafeCategory)

/* "<city>, <time>, <day>, " with the time marked as a clock-time token. */
- (id)accessibilityTableViewCellText {
    id city = [[self safeValueForKey:@"cityLabel"] safeValueForKey:@"text"];
    id clock = [self safeValueForKey:@"digitalClock"];
    id timeLabel = [clock safeValueForKey:@"timeLabel"];
    id day = [[clock safeValueForKey:@"dayLabel"] safeValueForKey:@"text"];
    id time = [timeLabel accessibilityLabel];
    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"%@, ", city];
    NSUInteger start = [text length];
    [text appendFormat:@"%@, ", time];
    NSUInteger end = [text length];
    [text appendFormat:@"%@, ", day];
    AXAttributedString *attributed = [AXAttributedString axAttributedStringWithString:text];
    [attributed setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenClockTime
                   withRange:NSMakeRange(start, end - start)];
    return attributed;
}

@end

@implementation WorldClockCellAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"WorldClockCell");
}

@end

@implementation WorldClockCellAccessibility_super
@end

#pragma mark - AlarmCell

@implementation AlarmCellAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"AlarmCell");
}

@end

@implementation AlarmCellAccessibility_super
@end

@implementation AlarmCellAccessibility (SafeCategory)

/* alarm.cell.text with on/off, the alarm's label, its time and its repeat days. */
- (id)accessibilityTableViewCellText {
    id repeat = [[self safeValueForKey:@"repeatLabel"] accessibilityLabel];
    id name = [[self safeValueForKey:@"alarmLabel"] accessibilityLabel];
    id clock = [[self safeValueForKey:@"clockLabel"] accessibilityLabel];
    BOOL on = [[self safeValueForKey:@"switchControl"] isOn];
    NSString *format = accessibilityLocalizedString(@"alarm.cell.text");
    NSString *state = accessibilityLocalizedString(on ? @"alarm.active" : @"alarm.inactive");
    return [NSString stringWithFormat:format, state, name, clock, repeat];
}

@end

#pragma mark - LapTableCell

@implementation LapTableCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitUpdatesFrequently;
}

/* "Lap <n>, <time>" (the cell's own -_accessibilityFormatTime:showHours:showSubseconds: with
 * subseconds, reformatted), or the empty-lap text for the placeholder row (lap INT_MAX). */
- (NSString *)accessibilityLabel {
    int lap = [[self safeValueForKey:@"lap"] intValue];
    if (lap == 0x7fffffff) {
        return accessibilityLocalizedString(@"lap.cell.empty.text");
    }
    double time = [[self safeValueForKey:@"time"] doubleValue];
    BOOL showHours;
    NSString *spoken = accessibilityReformatTime([self _accessibilityFormatTime:time showHours:&showHours showSubseconds:YES]);
    return [NSString stringWithFormat:accessibilityLocalizedString(@"lap.cell.text"), lap, spoken];
}

@end

@implementation LapTableCellAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"LapTableCell");
}

@end

@implementation LapTableCellAccessibility_super
@end

#pragma mark - DigitalClockLabel and StopwatchTimeView

@implementation DigitalClockLabelAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

@implementation DigitalClockLabelAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"DigitalClockLabel");
}

@end

@implementation DigitalClockLabelAccessibility_super
@end

@implementation StopwatchTimeViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

/* Tag the stopwatch's two labels (spoken by the UILabel category below) and mark them as
 * frequently updating. */
- (id)initWithFrame:(CGRect)frame timeLabelFrame:(CGRect)timeLabelFrame currentLapTimeLabelFrame:(CGRect)lapFrame {
    id view = [super initWithFrame:frame timeLabelFrame:timeLabelFrame currentLapTimeLabelFrame:lapFrame];
    id timeLabel = [view safeValueForKey:@"_timeLabel"];
    [timeLabel accessibilitySetIdentification:@"timeLabel"];
    [timeLabel setAccessibilityTraits:[timeLabel accessibilityTraits] | UIAccessibilityTraitUpdatesFrequently];
    id lapLabel = [view safeValueForKey:@"_currentLapTimeLabel"];
    [lapLabel accessibilitySetIdentification:@"currentLapTimeLabel"];
    [lapLabel setAccessibilityTraits:[lapLabel accessibilityTraits] | UIAccessibilityTraitUpdatesFrequently];
    return view;
}

@end

@implementation StopwatchTimeViewAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"StopwatchTimeView");
}

@end

@implementation StopwatchTimeViewAccessibility_super
@end

#pragma mark - UILabel (the stopwatch labels; the 3GS spells the class ...Accessiblity)

@implementation MobileTimerUILabelAccessiblity

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"UILabel");
}

@end

@implementation MobileTimerUILabelAccessiblity_super
@end

@implementation MobileTimerUILabelAccessiblity (SafeCategory)

/* "Elapsed time <t>" / "Lap time <t>" for the tagged stopwatch labels. */
- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    NSString *format;
    if ([identification isEqualToString:@"timeLabel"]) {
        format = accessibilityLocalizedString(@"elapsed.time.format");
    } else if ([identification isEqualToString:@"currentLapTimeLabel"]) {
        format = accessibilityLocalizedString(@"lap.time.format");
    } else {
        return [super accessibilityLabel];
    }
    return [NSString stringWithFormat:format, accessibilityReformatTime([super accessibilityLabel])];
}

@end

#pragma mark - TableViewController (the empty list)

@implementation TableViewControllerAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"TableViewController");
}

@end

@implementation TableViewControllerAccessibility_super
@end

@implementation TableViewControllerAccessibility (SafeCategory)

/* An empty list ("No Alarms"): the table speaks the no-items text, the label itself is hidden. */
- (void)loadView {
    [super loadView];
    id noItemsLabel = [self safeValueForKey:@"_noItemsLabel"];
    if (noItemsLabel != nil) {
        id table = [self safeValueForKey:@"_itemsTable"];
        id text = [noItemsLabel accessibilityLabel];
        if ([text length] != 0) {
            [noItemsLabel setIsAccessibilityElement:NO];
            [table setAccessibilityLabel:text];
        }
    }
}

@end

#pragma mark - TimerTimeView

@implementation TimerTimeViewAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"TimerTimeView");
}

@end

@implementation TimerTimeViewAccessibility_super
@end

@implementation TimerTimeViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *label = [super accessibilityLabel];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"timer.countdown.text"), label];
}

@end

#pragma mark - LapControl (stopwatch start / stop)

/* Private (nm: b): the start and stop sounds, created on first use from the bundle's
 * timer-start.aiff / timer-stop.aiff. */
static SystemSoundID StopSound = 0;
static SystemSoundID StartSound = 0;

@implementation LapControlAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"LapControl");
}

@end

@implementation LapControlAccessibility_super
@end

@implementation LapControlAccessibility (SafeCategory)

/* On a real mode change: modes 1 and 3 (stopped / paused) play the stop sound, mode 2 (running)
 * the start sound, then a layout change is posted (also for any other new mode). */
- (void)setMode:(int)mode {
    int oldMode = [[self safeValueForKey:@"mode"] intValue];
    [super setMode:mode];
    if (oldMode == mode) {
        return;
    }
    SystemSoundID *sound = NULL;
    if (mode == 1 || mode == 3) {
        if (StopSound == 0) {
            NSString *path = [[NSBundle bundleWithIdentifier:@"com.apple.MobileTimer.axbundle"] pathForResource:@"timer-stop" ofType:@"aiff"];
            AudioServicesCreateSystemSoundID((CFURLRef)[NSURL fileURLWithPath:path], &StopSound);
        }
        sound = &StopSound;
    } else if (mode == 2) {
        if (StartSound == 0) {
            NSString *path = [[NSBundle bundleWithIdentifier:@"com.apple.MobileTimer.axbundle"] pathForResource:@"timer-start" ofType:@"aiff"];
            AudioServicesCreateSystemSoundID((CFURLRef)[NSURL fileURLWithPath:path], &StartSound);
        }
        sound = &StartSound;
    }
    if (sound != NULL) {
        MTAX_TRACE(@"VOT2G: Clock lap control mode %d -> %d, sound %u", oldMode, mode, (unsigned int)*sound);
        AudioServicesPlaySystemSound(*sound);
    }
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

#pragma mark - TimerViewController

@implementation TimerViewControllerAccessibility

+ (void)_initializeSafeCategory {
    MTAX_INSTALL_ON(@"TimerViewController");
}

@end

@implementation TimerViewControllerAccessibility_super
@end

@implementation TimerViewControllerAccessibility (SafeCategory)

- (void)_stopTimer {
    [super _stopTimer];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_startTimer {
    [super _startTimer];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end
