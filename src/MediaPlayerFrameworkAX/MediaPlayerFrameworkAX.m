#include "MPFAXInternal.h"
#include "AXRuntime.h"

/* The armv6 rewrite of MediaPlayerFramework.axbundle (3GS __text 0x738-0x1c80, the whole bundle:
 * 36 classes, 18 categories), loaded by UIAccessibilityLoader into any process that has
 * MediaPlayer.framework loaded (the iPod app, YouTube, the iTunes Store, Voice Memos ...).
 *
 * What it covers: MediaPlayer.framework's now-playing and video controls (transport buttons,
 * the scrubber MPDetailSlider, the volume sliders, the repeat / shuffle / genius / playback-speed
 * overlay buttons, album artwork, the full-screen video view and overlay) and its only two table
 * cells, MPVideoChapterCell (the video chapter list) and MPAudioRouteCell (the audio route picker).
 * It has no category for the iPod app's song, artist, album or playlist list cells; those belong
 * to the app's own MobileMusicPlayer.axbundle (and UIKit.axbundle's table-cell support). */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitImage;
extern UIAccessibilityTraits UIAccessibilityTraitSelected;
extern BOOL _UIAccessibilityIsEnabled(void);
extern id UIApp;
extern double floor(double x);
extern long lround(double x);

@interface NSObject (MPFAXAppMessages)
+ (id)sharedInstance;
+ (id)sharedMPAVControllerInstance;
- (BOOL)isPlaying;
- (void)commitVolume:(id)sender;
- (double)doubleValue;
- (NSInteger)integerValue;
- (unsigned long long)unsignedLongLongValue;
- (id)initWithDouble:(double)value;
- (id)accessibilityIdentification;
- (id)accessibilityUserDefinedTraits;
- (void)setAccessibilityLabel:(id)label;
- (NSString *)accessibilityHint;
- (NSString *)accessibilityValue;
- (UIAccessibilityTraits)accessibilityTraits;
- (CGRect)accessibilityFrame;
- (void)accessibilityIncrement;
- (void)accessibilityDecrement;
- (void)_accessibilityCommitPositionChange;
- (id)imageForState:(unsigned int)state;
- (int)statusBarOrientation;
- (void)_setValue:(float)value andSendAction:(BOOL)sendAction;
- (id)initWithFrame:(CGRect)frame isForMovie:(BOOL)isForMovie;
- (BOOL)disableControlsAutohide;
- (void)_createSubviews;
- (void)_playbackStateChangedNotification:(id)notification;
- (void)_showOverlay;
- (void)_hideOverlayAnimationFinished:(id)sender;
- (void)detailSlider:(id)slider didChangeValue:(float)value;
@end

MPFAX_SAFE_CATEGORY_INTERFACE(MediaVolumeSliderAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPTransportButtonAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MediaPlayerUINavigationButtonAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPVideoBackgroundViewAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPDetailSliderAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPVolumeSliderAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPReflectionImageViewAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPOverlayPushButtonAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPVideoViewControllerAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPVideoViewAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPVolumeViewAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPTransportControlsAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPPortraitControlsOverlayAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPFullScreenVideoOverlayAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPFullScreenVideoViewControllerAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPVideoChapterCellAccessibility)
MPFAX_SAFE_CATEGORY_INTERFACE(MPAudioRouteCellAccessibility)

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MediaPlayerFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - MediaPlayerAccessibility

@interface MediaPlayerAccessibility : NSObject
+ (id)stringForDuration:(id)duration;
@end

@implementation MediaPlayerAccessibility

/* A duration (an NSNumber of seconds) as "1 hour 5 minutes", "3 minutes 2 seconds" or "40 seconds"
 * (3GS 0x798, read against the disassembly: floor of the seconds, whole minutes and hours by
 * floor(x / 60), each part rounded with lround; hours shown with minutes, else minutes with
 * seconds, else seconds; the singular/plural keys pick the format). Where both counts are 1 the
 * 3GS passes the same register twice; the values are equal, so the text is the same. */
