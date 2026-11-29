#include "MSSAXInternal.h"

/* The armv6 rewrite of MobileSlideShow.axbundle (the Photos and Camera app's accessibility bundle,
 * 3GS __text 0x1470-0x19d8), loaded by UIAccessibilityLoader into MobileSlideShow.app. The whole
 * 3GS bundle: 5 classes, 3 categories.
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: "Camera" while the
 * PhotosApplication has a camera view controller (the app launched in its Camera role), else
 * "Photos" (Accessibility.strings app.name.camera / app.name.photos), instead of UIKit.axbundle's
 * generic CFBundleName/bundle-id fallback ("MobileSlideShow"). */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);

@interface UIAccessibilityLoader : NSObject
+ (NSBundle *)_loadAXBundleForBundle:(NSBundle *)bundle didLoad:(BOOL *)didLoad;
@end

@interface NSObject (MSSAXAppMessages)
- (void)accessibilityStartStopToggle;
- (void)accessibilitySetIdentification:(NSString *)identification;
- (void)_showTextMessageComposition:(id)sender;
- (id)_defaultToolbarItems;
- (void)_showRemakerProgressView:(BOOL)show;
- (void)_filterWasToggled:(id)sender;
- (void)albumView:(id)albumView selectedPhotosDidChange:(id)photos;
- (void)_showActions:(id)sender;
- (void)_hideActions;
@end

MSSAX_SAFE_CATEGORY_INTERFACE(UIApplicationAccessibilityMobileSlideShow)
MSSAX_SAFE_CATEGORY_INTERFACE(AlbumViewControllerAccessibility)

#pragma mark - NSObject (VOMemosAXPrivate)

/* Empty methods on NSObject (3GS 0x1470-0x1480; the category name is the 3GS one, shared with the
 * VoiceMemos bundle). They only declare the camera and slideshow actions the start/stop toggle
 * sends; the app's own implementations override them. */
@implementation NSObject (VOMemosAXPrivate)

- (void)stopVideoCaptureAndPausePreview:(BOOL)pause {
    (void)pause;
}

- (void)playSlideshowClicked:(id)sender {
    (void)sender;
}

- (void)_shutterButtonClicked {
}

- (void)cameraShutterClicked:(id)sender {
    (void)sender;
}

@end

#pragma mark - UIApplication (UIApplicationAccessibilityMobileSlideShow)

@implementation UIApplicationAccessibilityMobileSlideShow

+ (void)_initializeSafeCategory {
    MSSAX_INSTALL_ON(@"UIApplication");
}

@end

@implementation UIApplicationAccessibilityMobileSlideShow_super
@end

@implementation UIApplicationAccessibilityMobileSlideShow (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *key = [self safeValueForKey:@"_cameraViewController"] == nil ? @"app.name.photos" : @"app.name.camera";
    NSString *label = accessibilityLocalizedString(key);
    MSSAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (MobileSlideShow.axbundle) -> %@", label);
    return label;
}

/* The two-finger double tap (3GS 0x14d0). In the camera (a camera view whose iris is open): in
 * camera mode 1 (video) it stops a running capture (-[PLCameraController
 * stopVideoCaptureAndPausePreview:NO]) or starts one (-[PLCameraView cameraShutterClicked:nil]);
 * in mode 0 (still) it presses the shutter (-[PLCameraView _shutterButtonClicked]); any other mode
 * does nothing. Otherwise, with a photo on screen (the library navigation controller's top view
 * controller is a PhotoScrollerViewController), it starts the slideshow via its albums controller
 * (-playSlideshowClicked:nil). */
- (void)accessibilityStartStopToggle {
    id controller = [NSClassFromString(@"PLCameraController") safeValueForKey:@"sharedInstance"];
    BOOL cameraMode = [[controller safeValueForKey:@"cameraMode"] boolValue];
    id cameraView = [[self safeValueForKey:@"_cameraViewController"] safeValueForKey:@"_cameraView"];
    if (cameraView != nil && ![[cameraView safeValueForKey:@"irisIsClosed"] boolValue]) {
        if (cameraMode == 1) {
            if ([[controller safeValueForKey:@"isCapturingVideo"] boolValue]) {
                [controller stopVideoCaptureAndPausePreview:NO];
            } else {
                [cameraView cameraShutterClicked:nil];
            }
        } else if (cameraMode == 0) {
            [cameraView _shutterButtonClicked];
        }
        return;
    }
    id top = [[self safeValueForKey:@"_libraryNavigationController"] safeValueForKey:@"topViewController"];
    if ([top isKindOfClass:NSClassFromString(@"PhotoScrollerViewController")]) {
        [[top safeValueForKey:@"albumsController"] playSlideshowClicked:nil];
    }
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobileSlideShow.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXMobileSlideShowGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the app. */
static void _MSSAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MSSAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles names the framework bundles whose .axbundles
 * the loader loads too (AddressBookUI, TelephonyUI, PhotoLibrary, MediaPlayer; as on the 3GS the
 * array stops at the first of them that is not loaded, because -bundleWithIdentifier: then returns
 * nil, the arrayWithObjects: terminator). */
@interface AXMobileSlideShowGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXMobileSlideShowGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.TelephonyUI"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.PhotoLibrary"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.MediaPlayer"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MSSAX_TRACE(@"VOT2G: +[AXMobileSlideShowGlue accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _MSSAXInstallSafeCategory(@"AlbumViewControllerAccessibility");
        _MSSAXInstallSafeCategory(@"UIApplicationAccessibilityMobileSlideShow");
        MSSAX_TRACE(@"VOT2G: MobileSlideShow.axbundle initialised: failover %p", _Failover);
    }
}

@end

#pragma mark - AlbumViewController

@implementation AlbumViewControllerAccessibility

+ (void)_initializeSafeCategory {
    MSSAX_INSTALL_ON(@"AlbumViewController");
}

@end

@implementation AlbumViewControllerAccessibility_super
@end

@implementation AlbumViewControllerAccessibility (SafeCategory)

/* Composing a text message brings ChatKit in: load its accessibility bundle as well. */
- (void)_showTextMessageComposition:(id)sender {
    [super _showTextMessageComposition:sender];
    BOOL didLoad = YES;
    [UIAccessibilityLoader _loadAXBundleForBundle:[NSBundle bundleWithIdentifier:@"com.apple.chatkit"] didLoad:&didLoad];
}

/* With the 4-item album toolbar, a third item of style 0 is the slideshow play button. */
- (id)_defaultToolbarItems {
    id items = [super _defaultToolbarItems];
    if ([items count] == 4 && [[[items objectAtIndex:2] safeValueForKey:@"style"] intValue] == 0) {
        [[items objectAtIndex:2] accessibilitySetIdentification:@"playButton"];
    }
    return items;
}

- (void)_showRemakerProgressView:(BOOL)show {
    [super _showRemakerProgressView:show];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_filterWasToggled:(id)sender {
    [super _filterWasToggled:sender];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)albumView:(id)albumView selectedPhotosDidChange:(id)photos {
    [super albumView:albumView selectedPhotosDidChange:photos];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_showActions:(id)sender {
    [super _showActions:sender];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_hideActions {
    [super _hideActions];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end
