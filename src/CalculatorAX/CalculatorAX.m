#include "CALCAXInternal.h"

/* The armv6 rewrite of Calculator.axbundle, loaded by UIAccessibilityLoader into Calculator.app. This
 * file holds the app-level safe category on the app's Application class (3GS __text 0x1510-0x1540),
 * the bundle's localized-string helper (0x16bc), the glue, the principal class AXCalculatorGlue
 * (0x171c-0x17bc), and the exported _DidSetDisplay flag; CalculatorAXKeypad.m holds the rest.
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * app.name ("Calculator" in English) instead of UIKit.axbundle's generic bundle-id fallback. */

CALCAX_SAFE_CATEGORY_INTERFACE(ApplicationAccessibility)

/* Exported (nm: D, __DATA,__data, one byte, 0): set by the CalculatorController category when the
 * display value changes, read and cleared by its -_equals. */
__attribute__((section("__DATA,__data"))) BOOL _DidSetDisplay = NO;

#pragma mark - Application (the app's UIApplication subclass)

@implementation ApplicationAccessibility

+ (void)_initializeSafeCategory {
    CALCAX_INSTALL_ON(@"Application");
}

@end

@implementation ApplicationAccessibility_super
@end

/* The 3GS names this category (Accessibility), not (SafeCategory). */
@implementation ApplicationAccessibility (Accessibility)

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"app.name");
    CALCAX_TRACE(@"VOT2G: -[Application accessibilityLabel] (Calculator.axbundle) -> %@", label);
    return label;
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.Calculator.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXCalculatorGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the app. */
static void _CALCAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        CALCAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass, and the failover target of CalcValueView. */
@interface AXCalculatorGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXCalculatorGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        CALCAX_TRACE(@"VOT2G: +[AXCalculatorGlue accessibilityInitializeBundle] in %@",
                     [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"CalcValueView"];
        _CALCAXInstallSafeCategory(@"CalcDisplayViewAccessibility");
        _CALCAXInstallSafeCategory(@"ApplicationAccessibility");
        _CALCAXInstallSafeCategory(@"CalcKeypadViewAccessibility");
        _CALCAXInstallSafeCategory(@"CalculatorControllerAccessibility");
        CALCAX_TRACE(@"VOT2G: Calculator.axbundle initialised: failover %p, app label %@", _Failover,
                     accessibilityLocalizedString(@"app.name"));
    }
}

@end
