#include "PLAXInternal.h"

/* The armv6 rewrite of PhotoLibraryFramework.axbundle (3GS __text 0xd68-0x2ac0, the whole bundle: 42
 * classes, 21 categories), loaded by UIAccessibilityLoader into any process that has
 * PhotoLibrary.framework loaded (Photos, Camera and the image pickers).
 *
 * What it covers: the camera (shutter, photo/video switch, viewfinder with "auto focused", elapsed
 * recording time, iris open/close), the photo grid (one element per thumbnail, "Photo" / "Video" or
 * the file name, selected ones marked), the album list, the photo and video viewers (play button,
 * scrubber), the photo toolbar buttons (previous, next, play slideshow, send by e-mail, action, leave),
 * the crop screen, the video-trimming progress, and loading the MessageUI and ChatKit .axbundles when
 * Photos opens a mail or MMS sheet. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityAnnouncementNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitButton;
extern UIAccessibilityTraits UIAccessibilityTraitImage;
extern UIAccessibilityTraits UIAccessibilityTraitSelected;
extern UIAccessibilityTraits UIAccessibilityTraitUpdatesFrequently;
extern NSString *UIAccessibilityTokenDurationTimeMMSS;
extern BOOL _UIAccessibilityIsEnabled(void);

@interface UIAccessibilityLoader : NSObject
+ (NSBundle *)_loadAXBundleForBundle:(NSBundle *)bundle didLoad:(BOOL *)didLoad;
@end

@interface NSNull : NSObject
+ (NSNull *)null;
@end

@interface AXAttributedString : NSObject
- (id)initWithString:(NSString *)string;
- (void)setAttribute:(id)value forKey:(NSString *)key withRange:(NSRange)range;
@end

@interface UIAccessibilityElement : NSObject {
    id _storage;
}
- (id)initWithAccessibilityContainer:(id)container;
- (id)accessibilityContainer;
- (CGRect)accessibilityFrame;
- (void)setAccessibilityFrame:(CGRect)frame;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
@end

@interface NSObject (PLAXAppMessages)
- (id)_accessibilityChildren;
- (id)_accessibilityInternalData;
- (CGRect)_accessibilityFrameForView:(id)view;
- (CGRect)accessibilityFrame;
- (id)accessibilityIdentification;
- (NSInteger)accessibilityElementCount;
- (UIAccessibilityTraits)accessibilityTraits;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityLabel:(id)label;
- (void)setAccessibilityValue:(id)value;
- (void)setIsAccessibilityElement:(BOOL)isElement;
- (NSTimeInterval)timeIntervalSinceNow;
- (double)doubleValue;
- (NSUInteger)firstIndex;
- (NSUInteger)indexGreaterThanIndex:(NSUInteger)index;
- (CGFloat)alpha;
- (id)_updateSelectedColumnAtPoint:(CGPoint)point didSelectPhoto:(BOOL *)didSelectPhoto;
- (void)_setOn:(BOOL)on animationDuration:(float)duration;
- (void)showAutofocusView;
- (void)_showMMSComposeSheet;
- (void)sendViaMMSClicked;
- (void)hideOverlays;
- (void)videoRemakerDidEndRemaking:(id)remaker temporaryPath:(id)path;
- (void)updateProgressView;
- (void)_removeProgressView;
- (void)_showRemakerProgressView;
- (void)_slideAnimationComplete:(id)animation;
+ (Class)MailCompositionContextClass;
+ (Class)MFMailComposeViewControllerClass;
- (void)_createScrubber:(BOOL)animated;
- (void)setIsDisplayingToTVOut:(BOOL)displaying;
- (void)viewDidDisappear;
- (void)_videoOverlayFadeOutDidFinish;
- (void)_showVideoOverlay;
- (void)_update:(id)timer;
- (void)openIrisWithDidFinishSelector:(SEL)selector;
- (void)hideStaticClosedIris;
- (void)showStaticClosedIris;
- (void)cameraControllerVideoCaptureDidStop:(id)controller;
- (void)cameraControllerVideoCaptureDidStart:(id)controller;
- (void)_updateProgressWidthForPercent:(float)percent;
- (void)_remakerDidFinish:(id)remaker;
- (void)cancel;
- (void)cropOverlayWasOKed:(id)overlay;
@end

PLAX_SAFE_CATEGORY_INTERFACE(PLCameraButtonAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLCameraImageWellViewAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PhotoLibraryAccessibilityUIToolbarButton)
PLAX_SAFE_CATEGORY_INTERFACE(PLThumbnailTableCellAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLCropLCDLayerAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLLibraryTableViewCellAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(TPCameraPushButtonAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLCameraVideoSwitchAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLPreviewViewAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLAlbumsControllerAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLCropOverlayBottomBarAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLMessageUIProxyAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLTextViewAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLVideoViewAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLImageViewAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLCameraElapsedTimeViewAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLCameraViewAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLProgressViewAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLVideoRemakerAccessibility)
PLAX_SAFE_CATEGORY_INTERFACE(PLUIImageViewControllerAccessibility)

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.PhotoLibraryFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

/* Exported (symbol _accessibilityLocalizedStringFromBundle): the key from another bundle's
 * Accessibility table (the toolbar's play / pause come from UIKit.axbundle). */
