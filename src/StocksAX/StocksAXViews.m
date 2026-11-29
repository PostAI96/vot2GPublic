#include "STKAXInternal.h"

/* Tier B completion (second worker): the 16 safe categories of Stocks.axbundle (3GS __text
 * 0x1298-0x2cb0) and its exported _textForStockValue, in the 3GS __text order. Method order inside each
 * category follows the 3GS method lists; numeric constants and format strings were taken from the thumb
 * disassembly (frame offsets, the 0.3 s / 7 point HUD thresholds, the 1200 s quote age, the graph's
 * ten samples). */

STKAX_SAFE_CATEGORY_INTERFACE(StocksUIButtonAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StocksListTableViewCellAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(ChartIntervalButtonAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StocksStatusViewAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StocksStatusLabelAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StockGraphViewAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StockInfoViewAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StockNewsViewAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(ChartTitleLabelAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StockChartViewAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StockDetailScrollViewAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StocksBacksideTableViewCellAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StocksBacksideViewAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StocksControllerAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(StockAccessibility)
STKAX_SAFE_CATEGORY_INTERFACE(ChartHUDViewAccessibility)

@implementation StocksUIButtonAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"UIButton");
}

@end

@implementation StocksUIButtonAccessibility_super
@end

@implementation StocksListTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StocksListTableViewCell");
}

@end

@implementation StocksListTableViewCellAccessibility_super
@end

@implementation ChartIntervalButtonAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"ChartIntervalButton");
}

@end

@implementation ChartIntervalButtonAccessibility_super
@end

@implementation StocksStatusViewAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StocksStatusView");
}

@end

@implementation StocksStatusViewAccessibility_super
@end

@implementation StocksStatusLabelAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StocksStatusLabel");
}

@end

@implementation StocksStatusLabelAccessibility_super
@end

@implementation StockGraphViewAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StockGraphView");
}

@end

@implementation StockGraphViewAccessibility_super
@end

@implementation StockInfoViewAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StockInfoView");
}

@end

@implementation StockInfoViewAccessibility_super
@end

@implementation StockNewsViewAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StockNewsView");
}

@end

@implementation StockNewsViewAccessibility_super
@end

@implementation ChartTitleLabelAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"ChartTitleLabel");
}

@end

@implementation ChartTitleLabelAccessibility_super
@end

@implementation StockChartViewAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StockChartView");
}

@end

@implementation StockChartViewAccessibility_super
@end

@implementation StockDetailScrollViewAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StockDetailScrollView");
}

@end

@implementation StockDetailScrollViewAccessibility_super
@end

@implementation StocksBacksideTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StocksBacksideTableViewCell");
}

@end

@implementation StocksBacksideTableViewCellAccessibility_super
@end

@implementation StocksBacksideViewAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StocksBacksideView");
}

@end

@implementation StocksBacksideViewAccessibility_super
@end

@implementation StocksControllerAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"StocksController");
}

@end

@implementation StocksControllerAccessibility_super
@end

@implementation StockAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"Stock");
}

@end

@implementation StockAccessibility_super
@end

@implementation ChartHUDViewAccessibility

+ (void)_initializeSafeCategory {
    STKAX_INSTALL_ON(@"ChartHUDView");
}

@end

@implementation ChartHUDViewAccessibility_super
@end

#pragma mark - Buttons, list cells

@implementation StocksUIButtonAccessibility (StocksAccessibilityUIButton)

- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    NSString *key;
    if ([identification isEqualToString:@"InfoButton"]) {
        key = @"info.button.text";
    } else if ([identification isEqualToString:@"YahooButton"] || [identification isEqualToString:@"LogoButton"]) {
        key = @"yahoo.button.text";
    } else {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(key);
}

/* The "i" button's frame grows 10 points on every side. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    if ([[self accessibilityIdentification] isEqualToString:@"InfoButton"]) {
        frame = CGRectInset(frame, -10.0f, -10.0f);
    }
    return frame;
}

/* The Yahoo / logo buttons are links. */
- (UIAccessibilityTraits)accessibilityTraits {
    id identification = [self accessibilityIdentification];
    if ([identification isEqualToString:@"YahooButton"] || [identification isEqualToString:@"LogoButton"]) {
        return UIAccessibilityTraitLink;
    }
    return [super accessibilityTraits];
}

@end

