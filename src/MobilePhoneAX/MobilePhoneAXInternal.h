#ifndef MOBILEPHONEAX_INTERNAL_H
#define MOBILEPHONEAX_INTERNAL_H

/* Private header of the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/MobilePhone.axbundle/MobilePhone (analysis/headers_3gs/MobilePhone_axbundle.h,
 * analysis/ghidra/axbundles_tierA/MobilePhone.c). UIAccessibilityLoader loads it into the Phone app
 * (MobilePhone.app -> MobilePhone.axbundle).
 *
 * Like the 3GS bundle (otool -L: libgcc_s and libSystem only) everything else (libobjc, Foundation,
 * UIKit, UIAccessibility) is an undefined symbol that dyld resolves by flat lookup inside the app.
 * The shared headers are used for declarations only; nothing here links against them. */

#include "UIAccessibility.h"
#include "vo2g_system.h"

#define APPAX_HIDDEN __attribute__((visibility("hidden")))
#define APPAX_BUNDLE_NAME "MobilePhone.axbundle"

#ifdef __cplusplus
extern "C" {
#endif

/* POSIX calls used by the VOT2G debug trace (libSystem, two-level). */
#define APPAX_O_WRONLY 0x0001
#define APPAX_O_APPEND 0x0008
#define APPAX_O_CREAT 0x0200
extern int open(const char *path, int flags, ...);
extern long write(int fd, const void *buf, size_t nbyte); /* ssize_t */
extern int fchmod(int fd, mode_t mode);
extern const char *getprogname(void);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif

/* ---- The 8 non-ObjC exports of the 3GS bundle (nm -gU) ---- */

/* D __Failover: the AXMobilePhoneGlue instance made once by +accessibilityInitializeBundle (it also
 * guards that method against running twice). Initialised data on the 3GS. */
extern id _Failover;

/* S kRecentCall* / kTimeStringForDisplay / kTimeUnits / kTimeValue: the dictionary keys of the
 * call-summary strings (CallSummaryHeaderViewAccessibility). */
extern NSString *const kRecentCallDate;
extern NSString *const kRecentCallDuration;
extern NSString *const kRecentCallType;
extern NSString *const kTimeStringForDisplay;
extern NSString *const kTimeUnits;
extern NSString *const kTimeValue;

/* T accessibilityLocalizedString: key -> string from this bundle's Accessibility.strings
 * (identifier com.apple.MobilePhone.axbundle), or nil when the bundle cannot be found. */
extern NSString *accessibilityLocalizedString(NSString *key);

/* ---- VOT2G debug trace (not in the 3GS bundle; exports nothing) ----
 * While /var/tmp/vot2g-m5-debug exists (checked on every call, as UIKit.axbundle does), AppAXTrace
 * appends one line to /var/tmp/vot2g-m5-debug.log:
 *   <CFAbsoluteTime> <process name>[<pid>] VOT2G: <message>
 * opened O_APPEND (created 0666, so mobile apps and root daemons share it) and written with one
 * write(). Every format string passed in MUST begin with "VOT2G: " so the check script can tell
 * these CFStrings from the 3GS ones. */
#define APPAX_DEBUG_FLAG_PATH "/var/tmp/vot2g-m5-debug"
#define APPAX_DEBUG_LOG_PATH "/var/tmp/vot2g-m5-debug.log"
APPAX_HIDDEN extern BOOL AppAXDebugEnabled(void);
APPAX_HIDDEN extern void AppAXTrace(NSString *format, ...);
/* Builds the message only while the flag exists, so a trace point costs one access() otherwise. */
#define APPAX_TRACE(...) do { if (AppAXDebugEnabled()) AppAXTrace(__VA_ARGS__); } while (0)
/* VOT2G: the app label's first answer in a process is traced once (one access() per process, made
 * on that first call), so the log shows what vot was told without a line per query. */
APPAX_HIDDEN extern NSString *AppAXTraceFirstAppLabel(NSString *label);

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist. The
 * 3GS install list of +accessibilityInitializeBundle is kept whole and in order, but each name is
 * installed only when its class exists in the process: a category not (yet) in this build is
 * skipped (and traced) instead of raising inside the app, as UIKit.axbundle did in Milestone 5. */
APPAX_HIDDEN extern void AppAXInstallSafeCategory(NSString *categoryName);

/* Body of every +[<Target>Accessibility _initializeSafeCategory]: the 3GS sends
 * [self installCategoryOnClassNamed:@"<Target>"]; VOT2G adds a trace line (installed / target class
 * missing in this process) while the debug flag exists. */
APPAX_HIDDEN extern void AppAXInstallCategoryOnClassNamed(Class category, NSString *targetClassName);

#ifdef __cplusplus
}
#endif