NSString *accessibilityLocalizedStringFromBundle(NSString *key, NSString *bundleIdentifier) {
    NSBundle *bundle = [NSBundle bundleWithIdentifier:bundleIdentifier];
    if (bundle == nil) {
        return nil;
    }
    return [bundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXPhotoLibraryFrameworkGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. The 3GS glue registers no failover class. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the host. */
static void _PLAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        PLAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. */
@interface AXPhotoLibraryFrameworkGlue : NSObject
+ (void)accessibilityInitializeBundle;
@end

@implementation AXPhotoLibraryFrameworkGlue

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        PLAX_TRACE(@"VOT2G: +[AXPhotoLibraryFrameworkGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _PLAXInstallSafeCategory(@"PhotoLibraryAccessibilityUIToolbarButton");
        _PLAXInstallSafeCategory(@"PLAlbumsControllerAccessibility");
        _PLAXInstallSafeCategory(@"PLCameraButtonAccessibility");
        _PLAXInstallSafeCategory(@"PLCameraImageWellViewAccessibility");
        _PLAXInstallSafeCategory(@"PLCameraVideoSwitchAccessibility");
        _PLAXInstallSafeCategory(@"PLPreviewViewAccessibility");
        _PLAXInstallSafeCategory(@"PLCropLCDLayerAccessibility");
        _PLAXInstallSafeCategory(@"PLLibraryTableViewCellAccessibility");
        _PLAXInstallSafeCategory(@"PLThumbnailTableCellAccessibility");
        _PLAXInstallSafeCategory(@"TPCameraPushButtonAccessibility");
        _PLAXInstallSafeCategory(@"PLCropOverlayBottomBarAccessibility");
        _PLAXInstallSafeCategory(@"PLMessageUIProxyAccessibility");
        _PLAXInstallSafeCategory(@"PLTextViewAccessibility");
        _PLAXInstallSafeCategory(@"PLVideoViewAccessibility");
        _PLAXInstallSafeCategory(@"PLImageViewAccessibility");
        _PLAXInstallSafeCategory(@"PLCameraViewAccessibility");
        _PLAXInstallSafeCategory(@"PLCameraElapsedTimeViewAccessibility");
        _PLAXInstallSafeCategory(@"PLProgressViewAccessibility");
        _PLAXInstallSafeCategory(@"PLVideoRemakerAccessibility");
        _PLAXInstallSafeCategory(@"PLUIImageViewControllerAccessibility");
    }
}

@end

static void _PLAXLoadAXBundle(NSString *bundleIdentifier, BOOL *didLoad) {
    [UIAccessibilityLoader _loadAXBundleForBundle:[NSBundle bundleWithIdentifier:bundleIdentifier] didLoad:didLoad];
}

#pragma mark - Camera buttons

@implementation PLCameraButtonAccessibility (SafeCategory)

/* The shutter: "take picture", or in video mode "record" / "stop recording". */
- (NSString *)accessibilityLabel {
    NSString *key;
    if (![[self safeValueForKey:@"_videoMode"] boolValue]) {
        key = @"camera.photo.button.text";
    } else if (![[self safeValueForKey:@"_videoIsRecording"] boolValue]) {
        key = @"camera.video.record.button.text";
    } else {
        key = @"camera.video.stop.record.button.text";
    }
    return accessibilityLocalizedString(key);
}

@end

@implementation PLCameraButtonAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLCameraButton");
}

