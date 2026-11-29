#ifndef MOBILEADDRESSBOOKAX_INTERNAL_H
#define MOBILEADDRESSBOOKAX_INTERNAL_H

/* Private header of the armv6 rewrite of the iPhone 3GS 3.1.3
 * /System/Library/AccessibilityBundles/MobileAddressBook.axbundle/MobileAddressBook (analysis/headers_3gs/MobileAddressBook_axbundle.h,
 * analysis/ghidra/axbundles_tierA/MobileAddressBook.c). UIAccessibilityLoader loads it into the Contacts app
 * (MobileAddressBook.app -> MobileAddressBook.axbundle).
 *
 * Like the 3GS bundle (otool -L: UIKit, GraphicsServices, libgcc_s, libSystem) the UIApplication
 * class reference binds two-level to UIKit and everything else (libobjc, Foundation) is an undefined
 * symbol that dyld resolves by flat lookup inside the app. The shared headers are used for
 * declarations only. */

#include "UIAccessibility.h"
#include "vo2g_system.h"

#define APPAX_HIDDEN __attribute__((visibility("hidden")))
#define APPAX_BUNDLE_NAME "MobileAddressBook.axbundle"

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

/* ---- The 2 non-ObjC exports of the 3GS bundle (nm -gU) ---- */

/* D __Failover: the AXMobileAddressBookGlue instance made once by +accessibilityInitializeBundle (it also
 * guards that method against running twice). Initialised data on the 3GS. */
extern id _Failover;

/* T accessibilityLocalizedString: key -> string from this bundle's Accessibility.strings
 * (identifier com.apple.MobileAddressBook.axbundle), or nil when the bundle cannot be found. */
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

#ifdef __cplusplus
}
#endif

@interface NSString (MobileAddressBookAXFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
@end

#endif /* __OBJC__ */

#endif /* MOBILEADDRESSBOOKAX_INTERNAL_H */
