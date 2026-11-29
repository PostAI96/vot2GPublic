#include "UIAInternal.h"

/* Exported data. In the 3GS framework these live in __DATA and stay zero until
 * _UIAccessibilityStart() copies the AXRuntime trait masks and assigns the notification and
 * action numbers (see UIAccessibilityServer.m); the private set is exported from here, the public
 * set (UIAccessibilityTraitButton etc.) is UIKit's own. */

UIAccessibilityTraits UIAccessibilityTraitHeader = 0;
UIAccessibilityTraits UIAccessibilityTraitWebContent = 0;
UIAccessibilityTraits UIAccessibilityTraitTextEntry = 0;
UIAccessibilityTraits UIAccessibilityTraitPickerElement = 0;
UIAccessibilityTraits UIAccessibilityTraitIncremental = 0;
UIAccessibilityTraits UIAccessibilityTraitHasTextCursor = 0;
UIAccessibilityTraits UIAccessibilityTraitLaunchIcon = 0;
UIAccessibilityTraits UIAccessibilityTraitStatusBarElement = 0;
UIAccessibilityTraits UIAccessibilityTraitSecureTextField = 0;
UIAccessibilityTraits UIAccessibilityTraitUsesAutoCorrection = 0;
UIAccessibilityTraits UIAccessibilityTraitUsesAutoCapitalization = 0;
UIAccessibilityTraits UIAccessibilityTraitPageControl = 0;
UIAccessibilityTraits UIAccessibilityTraitHighlighted = 0;
UIAccessibilityTraits UIAccessibilityTraitOn = 0;
UIAccessibilityTraits UIAccessibilityTraitOff = 0;
UIAccessibilityTraits UIAccessibilityTraitSelectionDismissesItem = 0;
UIAccessibilityTraits UIAccessibilityTraitVisited = 0;
UIAccessibilityTraits UIAccessibilityTraitScrollable = 0;
UIAccessibilityTraits UIAccessibilityTraitSpacer = 0;
UIAccessibilityTraits UIAccessibilityTraitTableIndex = 0;
UIAccessibilityTraits UIAccessibilityTraitMap = 0;
UIAccessibilityTraits UIAccessibilityTraitTextOperationsAvailable = 0;
UIAccessibilityTraits UIAccessibilityTraitDraggable = 0;
UIAccessibilityTraits UIAccessibilityTraitGesturePracticeRegion = 0;
UIAccessibilityTraits UIAccessibilityTraitPopupButton = 0;

UIAccessibilityNotifications UIAccessibilityGSEventReceivedNotification = 0;
UIAccessibilityNotifications UIAccessibilityScreenLockedNotification = 0;
UIAccessibilityNotifications UIAccessibilityValueChangedNotification = 0;
UIAccessibilityNotifications UIAccessibilityAlertNotification = 0;
UIAccessibilityNotifications UIAccessibilityWebPageLoadedNotification = 0;
UIAccessibilityNotifications UIAccessibilityAnnouncementNotification = 0;
UIAccessibilityNotifications UIAccessibilityElementScrolledByPageNotification = 0;
UIAccessibilityNotifications UIAccessibilityAutoCorrectionMadeNotification = 0;
UIAccessibilityNotifications UIAccessibilityKeyboardKeySelectedNotification = 0;
UIAccessibilityNotifications UIAccessibilityAutoCorrectionDisplayedNotification = 0;
UIAccessibilityNotifications UIAccessibilityKeyboardChangedNotification = 0;
UIAccessibilityNotifications UIAccessibilitySpringBoardReturnNotification = 0;
UIAccessibilityNotifications UIAccessibilityElementMovedNotification = 0;

int UIAccessibilityScrollToVisibleAction = 0;
int UIAccessibilityIncrementAction = 0;
int UIAccessibilityDecrementAction = 0;
int UIAccessibilityScrollDownPageAction = 0;
int UIAccessibilityScrollUpPageAction = 0;
int UIAccessibilityScrollLeftPageAction = 0;
int UIAccessibilityScrollRightPageAction = 0;
int UIAccessibilityActivateAction = 0;
int UIAccessibilityStartStopToggleAction = 0;

uint32_t kUIAccessibilityGSEventFlagEventFallThru = 0;
CFStringRef kUIAccessibilityBundleExtension = CFSTR("axbundle");

/* Exported (as on the 3GS), not static. */
CFStringRef _kUIAccessibilityBundlesFolder = CFSTR("/System/Library/AccessibilityBundles");

CFStringRef _UIAccessibilityBundlesFolder(void) {
    return _kUIAccessibilityBundlesFolder;
}