+ (id)stringForDuration:(id)duration {
    double seconds = floor([duration doubleValue]);
    double totalMinutes = floor(seconds / 60.0);
    double hoursValue = floor(totalMinutes / 60.0);
    int minutes = (int)lround(totalMinutes + hoursValue * -60.0);
    int hours = (int)lround(hoursValue);
    NSString *key;
    if (hours > 0) {
        if (hours == 1) {
            key = minutes == 1 ? @"hours.singular.minutes.singular" : @"hours.singular.minutes.plural";
        } else {
            key = minutes == 1 ? @"hours.plural.minutes.singular" : @"hours.plural.minutes.plural";
        }
        return [NSString stringWithFormat:accessibilityLocalizedString(key), hours, minutes];
    }
    int secs = (int)lround(seconds + totalMinutes * -60.0);
    if (minutes > 0) {
        if (minutes == 1) {
            key = secs == 1 ? @"minutes.singular.seconds.singular" : @"minutes.singular.seconds.plural";
        } else {
            key = secs == 1 ? @"minutes.plural.seconds.singular" : @"minutes.plural.seconds.plural";
        }
        return [NSString stringWithFormat:accessibilityLocalizedString(key), minutes, secs];
    }
    key = secs == 1 ? @"seconds.singular" : @"seconds.plural";
    return [NSString stringWithFormat:accessibilityLocalizedString(key), secs];
}

@end

#pragma mark - AXMediaPlayerFrameworkGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* Private flag (nm: d, __DATA,__data, initial 1): cleared while MediaVolumeSlider's
 * -initWithFrame:isForMovie: runs, so the initial value set there does not commit a volume. */
static BOOL _ShouldCommitVolume = YES;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the host. */
static void _MPFAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MPFAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass, and the failover target of MPAVController and (as on the 3GS)
 * of the MediaVolumeSliderAccessibility category class: +sharedMPAVControllerInstance,
 * -isPlaying and -commitVolume: answer nil / NO / nothing for a class that lacks them. It has no
 * +accessibilityBundles, so NSObject's default (nil) applies. */
@interface AXMediaPlayerFrameworkGlue : NSObject
+ (id)sharedInstance;
- (void)commitVolume:(id)sender;
- (BOOL)isPlaying;
+ (id)sharedMPAVControllerInstance;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXMediaPlayerFrameworkGlue

+ (id)sharedInstance {
    return nil;
}

- (void)commitVolume:(id)sender {
    (void)sender;
}

- (BOOL)isPlaying {
    return NO;
}

+ (id)sharedMPAVControllerInstance {
    return [self sharedInstance];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MPFAX_TRACE(@"VOT2G: +[AXMediaPlayerFrameworkGlue accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"MPAVController"];
        [_Failover handleFailoversForClassNamed:@"MediaVolumeSliderAccessibility"];
        _MPFAXInstallSafeCategory(@"MPTransportButtonAccessibility");
        _MPFAXInstallSafeCategory(@"MPTransportControlsAccessibility");
        _MPFAXInstallSafeCategory(@"MediaVolumeSliderAccessibility");
        _MPFAXInstallSafeCategory(@"MPVideoBackgroundViewAccessibility");
        _MPFAXInstallSafeCategory(@"MediaPlayerUINavigationButtonAccessibility");
        _MPFAXInstallSafeCategory(@"MPDetailSliderAccessibility");
        _MPFAXInstallSafeCategory(@"MPReflectionImageViewAccessibility");
        _MPFAXInstallSafeCategory(@"MPOverlayPushButtonAccessibility");
        _MPFAXInstallSafeCategory(@"MPVolumeSliderAccessibility");
        _MPFAXInstallSafeCategory(@"MPVideoViewControllerAccessibility");
        _MPFAXInstallSafeCategory(@"MPVideoViewAccessibility");
        _MPFAXInstallSafeCategory(@"MPVolumeViewAccessibility");
        _MPFAXInstallSafeCategory(@"MPPortraitControlsOverlayAccessibility");
        _MPFAXInstallSafeCategory(@"MPFullScreenVideoViewControllerAccessibility");
        _MPFAXInstallSafeCategory(@"MPFullScreenVideoOverlayAccessibility");
        _MPFAXInstallSafeCategory(@"MPVideoChapterCellAccessibility");
        _MPFAXInstallSafeCategory(@"MPAudioRouteCellAccessibility");
        MPFAX_TRACE(@"VOT2G: MediaPlayerFramework.axbundle initialised: failover %p, 17 safe categories", _Failover);
    }
}

