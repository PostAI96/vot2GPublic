#include "UIKAXInternal.h"

/* UIAccessibilityBundle is UIKit.axbundle's principal class. UIKit 3.1.3
 * (-[UIApplication(UIKitApplicationAccessibility) _updateApplicationAccessibility]) sends
 * +_accessibilityStartServer / +_accessibilityStopServer to
 * [[NSBundle bundleWithPath:@"/System/Library/AccessibilityBundles/UIKit.axbundle"] principalClass]
 * whenever application accessibility is switched on or off. Starting installs every safe category of
 * this bundle, then UIAccessibilityLoader's implementation loads the app's own .axbundles, starts the
 * in-process AX server (_UIAccessibilityStart), sends -_accessibilityInitialize to UIApp (defined by
 * UIApplicationAccessibility below) and installs NSBundleAccessibility. */

@interface UIAccessibilityBundle : UIAccessibilityLoader
+ (void)_accessibilityStartServer;
- (id)titelForState:(int)state;
- (id)_currentAccessoryView:(BOOL)flag;
@end

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.UIKit.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist.
 * Milestone 5 built only the core of the bundle, so the 3GS install list is kept whole and in order
 * but each name is installed only when its class exists in the process: a missing category is
 * skipped (and traced) instead of raising. Since Milestone 6 all 96 classes are in the build
 * (scripts/m5/check_uikit_ax.sh checks it), so this guard no longer fires; it stays as protection
 * inside SpringBoard and every app. */