@end

@implementation PLCameraButtonAccessibility_super
@end

@implementation PLCameraImageWellViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"photos.button.text");
}

@end

@implementation PLCameraImageWellViewAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLCameraImageWellView");
}

@end

@implementation PLCameraImageWellViewAccessibility_super
@end

#pragma mark - NSObject (PLNSAXPrivate)

/* Declarations-only stubs on NSObject, as on the 3GS. */
@implementation NSObject (PLNSAXPrivate)

- (id)_imageScrollerForIndex:(int)index image:(id)image {
    return nil;
}

- (int)_albumImageIndexForTileIndex:(int)index {
    return 0;
}

@end

#pragma mark - UIToolbarButton (photo toolbar)

@implementation PhotoLibraryAccessibilityUIToolbarButton (SafeCategory)

- (BOOL)isAccessibilityElement {
    return ![[self safeValueForKey:@"isHidden"] boolValue];
}

/* The photo toolbar's buttons are named by their tag. Tag 2 is "play slideshow", or "play" (from
 * UIKit.axbundle) for a video in the albums controller. */
- (NSString *)accessibilityLabel {
    NSString *key;
    switch ([[self safeValueForKey:@"tag"] intValue]) {
    case 2: {
        id toolbar = [self safeValueForKey:@"superview"];
        if ([toolbar isKindOfClass:NSClassFromString(@"PLPhotoToolbar")]) {
            id controller = [toolbar safeValueForKey:@"delegate"];
            if ([controller isKindOfClass:NSClassFromString(@"PLAlbumsController")] &&
                [[[controller safeValueForKey:@"currentImage"] safeValueForKey:@"isVideo"] boolValue] &&
                [controller safeValueForKey:@"_currentItemIsPlaying"] != nil) {
                return accessibilityLocalizedStringFromBundle(@"play.button", @"com.apple.UIKit.axbundle");
            }
        }
        key = @"play.slideshow.button.text";
        break;
    }
    case 3:
        key = @"action.button.text";
        break;
    case 4:
        key = @"send.via.email.button.text";
        break;
    case 7:
        key = @"previous.button.text";
        break;
    case 8:
        key = @"next.button.text";
        break;
    case 11:
        key = @"photos.button.text";
        break;
    case 12:
        key = @"leave.photos.button.text";
        break;
    case 13:
        return accessibilityLocalizedStringFromBundle(@"pause.button", @"com.apple.UIKit.axbundle");
    case 0x101:
        key = @"camera.photo.button.text";
        break;
    default:
        if (![[self accessibilityIdentification] isEqualToString:@"playButton"]) {
            return [super accessibilityLabel];
        }
        key = @"play.slideshow.button.text";
        break;
    }
    return accessibilityLocalizedString(key);
}

@end

@implementation PhotoLibraryAccessibilityUIToolbarButton

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"UIToolbarButton");
}

@end

@implementation PhotoLibraryAccessibilityUIToolbarButton_super
@end

#pragma mark - The thumbnail grid

/* One grid thumbnail: its frame keeps the row's top edge. */
@interface PLThumbAccessibilityElement : UIAccessibilityElement
@end

@implementation PLThumbAccessibilityElement

- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    CGRect containerFrame = [[self accessibilityContainer] accessibilityFrame];
    frame.origin.y = containerFrame.origin.y;
    return frame;
}

@end

/* NSIndexSet's "no more indexes" (NSNotFound on this ABI). */
#define PLAX_NOT_FOUND ((NSUInteger)0x7fffffff)

@implementation PLThumbnailTableCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[self _accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    NSArray *children = [self _accessibilityChildren];
    if ((NSUInteger)index < [children count]) {
        return [children objectAtIndex:index];
    }
    return nil;
}