@end

/* Exported (symbol _AXMobileMusicPlayerGlueMPAVControllerClass, the 3GS name): the MPAVController
 * class, looked up once and cached. */
Class AXMobileMusicPlayerGlueMPAVControllerClass(void) {
    static Class class = Nil;
    if (class == Nil) {
        class = NSClassFromString(@"MPAVController");
    }
    return class;
}

#pragma mark - MediaVolumeSlider

@implementation MediaVolumeSliderAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MediaVolumeSlider");
}

@end

@implementation MediaVolumeSliderAccessibility_super
@end

@implementation MediaVolumeSliderAccessibility (SafeCategory)

/* A value change (vot's increment / decrement included) commits the volume, except while the
 * slider is being initialised. */
- (void)_setValue:(float)value andSendAction:(BOOL)sendAction {
    [super _setValue:value andSendAction:sendAction];
    if (_ShouldCommitVolume) {
        [self commitVolume:nil];
    }
}

- (id)initWithFrame:(CGRect)frame isForMovie:(BOOL)isForMovie {
    _ShouldCommitVolume = NO;
    id slider = [super initWithFrame:frame isForMovie:isForMovie];
    _ShouldCommitVolume = YES;
    return slider;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"volumeslider");
}

@end

#pragma mark - MPTransportButton

@implementation MPTransportButtonAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPTransportButton");
}

@end

@implementation MPTransportButtonAccessibility_super
@end

@implementation MPTransportButtonAccessibility (SafeCategory)

/* The transport buttons by identification; the play button says "pause" while MPAVController's
 * shared controller is playing. */
- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    NSString *key;
    if ([identification isEqualToString:@"PlayButton"]) {
        key = [[AXMobileMusicPlayerGlueMPAVControllerClass() sharedMPAVControllerInstance] isPlaying]
            ? @"button.pause.text" : @"button.play.text";
    } else if ([identification isEqualToString:@"NextButton"]) {
        key = @"button.next.text";
    } else if ([identification isEqualToString:@"PrevButton"]) {
        key = @"button.prev.text";
    } else if ([identification isEqualToString:@"BookmarkButton"]) {
        key = @"button.bookmark.text";
    } else if ([identification isEqualToString:@"EmailLinkButton"]) {
        key = @"button.email.text";
    } else if ([identification isEqualToString:@"ChaptersButton"]) {
        key = @"button.chapters.text";
    } else if ([identification isEqualToString:@"AlternateTracksButton"]) {
        key = @"button.alternate.track.text";
    } else if ([identification isEqualToString:@"DevicePickerButton"]) {
        key = @"route.audio.button.text";
    } else {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(key);
}

@end

#pragma mark - UINavigationButton (the video scale button)

@implementation MediaPlayerUINavigationButtonAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"UINavigationButton");
}

@end

@implementation MediaPlayerUINavigationButtonAccessibility_super
@end

@implementation MediaPlayerUINavigationButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"scaleButton"]) {
        return accessibilityLocalizedString(@"scaleButton.text");
    }
    return [super accessibilityLabel];
}

/* The scale button's value from its image: zoomin_icon -> size to fit, zoomout_icon -> full screen. */
- (NSString *)accessibilityValue {
    if (![[self accessibilityIdentification] isEqualToString:@"scaleButton"]) {
        return [super accessibilityValue];
    }
    NSString *imageName = [[self safeValueForKey:@"image"] accessibilityIdentification];
    if (imageName == nil) {
        return nil;
    }
    if ([imageName rangeOfString:@"zoomin_icon"].location != NSNotFound) {
        return accessibilityLocalizedString(@"sizeToFit.scale.text");
    }
    if ([imageName rangeOfString:@"zoomout_icon"].location != NSNotFound) {
        return accessibilityLocalizedString(@"fullScreen.scale.text");
    }
    return nil;
}

@end

#pragma mark - MPVideoBackgroundView

