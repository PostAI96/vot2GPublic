#include "VMAXInternal.h"

/* Tier B completion (second worker): the 8 view / controller safe categories of VoiceMemos.axbundle
 * (3GS __text 0xc0c-0x2c60, outside the app category and glue in VoiceMemosAX.m), the
 * RCUIAccessibilityMockSlider element class (0x1a24) and the file-local _createFormatDurationString
 * (0x1fe8), in the 3GS __text order. Format strings, numeric constants (the VU meter's "* 20 - 20",
 * the 0.17-of-a-handle-width slider step, DBL_EPSILON in the trim limits) and string-array slots were
 * taken from the thumb disassembly where Ghidra dropped or garbled them. */

VMAX_SAFE_CATEGORY_INTERFACE(UIVoiceMemosButtonAccessibility)
VMAX_SAFE_CATEGORY_INTERFACE(RCControlsViewAccessibility)
VMAX_SAFE_CATEGORY_INTERFACE(VoiceMemosUIImageViewAccessibility)
VMAX_SAFE_CATEGORY_INTERFACE(RCSavedRecordingTableViewCellAccessibility)
VMAX_SAFE_CATEGORY_INTERFACE(RCRecordingDetailViewControllerAccessibility)
VMAX_SAFE_CATEGORY_INTERFACE(RCSavedRecordingsViewControllerAccessibility)
VMAX_SAFE_CATEGORY_INTERFACE(RCTrimControllerAccessibility)
VMAX_SAFE_CATEGORY_INTERFACE(RCTrimControlAccessibility)

@implementation UIVoiceMemosButtonAccessibility

+ (void)_initializeSafeCategory {
    VMAX_INSTALL_ON(@"UIButton");
}

@end

@implementation UIVoiceMemosButtonAccessibility_super
@end

@implementation RCControlsViewAccessibility

+ (void)_initializeSafeCategory {
    VMAX_INSTALL_ON(@"RCControlsView");
}

@end

@implementation RCControlsViewAccessibility_super
@end

@implementation VoiceMemosUIImageViewAccessibility

+ (void)_initializeSafeCategory {
    VMAX_INSTALL_ON(@"UIImageView");
}

@end

@implementation VoiceMemosUIImageViewAccessibility_super
@end

@implementation RCSavedRecordingTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    VMAX_INSTALL_ON(@"RCSavedRecordingTableViewCell");
}

@end

@implementation RCSavedRecordingTableViewCellAccessibility_super
@end

@implementation RCRecordingDetailViewControllerAccessibility

+ (void)_initializeSafeCategory {
    VMAX_INSTALL_ON(@"RCRecordingDetailViewController");
}

@end

@implementation RCRecordingDetailViewControllerAccessibility_super
@end

@implementation RCSavedRecordingsViewControllerAccessibility

+ (void)_initializeSafeCategory {
    VMAX_INSTALL_ON(@"RCSavedRecordingsViewController");
}

@end

@implementation RCSavedRecordingsViewControllerAccessibility_super
@end

@implementation RCTrimControllerAccessibility

+ (void)_initializeSafeCategory {
    VMAX_INSTALL_ON(@"RCTrimController");
}

@end

@implementation RCTrimControllerAccessibility_super
@end

@implementation RCTrimControlAccessibility

+ (void)_initializeSafeCategory {
    VMAX_INSTALL_ON(@"RCTrimControl");
}

@end

@implementation RCTrimControlAccessibility_super
@end

#pragma mark - Recorder: buttons, controls view, VU meter

@implementation UIVoiceMemosButtonAccessibility (SafeCategory)

/* The recorder's two buttons speak their current action: "Show recordings" / "Stop recording" (the
 * list button while recording) and "Record" / "Pause". */
- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    NSString *key;
    if ([identification isEqualToString:@"showRecordingButton"]) {
        int state = [[[self safeValueForKey:@"superview"] safeValueForKey:@"_recordingState"] intValue];
        key = (state == 1) ? @"stop.recordings.button" : @"show.recordings.button";
    } else if ([identification isEqualToString:@"recordButton"]) {
        int state = [[[self safeValueForKey:@"superview"] safeValueForKey:@"_recordingState"] intValue];
        key = (state == 1) ? @"pause.recording.button" : @"record.button";
    } else {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(key);
}

@end

@implementation RCControlsViewAccessibility (SafeCategory)

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

/* Remembers the VU meter image (the "vu.png" subview of the "bezel.png" subview) as an object ivar,
 * so the level setter below can give it a value. */
- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self == nil) {
        return nil;
    }
    if (UIAccessibilityObjectIvarForKey(self) != nil) {
        return self;
    }
    for (id subview in [self subviews]) {
        id identification = [subview accessibilityIdentification];
        if (identification != nil && [identification rangeOfString:@"bezel.png"].location != NSNotFound) {
            for (id inner in [subview subviews]) {
                id innerIdentification = [inner accessibilityIdentification];
                if (innerIdentification != nil && [innerIdentification rangeOfString:@"vu.png"].location != NSNotFound) {
                    UIAccessibilitySetObjectIvarForKey(inner, self);
                    return self;
                }
            }
            return self;
        }
    }
    return self;
}

- (void)setRecordingState:(int)state {
    [super setRecordingState:state];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* The VU meter's value, vu.format with level * 20 - 20 ("%d VU" in English), refreshed when the level changed (or has no value). */
- (void)setAverageAudioLevel:(float)average peakAudioLevel:(float)peak force:(BOOL)force {
    float before = [[self safeValueForKey:@"_level"] floatValue];
    [super setAverageAudioLevel:average peakAudioLevel:peak force:force];
    float after = [[self safeValueForKey:@"_level"] floatValue];
    id meter = UIAccessibilityObjectIvarForKey(self);
    if (before != after || [meter accessibilityValue] == nil) {
        NSString *value = [[NSString allocWithZone:NULL] initWithFormat:accessibilityLocalizedString(@"vu.format"),
                                                                         (int)((double)after * 20.0 - 20.0)];
        [meter setAccessibilityValue:value];
        [value release];
    }
}

@end

@implementation VoiceMemosUIImageViewAccessibility (SafeCategory)

/* The VU meter image is an element; other images keep UIKit's behaviour. */
- (BOOL)isAccessibilityElement {
    id identification = [self accessibilityIdentification];
    if (identification != nil && [identification rangeOfString:@"vu.png"].location != NSNotFound) {
        return YES;
    }
    return [super isAccessibilityElement];
}

- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    if (identification != nil && [identification rangeOfString:@"vu.png"].location != NSNotFound) {
        return accessibilityLocalizedString(@"vu.meter");
    }
    return [super accessibilityLabel];
}

@end

#pragma mark - Saved recordings

@implementation RCSavedRecordingTableViewCellAccessibility (SafeCategory)

/* The cell speaks for its play/pause button. */
- (void)layoutSubviews {
    [super layoutSubviews];
    [[self safeValueForKey:@"_playbackControlButton"] setIsAccessibilityElement:NO];
}

/* "Double tap to play or pause" on the highlighted (selected) cell. */
- (NSString *)accessibilityHint {
    if (([self accessibilityTraits] & UIAccessibilityTraitHighlighted) != 0) {
        return accessibilityLocalizedString(@"play.pause.hint");
    }
    return nil;
}

/* "[Playing|Paused, ]<name>, <date>, <seconds>" with the date and duration tokens. */
- (NSString *)accessibilityLabel {
    NSMutableString *text = [NSMutableString string];
    id name = [[self safeValueForKey:@"_nameLabel"] accessibilityLabel];
    id date = [[self safeValueForKey:@"_dateLabel"] accessibilityLabel];
    NSString *duration = [NSString stringWithFormat:@"%d",
                                   (int)[[[self safeValueForKey:@"_savedRecording"] safeValueForKey:@"duration"] doubleValue]];
    int state = [[self safeValueForKey:@"_playbackState"] intValue];
    if (([self accessibilityTraits] & UIAccessibilityTraitHighlighted) != 0) {
        NSString *key = nil;
        if (state == 1) {
            key = @"playing.status";
        } else if (state == 0) {
            key = @"paused.status";
        }
        if (key != nil) {
            [text appendFormat:@"%@, ", accessibilityLocalizedString(key)];
        }
    }
    if ([name length] != 0) {
        [text appendFormat:@"%@, ", name];
    }
    NSRange dateRange = NSMakeRange(NSNotFound, 0);
    if ([date length] != 0) {
        [text appendFormat:@"%@, ", date];
        dateRange = [text rangeOfString:date];
    }
    AXAttributedString *label;
    if ([duration length] == 0) {
        label = [AXAttributedString axAttributedStringWithString:text];
    } else {
        [text appendFormat:@"%@", duration];
        NSRange durationRange = [text rangeOfString:duration];
        label = [AXAttributedString axAttributedStringWithString:text];
        if (durationRange.length != 0) {
            [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDurationTimeMMSS withRange:durationRange];
        }
    }
    if (dateRange.length != 0) {
        [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDate withRange:dateRange];
    }
    return label;
}