- (NSInteger)accessibilityElementCount {
    return [[self _accessibilityChildren] count];
}

/* After a tap, the highlighted thumbnails are "selected". */
- (id)_updateSelectedColumnAtPoint:(CGPoint)point didSelectPhoto:(BOOL *)didSelectPhoto {
    id result = [super _updateSelectedColumnAtPoint:point didSelectPhoto:didSelectPhoto];
    NSArray *children = [self _accessibilityChildren];
    NSUInteger count = [children count];
    for (id child in children) {
        [child setAccessibilityTraits:UIAccessibilityTraitImage];
    }
    id highlighted = [self safeValueForKey:@"_highlightedIndexes"];
    if (highlighted != nil) {
        for (NSUInteger index = [highlighted firstIndex]; index != PLAX_NOT_FOUND;
             index = [highlighted indexGreaterThanIndex:index]) {
            if (index < count) {
                id child = [children objectAtIndex:index];
                [child setAccessibilityTraits:[child accessibilityTraits] | UIAccessibilityTraitSelected];
            }
        }
    }
    return result;
}

/* One image element per thumbnail in the row ("Photo", "Video", or with the file name), 75 x 79
 * points each, 79 points apart from 4 points in; built once into the cell's AX children array.
 * NSNull slots (empty columns) get no element and no advance, as on the 3GS. */
- (id)_accessibilityChildren {
    NSMutableArray *children = [[self _accessibilityInternalData] safeValueForKey:@"children"];
    if (children != nil && [children count] == 0) {
        CGRect cellFrame = [self _accessibilityFrameForView:self];
        float originX = cellFrame.origin.x + 4.0f;
        Class cameraImageClass = NSClassFromString(@"PLCameraImage");
        id null = [NSNull null];
        float offset = 0.0f;
        for (id image in [self safeValueForKey:@"slideImages"]) {
            if (image == null) {
                continue;
            }
            BOOL isVideo = [[image safeValueForKey:@"isVideo"] boolValue];
            id name = nil;
            if ([image isKindOfClass:cameraImageClass]) {
                name = [[image safeValueForKey:@"fileGroup"] safeValueForKey:@"name"];
            }
            NSString *label;
            if (!isVideo) {
                label = [name length] != 0
                            ? [NSString stringWithFormat:accessibilityLocalizedString(@"photo.text.format"), name]
                            : accessibilityLocalizedString(@"photo.text");
            } else {
                label = [name length] != 0
                            ? [NSString stringWithFormat:accessibilityLocalizedString(@"video.text.format"), name]
                            : accessibilityLocalizedString(@"video.text");
            }
            PLThumbAccessibilityElement *element =
                [[PLThumbAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [element setAccessibilityTraits:UIAccessibilityTraitImage];
            [element setAccessibilityLabel:label];
            CGRect frame;
            frame.origin.x = offset + originX;
            frame.origin.y = cellFrame.origin.y;
            frame.size.width = 75.0f;
            frame.size.height = 79.0f;
            [element setAccessibilityFrame:frame];
            [children addObject:element];
            offset += 79.0f;
            [element release];
        }
    }
    return children;
}

@end

@implementation PLThumbnailTableCellAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLThumbnailTableCell");
}

@end

@implementation PLThumbnailTableCellAccessibility_super
@end

#pragma mark - Crop screen, album list, push button

@implementation PLCropLCDLayerAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "<title>, <subtitle>, " (each part only when non-empty). */
- (NSString *)accessibilityLabel {
    id title = [self safeValueForKey:@"_title"];
    id subtitle = [self safeValueForKey:@"_subtitle"];
    NSMutableString *label = [NSMutableString string];
    if ([title length] != 0) {
        [label appendFormat:@"%@, ", title];
    }
    if ([subtitle length] != 0) {
        [label appendFormat:@"%@, ", subtitle];
    }
    return label;
}

@end

@implementation PLCropLCDLayerAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLCropLCDLayer");
}

@end

@implementation PLCropLCDLayerAccessibility_super
@end