@implementation MPVideoBackgroundViewAccessibility (SafeCategory)

- (BOOL)_accessibilityIgnoresMouseEvents {
    return NO;
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"video");
}

@end

@implementation MPVideoBackgroundViewAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPVideoBackgroundView");
}

@end

@implementation MPVideoBackgroundViewAccessibility_super
@end

#pragma mark - NSObject (ZOTNSObjectMPDetailSlider)

/* An empty default on NSObject: declares the scrubber delegate's -detailSlider:didChangeValue:,
 * which the slider's delegate (the app's own class) implements. */
@implementation NSObject (ZOTNSObjectMPDetailSlider)

- (void)detailSlider:(id)slider didChangeValue:(float)value {
    (void)slider;
    (void)value;
}

@end

#pragma mark - MPDetailSlider (the scrubber)

@implementation MPDetailSliderAccessibility (SafeCategory)

/* The playback position as a duration: value (0..1) times the track duration. */
- (NSString *)accessibilityValue {
    double duration = [[self safeValueForKey:@"_duration"] doubleValue];
    double value = [[self safeValueForKey:@"value"] doubleValue];
    id position = [[NSNumber allocWithZone:NULL] initWithDouble:value * (double)(float)duration];
    id text = [MediaPlayerAccessibility stringForDuration:position];
    [position release];
    return text;
}

/* After vot's increment / decrement, tell the slider's delegate the new position, as a drag does. */
- (void)_accessibilityCommitPositionChange {
    id delegate = [self safeValueForKey:@"_delegate"];
    float duration = (float)[[self safeValueForKey:@"_duration"] doubleValue];
    if (duration > 0.0f) {
        double value = [[self safeValueForKey:@"value"] doubleValue];
        [delegate detailSlider:self didChangeValue:(float)(value * (double)duration)];
    }
}

- (void)accessibilityDecrement {
    [super accessibilityDecrement];
    [self _accessibilityCommitPositionChange];
}

- (void)accessibilityIncrement {
    [super accessibilityIncrement];
    [self _accessibilityCommitPositionChange];
}

/* The slider's frame nudged per interface orientation (3GS 0x1200, from the disassembly: only
 * these fields change): status-bar orientation 4 -> x + 2.5; 3 -> x - 5; 1 (portrait) ->
 * y - 2.5 and height + 2.5. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    int orientation = [UIApp statusBarOrientation];
    if (orientation == 4) {
        frame.origin.x += 2.5f;
    } else if (orientation == 3) {
        frame.origin.x -= 5.0f;
    } else if (orientation == 1) {
        frame.size.height += 2.5f;
        frame.origin.y -= 2.5f;
    }
    return frame;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"track.slider");
}

@end

@implementation MPDetailSliderAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPDetailSlider");
}

@end

@implementation MPDetailSliderAccessibility_super
@end

#pragma mark - MPVolumeSlider

@implementation MPVolumeSliderAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPVolumeSlider");
}

@end

@implementation MPVolumeSliderAccessibility_super
@end

#pragma mark - MPVolumeSlider (category)

@implementation MPVolumeSliderAccessibility (SafeCategory)

/* A value change that really moved the slider commits the volume change (KVC -_commitVolumeChange). */
- (void)_setValue:(float)value andSendAction:(BOOL)sendAction {
    [super _setValue:value andSendAction:sendAction];
    if (value != [[self safeValueForKey:@"value"] floatValue]) {
        [self safeValueForKey:@"_commitVolumeChange"];
    }
}

@end

#pragma mark - MPReflectionImageView (album artwork)

@implementation MPReflectionImageViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    if ([self accessibilityUserDefinedTraits] == nil) {
        return UIAccessibilityTraitImage;
    }
    return [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"album.artwork.text");
}

@end

@implementation MPReflectionImageViewAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPReflectionImageView");
}

@end

@implementation MPReflectionImageViewAccessibility_super
@end

#pragma mark - MPOverlayPushButton (repeat, shuffle, genius, speed, rewind, mail)

@implementation MPOverlayPushButtonAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPOverlayPushButton");
}

@end

@implementation MPOverlayPushButtonAccessibility_super
@end