@implementation StocksListTableViewCellAccessibility (AXPrivate)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* The row's stock speaks for it (StockAccessibility below). */
- (NSString *)accessibilityLabel {
    return [[[self safeValueForKey:@"contents"] safeValueForKey:@"stock"] accessibilityLabel];
}

@end

@implementation ChartIntervalButtonAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* Tags 0-6: one day ... two years; otherwise (or with no string) the button's title. */
- (NSString *)accessibilityLabel {
    NSString *key;
    switch ([[self safeValueForKey:@"tag"] intValue]) {
        case 0: key = @"one.day.button"; break;
        case 1: key = @"one.week.button"; break;
        case 2: key = @"one.month.button"; break;
        case 3: key = @"three.months.button"; break;
        case 4: key = @"six.months.button"; break;
        case 5: key = @"one.year.button"; break;
        case 6: key = @"two.years.button"; break;
        default: key = nil; break;
    }
    if (key != nil) {
        NSString *label = accessibilityLocalizedString(key);
        if (label != nil) {
            return label;
        }
    }
    return [self safeValueForKey:@"title"];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitButton;
}

/* 6 points narrower, moved 3 points right. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    frame.size.width = frame.size.width - 6.0f;
    frame.origin.x = frame.origin.x + 3.0f;
    return frame;
}

@end

#pragma mark - Status bar (bottom of the list)

@implementation StocksStatusViewAccessibility (SafeCategory)

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityChildren] objectAtIndex:index];
}

/* The status label, the previous / next detail-view buttons, the "view stock" and info buttons; built
 * once and cached as an object ivar keyed by the view. */
- (id)_accessibilityChildren {
    id children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSArray allocWithZone:NULL] initWithObjects:[self safeValueForKey:@"_statusLabel"],
                                                                  [self _accessibilityButtonForDetailView:NO],
                                                                  [self _accessibilityButtonForDetailView:YES],
                                                                  [self safeValueForKey:@"_viewStockButton"],
                                                                  [self safeValueForKey:@"_infoButton"], nil];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
    }
    return children;
}

/* A button element over the page dots' left (previous, x + 70) or right (next, half the width + 10)
 * half: width half the view's minus 80, height a third of it, 5 points below the first third. The
 * element is returned retained (+1, as on the 3GS) and the array above keeps another reference. */
- (id)_accessibilityButtonForDetailView:(BOOL)next {
    UIAccessibilityElement *element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
    [element setAccessibilityTraits:UIAccessibilityTraitButton];
    CGRect frame = [self accessibilityFrame];
    CGFloat third = frame.size.height / 3.0f;
    CGFloat half = frame.size.width * 0.5f;
    if (next) {
        [element setAccessibilityLabel:accessibilityLocalizedString(@"nextDetailViewButton")];
        frame.origin.x = half + 10.0f;
    } else {
        [element setAccessibilityLabel:accessibilityLocalizedString(@"previousDetailViewButton")];
        frame.origin.x = frame.origin.x + 70.0f;
    }
    frame.size.width = half - 80.0f;
    frame.size.height = third;
    frame.origin.y = frame.origin.y + (third + 5.0f);
    [element setAccessibilityFrame:frame];
    return element;
}

/* Always 5, the size of the children array. */
- (NSInteger)accessibilityElementCount {
    return 5;
}

@end

@implementation StocksStatusLabelAccessibility (SafeCategory)

/* WebKit's "Updated" once the quote is older than 20 minutes (nil when there is none), otherwise
 * "Quotes delayed by 20 minutes" or "Market closed". */
- (NSString *)accessibilityLabel {
    id stock = [AXStocksGlueSharedStocksController() safeValueForKey:@"selectedStock"];
    double updated = [[stock safeValueForKey:@"timeQuoteLastUpdated"] doubleValue];
    const char *key;
    if (CFAbsoluteTimeGetCurrent() - updated > 1200.0) {
        if (updated == 0.0) {
            return nil;
        }
        key = "Updated";
    } else if ([[stock safeValueForKey:@"marketIsOpen"] boolValue]) {
        key = "Quotes delayed by 20 minutes";
    } else {
        key = "Market closed";
    }
    return WebLocalizedString(NULL, key);
}