@implementation PLLibraryTableViewCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* The album name followed by its count, or nil when both are empty. */
- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    id title = [[self safeValueForKey:@"titleTextLabel"] accessibilityLabel];
    if (title != nil) {
        [label appendString:title];
    }
    id count = [[self safeValueForKey:@"countLabel"] accessibilityLabel];
    if (count != nil) {
        [label appendString:count];
    }
    if ([label length] == 0) {
        return nil;
    }
    return label;
}

@end

@implementation PLLibraryTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLLibraryTableViewCell");
}

@end

@implementation PLLibraryTableViewCellAccessibility_super
@end

@implementation TPCameraPushButtonAccessibility (SafeCategory)

/* A push button showing the camera icon is the shutter. */
- (NSString *)accessibilityLabel {
    if ([self safeValueForKey:@"cameraIcon"] == nil) {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(@"camera.photo.button.text");
}

@end

@implementation TPCameraPushButtonAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"TPCameraPushButton");
}

@end

@implementation TPCameraPushButtonAccessibility_super
@end

#pragma mark - Camera switch and viewfinder

@implementation PLCameraVideoSwitchAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityHint {
    return accessibilityLocalizedString([[self safeValueForKey:@"isOn"] boolValue] ? @"mode.photo.hint.text"
                                                                                    : @"mode.video.hint.text");
}

- (NSString *)accessibilityValue {
    return accessibilityLocalizedString([[self safeValueForKey:@"isOn"] boolValue] ? @"mode.video.text"
                                                                                    : @"mode.photo.text");
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"mode.button.text");
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitButton;
}

/* Announce the new mode when the switch changes. */
- (void)_setOn:(BOOL)on animationDuration:(float)duration {
    BOOL wasOn = [[self safeValueForKey:@"isOn"] boolValue];
    [super _setOn:on animationDuration:duration];
    if ((signed char)wasOn != (int)on) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        accessibilityLocalizedString(on ? @"mode.video.alert.text"
                                                                        : @"mode.photo.alert.text"));
    }
}

@end

@implementation PLCameraVideoSwitchAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLCameraVideoSwitch");
}

@end

@implementation PLCameraVideoSwitchAccessibility_super
@end

@implementation PLPreviewViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitImage;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"viewfinder.text");
}

/* "Auto focused" when the focus square appears. */
- (void)showAutofocusView {
    [super showAutofocusView];
    if ([self safeValueForKey:@"_focusView"] != nil || [self safeValueForKey:@"_autoFocusView"] != nil) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                        accessibilityLocalizedString(@"auto.focused"));
    }
}

@end

@implementation PLPreviewViewAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLPreviewView");
}

@end

@implementation PLPreviewViewAccessibility_super
@end

#pragma mark - Albums controller

@implementation PLAlbumsControllerAccessibility (SafeCategory)

/* Opening the MMS sheet loads ChatKit's .axbundle. */
- (void)_showMMSComposeSheet {
    [super _showMMSComposeSheet];
    BOOL didLoad = NO;
    _PLAXLoadAXBundle(@"com.apple.chatkit", &didLoad);
}

- (void)sendViaMMSClicked {
    BOOL wasVideo = [[self safeValueForKey:@"_currentItemIsVideo"] boolValue];
    [super sendViaMMSClicked];
    if (wasVideo) {
        BOOL didLoad = NO;
        _PLAXLoadAXBundle(@"com.apple.chatkit", &didLoad);
    }
}

/* With VoiceOver on, the photo viewer's bars never hide themselves. */
- (void)hideOverlays {
    if (!_UIAccessibilityIsEnabled()) {
        [super hideOverlays];
    }
}