@implementation MPOverlayPushButtonAccessibility (SafeCategory)

/* Repeat is "selected" while the controls' _repeatType is 1 or 2, shuffle while _shuffleIsOn. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    id identification = [self accessibilityIdentification];
    if ([identification isEqualToString:@"repeatButton"]) {
        NSInteger repeatType = [[[self safeValueForKey:@"superview"] safeValueForKey:@"_repeatType"] integerValue];
        if ((unsigned int)(repeatType - 1) > 1) {
            return traits;
        }
    } else if (![identification isEqualToString:@"shuffleButton"] ||
               ![[[self safeValueForKey:@"superview"] safeValueForKey:@"_shuffleIsOn"] boolValue]) {
        return traits;
    }
    return traits | UIAccessibilityTraitSelected;
}

- (NSString *)accessibilityHint {
    if ([[self accessibilityIdentification] isEqualToString:@"playbackSpeedButton"]) {
        return accessibilityLocalizedString(@"playbackSpeed.hint");
    }
    return [super accessibilityHint];
}

/* The playback-speed button's value from its image: double.png, half.png, else normal. */
- (NSString *)accessibilityValue {
    if (![[self accessibilityIdentification] isEqualToString:@"playbackSpeedButton"]) {
        return [super accessibilityValue];
    }
    id imageName = [[self imageForState:0] accessibilityIdentification];
    NSString *key;
    if ([imageName isEqualToString:@"double.png"]) {
        key = @"playbackSpeed.double";
    } else if ([imageName isEqualToString:@"half.png"]) {
        key = @"playbackSpeed.half";
    } else {
        key = @"playbackSpeed.normal";
    }
    return accessibilityLocalizedString(key);
}

- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    NSString *key;
    if ([identification isEqualToString:@"repeatButton"]) {
        NSInteger repeatType = [[[self safeValueForKey:@"superview"] safeValueForKey:@"_repeatType"] integerValue];
        key = repeatType == 1 ? @"repeatButtonOne.text" : @"repeatButton.text";
    } else if ([identification isEqualToString:@"shuffleButton"]) {
        key = @"shuffleButton.text";
    } else if ([identification isEqualToString:@"geniusButton"]) {
        key = @"geniusButton.text";
    } else if ([identification isEqualToString:@"playbackSpeedButton"]) {
        key = @"playbackSpeed.text";
    } else if ([identification isEqualToString:@"rewindButton"]) {
        key = @"rewindButton.text";
    } else if ([identification isEqualToString:@"mailLinkButton"]) {
        key = @"mail.button.text";
    } else {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(key);
}

@end

#pragma mark - MPVideoView and MPVideoViewController

@implementation MPVideoViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityHint {
    return accessibilityLocalizedString(@"video.hint");
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"video");
}

@end

@implementation MPVideoViewControllerAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPVideoViewController");
}

@end

@implementation MPVideoViewControllerAccessibility_super
@end

@implementation MPVideoViewAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPVideoView");
}

@end

@implementation MPVideoViewAccessibility_super
@end

/* With accessibility on, the video controls never hide on their own. */
@implementation MPVideoViewControllerAccessibility (SafeCategory)

- (BOOL)disableControlsAutohide {
    if (!_UIAccessibilityIsEnabled()) {
        return [super disableControlsAutohide];
    }
    return YES;
}

@end

#pragma mark - MPVolumeView

@implementation MPVolumeViewAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPVolumeView");
}

@end

@implementation MPVolumeViewAccessibility_super
@end

@implementation MPVolumeViewAccessibility (SafeCategory)

/* Label the route (AirPlay / Bluetooth) button once the view has made it. */
- (void)_createSubviews {
    [super _createSubviews];
    id routeButton = [[self safeValueForKey:@"_internal"] safeValueForKey:@"_routeButton"];
    [routeButton setAccessibilityLabel:accessibilityLocalizedString(@"route.audio.button.text")];
}

@end

#pragma mark - MPTransportControls, MPPortraitControlsOverlay, MPFullScreenVideoOverlay

@implementation MPTransportControlsAccessibility (SafeCategory)

- (BOOL)_accessibilityObscuresScreen {
    return YES;
}