/* Hit when the touch (the event's window location) is inside the label. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(id)event {
    (void)point;
    CGPoint location = {0.0f, 0.0f};
    GSEventRef gsEvent = (GSEventRef)[event _gsEvent];
    if (gsEvent != NULL) {
        location = GSEventGetLocationInWindow(gsEvent);
    }
    if (!CGRectContainsPoint([self accessibilityFrame], location)) {
        return nil;
    }
    return self;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

#pragma mark - Graph

@implementation StockGraphViewAccessibility (SafeCategory)

/* nil past the end (the 3GS compares count < index, so index == count still raises). */
- (id)accessibilityElementAtIndex:(NSInteger)index {
    id children = [self _accessibilityChildren];
    if ([children count] < (NSUInteger)index) {
        return nil;
    }
    return [children objectAtIndex:index];
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityChildren] indexOfObject:element];
}

/* Ten elements, one per tenth of the graph (a vertical strip in portrait, a horizontal band in
 * landscape), each reading the sample at that point: "<time or date>, <value>". */
- (id)_accessibilityChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        id chartData = [self safeValueForKey:@"_chartData"];
        const char *value = (const char *)[chartData stockValues];
        NSInteger count = [[chartData safeValueForKey:@"stockValueCount"] integerValue];
        id openDate = [chartData safeValueForKey:@"marketOpenDate"];
        CGRect frame = [self accessibilityFrame];
        int interval = [[[self safeValueForKey:@"superview"] safeValueForKey:@"_selectedInterval"] intValue];
        int gmtOffset = (int)[[openDate safeValueForKey:@"timeZone"] secondsFromGMT];
        int step = ((int)count - 1) / 9 * 24;
        for (int i = 0; i != 10; i++) {
            UIAccessibilityElement *element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [element setAccessibilityLabel:_textForStockValue(value, interval, gmtOffset)];
            CGRect strip = frame;
            int orientation = [UIApp orientation];
            if (orientation == 90) {
                strip.size.height = frame.size.height / 10.0f;
                strip.origin.y = frame.origin.y + strip.size.height * (float)i;
            } else if (orientation == -90) {
                strip.size.height = frame.size.height / 10.0f;
                strip.origin.y = (frame.size.height + frame.origin.y) - strip.size.height - strip.size.height * (float)i;
            } else {
                strip.size.width = frame.size.width / 10.0f;
                strip.origin.x = frame.origin.x + strip.size.width * (float)i;
            }
            [element setAccessibilityFrame:strip];
            [children addObject:element];
            [element release];
            value += step;
        }
    }
    return children;
}

/* Ten while the graph is visible (alpha != 0), else none. */
- (NSInteger)accessibilityElementCount {
    return ([[self safeValueForKey:@"alpha"] floatValue] == 0.0f) ? 0 : 10;
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(nil, self);
    [super dealloc];
}

- (void)clearData {
    [super clearData];
    UIAccessibilitySetObjectIvarForKey(nil, self);
}

/* Inset 20 points from the start and 40 shorter along the graph's long axis. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    int orientation = [UIApp orientation];
    if (orientation == -90 || [UIApp orientation] == 90) {
        frame.origin.y = frame.origin.y + 20.0f;
        frame.size.height = frame.size.height - 40.0f;
    } else {
        frame.origin.x = frame.origin.x + 20.0f;
        frame.size.width = frame.size.width - 40.0f;
    }
    return frame;
}

@end

/* Exported (symbol __textForStockValue), as on the 3GS. */
NSString *_textForStockValue(const void *value, int interval, int secondsFromGMT) {
    const double *sample = (const double *)value;
    id date = [NSDate dateWithTimeIntervalSince1970:sample[0] - (double)secondsFromGMT];
    NSDateFormatter *formatter = [[NSDateFormatter allocWithZone:NULL] init];
    [formatter setDateFormat:(interval == 0) ? @"h:mm a" : @"MMMM d, YY"];
    NSString *text = [formatter stringFromDate:date];
    [formatter release];
    return [NSString stringWithFormat:@"%@, %.02f", text, sample[1]];
}

#pragma mark - Info and news pages

@implementation StockInfoViewAccessibility (SafeCategory)

/* "Open: <v>.\nHigh: <v>.\n..." from the info grid, or the loading label's text while loading. The
 * key array is never released (3GS). */