- (void)videoRemakerDidEndRemaking:(id)remaker temporaryPath:(id)path {
    [super videoRemakerDidEndRemaking:remaker temporaryPath:path];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)updateProgressView {
    id previous = [self safeValueForKey:@"_progressView"];
    [super updateProgressView];
    if (previous != [self safeValueForKey:@"_progressView"]) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)_removeProgressView {
    [super _removeProgressView];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_showRemakerProgressView {
    [super _showRemakerProgressView];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation PLAlbumsControllerAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLAlbumsController");
}

@end

@implementation PLAlbumsControllerAccessibility_super
@end

@implementation PLCropOverlayBottomBarAccessibility (SafeCategory)

- (void)_slideAnimationComplete:(id)animation {
    [super _slideAnimationComplete:animation];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation PLCropOverlayBottomBarAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLCropOverlayBottomBar");
}

@end

@implementation PLCropOverlayBottomBarAccessibility_super
@end

@implementation PLMessageUIProxyAccessibility (SafeCategory)

/* Once Photos has loaded MessageUI's classes, load its .axbundle too. */
+ (Class)MailCompositionContextClass {
    Class result = [super MailCompositionContextClass];
    _PLAXLoadAXBundle(@"com.apple.messageui", NULL);
    return result;
}

+ (Class)MFMailComposeViewControllerClass {
    Class result = [super MFMailComposeViewControllerClass];
    _PLAXLoadAXBundle(@"com.apple.messageui", NULL);
    return result;
}

@end

@implementation PLMessageUIProxyAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLMessageUIProxy");
}

@end

@implementation PLMessageUIProxyAccessibility_super
@end

@implementation PLTextViewAccessibility (SafeCategory)

/* The placeholder's text while it shows, else nil. */
- (NSString *)accessibilityLabel {
    id placeholder = [[self safeValueForKey:@"_placeholder"] accessibilityLabel];
    if (![[self safeValueForKey:@"_showingPlaceholder"] boolValue]) {
        return nil;
    }
    return placeholder;
}

@end

@implementation PLTextViewAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLTextView");
}

@end

@implementation PLTextViewAccessibility_super
@end

#pragma mark - Video viewer

@implementation PLVideoViewAccessibility (SafeCategory)

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[self _accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    NSArray *children = [self _accessibilityChildren];
    if ((NSUInteger)index < [children count]) {
        return [children objectAtIndex:index];
    }
    return nil;
}

- (NSInteger)accessibilityElementCount {
    return [[self _accessibilityChildren] count];
}

/* The scrubber, and the overlay play button while it is visible. */
- (id)_accessibilityChildren {
    NSMutableArray *children = nil;
    id scrubber = [self safeValueForKey:@"_scrubber"];
    if (scrubber != nil) {
        children = [NSMutableArray array];
        [children addObject:scrubber];
    }
    id playButton = [self safeValueForKey:@"_videoOverlayPlayButton"];
    if ([playButton alpha] > 0.0f) {
        if (children == nil) {
            children = [NSMutableArray array];
        }
        [children addObject:playButton];
    }
    return children;
}

/* The video itself is the element only when it has no controls showing. */
- (BOOL)isAccessibilityElement {
    return [self accessibilityElementCount] < 1;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"video.text");
}

- (void)_createScrubber:(BOOL)animated {
    id previous = [self safeValueForKey:@"_scrubber"];
    [super _createScrubber:animated];
    if (previous != [self safeValueForKey:@"_scrubber"]) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)setIsDisplayingToTVOut:(BOOL)displaying {
    id previous = [self safeValueForKey:@"_scrubber"];
    [super setIsDisplayingToTVOut:displaying];
    if (previous != [self safeValueForKey:@"_scrubber"]) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)viewDidDisappear {
    id previous = [self safeValueForKey:@"_scrubber"];
    [super viewDidDisappear];
    if (previous != [self safeValueForKey:@"_scrubber"]) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)_videoOverlayFadeOutDidFinish {
    [super _videoOverlayFadeOutDidFinish];
    id playButton = [self safeValueForKey:@"_videoOverlayPlayButton"];
    [playButton setIsAccessibilityElement:[playButton alpha] > 0.0f];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* A newly created overlay play button gets its "play video" label. */
- (void)_showVideoOverlay {
    id previous = [self safeValueForKey:@"_videoOverlayPlayButton"];
    [super _showVideoOverlay];
    id playButton = [self safeValueForKey:@"_videoOverlayPlayButton"];
    if (previous != playButton) {
        [playButton setAccessibilityLabel:accessibilityLocalizedString(@"play.video.button.txt")];
    }
    [playButton setIsAccessibilityElement:[playButton alpha] > 0.0f];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation PLVideoViewAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLVideoView");
}

@end

@implementation PLVideoViewAccessibility_super
@end

@implementation PLImageViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitImage;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"photo.text");
}

