#include "UIKAXInternal.h"

/* Milestone 6: pickers and media of UIKit.axbundle.
 *   UIPickerView (UIPickerViewAccessibility)   a container of one UIAccessibilityPickerComponent per
 *                                               component (wheel), built lazily and cached per picker
 *   UIAccessibilityPickerComponent             one wheel: value = the selected row's title, traits
 *                                               PickerElement | Incremental, increment / decrement
 *                                               select the next / previous row
 *   UIPickerTableCell, UIDatePicker            a picker row answers its title; a date picker is not an
 *                                               element itself (its picker view's wheels are)
 *   UIMovieScrubber                            the video scrubber/trimmer: up to three mock sliders
 *                                               (trim start, current position, trim end) valued as
 *                                               durations (UIAccessibilityTokenDurationTimeMMSS)
 *   UICoverFlowLayer                           layout change after a cover flips
 *   UIImagePickerController                    loads PhotoLibrary's .axbundle with the photo library
 * Reconstructed from the 3GS decompile (0x541c..0x5628, 0x12984..0x12e1c, 0x15064..0x15e98,
 * 0x163a8..0x17bd8) and checked against the disassembly (CFStrings, comparisons, softfp doubles,
 * the duration arithmetic). Method order follows the 3GS method lists. */

/* UIKit classes the 3GS code names directly (class refs bound to UIKit; 2G UIKit dump:
 * UIPickerTableCell : UIImageAndTextTableCell, UIImageAndTextTableCell : UITableCell). */
@interface UIImageAndTextTableCell : UITableCell
@end
@interface UIPickerTableCell : UIImageAndTextTableCell
@end

/* M5's UIAccessibilityElementMockSlider (UIKAXElements.m); only the methods sent here. Its
 * -accessibilityIncrement / -accessibilityDecrement call back -_accessibilityIncrementMockSlider: /
 * -_accessibilityDecrementMockSlider: on the delegate. */
@interface UIAccessibilityElementMockSlider : UIAccessibilityElement
- (void)setView:(UIView *)view;
- (void)setDelegate:(id)delegate;
@end

@interface NSObject (UIKAXPickersSelectors)
/* UIAccessibility private API */
- (id)_accessibilityInternalData;
/* UIPickerView 3.1.3 (2G dump: i12@0:4i8, v24@0:4i8i12c16c20, @16@0:4i8i12) */
- (NSInteger)selectedRowInComponent:(NSInteger)component;
- (NSInteger)numberOfRowsInComponent:(NSInteger)component;
- (void)_selectRow:(NSInteger)row inComponent:(NSInteger)component animated:(BOOL)animated notify:(BOOL)notify;
- (id)cellForRow:(NSInteger)row column:(NSInteger)column;
- (id)viewForRow:(NSInteger)row forComponent:(NSInteger)component;
- (double)scrollAnimationDuration;
- (void)reloadAllComponents;
/* UIPickerTable (UITable) 3.1.3: v20@0:4i8c12c16 */
- (void)selectRow:(NSInteger)row byExtendingSelection:(BOOL)extend withFade:(BOOL)fade;
/* UIPickerViewDelegate */
- (NSString *)pickerView:(id)pickerView titleForRow:(NSInteger)row forComponent:(NSInteger)component;
- (id)pickerView:(id)pickerView tableCellForRow:(NSInteger)row inColumn:(NSInteger)column;
- (id)pickerView:(id)pickerView viewForRow:(NSInteger)row forComponent:(NSInteger)component reusingView:(id)view;
/* Foundation */
- (NSUInteger)unsignedIntegerValue;
- (double)doubleValue;
/* UIMovieScrubber 3.1.3 */
- (void)setEditing:(BOOL)editing animated:(BOOL)animated;
- (void)setTrimStartValue:(double)value;
- (void)setTrimEndValue:(double)value;
- (void)setThumbIsVisible:(BOOL)visible;
- (void)_setValue:(double)value andSendAction:(BOOL)sendAction;
- (BOOL)continueTrackingWithTouch:(id)touch withEvent:(id)event;
- (void)_sliderAnimationDidStop:(id)animationID finished:(id)finished context:(void *)context;
- (void)_trimAnimationDidStop:(id)animationID finished:(id)finished context:(id)context;
- (void)_updateThumbLocation;
- (void)_initSubviews;
/* UIMovieScrubberDelegate (sent only after -respondsToSelector:) */
- (void)movieScrubber:(id)scrubber editingEndValueDidChange:(double)value;
- (void)movieScrubber:(id)scrubber editingStartValueDidChange:(double)value;
- (void)movieScrubberDidEndScrubbing:(id)scrubber withHandle:(int)handle;
- (void)movieScrubberDidBeginScrubbing:(id)scrubber withHandle:(int)handle;
/* UICoverFlowLayer / UIImagePickerController 3.1.3 */
- (void)flipSelectedCover;
+ (BOOL)_loadPhotoLibraryIfNecessary;
@end