- (id)accessibilityValue {
    id loading = [self safeValueForKey:@"_loadingLabel"];
    if (![loading isHidden]) {
        return [[loading safeValueForKey:@"_label"] accessibilityLabel];
    }
    id grid = [self safeValueForKey:@"_gridView"];
    NSArray *keys = [[NSArray allocWithZone:NULL] initWithObjects:@"Open:", @"High:", @"Low:", @"Vol:", @"P/E:", @"Mkt Cap:",
                                                                  @"52w High:", @"52w Low:", @"Avg Vol:", @"Yield:", nil];
    id values = [grid safeValueForKey:@"_valueArray"];
    NSMutableString *text = [NSMutableString string];
    int keyCount = (int)[keys count];
    int valueCount = (int)[values count];
    for (int i = 0; i < keyCount; i++) {
        id value = (i < valueCount) ? [values objectAtIndex:i] : @"";
        [text appendFormat:@"%@ %@.\n", accessibilityLocalizedString([keys objectAtIndex:i]), value];
    }
    return text;
}

- (void)layoutSubviews {
    id loading = [self safeValueForKey:@"_loadingLabel"];
    BOOL wasHidden = [loading isHidden];
    [super layoutSubviews];
    if (wasHidden != [loading isHidden]) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

/* "Stock info: <company>". */
- (NSString *)accessibilityLabel {
    id company = [[AXStocksGlueSharedStocksController() safeValueForKey:@"selectedStock"] safeValueForKey:@"companyName"];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"stock.info.title"), company];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    frame.size.width = frame.size.width - 40.0f;
    frame.origin.x = frame.origin.x + 20.0f;
    return frame;
}

@end

@implementation StockNewsViewAccessibility (SafeCategory)

- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    frame.size.width = frame.size.width - 40.0f;
    frame.origin.x = frame.origin.x + 20.0f;
    return frame;
}

@end

#pragma mark - Chart

@implementation ChartTitleLabelAccessibility (SafeCategory)

