#include "NOTESAXInternal.h"

/* The armv6 rewrite of MobileNotes.axbundle, loaded by UIAccessibilityLoader into MobileNotes.app.
 * This file holds the bundle's localized-string helper (3GS __text 0x11bc), the glue, the principal
 * class AXMobileNotesGlue (0x121c-0x1314), and the app-level category on UIApplication (0x14d4);
 * MobileNotesAXViews.m holds the rest.
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * app.name ("Notes" in English) instead of UIKit.axbundle's generic bundle-id fallback. */

@interface UIResponder : NSObject
@end

@interface UIApplication : UIResponder
@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MobileNotes.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXMobileNotesGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the app. */
static void _NOTESAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        NOTESAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles: AddressBookUI's and MessageUI's .axbundles as
 * well (the array stops at the first framework that is not loaded). */
@interface AXMobileNotesGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXMobileNotesGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.messageui"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        NOTESAX_TRACE(@"VOT2G: +[AXMobileNotesGlue accessibilityInitializeBundle] in %@",
                      [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _NOTESAXInstallSafeCategory(@"NoteDateViewAccessibility");
        _NOTESAXInstallSafeCategory(@"NoteCellAccessibility");
        _NOTESAXInstallSafeCategory(@"NotesNavigationButtonAccessibility");
        _NOTESAXInstallSafeCategory(@"MobileNotesUIButtonAccessibility");
        _NOTESAXInstallSafeCategory(@"NotesTableViewAccessibility");
        _NOTESAXInstallSafeCategory(@"ResumableViewControllerAccessibility");
        _NOTESAXInstallSafeCategory(@"NotesDisplayControllerAccessibility");
        _NOTESAXInstallSafeCategory(@"NotesListControllerAccessibility");
        NOTESAX_TRACE(@"VOT2G: MobileNotes.axbundle initialised: failover %p, app label %@", _Failover,
                      accessibilityLocalizedString(@"app.name"));
    }
}

@end

#pragma mark - UIApplication (SafeAccessibility)

/* A plain ObjC category (not a safe category, despite its name): attached to UIApplication when the
 * bundle loads, after UIKit.axbundle installed its UIApplicationAccessibility methods, so it wins
 * (the Notes app's NotesApp class inherits it). */
@implementation UIApplication (SafeAccessibility)

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"app.name");
    NOTESAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (MobileNotes.axbundle) -> %@", label);
    return label;
}

@end
