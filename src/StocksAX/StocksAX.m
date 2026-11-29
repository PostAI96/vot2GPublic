#include "STKAXInternal.h"

/* The armv6 rewrite of Stocks.axbundle, loaded by UIAccessibilityLoader into Stocks.app. This file
 * holds the app-level category on UIApplication (3GS __text 0x1074), the bundle's localized-string
 * helper (0x1088), the glue, the principal class AXStocksGlue (0x10e8-0x1244) with its
 * StocksController accessor (0x1244) and the exported _AXMaxIconIndex constant.
 *
 * The app-level -accessibilityLabel is what vot speaks when the app comes up: Accessibility.strings
 * application.name ("Stocks" in English) instead of UIKit.axbundle's generic bundle-id fallback. */

@interface UIResponder : NSObject
@end

@interface UIApplication : UIResponder
@end

@interface NSObject (STKAXAppMessages)
+ (id)sharedStocksController;
@end

/* Exported constant (nm: S in __TEXT,__const, value 0x2f), as on the 3GS. */
const int _AXMaxIconIndex = 47;

#pragma mark - UIApplication (UIApplicationAccessibilityStocks)

/* A plain ObjC category (not a safe category): attached to UIApplication when the bundle loads,
 * after UIKit.axbundle installed its UIApplicationAccessibility methods, so it wins. */
@implementation UIApplication (UIApplicationAccessibilityStocks)

- (NSString *)accessibilityLabel {
    NSString *label = accessibilityLocalizedString(@"application.name");
    STKAX_TRACE(@"VOT2G: -[UIApplication accessibilityLabel] (Stocks.axbundle) -> %@", label);
    return label;
}

@end

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.Stocks.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXStocksGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist. The
 * 3GS install list is kept whole and in order, but a category class that is not in this build yet
 * is skipped (and traced) instead of raising inside the app. Once every class is ported the guard
 * no longer fires (the check script reports how many install names exist in the binary). */
static void _STKAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        STKAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass, and the failover target of Stock and StocksController: a selector
 * one of them lacks answers with the glue's zero/nil defaults below instead of raising. */
@interface AXStocksGlue : NSObject
+ (id)sharedStocksController;
- (id)selectedStock;
- (double)timeQuoteLastUpdated;
- (id)formattedChangePercent:(BOOL)percent;
+ (id)formattedStringForString:(id)string fractionDigits:(unsigned int)digits percentStyle:(BOOL)percentStyle;
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXStocksGlue

+ (id)sharedStocksController {
    return nil;
}

- (id)selectedStock {
    return nil;
}

- (double)timeQuoteLastUpdated {
    return 0.0;
}

- (id)formattedChangePercent:(BOOL)percent {
    (void)percent;
    return nil;
}

+ (id)formattedStringForString:(id)string fractionDigits:(unsigned int)digits percentStyle:(BOOL)percentStyle {
    (void)string;
    (void)digits;
    (void)percentStyle;
    return nil;
}

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        STKAX_TRACE(@"VOT2G: +[AXStocksGlue accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[AXStocksGlue allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"Stock"];
        [_Failover handleFailoversForClassNamed:@"StocksController"];
        _STKAXInstallSafeCategory(@"StockInfoViewAccessibility");
        _STKAXInstallSafeCategory(@"StocksStatusLabelAccessibility");
        _STKAXInstallSafeCategory(@"StockAccessibility");
        _STKAXInstallSafeCategory(@"ChartIntervalButtonAccessibility");
        _STKAXInstallSafeCategory(@"StockGraphViewAccessibility");
        _STKAXInstallSafeCategory(@"StocksListTableViewCellAccessibility");
        _STKAXInstallSafeCategory(@"StockNewsViewAccessibility");
        _STKAXInstallSafeCategory(@"ChartTitleLabelAccessibility");
        _STKAXInstallSafeCategory(@"StockChartViewAccessibility");
        _STKAXInstallSafeCategory(@"StockDetailScrollViewAccessibility");
        _STKAXInstallSafeCategory(@"StocksStatusViewAccessibility");
        _STKAXInstallSafeCategory(@"StocksUIButtonAccessibility");
        _STKAXInstallSafeCategory(@"StocksBacksideTableViewCellAccessibility");
        _STKAXInstallSafeCategory(@"StocksBacksideViewAccessibility");
        _STKAXInstallSafeCategory(@"StocksControllerAccessibility");
        _STKAXInstallSafeCategory(@"ChartHUDViewAccessibility");
        STKAX_TRACE(@"VOT2G: Stocks.axbundle initialised: failover %p, app label %@", _Failover,
                    accessibilityLocalizedString(@"application.name"));
    }
}

@end

/* Exported (symbol _AXStocksGlueSharedStocksController): +[StocksController sharedStocksController],
 * looked up once and cached. */
id AXStocksGlueSharedStocksController(void) {
    static id object = nil;
    if (object == nil) {
        object = [NSClassFromString(@"StocksController") sharedStocksController];
    }
    return object;
}