@end

@implementation RCRecordingDetailViewControllerAccessibility (SafeCategory)

/* The detail cell's label: "<tag 1001> <tag 1002 duration><tag 1003 date>", with the duration and
 * date tokens over their spans. */
- (void)tableView:(id)tableView willDisplayCell:(id)cell forRowAtIndexPath:(id)indexPath {
    [super tableView:tableView willDisplayCell:cell forRowAtIndexPath:indexPath];
    id content = [cell contentView];
    id first = [[content viewWithTag:1001] accessibilityLabel];
    id date = [[content viewWithTag:1003] accessibilityLabel];
    id duration = [[content viewWithTag:1002] accessibilityLabel];
    NSMutableString *text = [NSMutableString string];
    if ([first length] != 0) {
        [text appendFormat:@"%@ ", first];
    }
    NSUInteger durationStart = [text length];
    NSUInteger durationLength = [duration length];
    if (durationLength != 0) {
        [text appendFormat:@"%@", duration];
    }
    NSUInteger dateStart = [text length];
    NSUInteger dateLength = [date length];
    if (dateLength != 0) {
        [text appendFormat:@"%@", date];
    }
    AXAttributedString *label = [AXAttributedString axAttributedStringWithString:text];
    id yes = (id)kCFBooleanTrue;
    [label setAttribute:yes forKey:(NSString *)UIAccessibilityTokenDate withRange:NSMakeRange(dateStart, dateLength)];
    [label setAttribute:yes forKey:(NSString *)UIAccessibilityTokenDurationTimeMMSS
              withRange:NSMakeRange(durationStart, durationLength)];
    [cell setAccessibilityLabel:label];
}

@end

@implementation RCSavedRecordingsViewControllerAccessibility (SafeCategory)

/* The speaker / audio-route item, once it has an image: "Audio devices". */
- (void)_updateSpeakerItemForCurrentRoutes {
    [super _updateSpeakerItemForCurrentRoutes];
    id item = [self safeValueForKey:@"_speakerItem"];
    if ([item image] != nil) {
        [item setAccessibilityLabel:accessibilityLocalizedString(@"audio.devices.button")];
        [item setAccessibilityHint:accessibilityLocalizedString(@"audio.devices.button.hint")];
    }
}

