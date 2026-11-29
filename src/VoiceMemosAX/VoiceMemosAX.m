#include "VMAXInternal.h"

/* The armv6 rewrite of VoiceMemos.axbundle, loaded by UIAccessibilityLoader into VoiceMemos.app.
 * This file holds the glue (the principal class AXVoiceMemosGlue, 3GS __text 0x954-0xa44), the
 * NSObject (VOMemosAXPrivate) declarations (0xa44), the app-level safe category on UIApplication
 * (0xa4c-0xbb8) and the bundle's localized-string helper (0x8f4).
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * app.name ("Voice Memos" in English) instead of UIKit.axbundle's generic CFBundleName fallback
 * ("VoiceMemos"). */

@interface UINavigationController : NSObject
- (id)topViewController;
@end

@interface NSObject (VMAXAppMessages)
- (void)accessibilityStartStopToggle;
- (id)cellForRowAtIndexPath:(id)indexPath;
- (void)recordingControlsViewDidStopRecording:(id)controlsView;
- (void)recordingControlsViewDidStartRecording:(id)controlsView;
@end

VMAX_SAFE_CATEGORY_INTERFACE(UIVoiceMemosApplicationAccessibility)

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.VoiceMemos.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXVoiceMemosGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist. The
 * 3GS install list is kept whole and in order, but a category class that is not in this build yet
 * is skipped (and traced) instead of raising inside the app. Once every class is ported the guard
 * no longer fires (the check script reports how many install names exist in the binary). */
static void _VMAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        VMAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles: MediaPlayer's .axbundle as well (an empty
 * array when MediaPlayer is not loaded: -bundleWithIdentifier: then returns nil, the terminator). */
@interface AXVoiceMemosGlue : NSObject
+ (void)accessibilityInitializeBundle;
+ (NSArray *)accessibilityBundles;
@end

@implementation AXVoiceMemosGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.MediaPlayer"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        VMAX_TRACE(@"VOT2G: +[AXVoiceMemosGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[AXVoiceMemosGlue allocWithZone:NULL] init];
        _VMAXInstallSafeCategory(@"UIVoiceMemosButtonAccessibility");
        _VMAXInstallSafeCategory(@"RCControlsViewAccessibility");
        _VMAXInstallSafeCategory(@"VoiceMemosUIImageViewAccessibility");
        _VMAXInstallSafeCategory(@"UIVoiceMemosApplicationAccessibility");
        _VMAXInstallSafeCategory(@"RCSavedRecordingTableViewCellAccessibility");
        _VMAXInstallSafeCategory(@"RCRecordingDetailViewControllerAccessibility");
        _VMAXInstallSafeCategory(@"RCSavedRecordingsViewControllerAccessibility");
        _VMAXInstallSafeCategory(@"RCTrimControllerAccessibility");
        _VMAXInstallSafeCategory(@"RCTrimControlAccessibility");
        VMAX_TRACE(@"VOT2G: VoiceMemos.axbundle initialised: failover %p, app label %@", _Failover,
                   accessibilityLocalizedString(@"app.name"));
    }
}

@end

#pragma mark - NSObject (VOMemosAXPrivate)

/* Empty methods on NSObject (3GS 0xa44-0xa4c): they only declare the recorder view controller's
 * actions the start/stop toggle sends; the app's own implementations override them. */
@implementation NSObject (VOMemosAXPrivate)

- (void)recordingControlsViewDidStopRecording:(id)controlsView {
    (void)controlsView;
}

- (void)recordingControlsViewDidStartRecording:(id)controlsView {
    (void)controlsView;
}

@end

#pragma mark - UIApplication (UIVoiceMemosApplicationAccessibility)

@implementation UIVoiceMemosApplicationAccessibility

+ (void)_initializeSafeCategory {
    VMAX_INSTALL_ON(@"UIApplication");
}

@end

@implementation UIVoiceMemosApplicationAccessibility_super
@end

@implementation UIVoiceMemosApplicationAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"app.name");
    VMAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (VoiceMemos.axbundle) -> %@", label);
    return label;
}

/* The two-finger double tap (3GS 0xa7c). Not recording, with the saved-recordings list up (the
 * recorder's modal view controller is a navigation controller whose top view controller is an
 * RCSavedRecordingsViewController): play or pause the selected recording (-_pause when its cell's
 * playbackState is 1, else -_play, sent through KVC). Otherwise start or stop recording through the
 * recorder's controls view (recordingState 1 -> ...DidStopRecording:, else ...DidStartRecording:). */
- (void)accessibilityStartStopToggle {
    id recorder = [[self safeValueForKey:@"delegate"] safeValueForKey:@"_recorderViewController"];
    BOOL recording = [[recorder safeValueForKey:@"recording"] boolValue];
    id modal = [recorder safeValueForKey:@"modalViewController"];
    if (!recording && [modal isKindOfClass:[UINavigationController class]]) {
        id top = [modal topViewController];
        if ([top isKindOfClass:NSClassFromString(@"RCSavedRecordingsViewController")]) {
            id tableView = [top safeValueForKey:@"_tableView"];
            id cell = [tableView cellForRowAtIndexPath:[top safeValueForKey:@"_selectedIndexPath"]];
            int state = [[cell safeValueForKey:@"playbackState"] intValue];
            VMAX_TRACE(@"VOT2G: Voice Memos start/stop toggle: saved recording playbackState %d", state);
            [top safeValueForKey:(state == 1 ? @"_pause" : @"_play")];
            return;
        }
    }
    id controlsView = [recorder safeValueForKey:@"_controlsView"];
    int recordingState = [[controlsView safeValueForKey:@"recordingState"] intValue];
    VMAX_TRACE(@"VOT2G: Voice Memos start/stop toggle: recordingState %d", recordingState);
    if (recordingState == 1) {
        [recorder recordingControlsViewDidStopRecording:controlsView];
    } else {
        [recorder recordingControlsViewDidStartRecording:controlsView];
    }
}

@end
