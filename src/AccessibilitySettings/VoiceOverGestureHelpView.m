#include "ASInternal.h"

/* "Practice VoiceOver Gestures": a full-screen sheet that slides up over Settings. While it is up,
 * VoiceOver (vot) reports each gesture it recognises on the pinstriped mat via
 * -_accessibilitySetCurrentGesture: (an array of title and optional detail text) instead of
 * acting on it, and the sheet shows that text. */

#define AS_HELP_NAVBAR_HEIGHT       43.0f
#define AS_HELP_SIDE_MARGIN         15.0f
#define AS_HELP_ANIMATION_DURATION  0.5

@implementation VoiceOverGestureHelpView

- (void)dealloc {
    [super dealloc];
}

/* Slide back down below the screen. */
- (void)hide {
    CGRect frame = [self frame];
    frame.origin.y = frame.size.height + frame.size.height;
    [UIView beginAnimations:@"show"];
    [UIView setAnimationDuration:AS_HELP_ANIMATION_DURATION];
    [self setFrame:frame];
    [UIView commitAnimations];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

/* Reset the text and slide up to cover the screen. */
- (void)show {
    [self setTitleText:accessibilitySettingLocalizedStringForKey(@"VOICEOVER_GESTURE_HELP_BUTTON_TITLE", AS_TABLE_VOICEOVER) infoText:AS_EMPTY];
    CGRect frame = [self frame];
    frame.origin.y = 0.0f;
    [UIView beginAnimations:@"show"];
    [UIView setAnimationDuration:AS_HELP_ANIMATION_DURATION];
    [self setFrame:frame];
    [UIView commitAnimations];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)_gestureHelpDonePressed {
    [self hide];
}

/* Size both labels to their text and stack them, with the detail text 5 points under the title,
 * so the pair sits 25 points above the bottom of the mat. */
- (void)setTitleText:(NSString *)title infoText:(NSString *)info {
    [_titleLabel setText:title];
    CGRect titleFrame = [_titleLabel frame];
    titleFrame.size.height = [_titleLabel textSizeForWidth:titleFrame.size.width].height;

    [_infoLabel setText:info];
    CGRect infoFrame = [_infoLabel frame];
    infoFrame.size.height = [_infoLabel textSizeForWidth:infoFrame.size.width].height;

    CGRect matFrame = [[_infoLabel superview] frame];
    titleFrame.origin.y = matFrame.size.height - (titleFrame.size.height + infoFrame.size.height + 25.0f);
    infoFrame.origin.y = titleFrame.size.height + titleFrame.origin.y + 5.0f;

    [_infoLabel setFrame:infoFrame];
    [_titleLabel setFrame:titleFrame];
}

- (void)_accessibilitySetCurrentGesture:(NSArray *)gesture {
    NSInteger count = (NSInteger)[gesture count];
    NSString *title = nil;
    NSString *info = nil;
    if (count >= 1) {
        title = [gesture objectAtIndex:0];
        if (count != 1) {
            info = [gesture objectAtIndex:1];
        }
    }
    [UIView beginAnimations:@"text"];
    [UIView setAnimationDuration:0.0];
    [self setTitleText:title infoText:info];
    [UIView commitAnimations];
}

- (id)init {
    CGRect screen = [UIHardware fullScreenApplicationContentRect];
    CGFloat width = screen.size.width;
    CGFloat height = screen.size.height;

    /* Starts off-screen (below the bottom edge); -show slides it up. */
    self = [super initWithFrame:CGRectMake(screen.origin.x, height + height, width, height)];
    if (self == nil) {
        return nil;
    }
    [self setBackgroundColor:[UIColor whiteColor]];

    VOGestureMat *mat = [[VOGestureMat allocWithZone:NULL] initWithFrame:CGRectMake(0.0f, 0.0f, width, height)];
    [self addSubview:mat];
    [mat release];

    UINavigationBar *navBar = [[UINavigationBar allocWithZone:NULL] initWithFrame:CGRectMake(0.0f, 0.0f, width, AS_HELP_NAVBAR_HEIGHT)];
    UINavigationItem *item = [[UINavigationItem allocWithZone:NULL]
        initWithTitle:accessibilitySettingLocalizedStringForKey(@"VOICEOVER_GESTURE_HELP_NAVBAR_TITLE", AS_TABLE_VOICEOVER)];
    [item setHidesBackButton:YES];
    UIBarButtonItem *done = [[UIBarButtonItem allocWithZone:NULL] initWithBarButtonSystemItem:0 /* Done */
                                                                                      target:self
                                                                                      action:@selector(_gestureHelpDonePressed)];
    [item setRightBarButtonItem:done];
    [done release];
    [navBar pushNavigationItem:item animated:YES];
    [item release];
    [self addSubview:navBar];
    [navBar release];

    CGFloat labelWidth = width - 2.0f * AS_HELP_SIDE_MARGIN;

    _titleLabel = [[UILabel allocWithZone:NULL]
        initWithFrame:CGRectMake(AS_HELP_SIDE_MARGIN, [mat frame].size.height - 75.0f, labelWidth, 20.0f)];
    [_titleLabel setFont:[UIFont boldSystemFontOfSize:18.0f]];
    [_titleLabel setTextAlignment:1];
    [_titleLabel setLineBreakMode:0];
    [_titleLabel setNumberOfLines:0];
    [_titleLabel setColor:[UIColor infoTextOverPinStripeTextColor]];
    [_titleLabel setShadowColor:[UIColor whiteColor]];
    [_titleLabel setShadowOffset:CGSizeMake(0.0f, 1.0f)];
    [_titleLabel setIsAccessibilityElement:NO];
    [_titleLabel setBackgroundColor:[UIColor clearColor]];
    [mat addSubview:_titleLabel];
    [_titleLabel release];

    _infoLabel = [[UILabel allocWithZone:NULL]
        initWithFrame:CGRectMake(AS_HELP_SIDE_MARGIN, [mat frame].size.height - 50.0f, labelWidth, 65.0f)];
    [_infoLabel setFont:[UIFont systemFontOfSize:16.0f]];
    [_infoLabel setNumberOfLines:0];
    [_infoLabel setTextAlignment:1];
    [_infoLabel setLineBreakMode:0];
    [_infoLabel setBackgroundColor:[UIColor whiteColor]];
    [_infoLabel setColor:[UIColor infoTextOverPinStripeTextColor]];
    [_infoLabel setShadowColor:[UIColor whiteColor]];
    [_infoLabel setShadowOffset:CGSizeMake(0.0f, 1.0f)];
    [_infoLabel setIsAccessibilityElement:NO];
    [_infoLabel setBackgroundColor:[UIColor clearColor]];
    [mat addSubview:_infoLabel];
    [_infoLabel release];

    [[UIApp keyWindow] addSubview:self];
    return self;
}

@end

/* The pinstriped practice area. It is a single accessibility element with the gesture-practice
 * trait, so VoiceOver passes gestures made on it to -_accessibilitySetCurrentGesture: instead of
 * performing them. */
@implementation VOGestureMat

- (void)_accessibilitySetCurrentGesture:(NSArray *)gesture {
    [(VoiceOverGestureHelpView *)[self superview] _accessibilitySetCurrentGesture:gesture];
}

- (void)drawRect:(CGRect)rect {
    [UIImageGetPinstripe() drawAsPatternInRect:rect];
}

/* Everything below the navigation bar. */
- (CGRect)_accessibilityGesturePracticeRegion {
    CGRect region = [self accessibilityFrame];
    region.size.height = region.size.height - AS_HELP_NAVBAR_HEIGHT;
    region.origin.y = region.origin.y + AS_HELP_NAVBAR_HEIGHT;
    return region;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitSummaryElement | UIAccessibilityTraitGesturePracticeRegion;
}

- (NSString *)accessibilityLabel {
    return [NSString stringWithFormat:@"%@ %@",
            accessibilitySettingLocalizedStringForKey(@"VOICEOVER_GESTURE_HELP_HINT_PART1", AS_TABLE_VOICEOVER),
            accessibilitySettingLocalizedStringForKey(@"VOICEOVER_GESTURE_HELP_HINT_PART2", AS_TABLE_VOICEOVER)];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end