/* ---- UIAccessibilityPickerComponent: one wheel of a UIPickerView ---- */

@interface UIAccessibilityPickerComponent : UIAccessibilityElement {
    NSUInteger _component;
}
@property (nonatomic) NSUInteger component;
@end

@implementation UIAccessibilityPickerComponent

@synthesize component = _component;

/* PickerElement and Incremental on top of the element's traits, plus the traits of the selected row's
 * view when the delegate vends views (-pickerView:viewForRow:forComponent:reusingView:, reusing nil). */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits =
        [super accessibilityTraits] | UIAccessibilityTraitPickerElement | UIAccessibilityTraitIncremental;
    id picker = [self accessibilityContainer];
    NSInteger row = [picker selectedRowInComponent:_component];
    if ([[picker delegate] respondsToSelector:@selector(pickerView:viewForRow:forComponent:reusingView:)]) {
        traits |= [[[picker delegate] pickerView:picker viewForRow:row forComponent:_component
                                     reusingView:nil] accessibilityTraits];
    }
    return traits;
}

/* Previous row (when the selected row is not 0): select it animated and notifying the delegate, and
 * when that row's cell is a UIPickerTableCell also select it in the wheel's UIPickerTable (_tables). */
- (void)accessibilityDecrement {
    id picker = [self accessibilityContainer];
    NSInteger row = [picker selectedRowInComponent:_component];
    if (row == 0) {
        return;
    }
    row = row - 1;
    [picker _selectRow:row inComponent:_component animated:YES notify:YES];
    if ([[picker cellForRow:row column:_component] isKindOfClass:[UIPickerTableCell class]]) {
        [[[picker safeValueForKey:@"_tables"] objectAtIndex:_component] selectRow:row
                                                            byExtendingSelection:NO
                                                                        withFade:NO];
    }
}

/* Next row, while the selected row is below the last one (unsigned compare, as on the 3GS:
 * `cmp r4, r0; bhs` at 0x12ad2 against numberOfRowsInComponent - 1). */
- (void)accessibilityIncrement {
    id picker = [self accessibilityContainer];
    NSInteger row = [picker selectedRowInComponent:_component];
    NSInteger rows = [picker numberOfRowsInComponent:_component];
    if (!((NSUInteger)row < (NSUInteger)(rows - 1))) {
        return;
    }
    row = row + 1;
    [picker _selectRow:row inComponent:_component animated:YES notify:YES];
    if ([[picker cellForRow:row column:_component] isKindOfClass:[UIPickerTableCell class]]) {
        [[[picker safeValueForKey:@"_tables"] objectAtIndex:_component] selectRow:row
                                                            byExtendingSelection:NO
                                                                        withFade:NO];
    }
}

/* The frame of this component's UIPickerTable. */
- (CGRect)accessibilityFrame {
    return [[[[self accessibilityContainer] safeValueForKey:@"_tables"] objectAtIndex:_component] accessibilityFrame];
}

/* The selected row: the label of the picker's view for it; else the delegate's title, or the label of
 * the delegate's table cell or view for that row (the 3GS asks [picker delegate] again each time). */
- (NSString *)accessibilityValue {
    id picker = [self accessibilityContainer];
    NSInteger row = [picker selectedRowInComponent:_component];
    NSString *value = [[picker viewForRow:row forComponent:_component] accessibilityLabel];
    if (value != nil) {
        return value;
    }
    if ([[picker delegate] respondsToSelector:@selector(pickerView:titleForRow:forComponent:)]) {
        return [[picker delegate] pickerView:picker titleForRow:row forComponent:_component];
    }
    id rowView;
    if ([[picker delegate] respondsToSelector:@selector(pickerView:tableCellForRow:inColumn:)]) {
        rowView = [[picker delegate] pickerView:picker tableCellForRow:row inColumn:_component];
    } else if ([[picker delegate] respondsToSelector:@selector(pickerView:viewForRow:forComponent:reusingView:)]) {
        rowView = [[picker delegate] pickerView:picker viewForRow:row forComponent:_component reusingView:nil];
    } else {
        return nil;
    }
    return [rowView accessibilityLabel];
}