@interface NSString (MobilePhoneAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
@end


/* ---- Safe-category scaffolding ----
 * APPAX_DECLARE_SAFE_CATEGORY(FooAccessibility) declares the class pair; after it, write
 *   APPAX_DEFINE_SAFE_CATEGORY(FooAccessibility, @"Foo")
 *   @implementation FooAccessibility (SafeCategory) ... @end
 * which reproduces the 3GS metadata exactly: FooAccessibility (+_initializeSafeCategory only),
 * FooAccessibility_super (no methods; defined second, as in the 3GS __objc_classlist) and the category
 * holding the real methods. The check script reads
 * the target class names from the APPAX_DEFINE_SAFE_CATEGORY lines. */
#define APPAX_DECLARE_SAFE_CATEGORY(Name)                     \
    @interface Name##_super : UIAccessibilitySafeCategory    \
    @end                                                      \
    @interface Name : Name##_super                            \
    + (void)_initializeSafeCategory;                          \
    @end

#define APPAX_DEFINE_SAFE_CATEGORY(Name, TargetLiteral)       \
    @implementation Name                                      \
    + (void)_initializeSafeCategory {                         \
        AppAXInstallCategoryOnClassNamed(self, TargetLiteral); \
    }                                                         \
    @end                                                      \
    @implementation Name##_super                              \
    @end


/* ---- Celestial (flat lookup, as on the 3GS) ---- */
extern NSString *AVController_ClientNameAttribute;

/* ---- Selectors the categories send to the Phone app's classes, UIKit, AXRuntime and Foundation
 * (checked against the 2G MobilePhone process by scripts/m6/check_mobilephone_ax.sh) ---- */
@interface NSObject (MobilePhoneAXMessages)
- (NSInteger)integerValue;
- (double)doubleValue;
- (void)phonePad:(id)pad appendString:(NSString *)string;
- (void)phonePadDeleteLastDigit:(id)pad;
- (void)setText:(NSString *)text;
- (void)animateToPreCallView:(id)view duration:(float)duration delay:(float)delay;
- (void)setTimeInterval:(double)interval;
- (BOOL)isAXAttributedString;
- (id)attributesAtIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (id)allKeys;
- (id)lastObject;
- (NSString *)stringByAppendingFormat:(NSString *)format, ...;
- (NSRange)rangeOfCharacterFromSet:(id)set;
- (void)setAttribute:(id)value forKey:(NSString *)key withRange:(NSRange)range;
- (BOOL)_accessibilityIgnoresMouseEvents;
- (id)initWithWidth:(float)width dueToRoaming:(BOOL)roaming;
- (NSUInteger)indexOfObject:(id)object;
- (id)_accessibilityChildren;
- (id)_formatTimeInterval:(int)interval;
- (float)_secondHeaderYPoint;
- (id)_accessibilityStringForCallDictionary:(id)dictionary;
- (id)_accessibilityStringForCalls:(id)keys withDateDictionary:(id)dictionary;
- (void)_keypadDualBottomBarFadedOut;
- (void)_keypadFieldFadedOut;
- (void)_dualDismissButtonClicked:(id)sender;
- (void)_revealKeypadWithDuration:(float)duration label:(id)label;
- (void)viewWillBeDisplayed;
- (void)showTable;
- (void)_controlsFinishedAnimatingUp;
- (void)_showCustomGreetingControls:(BOOL)show animating:(BOOL)animating;
- (void)voicemailControlsView:(id)view buttonClicked:(int)button;
- (id)controlsView;
- (BOOL)play:(id *)error;
- (id)attributeForKey:(NSString *)key;
@end

@interface NSNumber (MobilePhoneAX)
+ (id)numberWithInteger:(NSInteger)value;
@end

@interface NSCharacterSet (MobilePhoneAX)
+ (id)decimalDigitCharacterSet;
@end

@interface UIAccessibilityElement (MobilePhoneAX)
- (void)setAccessibilityLabel:(id)label;
- (void)setAccessibilityFrame:(CGRect)frame;
@end

@interface UIDateLabel : UIView
@end

#endif /* __OBJC__ */

#endif /* MOBILEPHONEAX_INTERNAL_H */