static void _UIKAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        UIKAXTrace(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

@implementation UIAccessibilityBundle

/* Failover targets for selectors UITableViewCell and UIButton lack (the 3GS spelling of
 * titelForState: is kept: it is the selector some 3.1.3 code sends). */
- (id)_currentAccessoryView:(BOOL)flag {
    (void)flag;
    return nil;
}

- (id)titelForState:(int)state {
    (void)state;
    return nil;
}

+ (void)_accessibilityStartServer {
    UIKAXTrace(@"VOT2G: +[UIAccessibilityBundle _accessibilityStartServer] in %@",
               [[NSBundle mainBundle] bundleIdentifier]);
    [UIAccessibilitySafeCategory self];
    if (_Failover == nil) {
        _Failover = [[self allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"UITableViewCell"];
        [_Failover handleFailoversForClassNamed:@"UIButton"];
        [_Failover handleFailoversForClassNamed:@"UIScrollView"];
    }
    _UIKAXInstallSafeCategory(@"UITableCellDisclosureViewAccessibility");
    _UIKAXInstallSafeCategory(@"UITableCellAccessibility");
    _UIKAXInstallSafeCategory(@"UITableViewCellAccessibility");
    _UIKAXInstallSafeCategory(@"_UISwitchSliderAccessibility");
    _UIKAXInstallSafeCategory(@"UIRemoveControlMinusButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UIRemoveControlTextButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UIPreferencesTextTableCellAccessibility");
    _UIKAXInstallSafeCategory(@"UIPickerViewAccessibility");
    _UIKAXInstallSafeCategory(@"UINavBarPromptAccessibility");
    _UIKAXInstallSafeCategory(@"UINavigationItemViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIModalViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardLayoutRomanAccessibility");
    _UIKAXInstallSafeCategory(@"UIDateTableCellAccessibility");
    _UIKAXInstallSafeCategory(@"UITabBarButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UISegmentAccessibility");
    _UIKAXInstallSafeCategory(@"UISegmentedControlAccessibility");
    _UIKAXInstallSafeCategory(@"UIFieldEditorAccessibility");
    _UIKAXInstallSafeCategory(@"UISearchFieldAccessibility");
    _UIKAXInstallSafeCategory(@"UIScrollerAccessibility");
    _UIKAXInstallSafeCategory(@"UIScrollViewAccessibility");
    _UIKAXInstallSafeCategory(@"UITableViewAccessibility");
    _UIKAXInstallSafeCategory(@"UINavigationBarAccessibility");
    _UIKAXInstallSafeCategory(@"UITableAccessibility");
    _UIKAXInstallSafeCategory(@"UIPreferencesTableAccessibility");
    _UIKAXInstallSafeCategory(@"UIPreferencesTableCellAccessibility");
    _UIKAXInstallSafeCategory(@"UICompletionTableAccessibility");
    _UIKAXInstallSafeCategory(@"UISimpleTableCellAccessibility");
    _UIKAXInstallSafeCategory(@"WebViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIWebDocumentViewAccessibility");
    _UIKAXInstallSafeCategory(@"UITextFieldAccessibility");
    _UIKAXInstallSafeCategory(@"UITableViewCellEditControlAccessibility");
    _UIKAXInstallSafeCategory(@"UITableViewCellDeleteConfirmationControlAccessibility");
    _UIKAXInstallSafeCategory(@"UITabBarAccessibility");
    _UIKAXInstallSafeCategory(@"_UILabeledPushButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UIToolbarTextButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UITabBarItemAccessibility");
    _UIKAXInstallSafeCategory(@"UIBarButtonItemAccessibility");
    _UIKAXInstallSafeCategory(@"UITransitionViewAccessibility");
    _UIKAXInstallSafeCategory(@"UITextViewAccessibility");
    _UIKAXInstallSafeCategory(@"UITextEffectsWindowAccessibility");
    _UIKAXInstallSafeCategory(@"UIAlertViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardLayoutStarAccessibility");
    _UIKAXInstallSafeCategory(@"UIImageViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIPageControlAccessibility");
    _UIKAXInstallSafeCategory(@"UICalloutBarAccessibility");
    _UIKAXInstallSafeCategory(@"UIImagePickerControllerAccessibility");
    _UIKAXInstallSafeCategory(@"UITextContentViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIProgressViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardImplAccessibility");
    _UIKAXInstallSafeCategory(@"UIControlAccessibility");
    _UIKAXInstallSafeCategory(@"UISliderAccessibility");
    _UIKAXInstallSafeCategory(@"UIKitPushButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UIKitButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UIToolbarButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UINavigationButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UIDatePickerAccessibility");
    _UIKAXInstallSafeCategory(@"UISwitchAccessibility");
    _UIKAXInstallSafeCategory(@"UIRemoveControlAccessibility");
    _UIKAXInstallSafeCategory(@"UINavigationItemButtonViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIKitAccessibilityObjectWrapper");
    _UIKAXInstallSafeCategory(@"UIActionSheetAccessibility");
    _UIKAXInstallSafeCategory(@"UIPasscodeFieldAccessibility");
    _UIKAXInstallSafeCategory(@"UIAutocorrectInlinePromptAccessibility");
    _UIKAXInstallSafeCategory(@"InlineCandidateCellAccessibility");
    _UIKAXInstallSafeCategory(@"UITabBarCustomizeViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIInlineCandidateTextViewAccessibility");
    _UIKAXInstallSafeCategory(@"KBCandidateCellAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardCandidateInlineAccessibility");
    _UIKAXInstallSafeCategory(@"UIImageAccessibility");
    _UIKAXInstallSafeCategory(@"UISearchBarAccessibility");
    _UIKAXInstallSafeCategory(@"UIPushButtonAccessibility");
    _UIKAXInstallSafeCategory(@"WAKScrollViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIPickerTableCellAccessibility");
    _UIKAXInstallSafeCategory(@"UITableViewIndexAccessibility");
    _UIKAXInstallSafeCategory(@"UIDateLabelAccessibility");
    _UIKAXInstallSafeCategory(@"UIToolbarAccessibility");
    _UIKAXInstallSafeCategory(@"UIWindowAccessibility");
    _UIKAXInstallSafeCategory(@"UIApplicationAccessibility");
    _UIKAXInstallSafeCategory(@"UITableViewControllerAccessibility");
    _UIKAXInstallSafeCategory(@"UINavigationControllerAccessibility");
    _UIKAXInstallSafeCategory(@"UIViewControllerAccessibility");
    _UIKAXInstallSafeCategory(@"UICoverFlowLayerAccessibility");
    _UIKAXInstallSafeCategory(@"UIMovieScrubberAccessibility");
    _UIKAXInstallSafeCategory(@"UIImageNibPlaceholderAccessibility");
    _UIKAXInstallSafeCategory(@"UICalloutBarButtonAccessibility");
    _UIKAXInstallSafeCategory(@"UITabBarControllerAccessibility");
    _UIKAXInstallSafeCategory(@"UIAlertSheetTextFieldAccessibility");
    _UIKAXInstallSafeCategory(@"UITableViewCellReorderControlAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardEmojiImagesAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardEmojiAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardLayoutEmojiAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardEmojiViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardEmojiScrollViewAccessibility");
    _UIKAXInstallSafeCategory(@"UIKeyboardEmojiCategoriesControlAccessibility");
    _UIKAXInstallSafeCategory(@"EmojiScrollViewAccessibility");
    _UIKAXInstallSafeCategory(@"WebPDFViewAccessibility");
    [super _accessibilityStartServer];
    UIKAXTrace(@"VOT2G: AX server started in %@ (system-wide server %d)", [[NSBundle mainBundle] bundleIdentifier],
               (int)[UIApp _accessibilityIsSystemWideServer]);
}

@end