@end

/* ---- UIPickerView ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIPickerViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIPickerViewAccessibility, @"UIPickerView")

@implementation UIPickerViewAccessibility (SafeCategory)

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[self _accessibilityInternalData] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityInternalData] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return [[self _accessibilityInternalData] count];
}

- (BOOL)isAccessibilityElement {
    return NO;
}

/* The components may have changed: drop the cached elements and post a layout change (NULL). */
- (void)reloadAllComponents {
    [super reloadAllComponents];
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* One UIAccessibilityPickerComponent per component (numberOfComponents), kept in the per-object
 * accessibility ivar table under the picker itself. */
- (id)_accessibilityInternalData {
    NSMutableArray *components = UIAccessibilityObjectIvarForKey(self);
    if (components != nil) {
        return components;
    }
    components = [[NSMutableArray allocWithZone:NULL] init];
    UIAccessibilitySetObjectIvarForKey(components, self);
    [components release];
    NSUInteger count = [[self safeValueForKey:@"numberOfComponents"] unsignedIntegerValue];
    for (NSUInteger i = 0; i != count; i++) {
        UIAccessibilityPickerComponent *component =
            [[UIAccessibilityPickerComponent allocWithZone:NULL] initWithAccessibilityContainer:self];
        [component setComponent:i];
        [components addObject:component];
        [component release];
    }
    return components;
}

/* Wheels jump to the selected row at once while accessibility is on. */
- (double)scrollAnimationDuration {
    return 0.0;
}

@end

/* ---- UIDatePicker: not an element itself; its UIPickerView's components are ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIDatePickerAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIDatePickerAccessibility, @"UIDatePicker")

@implementation UIDatePickerAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

/* ---- UIPickerTableCell: a picker row ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIPickerTableCellAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIPickerTableCellAccessibility, @"UIPickerTableCell")

@implementation UIPickerTableCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"title"];
}

/* Selected while the row is checked. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ([[self safeValueForKey:@"isChecked"] boolValue]) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

/* ---- UIImagePickerController ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIImagePickerControllerAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIImagePickerControllerAccessibility, @"UIImagePickerController")

@implementation UIImagePickerControllerAccessibility (SafeCategory)

/* After UIKit loads the PhotoLibrary framework, load its accessibility bundle too. */
+ (BOOL)_loadPhotoLibraryIfNecessary {
    BOOL loaded = [super _loadPhotoLibraryIfNecessary];
    BOOL didLoad = NO;
    [UIAccessibilityLoader _loadAXBundleForBundle:[NSBundle bundleWithIdentifier:@"com.apple.PhotoLibrary"]
                                          didLoad:&didLoad];
    return loaded;
}

@end

/* ---- UICoverFlowLayer ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UICoverFlowLayerAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UICoverFlowLayerAccessibility, @"UICoverFlowLayer")

@implementation UICoverFlowLayerAccessibility (SafeCategory)

- (void)flipSelectedCover {
    [super flipSelectedCover];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

/* ---- UIMovieScrubber ---- */

/* 3GS __createFormatDurationString (0x16b88, local): "<hours>:<minutes>:<seconds with 2 decimals>"
 * for a duration in seconds, as a +1 AXAttributedString carrying UIAccessibilityTokenDurationTimeMMSS
 * over the whole string. The whole seconds are floor(duration) converted unsigned (negative -> 0);
 * the 3GS takes the remainders as total % (minutes * 60) and minutes % (hours * 60) (same results as
 * % 60 for these ranges) and adds the fraction in single precision. */
static AXAttributedString *_createFormatDurationString(double duration) {
    double whole = floor(duration);
    unsigned int total = (whole > 0.0) ? (unsigned int)whole : 0u;
    unsigned int minutes = total / 60;
    unsigned int seconds;
    unsigned int hours;
    if (minutes == 0) {
        seconds = total;
        hours = 0;
    } else {
        seconds = total % (minutes * 60);
        hours = minutes / 60;
        if (hours != 0) {
            minutes = minutes % (hours * 60);
        }
    }
    float secondsWithFraction = (float)seconds + (float)(duration - (double)total);
    NSString *text = [[NSString allocWithZone:NULL] initWithFormat:@"%d:%d:%.2f", hours, minutes,
                                                                   (double)secondsWithFraction];
    AXAttributedString *spoken = [[AXAttributedString allocWithZone:NULL] initWithString:text];
    [spoken setAttribute:(id)kCFBooleanTrue
                  forKey:(NSString *)UIAccessibilityTokenDurationTimeMMSS
               withRange:NSMakeRange(0, [text length])];
    [text release];
    return spoken;
}

UIKAX_DECLARE_SAFE_CATEGORY(UIMovieScrubberAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIMovieScrubberAccessibility, @"UIMovieScrubber")

/* The scrubber's accessibility state lives in a dictionary in the per-object accessibility ivar
 * table (key: the scrubber): "Children" (the element array), and the mock sliders "LeftHandle"
 * (trim start, label trim.beginning.slider), "Scrubber" (current position, current.position.slider)
 * and "RightHandle" (trim end, trim.end.slider). Handles in the delegate calls: 0 the playhead,
 * 1 the trim start, 2 the trim end. */
@implementation UIMovieScrubberAccessibility (SafeCategory)

- (void)_accessibilityNotifyDelegateEditingEndValueDidChange:(double)value {
    id delegate = [self safeValueForKey:@"_delegate"];
    if (delegate != nil && [delegate respondsToSelector:@selector(movieScrubber:editingEndValueDidChange:)]) {
        [delegate movieScrubber:self editingEndValueDidChange:value];
    }
}

- (void)_accessibilityNotifyDelegateEditingStartValueDidChange:(double)value {
    id delegate = [self safeValueForKey:@"_delegate"];
    if (delegate != nil && [delegate respondsToSelector:@selector(movieScrubber:editingStartValueDidChange:)]) {
        [delegate movieScrubber:self editingStartValueDidChange:value];
    }
}

- (void)_accessibilityNotifyDelegateScrubberDidEndScrubbingWithHandle:(int)handle {
    id delegate = [self safeValueForKey:@"_delegate"];
    if (delegate != nil && [delegate respondsToSelector:@selector(movieScrubberDidEndScrubbing:withHandle:)]) {
        [delegate movieScrubberDidEndScrubbing:self withHandle:handle];
    }
}

- (void)_accessibilityNotifyDelegateScrubberDidBeginScrubbingWithHandle:(int)handle {
    id delegate = [self safeValueForKey:@"_delegate"];
    if (delegate != nil && [delegate respondsToSelector:@selector(movieScrubberDidBeginScrubbing:withHandle:)]) {
        [delegate movieScrubberDidBeginScrubbing:self withHandle:handle];
    }
}

/* A mock slider was decremented by vot: move its handle (trim handles enter editing mode first) back
 * by -_accessibilitySliderDeltaForFrame: of the handle's view, telling the delegate as a drag would. */
- (void)_accessibilityDecrementMockSlider:(id)slider {
    NSMutableDictionary *data = UIAccessibilityObjectIvarForKey(self);
    int handle;
    if ([data objectForKey:@"LeftHandle"] == slider) {
        [self setEditing:YES animated:NO];
        [self _accessibilityNotifyDelegateScrubberDidBeginScrubbingWithHandle:1];
        CGRect frame = [[[self safeValueForKey:@"_editingView"] safeValueForKey:@"_leftImageView"] frame];
        double before = [[self safeValueForKey:@"_trimStartValue"] doubleValue];
        [self setTrimStartValue:before - [self _accessibilitySliderDeltaForFrame:frame]];
        double after = [[self safeValueForKey:@"_trimStartValue"] doubleValue];
        if (before != after) {
            [self _accessibilityNotifyDelegateEditingStartValueDidChange:after];
        }
        handle = 1;
    } else if ([data objectForKey:@"RightHandle"] == slider) {
        [self setEditing:YES animated:NO];
        [self _accessibilityNotifyDelegateScrubberDidBeginScrubbingWithHandle:2];
        CGRect frame = [[[self safeValueForKey:@"_editingView"] safeValueForKey:@"_rightImageView"] frame];
        double before = [[self safeValueForKey:@"_trimEndValue"] doubleValue];
        [self setTrimEndValue:before - [self _accessibilitySliderDeltaForFrame:frame]];
        double after = [[self safeValueForKey:@"_trimEndValue"] doubleValue];
        if (before != after) {
            [self _accessibilityNotifyDelegateEditingEndValueDidChange:after];
        }
        handle = 2;
    } else {
        if ([data objectForKey:@"Scrubber"] != slider) {
            return;
        }
        [self _accessibilityNotifyDelegateScrubberDidBeginScrubbingWithHandle:0];
        CGRect frame = [[self safeValueForKey:@"_thumbView"] frame];
        double value = [[self safeValueForKey:@"value"] doubleValue];
        [self _setValue:value - [self _accessibilitySliderDeltaForFrame:frame] andSendAction:YES];
        handle = 0;
    }
    [self _accessibilityNotifyDelegateScrubberDidEndScrubbingWithHandle:handle];
}

/* Same as -_accessibilityDecrementMockSlider:, moving forward. */
- (void)_accessibilityIncrementMockSlider:(id)slider {
    NSMutableDictionary *data = UIAccessibilityObjectIvarForKey(self);
    int handle;
    if ([data objectForKey:@"LeftHandle"] == slider) {
        [self setEditing:YES animated:NO];
        [self _accessibilityNotifyDelegateScrubberDidBeginScrubbingWithHandle:1];
        CGRect frame = [[[self safeValueForKey:@"_editingView"] safeValueForKey:@"_leftImageView"] frame];
        double before = [[self safeValueForKey:@"_trimStartValue"] doubleValue];
        [self setTrimStartValue:before + [self _accessibilitySliderDeltaForFrame:frame]];
        double after = [[self safeValueForKey:@"_trimStartValue"] doubleValue];
        if (before != after) {
            [self _accessibilityNotifyDelegateEditingStartValueDidChange:after];
        }
        handle = 1;
    } else if ([data objectForKey:@"RightHandle"] == slider) {
        [self setEditing:YES animated:NO];
        [self _accessibilityNotifyDelegateScrubberDidBeginScrubbingWithHandle:2];
        CGRect frame = [[[self safeValueForKey:@"_editingView"] safeValueForKey:@"_rightImageView"] frame];
        double before = [[self safeValueForKey:@"_trimEndValue"] doubleValue];
        [self setTrimEndValue:before + [self _accessibilitySliderDeltaForFrame:frame]];
        double after = [[self safeValueForKey:@"_trimEndValue"] doubleValue];
        if (before != after) {
            [self _accessibilityNotifyDelegateEditingEndValueDidChange:after];
        }
        handle = 2;
    } else {
        if ([data objectForKey:@"Scrubber"] != slider) {
            return;
        }
        [self _accessibilityNotifyDelegateScrubberDidBeginScrubbingWithHandle:0];
        CGRect frame = [[self safeValueForKey:@"_thumbView"] frame];
        double value = [[self safeValueForKey:@"value"] doubleValue];
        [self _setValue:value + [self _accessibilitySliderDeltaForFrame:frame] andSendAction:YES];
        handle = 0;
    }
    [self _accessibilityNotifyDelegateScrubberDidEndScrubbingWithHandle:handle];
}

/* One step: the value range scaled by a fifth of the handle's width over the track's width
 * ((_maximumValue - _minimumValue) * (double)(frame.width * 0.2f / _trackView.frame.width), the
 * ratio in single precision as on the 3GS, 0x176fc..0x17714). */
- (double)_accessibilitySliderDeltaForFrame:(CGRect)frame {
    double minimum = [[self safeValueForKey:@"_minimumValue"] doubleValue];
    double maximum = [[self safeValueForKey:@"_maximumValue"] doubleValue];
    CGRect track = [[self safeValueForKey:@"_trackView"] frame];
    float ratio = (frame.size.width * 0.2f) / track.size.width;
    return (maximum - minimum) * (double)ratio;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[self _accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityChildren] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return [[self _accessibilityChildren] count];
}

/* Builds the mock sliders once: the trim start (while the editing view has a left image view), the
 * playhead (when there is a thumb view; an element only while the thumb is visible), the trim end. Out
 * of editing mode the trim handles show the minimum / maximum value. */
- (id)_accessibilityChildren {
    NSMutableDictionary *data = UIAccessibilityObjectIvarForKey(self);
    NSMutableArray *children;
    if (data == nil) {
        data = [NSMutableDictionary dictionary];
        children = [NSMutableArray array];
        [data setObject:children forKey:@"Children"];
        UIAccessibilitySetObjectIvarForKey(data, self);
    } else {
        children = [data objectForKey:@"Children"];
        if (children != nil) {
            return children;
        }
        children = [NSMutableArray array];
        [data setObject:children forKey:@"Children"];
    }
    id editingView = [self safeValueForKey:@"_editingView"];
    BOOL editing = [[self safeValueForKey:@"isEditing"] boolValue];

    id view = [editingView safeValueForKey:@"_leftImageView"];
    if (view != nil) {
        UIAccessibilityElementMockSlider *slider =
            [[UIAccessibilityElementMockSlider allocWithZone:NULL] initWithAccessibilityContainer:self];
        [slider setView:view];
        [slider setDelegate:self];
        [slider setIsAccessibilityElement:YES];
        [slider setAccessibilityLabel:accessibilityLocalizedString(@"trim.beginning.slider")];
        AXAttributedString *value = _createFormatDurationString(
            [[self safeValueForKey:(editing ? @"_trimStartValue" : @"_minimumValue")] doubleValue]);
        [slider setAccessibilityValue:value];
        [value release];
        [children addObject:slider];
        [data setObject:slider forKey:@"LeftHandle"];
        [slider release];
    }

    view = [self safeValueForKey:@"_thumbView"];
    if (view != nil) {
        UIAccessibilityElementMockSlider *slider =
            [[UIAccessibilityElementMockSlider allocWithZone:NULL] initWithAccessibilityContainer:self];
        [slider setView:view];
        [slider setDelegate:self];
        [slider setIsAccessibilityElement:[[self safeValueForKey:@"thumbIsVisible"] boolValue]];
        [slider setAccessibilityLabel:accessibilityLocalizedString(@"current.position.slider")];
        AXAttributedString *value = _createFormatDurationString([[self safeValueForKey:@"value"] doubleValue]);
        [slider setAccessibilityValue:value];
        [value release];
        [children addObject:slider];
        [data setObject:slider forKey:@"Scrubber"];
        [slider release];
    }

    view = [editingView safeValueForKey:@"_rightImageView"];
    if (view != nil) {
        UIAccessibilityElementMockSlider *slider =
            [[UIAccessibilityElementMockSlider allocWithZone:NULL] initWithAccessibilityContainer:self];
        [slider setView:view];
        [slider setDelegate:self];
        [slider setIsAccessibilityElement:YES];
        [slider setAccessibilityLabel:accessibilityLocalizedString(@"trim.end.slider")];
        AXAttributedString *value = _createFormatDurationString(
            [[self safeValueForKey:(editing ? @"_trimEndValue" : @"_maximumValue")] doubleValue]);
        [slider setAccessibilityValue:value];
        [value release];
        [children addObject:slider];
        [data setObject:slider forKey:@"RightHandle"];
        [slider release];
    }
    return children;
}

- (BOOL)isAccessibilityElement {
    return NO;
}

/* A finger drag: announce the new value of whichever of trim start, trim end and playhead moved. */
- (BOOL)continueTrackingWithTouch:(id)touch withEvent:(id)event {
    double trimStart = [[self safeValueForKey:@"_trimStartValue"] doubleValue];
    double trimEnd = [[self safeValueForKey:@"_trimEndValue"] doubleValue];
    double value = [[self safeValueForKey:@"value"] doubleValue];
    BOOL result = [super continueTrackingWithTouch:touch withEvent:event];
    if (trimStart != [[self safeValueForKey:@"_trimStartValue"] doubleValue]) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        [[UIAccessibilityObjectIvarForKey(self) objectForKey:@"LeftHandle"] accessibilityValue]);
    }
    if (trimEnd != [[self safeValueForKey:@"_trimEndValue"] doubleValue]) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        [[UIAccessibilityObjectIvarForKey(self) objectForKey:@"RightHandle"] accessibilityValue]);
    }
    if (value != [[self safeValueForKey:@"value"] doubleValue]) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        [[UIAccessibilityObjectIvarForKey(self) objectForKey:@"Scrubber"] accessibilityValue]);
    }
    return result;
}