- (void)audioDeviceControllerAudioRoutesChanged:(id)notification {
    [super audioDeviceControllerAudioRoutesChanged:notification];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

#pragma mark - Trim

@implementation RCTrimControllerAccessibility (SafeCategory)

/* The dimmed status bar window behind the trim sheet is not an accessibility window. */
- (void)presentInWindow:(id)window {
    [super presentInWindow:window];
    [[self safeValueForKey:@"_statusBarDimmingWindow"] setIsAccessibilityWindow:NO];
}

/* The play button gets its label when the view is first built. */
- (id)_view {
    id playButton = [self safeValueForKey:@"_playButton"];
    id view = [super _view];
    if (playButton == nil) {
        [[self safeValueForKey:@"_playButton"] setAccessibilityLabel:accessibilityLocalizedString(@"trim.play.button")];
    }
    return view;
}

- (void)_dismissAnimationDidStop {
    [super _dismissAnimationDidStop];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)_endPreview {
    [super _endPreview];
    [[self safeValueForKey:@"_playButton"] setAccessibilityLabel:accessibilityLocalizedString(@"trim.play.button")];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_beginPreview {
    [super _beginPreview];
    [[self safeValueForKey:@"_playButton"] setAccessibilityLabel:accessibilityLocalizedString(@"trim.pause.button")];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

/* An adjustable element standing in for one of the trim control's handles or its scrubber knob: it
 * takes the knob view's frame (its container's when the knob has none) and forwards increment /
 * decrement to its delegate (the trim control). */
@interface RCUIAccessibilityMockSlider : UIAccessibilityElement {
    UIView *_view;
    id _delegate;
}
@property (nonatomic, assign) id delegate;
@property (nonatomic, retain) UIView *view;
@end

@implementation RCUIAccessibilityMockSlider

@synthesize delegate = _delegate;
@synthesize view = _view;

- (id)delegate {
    return _delegate;
}

- (void)setDelegate:(id)delegate {
    _delegate = delegate;
}

- (UIView *)view {
    return _view;
}

- (void)accessibilityDecrement {
    if ([_delegate respondsToSelector:@selector(_accessibilityDecrementMockSlider:)]) {
        [_delegate _accessibilityDecrementMockSlider:self];
    }
}

- (void)accessibilityIncrement {
    if ([_delegate respondsToSelector:@selector(_accessibilityIncrementMockSlider:)]) {
        [_delegate _accessibilityIncrementMockSlider:self];
    }
}

/* The knob view moves into this element's container. */
- (void)setView:(UIView *)view {
    [(id)view setAccessibilityContainer:nil];
    [(id)view retain];
    [(id)_view release];
    _view = view;
    [(id)view setAccessibilityContainer:[self accessibilityContainer]];
}

- (CGRect)accessibilityFrame {
    CGRect frame = [(id)_view accessibilityFrame];
    if (CGRectIsEmpty(frame)) {
        frame = [[self accessibilityContainer] accessibilityFrame];
    }
    return frame;
}

/* Incremental, plus the knob's (or this element's) not-enabled and updates-frequently traits. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitNone;
    UIAccessibilityTraits combined = [(id)_view accessibilityTraits] | [super accessibilityTraits];
    if ((combined & UIAccessibilityTraitNotEnabled) == UIAccessibilityTraitNotEnabled) {
        traits |= UIAccessibilityTraitNotEnabled;
    }
    if ((combined & UIAccessibilityTraitUpdatesFrequently) == UIAccessibilityTraitUpdatesFrequently) {
        traits |= UIAccessibilityTraitUpdatesFrequently;
    }
    return traits | UIAccessibilityTraitIncremental;
}

@end

/* "h:m:s.ss" for a time interval, carrying the MM:SS duration token; returned retained (+1), as on
 * the 3GS (the callers release it). Seconds and minutes are reduced with the unsigned modulo the 3GS
 * uses (total % (minutes * 60), minutes % (hours * 60)). */
static id _createFormatDurationString(double interval) {
    unsigned int total = (unsigned int)floor(interval);
    unsigned int seconds = total;
    unsigned int minutes = total / 60;
    unsigned int hours = 0;
    if (minutes != 0) {
        seconds = total % (minutes * 60);
        hours = minutes / 60;
        if (hours != 0) {
            minutes = minutes % (hours * 60);
        }
    }
    float fraction = (float)(interval - (double)total);
    NSString *text = [[NSString allocWithZone:NULL] initWithFormat:@"%d:%d:%.2f", hours, minutes,
                                                                     (double)((float)seconds + fraction)];
    AXAttributedString *value = [[AXAttributedString allocWithZone:NULL] initWithString:text];
    [value setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDurationTimeMMSS
              withRange:NSMakeRange(0, [text length])];
    [text release];
    return value;
}

@implementation RCTrimControlAccessibility (SafeCategory)

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityChildren] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[self _accessibilityChildren] count];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

/* One handle or the scrubber moved by `delta` seconds: the start handle stays within 0..end, the end
 * handle within start..duration, and both keep the trimmed length within the control's
 * min / max trimmed duration (each limit only when above DBL_EPSILON); the scrubber also tells the
 * delegate it scrubbed. */
- (void)_accessibilityAdjustMockSlider:(id)slider withDelta:(double)delta {
    double duration = [[self safeValueForKey:@"duration"] doubleValue];
    double start = [[self safeValueForKey:@"startTimeInterval"] doubleValue];
    double end = [[self safeValueForKey:@"endTimeInterval"] doubleValue];
    double minTrimmed = [[self safeValueForKey:@"minTrimmedDuration"] doubleValue];
    double maxTrimmed = [[self safeValueForKey:@"maxTrimmedDuration"] doubleValue];
    const double epsilon = 2.220446049250313e-16;
    id state = UIAccessibilityObjectIvarForKey(self);
    double value;
    if ([state objectForKey:@"LeftHandle"] == slider) {
        double proposed = start + delta;
        if (proposed < 0.0) {
            proposed = 0.0;
        }
        value = (proposed > end) ? end : proposed;
        if (maxTrimmed > epsilon && end - value > maxTrimmed) {
            value = end - maxTrimmed;
        } else if (minTrimmed > epsilon) {
            double limit = (duration < minTrimmed) ? duration : minTrimmed;
            if (limit > end - value) {
                value = end - minTrimmed;
            }
        }
        [self setStartTimeInterval:value];
    } else if ([state objectForKey:@"RightHandle"] == slider) {
        double proposed = end + delta;
        if (duration <= proposed) {
            proposed = duration;
        }
        value = (proposed > start) ? proposed : start;
        if (maxTrimmed > epsilon && value - start > maxTrimmed) {
            value = start + maxTrimmed;
        } else if (minTrimmed > epsilon) {
            double limit = (duration < minTrimmed) ? duration : minTrimmed;
            if (limit > value - start) {
                value = start + minTrimmed;
            }
        }
        [self setEndTimeInterval:value];
    } else if ([state objectForKey:@"Scrubber"] == slider) {
        [self setPlayingTimeInterval:[[self safeValueForKey:@"playingTimeInterval"] doubleValue] + delta animated:NO];
        id delegate = [self safeValueForKey:@"delegate"];
        if ([delegate respondsToSelector:@selector(trimControl:didScrubToTimeInterval:)]) {
            [delegate trimControl:self didScrubToTimeInterval:[[self safeValueForKey:@"playingTimeInterval"] doubleValue]];
        }
    }
}

/* The start handle, the scrubber knob (an element only while it shows) and the end handle, each an
 * RCUIAccessibilityMockSlider valued with its time; kept with the sliders by name in a dictionary
 * object ivar and rebuilt only when the "Children" array is gone. */
- (id)_accessibilityChildren {
    NSMutableDictionary *state = UIAccessibilityObjectIvarForKey(self);
    NSMutableArray *children;
    if (state == nil) {
        state = [NSMutableDictionary dictionary];
        children = [NSMutableArray array];
        [state setObject:children forKey:@"Children"];
        UIAccessibilitySetObjectIvarForKey(state, self);
    } else {
        children = [state objectForKey:@"Children"];
        if (children != nil) {
            return children;
        }
        children = [NSMutableArray array];
        [state setObject:children forKey:@"Children"];
    }
    id bezel = [self safeValueForKey:@"_bezel"];
    id leftHandle = [bezel safeValueForKey:@"_leftHandle"];
    if (leftHandle != nil) {
        RCUIAccessibilityMockSlider *slider = [[RCUIAccessibilityMockSlider allocWithZone:NULL] initWithAccessibilityContainer:self];
        [slider setView:leftHandle];
        [slider setDelegate:self];
        [slider setIsAccessibilityElement:YES];
        [slider setAccessibilityLabel:accessibilityLocalizedString(@"trim.beginning.slider")];
        [children addObject:slider];
        id value = _createFormatDurationString([[self safeValueForKey:@"startTimeInterval"] doubleValue]);
        [slider setAccessibilityValue:value];
        [value release];
        [state setObject:slider forKey:@"LeftHandle"];
        [slider release];
    }
    id knob = [self safeValueForKey:@"_scrubberKnob"];
    if (knob != nil) {
        RCUIAccessibilityMockSlider *slider = [[RCUIAccessibilityMockSlider allocWithZone:NULL] initWithAccessibilityContainer:self];
        [slider setView:knob];
        [slider setDelegate:self];
        [slider setIsAccessibilityElement:[[self safeValueForKey:@"showsScrubberKnob"] boolValue]];
        [slider setAccessibilityLabel:accessibilityLocalizedString(@"current.position.slider")];
        [children addObject:slider];
        id value = _createFormatDurationString([[self safeValueForKey:@"playingTimeInterval"] doubleValue]);
        [slider setAccessibilityValue:value];
        [value release];
        [state setObject:slider forKey:@"Scrubber"];
        [slider release];
    }
    id rightHandle = [bezel safeValueForKey:@"_rightHandle"];
    if (rightHandle != nil) {
        RCUIAccessibilityMockSlider *slider = [[RCUIAccessibilityMockSlider allocWithZone:NULL] initWithAccessibilityContainer:self];
        [slider setView:rightHandle];
        [slider setDelegate:self];
        [slider setIsAccessibilityElement:YES];
        [slider setAccessibilityLabel:accessibilityLocalizedString(@"trim.end.slider")];
        [children addObject:slider];
        id value = _createFormatDurationString([[self safeValueForKey:@"endTimeInterval"] doubleValue]);
        [slider setAccessibilityValue:value];
        [value release];
        [state setObject:slider forKey:@"RightHandle"];
        [slider release];
    }
    return children;
}

/* One step is 0.17 of the knob's width, in seconds of the whole recording. */
- (void)_accessibilityDecrementMockSlider:(id)slider {
    id view = [slider view];
    CGRect frame = [view convertRect:[view frame] toView:self];
    float step = frame.size.width * 0.17f;
    double duration = [[self safeValueForKey:@"duration"] doubleValue];
    float width = [self _widthForTotalDuration];
    [self _accessibilityAdjustMockSlider:slider withDelta:-((duration * (double)step) / (double)width)];
}

- (void)_accessibilityIncrementMockSlider:(id)slider {
    id view = [slider view];
    CGRect frame = [view convertRect:[view frame] toView:self];
    float step = frame.size.width * 0.17f;
    double duration = [[self safeValueForKey:@"duration"] doubleValue];
    float width = [self _widthForTotalDuration];
    [self _accessibilityAdjustMockSlider:slider withDelta:(duration * (double)step) / (double)width];
}

/* Showing / hiding the scrubber knob toggles its element (or rebuilds the children for a new knob). */
- (void)setShowsScrubberKnob:(BOOL)shows animated:(BOOL)animated {
    BOOL before = [[self safeValueForKey:@"showsScrubberKnob"] boolValue];
    [super setShowsScrubberKnob:shows animated:animated];
    BOOL after = [[self safeValueForKey:@"showsScrubberKnob"] boolValue];
    id scrubber = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"Scrubber"];
    if ([scrubber view] != [self safeValueForKey:@"_scrubberKnob"]) {
        UIAccessibilitySetObjectIvarForKey(nil, self);
        [self _accessibilityChildren];
    } else {
        if (after == before) {
            return;
        }
        [scrubber setIsAccessibilityElement:after];
    }
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)setPlayingTimeInterval:(double)interval animated:(BOOL)animated {
    double before = [[self safeValueForKey:@"playingTimeInterval"] doubleValue];
    [super setPlayingTimeInterval:interval animated:animated];
    double after = [[self safeValueForKey:@"playingTimeInterval"] doubleValue];
    if (before != after) {
        id value = _createFormatDurationString(after);
        id scrubber = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"Scrubber"];
        [scrubber setAccessibilityValue:value];
        [value release];
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, scrubber);
    }
}