/* "<company>. <list name>. <price>. +<change> (<percent>)". */
- (NSString *)accessibilityLabel {
    id stock = [self safeValueForKey:@"_stock"];
    int sign = [[stock safeValueForKey:@"changeIsNegative"] boolValue] ? '-' : '+';
    NSString *change = [NSString stringWithFormat:@"%c%@ (%@)", sign, [stock formattedChangePercent:NO],
                                                  [stock formattedChangePercent:YES]];
    id company = [stock safeValueForKey:@"companyName"];
    if (company == nil) {
        company = @"";
    }
    NSArray *parts = [NSArray arrayWithObjects:company, [stock safeValueForKey:@"listName"],
                                               [stock safeValueForKey:@"formattedPrice"], change, nil];
    return [parts componentsJoinedByString:@". "];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation StockChartViewAccessibility (SafeCategory)

/* Rotation rebuilds both graphs' elements. */
- (void)didRotateToInterfaceOrientation:(int)orientation {
    [super didRotateToInterfaceOrientation:orientation];
    UIAccessibilitySetObjectIvarForKey(nil, [self safeValueForKey:@"_graphViewStandard"]);
    UIAccessibilitySetObjectIvarForKey(nil, [self safeValueForKey:@"_graphViewDetailed"]);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_setShowingLoadingStatus:(BOOL)showing {
    [super _setShowingLoadingStatus:showing];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

/* A no-op default, so the detail scroller's message never raises. */
@interface NSObject (StockDetailViewAccessibilityFailsafe)
- (void)switchPagesLeft:(BOOL)left;
@end

@implementation NSObject (StockDetailViewAccessibilityFailsafe)

- (void)switchPagesLeft:(BOOL)left {
    (void)left;
}

@end

@implementation StockDetailScrollViewAccessibility (SafeCategory)

/* Three-finger swipes flip the detail pages (graph / info / news). */
- (void)accessibilityScrollRightPage {
    id detail = [self superview];
    if ([detail isKindOfClass:NSClassFromString(@"StockDetailView")]) {
        [detail switchPagesLeft:NO];
    }
}

- (void)accessibilityScrollLeftPage {
    id detail = [self superview];
    if ([detail isKindOfClass:NSClassFromString(@"StockDetailView")]) {
        [detail switchPagesLeft:YES];
    }
}

@end

#pragma mark - Back side (stock list editing), controller, stock

@implementation StocksBacksideTableViewCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [[[self safeValueForKey:@"_contents"] safeValueForKey:@"_stock"] safeValueForKey:@"companyName"];
}

@end

@implementation StocksBacksideViewAccessibility (SafeCategory)

- (void)_hideStockPickerAnimationDidStop:(id)animation {
    [super _hideStockPickerAnimationDidStop:animation];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)_showStockPickerAnimationDidStop:(id)animation {
    [super _showStockPickerAnimationDidStop:animation];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

@implementation StocksControllerAccessibility (SafeCategory)

- (void)animationDidStop:(id)animation finished:(BOOL)finished {
    [super animationDidStop:animation finished:finished];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

@implementation StockAccessibility (SafeCategory)

/* "<company>, <price>, up|down <change>, change of <percent>[, market cap: <cap>]", the numbers
 * carrying the number token. */
- (NSString *)accessibilityLabel {
    id company = [self safeValueForKey:@"companyName"];
    id price = [[self class] formattedStringForString:[self safeValueForKey:@"price"] fractionDigits:2 percentStyle:NO];
    id change = [[self class] formattedStringForString:[self safeValueForKey:@"change"] fractionDigits:2 percentStyle:NO];
    id percent = [self formattedChangePercent:YES];
    id marketCap = [self safeValueForKey:@"marketcap"];
    BOOL negative = [[self safeValueForKey:@"changeIsNegative"] boolValue];
    if (negative) {
        percent = [@"-" stringByAppendingString:percent];
    }
    if (company == nil) {
        return nil;
    }
    NSString *text;
    if ([marketCap length] != 0 && [marketCap rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].length != 0) {
        NSString *format = accessibilityLocalizedString(negative ? @"ticker.cell.format.down" : @"ticker.cell.format.up");
        text = [NSString stringWithFormat:format, company, price, change, percent, marketCap];
    } else {
        NSString *format = accessibilityLocalizedString(negative ? @"ticker.cell.format.down.nomarketcap"
                                                                 : @"ticker.cell.format.up.nomarketcap");
        text = [NSString stringWithFormat:format, company, price, change, percent];
    }
    AXAttributedString *label = [AXAttributedString axAttributedStringWithString:text];
    NSRange range;
    if (price != nil && (range = [text rangeOfString:price]).location != NSNotFound) {
        [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenNumber withRange:range];
    }
    if (marketCap != nil && (range = [text rangeOfString:marketCap]).location != NSNotFound) {
        [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenNumber withRange:range];
    }
    if (change != nil && (range = [text rangeOfString:change]).location != NSNotFound) {
        [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenNumber withRange:range];
    }
    if (percent != nil && (range = [text rangeOfString:percent]).location != NSNotFound) {
        [label setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenNumber withRange:range];
    }
    return label;
}

@end

#pragma mark - Chart HUD (touching the graph)

static CGPoint _LastTouchLocation;
static CFAbsoluteTime _LastTouchTime;

@implementation ChartHUDViewAccessibility (SafeCategory)

/* Dragging over the graph announces "<value>, <date>" from the HUD's labels, at most every 0.3 s and
 * only after the finger moved more than 7 points. */
- (void)touchesMoved:(id)touches withEvent:(id)event {
    [super touchesMoved:touches withEvent:event];
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    CGPoint location = [[[[event allTouches] allObjects] objectAtIndex:0] locationInView:self];
    if (!(now - _LastTouchTime > 0.3)) {
        return;
    }
    if (_LastTouchTime != 0.0) {
        CGFloat dx = _LastTouchLocation.x - location.x;
        CGFloat dy = _LastTouchLocation.y - location.y;
        if (__builtin_sqrtf(dy * dy + dx * dx) <= 7.0f) {
            return;
        }
    }
    id label = [[self safeValueForKey:@"_labelTag"] safeValueForKey:@"_label"];
    id centered = [self safeValueForKey:@"_centeredLabel"];
    if ([label isKindOfClass:[UILabel class]] && [centered isKindOfClass:[UILabel class]]) {
        id text = [label text];
        id centeredText = [centered text];
        if ([text isKindOfClass:[NSString class]] && [centeredText isKindOfClass:[NSString class]]) {
            UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                                            [text stringByAppendingFormat:@", %@", centeredText]);
        }
    }
    _LastTouchTime = now;
    _LastTouchLocation = location;
}

@end