- (void)_sliderAnimationDidStop:(id)animationID finished:(id)finished context:(void *)context {
    [super _sliderAnimationDidStop:animationID finished:finished context:context];
    id scrubber = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"Scrubber"];
    if (scrubber != nil) {
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, scrubber);
    }
}

/* The playhead element moved when its frame changed. */
- (void)_updateThumbLocation {
    id scrubber = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"Scrubber"];
    CGRect before = [scrubber accessibilityFrame];
    [super _updateThumbLocation];
    CGRect after = [scrubber accessibilityFrame];
    if (!CGRectEqualToRect(before, after)) {
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, scrubber);
    }
}

/* A new editing view (trim handles appeared or went): rebuild the children, post a layout change. */
- (void)_trimAnimationDidStop:(id)animationID finished:(id)finished context:(id)context {
    id editingView = [self safeValueForKey:@"_editingView"];
    [super _trimAnimationDidStop:animationID finished:finished context:context];
    if (editingView != [self safeValueForKey:@"_editingView"]) {
        UIAccessibilitySetObjectIvarForKey(NULL, self);
        [self _accessibilityChildren];
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)_initSubviews {
    id editingView = [self safeValueForKey:@"_editingView"];
    [super _initSubviews];
    if (editingView != [self safeValueForKey:@"_editingView"]) {
        UIAccessibilitySetObjectIvarForKey(NULL, self);
        [self _accessibilityChildren];
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* A new playhead value becomes the playhead element's value (formatted as a duration). */
- (void)_setValue:(double)value andSendAction:(BOOL)sendAction {
    double before = [[self safeValueForKey:@"value"] doubleValue];
    [super _setValue:value andSendAction:sendAction];
    double after = [[self safeValueForKey:@"value"] doubleValue];
    if (before != after) {
        id scrubber = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"Scrubber"];
        AXAttributedString *text = _createFormatDurationString(after);
        [scrubber setAccessibilityValue:text];
        [text release];
    }
}

/* New trim end: the right handle's value (the maximum while not editing) and an element-moved post. */
- (void)setTrimEndValue:(double)value {
    double before = [[self safeValueForKey:@"_trimEndValue"] doubleValue];
    [super setTrimEndValue:value];
    double after = [[self safeValueForKey:@"_trimEndValue"] doubleValue];
    if (before != after) {
        id handle = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"RightHandle"];
        if (![[self safeValueForKey:@"isEditing"] boolValue]) {
            after = [[self safeValueForKey:@"_maximumValue"] doubleValue];
        }
        AXAttributedString *text = _createFormatDurationString(after);
        [handle setAccessibilityValue:text];
        [text release];
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, handle);
    }
}