@end

@implementation PLImageViewAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLImageView");
}

@end

@implementation PLImageViewAccessibility_super
@end

#pragma mark - Camera recording

@implementation PLCameraElapsedTimeViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitUpdatesFrequently;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"elapsed.time.text");
}

/* The value is the elapsed recording time "h:m:s", tagged so VoiceOver speaks it as a duration. */
- (void)_update:(id)timer {
    [super _update:timer];
    int elapsed = (int)(0.0 - [[self safeValueForKey:@"_startTime"] timeIntervalSinceNow]);
    int remainder = elapsed % 3600;
    NSString *time = [[NSString allocWithZone:NULL]
        initWithFormat:@"%d:%d:%d", elapsed / 3600, remainder / 60, remainder % 60];
    AXAttributedString *value = [[AXAttributedString allocWithZone:NULL] initWithString:time];
    NSRange range;
    range.location = 0;
    range.length = [time length];
    [value setAttribute:(id)kCFBooleanTrue forKey:UIAccessibilityTokenDurationTimeMMSS withRange:range];
    [time release];
    [self setAccessibilityValue:value];
    [value release];
}

@end

@implementation PLCameraElapsedTimeViewAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLCameraElapsedTimeView");
}

@end

@implementation PLCameraElapsedTimeViewAccessibility_super
@end

@implementation PLCameraViewAccessibility (SafeCategory)

/* Opening the iris without a completion selector is a new screen. */
- (void)openIrisWithDidFinishSelector:(SEL)selector {
    [super openIrisWithDidFinishSelector:selector];
    if (selector == NULL) {
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    }
}

- (void)hideStaticClosedIris {
    [super hideStaticClosedIris];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)showStaticClosedIris {
    [super showStaticClosedIris];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)cameraControllerVideoCaptureDidStop:(id)controller {
    id previous = [self safeValueForKey:@"_timeView"];
    [super cameraControllerVideoCaptureDidStop:controller];
    if (previous != [self safeValueForKey:@"_timeView"]) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)cameraControllerVideoCaptureDidStart:(id)controller {
    id previous = [self safeValueForKey:@"_timeView"];
    [super cameraControllerVideoCaptureDidStart:controller];
    if (previous != [self safeValueForKey:@"_timeView"]) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

@end

@implementation PLCameraViewAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLCameraView");
}

@end

@implementation PLCameraViewAccessibility_super
@end

#pragma mark - Progress, video remaker, image picker

@implementation PLProgressViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_labelView"] accessibilityLabel];
}

- (BOOL)isAccessibilityElement {
    return [[self safeValueForKey:@"alpha"] doubleValue] > 0.0;
}

/* The value is the percentage done. */
- (void)_updateProgressWidthForPercent:(float)percent {
    [super _updateProgressWidthForPercent:percent];
    NSString *value = [[NSString allocWithZone:NULL]
        initWithFormat:accessibilityLocalizedString(@"percent.value.formatter"), (double)(percent * 100.0f)];
    [self setAccessibilityValue:value];
    [value release];
}

@end

@implementation PLProgressViewAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLProgressView");
}

@end

@implementation PLProgressViewAccessibility_super
@end

@implementation PLVideoRemakerAccessibility (SafeCategory)

- (void)_remakerDidFinish:(id)remaker {
    [super _remakerDidFinish:remaker];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)cancel {
    [super cancel];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation PLVideoRemakerAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLVideoRemaker");
}

@end

@implementation PLVideoRemakerAccessibility_super
@end

@implementation PLUIImageViewControllerAccessibility (SafeCategory)

- (void)cropOverlayWasOKed:(id)overlay {
    [super cropOverlayWasOKed:overlay];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

@implementation PLUIImageViewControllerAccessibility

+ (void)_initializeSafeCategory {
    PLAX_INSTALL_ON(@"PLUIImageViewController");
}

@end

@implementation PLUIImageViewControllerAccessibility_super
@end