- (void)setEndTimeInterval:(double)interval {
    double before = [[self safeValueForKey:@"endTimeInterval"] doubleValue];
    [super setEndTimeInterval:interval];
    double after = [[self safeValueForKey:@"endTimeInterval"] doubleValue];
    if (before != after) {
        id value = _createFormatDurationString(after);
        id handle = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"RightHandle"];
        [handle setAccessibilityValue:value];
        [value release];
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, handle);
    }
}

- (void)setStartTimeInterval:(double)interval {
    double before = [[self safeValueForKey:@"startTimeInterval"] doubleValue];
    [super setStartTimeInterval:interval];
    double after = [[self safeValueForKey:@"startTimeInterval"] doubleValue];
    if (before != after) {
        id value = _createFormatDurationString(after);
        id handle = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"LeftHandle"];
        [handle setAccessibilityValue:value];
        [value release];
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, handle);
    }
}

/* Dragging a handle or the scrubber with a finger: the moved slider's new time is announced. */
- (BOOL)continueTrackingWithTouch:(id)touch withEvent:(id)event {
    id state = UIAccessibilityObjectIvarForKey(self);
    id leftHandle = [state objectForKey:@"LeftHandle"];
    id rightHandle = [state objectForKey:@"RightHandle"];
    id scrubber = [state objectForKey:@"Scrubber"];
    double start = [[self safeValueForKey:@"startTimeInterval"] doubleValue];
    double end = [[self safeValueForKey:@"endTimeInterval"] doubleValue];
    double playing = [[self safeValueForKey:@"playingTimeInterval"] doubleValue];
    BOOL result = [super continueTrackingWithTouch:touch withEvent:event];
    double now = [[self safeValueForKey:@"startTimeInterval"] doubleValue];
    if (start != now) {
        id value = _createFormatDurationString(now);
        [leftHandle setAccessibilityValue:value];
        [value release];
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, leftHandle);
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [leftHandle accessibilityValue]);
    }
    now = [[self safeValueForKey:@"endTimeInterval"] doubleValue];
    if (end != now) {
        id value = _createFormatDurationString(now);
        [rightHandle setAccessibilityValue:value];
        [value release];
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, rightHandle);
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [rightHandle accessibilityValue]);
    }
    now = [[self safeValueForKey:@"playingTimeInterval"] doubleValue];
    if (playing != now) {
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, scrubber);
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [scrubber accessibilityValue]);
    }
    return result;
}

@end