/* New trim start: the left handle's value (the minimum while not editing) and an element-moved post. */
- (void)setTrimStartValue:(double)value {
    double before = [[self safeValueForKey:@"_trimStartValue"] doubleValue];
    [super setTrimStartValue:value];
    double after = [[self safeValueForKey:@"_trimStartValue"] doubleValue];
    if (before != after) {
        id handle = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"LeftHandle"];
        if (![[self safeValueForKey:@"isEditing"] boolValue]) {
            after = [[self safeValueForKey:@"_minimumValue"] doubleValue];
        }
        AXAttributedString *text = _createFormatDurationString(after);
        [handle setAccessibilityValue:text];
        [text release];
        UIAccessibilityPostNotification(UIAccessibilityElementMovedNotification, handle);
    }
}

/* The playhead element is an element only while the thumb is visible; with no cached playhead the
 * cache is dropped. Either change posts a layout change. */
- (void)setThumbIsVisible:(BOOL)visible {
    [super setThumbIsVisible:visible];
    id scrubber = [UIAccessibilityObjectIvarForKey(self) objectForKey:@"Scrubber"];
    if (scrubber == nil) {
        UIAccessibilitySetObjectIvarForKey(NULL, self);
    } else {
        if ([scrubber isAccessibilityElement] == visible) {
            return;
        }
        [scrubber setIsAccessibilityElement:visible];
    }
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* Entering or leaving trim editing adds or removes the trim handles: layout change. */
- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    BOOL wasEditing = [[self safeValueForKey:@"isEditing"] boolValue];
    [super setEditing:editing animated:animated];
    if (wasEditing != editing) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

@end
