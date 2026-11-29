#include "AXRuntime.h"
#include "vo2g_system.h"

/* 36 Accessibility trait bitmasks (verified byte-exact against 3GS 3.1.3 AXRuntime) */
const uint64_t kAXButtonTrait = 0x1ULL;
const uint64_t kAXLinkTrait = 0x2ULL;
const uint64_t kAXImageTrait = 0x4ULL;
const uint64_t kAXSelectedTrait = 0x8ULL;
const uint64_t kAXPlaysSoundTrait = 0x10ULL;
const uint64_t kAXKeyboardKeyTrait = 0x20ULL;
const uint64_t kAXStaticTextTrait = 0x40ULL;
const uint64_t kAXSummaryElementTrait = 0x80ULL;
const uint64_t kAXNotEnabledTrait = 0x100ULL;
const uint64_t kAXUpdatesFrequentlyTrait = 0x200ULL;
const uint64_t kAXSearchFieldTrait = 0x400ULL;
const uint64_t kAXHeaderTrait = 0x10000ULL;
const uint64_t kAXWebContentTrait = 0x20000ULL;
const uint64_t kAXTextEntryTrait = 0x40000ULL;
const uint64_t kAXPickerElementTrait = 0x80000ULL;
const uint64_t kAXIncrementalTrait = 0x100000ULL;
const uint64_t kAXHasTextCursorTrait = 0x200000ULL;
const uint64_t kAXLaunchIconTrait = 0x400000ULL;
const uint64_t kAXStatusBarElementTrait = 0x800000ULL;
const uint64_t kAXSecureTextFieldTrait = 0x1000000ULL;
const uint64_t kAXUsesAutoCorrectionTrait = 0x2000000ULL;
const uint64_t kAXUsesAutoCapitalizationTrait = 0x4000000ULL;
const uint64_t kAXPageControlTrait = 0x8000000ULL;
const uint64_t kAXHighlightedTrait = 0x10000000ULL;
const uint64_t kAXOnTrait = 0x20000000ULL;
const uint64_t kAXOffTrait = 0x40000000ULL;
const uint64_t kAXSelectionDismissesItemTrait = 0x80000000ULL;
const uint64_t kAXVisitedTrait = 0x100000000ULL;
const uint64_t kAXScrollableTrait = 0x200000000ULL;
const uint64_t kAXSpacerTrait = 0x400000000ULL;
const uint64_t kAXTableIndexTrait = 0x800000000ULL;
const uint64_t kAXMapTrait = 0x1000000000ULL;
const uint64_t kAXTextOperationsAvailableTrait = 0x2000000000ULL;
const uint64_t kAXDraggableTrait = 0x4000000000ULL;
const uint64_t kAXGesturePracticeRegionTrait = 0x8000000000ULL;
const uint64_t kAXPopupButtonTrait = 0x10000000000ULL;

/* 22 CFString constants */
CFStringRef kAXPreferenceDomain = CFSTR("com.apple.Accessibility");
CFStringRef kAXPreferenceEnabledStatus = CFSTR("AccessibilityEnabled");

CFStringRef kAXValueChangeTypeDelete = CFSTR("AXValueChangeTypeDelete");
CFStringRef kAXValueChangeTypeInsert = CFSTR("AXValueChangeTypeInsert");
CFStringRef kAXValueChangeTypeAutofill = CFSTR("AXValueChangeTypeAutofill");

CFStringRef kAXAnnouncementTypeReorderSound = CFSTR("AXAnnouncementTypeReorderSound");
CFStringRef kAXAnnouncementTypeScrollSound = CFSTR("AXAnnouncementTypeScrollSound");
CFStringRef kAXAnnouncementTypeStopSpeech = CFSTR("AXAnnouncementTypeStopSpeech");

CFStringRef kAXTextOperationActionCopy = CFSTR("AXTextOperationActionCopy");
CFStringRef kAXTextOperationActionPaste = CFSTR("AXTextOperationActionPaste");
CFStringRef kAXTextOperationActionCut = CFSTR("AXTextOperationActionCut");
CFStringRef kAXTextOperationActionSelectAll = CFSTR("AXTextOperationActionSelectAll");
CFStringRef kAXTextOperationActionSelect = CFSTR("AXTextOperationActionSelect");

CFStringRef UIAccessibilityTokenNumber = CFSTR("UIAccessibilityTokenNumber");
CFStringRef UIAccessibilityTokenPhoneNumber = CFSTR("UIAccessibilityTokenPhoneNumber");
CFStringRef UIAccessibilityTokenLanguage = CFSTR("UIAccessibilityTokenLanguage");
CFStringRef UIAccessibilityTokenDate = CFSTR("UIAccessibilityTokenDate");
CFStringRef UIAccessibilityTokenDurationTimeHHMM = CFSTR("UIAccessibilityTokenDurationTimeHHMM");
CFStringRef UIAccessibilityTokenDurationTimeMMSS = CFSTR("UIAccessibilityTokenDurationTimeMMSS");
CFStringRef UIAccessibilityTokenClockTime = CFSTR("UIAccessibilityTokenClockTime");
CFStringRef UIAccessibilityTokenAngularMeasurement = CFSTR("UIAccessibilityTokenAngularMeasurement");
CFStringRef UIAccessibilityTokenPhoneContext = CFSTR("UIAccessibilityTokenPhoneContext");

/* Other exported globals */
uint64_t kAXApplicationUID = 1ULL;
int gAXPortLock = 0;
pid_t sSystemWideServerPID = 0;
AXBroadcastRelayerCallback gSystemWideServerBroadcastRelayerCallback = NULL;
void *gSystemWideServerBroadcastRelayerCallbackInfo = NULL;
pthread_key_t gSerializeBufferKey = 0;