/* Play / pause changes the transport buttons: tell vot the layout changed. */
- (void)_playbackStateChangedNotification:(id)notification {
    [super _playbackStateChangedNotification:notification];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation MPTransportControlsAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPTransportControls");
}

@end

@implementation MPTransportControlsAccessibility_super
@end

@implementation MPPortraitControlsOverlayAccessibility (SafeCategory)

- (BOOL)_accessibilityObscuresScreen {
    return YES;
}

@end

@implementation MPPortraitControlsOverlayAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPPortraitControlsOverlay");
}

@end

@implementation MPPortraitControlsOverlayAccessibility_super
@end

@implementation MPFullScreenVideoOverlayAccessibility (SafeCategory)

- (BOOL)_accessibilityAllowsSiblingsWhenOvergrown {
    return YES;
}

@end

@implementation MPFullScreenVideoOverlayAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPFullScreenVideoOverlay");
}

@end

@implementation MPFullScreenVideoOverlayAccessibility_super
@end

#pragma mark - MPFullScreenVideoViewController

@implementation MPFullScreenVideoViewControllerAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPFullScreenVideoViewController");
}

@end

@implementation MPFullScreenVideoViewControllerAccessibility_super
@end

@implementation MPFullScreenVideoViewControllerAccessibility (SafeCategory)

- (void)_showOverlay {
    [super _showOverlay];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_hideOverlayAnimationFinished:(id)sender {
    [super _hideOverlayAnimationFinished:sender];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

#pragma mark - MPVideoChapterCell (the video chapter list)

@implementation MPVideoChapterCellAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPVideoChapterCell");
}

@end

@implementation MPVideoChapterCellAccessibility_super
@end

/* The 3GS spells this category (SafeCategor); the name is kept. */
@implementation MPVideoChapterCellAccessibility (SafeCategor)

/* "Chapter N, <title>, [playing ]<seconds>", the seconds marked as an MM:SS duration token so vot
 * speaks them as a time. */
- (NSString *)accessibilityLabel {
    id marker = [self safeValueForKey:@"timeMarker"];
    double time = [[marker safeValueForKey:@"time"] doubleValue];
    id title = [marker safeValueForKey:@"title"];
    int index = [[marker safeValueForKey:@"index"] intValue];
    BOOL isCurrent = [[self safeValueForKey:@"isCurrent"] boolValue];
    NSString *track = [NSString stringWithFormat:accessibilityLocalizedString(@"chapter.track.text"), index + 1];
    NSMutableString *label = [NSMutableString string];
    [label appendFormat:@"%@, ", track];
    [label appendFormat:@"%@, ", title];
    if (isCurrent) {
        [label appendFormat:@"%@ ", accessibilityLocalizedString(@"chapter.is.playing")];
    }
    NSUInteger start = [label length];
    [label appendFormat:@"%d", (int)time];
    NSUInteger end = [label length];
    AXAttributedString *attributed = [AXAttributedString axAttributedStringWithString:label];
    [attributed setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenDurationTimeMMSS
                   withRange:NSMakeRange(start, end - start)];
    return (NSString *)attributed;
}

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ([[[self safeValueForKey:@"_chapterContentView"] safeValueForKey:@"selected"] boolValue]) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

@end

#pragma mark - MPAudioRouteCell (the audio route picker)

@implementation MPAudioRouteCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return [[self accessibilityLabel] length] != 0;
}

/* The route's title, plus "selected" (after ". " when there is a title) for the picked route. */
- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    id title = [self safeValueForKey:@"title"];
    if ([title length] != 0) {
        [label appendString:title];
    }
    if ([self safeValueForKey:@"_pickedImage"] != nil) {
        if ([title length] == 0) {
            [label appendString:accessibilityLocalizedString(@"audio.route.selected")];
        } else {
            [label appendFormat:@". %@", accessibilityLocalizedString(@"audio.route.selected")];
        }
    }
    return label;
}

@end

@implementation MPAudioRouteCellAccessibility

+ (void)_initializeSafeCategory {
    MPFAX_INSTALL_ON(@"MPAudioRouteCell");
}

@end

@implementation MPAudioRouteCellAccessibility_super
@end

