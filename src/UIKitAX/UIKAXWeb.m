#include "UIKAXInternal.h"

/* Milestone 6, web and PDF family of UIKit.axbundle: safe categories on UIKit's UIWebDocumentView
 * (UIWebDocumentViewAccessibility), WebKit's WebView (WebViewAccessibility), WebCore's WAKScrollView
 * (WAKScrollViewAccessibility) and WebKit's WebPDFView (WebPDFViewAccessibility), and the element
 * class UIAccessibilityPDFElement (one element per PDF page, labelled with the page's text).
 * Reconstructed from the 3GS decompile (0xf654..0x10578, 0x19dec..0x1aa12) and checked against the
 * disassembly (every CFString, float constant, struct return and branch condition).
 *
 * How a web page reaches vot: UIWebDocumentView is a one-element container whose only child is the
 * root of WebCore's own accessibility tree (WebHTMLView -accessibilityRootElement, an
 * AccessibilityObjectWrapper; UIKitAccessibilityObjectWrapper in UIKAXElements.m adds to it). Hit
 * tests go into WebCore's tree, through attachments (frames), and fall back to UIView hit testing.
 * WebView and WAKScrollView point their accessibilityContainer back out to UIKit so a WebCore
 * element can find its UIKit ancestors. A PDF document view (WebPDFView) is a container of one
 * UIAccessibilityPDFElement per page, the page's text extracted with CoreGraphics' private
 * CGPDFTextString calls (spaces and line breaks inserted by geometry, as -_accessibilityPages
 * does on the 3GS).
 *
 * WebKit is not linked (the 3GS bundle links WebCore only, 13 libraries): WebKit classes are reached
 * by message and by NSClassFromString(@"WebView"), as on the 3GS. Method order follows the 3GS
 * method lists. */

#ifdef __cplusplus
extern "C" {
#endif

/* CoreGraphics (public and private PDF text calls; all exported by the 2G CoreGraphics, sdk/tbd). */
typedef struct {
    CGFloat a, b, c, d, tx, ty;
} UIKAXAffineTransform; /* CGAffineTransform */
typedef struct CGPDFDocument *CGPDFDocumentRef;
typedef struct CGPDFPage *CGPDFPageRef;
typedef struct CGPDFTextString *CGPDFTextStringRef;
extern size_t CGPDFDocumentGetNumberOfPages(CGPDFDocumentRef document);
extern CGPDFPageRef CGPDFDocumentGetPage(CGPDFDocumentRef document, size_t pageNumber);
extern CGRect CGPDFPageGetBoxRect(CGPDFPageRef page, int box); /* box 0 = kCGPDFMediaBox */
extern int CGPDFPageGetRotationAngle(CGPDFPageRef page);
extern CGPDFTextStringRef CGPDFPageCopyTextString(CGPDFPageRef page);
extern size_t CGPDFTextStringGetLength(CGPDFTextStringRef text);
extern UniChar CGPDFTextStringGetCharacterAtIndex(CGPDFTextStringRef text, size_t index);
/* The range out-parameter is where the returned value stays valid (3GS: r3 = &gBoundsRange /
 * &gXFormRange at 0x1a36a / 0x1a3a6; Ghidra dropped it for the bounding box call). */
extern CGRect CGPDFTextStringGetBBoxForIndex(CGPDFTextStringRef text, size_t index, NSRange *range);
extern UIKAXAffineTransform CGPDFTextStringGetTransformForIndex(CGPDFTextStringRef text, size_t index, NSRange *range);
extern CGPoint CGPDFTextStringGetPositionForIndex(CGPDFTextStringRef text, size_t index, CGFloat *advance);
extern void CGPDFTextStringRelease(CGPDFTextStringRef text);
extern bool CGAffineTransformIsIdentity(UIKAXAffineTransform t);
extern CGRect CGRectApplyAffineTransform(CGRect rect, UIKAXAffineTransform t);

/* libicucore.A */
extern int32_t uscript_getScript(int32_t codepoint, int *err);

/* libSystem */
extern void *calloc(size_t count, size_t size);
extern void *realloc(void *ptr, size_t size);

/* WebCore */
extern void WebThreadLock(void);

#ifdef __cplusplus
}
#endif

@interface NSObject (UIKAXWebSelectors)
/* UIKit 3.1.3 (2G dump): UIApplication, UIWebDocumentView, UIWindow, UIView (Internal) */
- (int)orientation;
- (void)_zoomToEvent:(GSEventRef)event scale:(float)scale animate:(BOOL)animate constrainScrollPoint:(BOOL)constrain;
- (void)_setScrollerOffset:(CGPoint)offset;
- (CGPoint)convertDeviceToWindow:(CGPoint)point;
- (void)webView:(id)webView didFinishLoadForFrame:(id)frame;
- (BOOL)keyboardInputShouldDelete:(id)input;
- (BOOL)keyboardInput:(id)input shouldInsertText:(id)text isMarkedText:(BOOL)marked;
/* WebKit (2G dump): WebView, WebFrame, WebFrameView, WebPDFView */
- (id)mainFrame;
- (id)frameView;
- (id)documentView;
- (id)parentFrame;
- (CGPDFDocumentRef)doc;
/* WebCore's accessibility (WebHTMLView, AccessibilityObjectWrapper) */
- (id)accessibilityRootElement;
/* This bundle's UIScroller / UIScrollView categories (UIKAXScrollAndWindows.m) and this file */
- (void)accessibilityScrollLeftPage;
- (void)accessibilityScrollRightPage;
- (void)accessibilityScrollDownPage;
- (void)accessibilityScrollUpPage;
- (id)_accessibilityScrollStatus;
- (id)_accessibilityRootObject;
- (id)_accessibilityDocumentView;
- (void)_accessibilityZoomAtPoint:(CGPoint)point zoomIn:(BOOL)zoomIn;
- (NSArray *)_accessibilityPages;
- (BOOL)hasSpaces:(CGPDFTextStringRef)text;
/* Foundation */
+ (id)stringWithCharacters:(const UniChar *)characters length:(NSUInteger)length;
- (id)initWithObjects:(id)firstObject, ...;
- (BOOL)isMemberOfClass:(Class)aClass;
@end

/* ---- UIAccessibilityPDFElement: one page of a PDF ---- */

@interface UIAccessibilityPDFElement : UIAccessibilityElement {
    int _page;
    int _pageCount;
}
@property (nonatomic) int pageCount;
@property (nonatomic) int page;
- (CGRect)frame;
@end

@implementation UIAccessibilityPDFElement

@synthesize pageCount = _pageCount;
@synthesize page = _page;

/* The page's rectangle in the scroller (frame), converted to the window and then to the screen. */
- (CGRect)accessibilityFrame {
    CGRect frame = [self frame];
    id scroller = [[[self accessibilityContainer] accessibilityContainer] safeValueForKey:@"_scroller"];
    id window = [scroller window];
    CGRect rect = [scroller convertRect:frame toView:window];
    return [window convertRect:rect toWindow:nil];
}

/* Pages are stacked down the scroller's content: x = the scroller's bounds origin, width = the
 * content width, height = content height / pageCount, y = page * that height. CGRectZero without
 * a scroller (container chain: WebPDFView -> UIWebDocumentView -> _scroller). */
- (CGRect)frame {
    id scroller = [[[self accessibilityContainer] accessibilityContainer] safeValueForKey:@"_scroller"];
    if (scroller == nil) {
        return CGRectZero;
    }
    CGRect bounds = [scroller bounds];
    CGSize content = [scroller _accessibilityContentSize];
    float pageHeight = content.height / (float)[self pageCount];
    CGRect frame;
    frame.origin.x = bounds.origin.x;
    frame.origin.y = (float)[self page] * pageHeight;
    frame.size.width = content.width;
    frame.size.height = pageHeight;
    return frame;
}

@end

/* ---- UIWebDocumentView: the web page (Safari, Mail, UIWebView) ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIWebDocumentViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIWebDocumentViewAccessibility, @"UIWebDocumentView")

@implementation UIWebDocumentViewAccessibility (SafeCategory)

/* In MobileSafari the frame moves 20 points: right in landscape (orientation 90 or -90), down
 * otherwise (3GS 0xfbb8..0xfbd4: cmp 90 / cmp 180 / cmn -90). */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    if ([[UIApp _accessibilityBundleIdentifier] isEqualToString:@"com.apple.mobilesafari"]) {
        int orientation = [UIApp orientation];
        if (orientation == 90 || (orientation != 180 && orientation == -90)) {
            frame.origin.x += 20.0f;
        } else {
            frame.origin.y += 20.0f;
        }
    }
    return frame;
}

- (BOOL)_accessibilityIsScrollAncestor {
    return YES;
}

/* Page scrolls go to the document's UIScroller (UIScrollerAccessibility posts the page summary). */
- (void)accessibilityScrollLeftPage {
    [[self safeValueForKey:@"_scroller"] accessibilityScrollLeftPage];
}

- (void)accessibilityScrollRightPage {
    [[self safeValueForKey:@"_scroller"] accessibilityScrollRightPage];
}

- (void)accessibilityScrollDownPage {
    [[self safeValueForKey:@"_scroller"] accessibilityScrollDownPage];
}

- (void)accessibilityScrollUpPage {
    [[self safeValueForKey:@"_scroller"] accessibilityScrollUpPage];
}

- (id)_accessibilityScrollStatus {
    return [[self safeValueForKey:@"_scroller"] _accessibilityScrollStatus];
}

/* Scroll so `frame` (device coordinates) is inside the scroller's frame minus the bars: the visible
 * area is the scroller's accessibilityFrame shrunk by orientation (3GS 0x103a8..0x10470:
 * 90: width -70, x +30; 180: height -45, y +5; -90: width -70, x +40; else: height -45, y +40), and
 * the point scrolled to is the frame's corner on the leading side (90: maxX,minY; 180: maxX,maxY;
 * -90: minX,maxY; else minX,minY), converted device -> window -> scroller. The view argument is
 * not used. */
- (void)_accessibilityScrollToFrame:(CGRect)frame forView:(id)view {
    (void)view;
    id scroller = [self safeValueForKey:@"_scroller"];
    CGRect visible = [scroller accessibilityFrame];
    int orientation = [UIApp orientation];
    CGPoint point;
    if (orientation == 90) {
        visible.size.width -= 70.0f;
        visible.origin.x += 30.0f;
        point.x = CGRectGetMaxX(frame);
        point.y = CGRectGetMinY(frame);
    } else if (orientation == 180) {
        visible.size.height -= 45.0f;
        visible.origin.y += 5.0f;
        point.x = CGRectGetMaxX(frame);
        point.y = CGRectGetMaxY(frame);
    } else if (orientation == -90) {
        visible.size.width -= 70.0f;
        visible.origin.x += 40.0f;
        point.x = CGRectGetMinX(frame);
        point.y = CGRectGetMaxY(frame);
    } else {
        visible.size.height -= 45.0f;
        visible.origin.y += 40.0f;
        point.x = CGRectGetMinX(frame);
        point.y = CGRectGetMinY(frame);
    }
    if (CGRectGetMinX(frame) < CGRectGetMinX(visible) || CGRectGetMinY(frame) < CGRectGetMinY(visible) ||
        CGRectGetMaxX(frame) > CGRectGetMaxX(visible) || CGRectGetMaxY(frame) > CGRectGetMaxY(visible)) {
        id window = [scroller window];
        CGPoint offset = [window convertDeviceToWindow:point];
        offset = [window convertPoint:offset toView:scroller];
        [self _setScrollerOffset:offset];
    }
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    (void)element;
    return 0;
}

/* One child, WebCore's root element, whatever the index. */
- (id)accessibilityElementAtIndex:(NSInteger)index {
    (void)index;
    return [self _accessibilityRootObject];
}

- (NSInteger)accessibilityElementCount {
    return ([self _accessibilityRootObject] != nil) ? 1 : 0;
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* Page loaded: after the original, in MobileSafari and Preferences only, and only for the main
 * frame (no parent frame), post UIAccessibilityWebPageLoadedNotification with no argument. */
- (void)webView:(id)webView didFinishLoadForFrame:(id)frame {
    static NSArray *appsOKToPost = nil;
    [super webView:webView didFinishLoadForFrame:frame];
    NSString *bundleIdentifier = [UIApp _accessibilityBundleIdentifier];
    if (appsOKToPost == nil) {
        appsOKToPost = [[NSArray allocWithZone:NULL] initWithObjects:@"com.apple.mobilesafari", @"com.apple.Preferences", nil];
    }
    if ([appsOKToPost containsObject:bundleIdentifier] && [frame parentFrame] == nil) {
        UIAccessibilityPostNotification(UIAccessibilityWebPageLoadedNotification, NULL);
    }
}

/* Into WebCore's tree at the point (document view coordinates), descending through attachments
 * (an AccessibilityObjectWrapper whose isAttachment is YES: a frame's own document view); when
 * that finds nothing that is an element, UIView hit testing of the document view itself. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    static Class AXObjectWrapperClass = Nil;
    if (AXObjectWrapperClass == Nil) {
        AXObjectWrapperClass = NSClassFromString(@"AccessibilityObjectWrapper");
    }
    id documentView = [self _accessibilityDocumentView];
    CGPoint local = [documentView convertPoint:point fromView:nil];
    id element = [documentView accessibilityHitTest:local];
    while (element != nil && [element isKindOfClass:AXObjectWrapperClass]) {
        if (![[element safeValueForKey:@"isAttachment"] boolValue]) {
            break;
        }
        documentView = [[[element safeValueForKey:@"attachmentView"] safeValueForKey:@"contentView"]
            safeValueForKey:@"documentView"];
        local = [documentView convertPoint:point fromView:nil];
        element = [documentView accessibilityHitTest:local];
    }
    if (![element isAccessibilityElement] || element == nil) {
        element = [self __accessibilityHitTest:point withEvent:event];
    }
    return element;
}

/* Every accessible subview of the web document view (form assistant bars and the like) comes
 * before the page content. */
- (NSArray *)_accessibilitySupplementaryHeaderViews {
    NSMutableArray *views = [[NSMutableArray allocWithZone:NULL] init];
    AXAddAccessibilityElementsFromSubviews(self, views);
    return [views autorelease];
}

/* The focused WebCore element when it has a text cursor; otherwise the form assistant's current
 * peripheral (the form picker / keyboard accessory), or nil. The 3GS sends -safeValueForKey: to
 * the UIFormAssistant class object (KVC then reaches +sharedFormAssistant); kept. */
- (id)_accessibilityResponderElement {
    id element = [[self _accessibilityRootObject] safeValueForKey:@"accessibilityFocusedUIElement"];
    if (([element accessibilityTraits] & UIAccessibilityTraitHasTextCursor) == 0) {
        id assistant = [(id)NSClassFromString(@"UIFormAssistant") safeValueForKey:@"sharedFormAssistant"];
        element = nil;
        if (assistant != nil) {
            element = [assistant safeValueForKey:@"_currentPeripheral"];
        }
    }
    return element;
}

- (id)_accessibilityRootObject {
    return [[self _accessibilityDocumentView] accessibilityRootElement];
}

/* Typed-character echo in web text fields and text areas, as UITextField / UITextView do
 * (UIKAXText.m): after the original, when UIKit accepted the deletion or insertion, post
 * UIAccessibilityValueChangedNotification (1005) with a NULL argument. */
- (BOOL)keyboardInputShouldDelete:(id)input {
    BOOL accepted = [super keyboardInputShouldDelete:input];
    if (accepted) {
        UIAccessibilityPostNotification(UIAccessibilityValueChangedNotification, NULL);
    }
    return accepted;
}

- (BOOL)keyboardInput:(id)input shouldInsertText:(id)text isMarkedText:(BOOL)marked {
    BOOL accepted = [super keyboardInput:input shouldInsertText:text isMarkedText:marked];
    if (accepted) {
        UIAccessibilityPostNotification(UIAccessibilityValueChangedNotification, NULL);
    }
    return accepted;
}

/* WebKit's document view of the main frame (WebHTMLView, or WebPDFView for a PDF), under the web
 * thread lock: _webView.mainFrame.frameView.documentView. */
- (id)_accessibilityDocumentView {
    WebThreadLock();
    return [[[[self safeValueForKey:@"_webView"] mainFrame] frameView] documentView];
}

- (void)accessibilityZoomOutAtPoint:(CGPoint)point {
    [self _accessibilityZoomAtPoint:point zoomIn:NO];
}

- (void)accessibilityZoomInAtPoint:(CGPoint)point {
    [self _accessibilityZoomAtPoint:point zoomIn:YES];
}

/* Zoom by 0.1 (in double, as the 3GS) around the point, not below minimumScale, through a
 * synthesised finger event (hand event type 6); then announce "zoom.level" with
 * (int)((scale - minimumScale) * 10). The 3GS triggers -redrawScaledDocument through
 * -safeValueForKey:; kept. */
- (void)_accessibilityZoomAtPoint:(CGPoint)point zoomIn:(BOOL)zoomIn {
    WebThreadLock();
    float scale = [[self safeValueForKey:@"_zoomScale"] floatValue];
    float minimumScale = [[self safeValueForKey:@"minimumScale"] floatValue];
    if (zoomIn) {
        scale = (float)((double)scale + 0.1);
    } else {
        scale = (float)((double)scale - 0.1);
    }
    if (minimumScale > scale) {
        scale = minimumScale;
    }
    void *record = accessibilityCreateRawFingerEvent(6, point, 0, NULL);
    GSEventRef event = GSEventCreateWithEventRecord(record);
    free(record);
    [self _zoomToEvent:event scale:scale animate:NO constrainScrollPoint:YES];
    [self safeValueForKey:@"redrawScaledDocument"];
    CFRelease((CFTypeRef)event);
    UIAccessibilityPostNotification(
        UIAccessibilityAnnouncementNotification,
        [NSString stringWithFormat:accessibilityLocalizedString(@"zoom.level"), (int)((scale - minimumScale) * 10.0f)]);
}

@end

/* ---- WebView (WebKit): its container is the UIKit view that owns it ---- */

UIKAX_DECLARE_SAFE_CATEGORY(WebViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(WebViewAccessibility, @"WebView")

@implementation WebViewAccessibility (SafeCategory)

- (id)accessibilityContainer {
    return [self safeValueForKey:@"_UIKitDelegate"];
}

@end

/* ---- WAKScrollView (WebCore): a frame's scroll view, a one-child container of its document ---- */

UIKAX_DECLARE_SAFE_CATEGORY(WAKScrollViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(WAKScrollViewAccessibility, @"WAKScrollView")

@implementation WAKScrollViewAccessibility (SafeCategory)

/* The enclosing WebHTMLView's root element (two superviews up); NSLogs when that is not a
 * WebHTMLView, and asks it anyway. */
- (id)accessibilityContainer {
    id view = [[self safeValueForKey:@"superview"] safeValueForKey:@"superview"];
    if (![view isKindOfClass:NSClassFromString(@"WebHTMLView")]) {
        NSLog(@"******** AX: ScrollView cannot find its WebHTMLView");
    }
    return [view safeValueForKey:@"accessibilityRootElement"];
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    (void)element;
    return 0;
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    (void)index;
    return [[[self safeValueForKey:@"contentView"] safeValueForKey:@"documentView"] accessibilityRootElement];
}

- (NSInteger)accessibilityElementCount {
    return 1;
}

- (BOOL)accessibilityIsIgnored {
    return NO;
}

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

/* ---- WebPDFView (WebKit): a PDF document, one element per page ---- */

/* State of the last CGPDFTextString lookups (3GS: non-external __bss _gXFormRange 0x3095c, _gXForm
 * 0x30964, _gBoundsRange 0x3097c, _gBounds 0x30984, _gXFormIsIdentity 0x30994): the bounding box
 * and transform are fetched again only outside the range the previous call said they hold for. */
static NSRange gXFormRange;
static UIKAXAffineTransform gXForm;
static NSRange gBoundsRange;
static CGRect gBounds;
static bool gXFormIsIdentity;

/* Append a synthesised character (a space or a line break) with index `index` (-1 for breaks, -2
 * for spaces between words) after the last one, its rectangle half as wide (or high) as the last
 * one and placed just after it along the text direction of a page rotated by `rotation` degrees,
 * made integral (3GS 0x1a098). */
static void _insertChar(UniChar ch, UniChar **chars, int **indices, CGRect **rects, int *count, int rotation, int index) {
    **chars = ch;
    *chars += 1;
    **indices = index;
    *indices += 1;
    CGRect *slot = *rects;
    CGRect last = slot[-1];
    if (rotation == 0) {
        last.origin.x += last.size.width;
        last.size.width = last.size.height * 0.5f;
    } else if (rotation == 90) {
        last.origin.y += last.size.height;
        last.size.height = last.size.width * 0.5f;
    } else if (rotation == 180) {
        last.origin.x -= last.size.width;
        last.size.width = last.size.height * 0.5f;
    } else if (rotation == 270) {
        last.origin.y -= last.size.height;
        last.size.height = last.size.width * 0.5f;
    }
    *slot = CGRectIntegral(last);
    *rects += 1;
    *count += 1;
}

/* Hiragana/katakana (U+3040..U+30FF), halfwidth katakana (U+FF65..U+FF9F), or an ICU script of Han
 * (17), Hiragana (20) or Katakana (22): no space is put between two such characters. */
static BOOL _isCJK(UniChar ch) {
    if ((uint16_t)(ch - 0x3040) <= 0xbf || (uint16_t)(ch + 0x9b) <= 0x3a) {
        return YES;
    }
    int err = 0;
    int32_t script = uscript_getScript(ch, &err);
    if (script == 20 || script == 17) {
        return YES;
    }
    return (script == 22) ? YES : NO;
}

UIKAX_DECLARE_SAFE_CATEGORY(WebPDFViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(WebPDFViewAccessibility, @"WebPDFView")

@implementation WebPDFViewAccessibility (SafeCategory)

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* YES when, among the first 512 characters, a space follows a non-space character (the text has
 * word spaces of its own, so gaps between glyphs need a wider threshold before a space is added). */
- (BOOL)hasSpaces:(CGPDFTextStringRef)text {
    size_t length = CGPDFTextStringGetLength(text);
    size_t limit = (length < 0x200) ? length : 0x200;
    int lastNonSpace = -1;
    for (size_t i = 0; i != limit; i++) {
        if (CGPDFTextStringGetCharacterAtIndex(text, i) != ' ') {
            lastNonSpace = (int)i;
        } else if (lastNonSpace >= 0) {
            return YES;
        }
    }
    return NO;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[self _accessibilityPages] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityPages] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return [[self _accessibilityPages] count];
}

/* The first page whose frame contains the point (converted to window coordinates), or nil. */
- (id)accessibilityHitTest:(CGPoint)point {
    CGPoint local = [(id)self convertPoint:point toView:nil];
    NSInteger count = [self accessibilityElementCount];
    for (NSInteger i = 0; i < count; i++) {
        id page = [self accessibilityElementAtIndex:i];
        if (CGRectContainsPoint([page frame], local)) {
            return page;
        }
    }
    return nil;
}

/* The UIWebDocumentView that shows this PDF: the first ancestor (self included) that is exactly a
 * WebView, then its accessibilityContainer if that is a UIWebDocumentView; else nil. */
- (id)accessibilityContainer {
    id view = self;
    while (view != nil) {
        if ([view isMemberOfClass:NSClassFromString(@"WebView")]) {
            id container = [view accessibilityContainer];
            if (![container isKindOfClass:[UIWebDocumentView class]]) {
                return nil;
            }
            return container;
        }
        view = [view superview];
    }
    return nil;
}

/* One UIAccessibilityPDFElement per page, built once and kept as this view's accessibility ivar
 * (UIAccessibilitySetObjectIvarForKey(pages, self); cleared in -dealloc). Each page's label is its
 * text in reading order: characters whose rectangle meets the media box, with a space and a line
 * break added where the text jumps to another line, and a space where the gap to the previous
 * character is wider than its extent times 1.0 (text with its own spaces) or 0.09 (text without),
 * except between two CJK characters. Rotation 0/90/180/270 decides the text direction. The 3GS
 * also builds per-character index and rectangle arrays (rectangles of neighbours stretched to
 * touch), then frees them unused; kept, so the label is identical. */
- (NSArray *)_accessibilityPages {
    NSMutableArray *pages = UIAccessibilityObjectIvarForKey(self);
    if (pages != nil) {
        return pages;
    }
    pages = [[NSMutableArray allocWithZone:NULL] init];
    UIAccessibilitySetObjectIvarForKey((CFTypeRef)pages, self);
    [pages release];
    CGPDFDocumentRef document = [(id)self doc];
    int pageCount = (int)CGPDFDocumentGetNumberOfPages(document);
    /* VOT2G: the 3GS keeps these in callee-saved VFP registers that are only read after the first
     * stored character of a page has set them; they start at 0 here so the compiler sees them set
     * (no behaviour change). The same holds for `advance`, which the position call always writes. */
    float lineStart = 0.0f;
    float expected = 0.0f;
    float lastExtent = 0.0f;
    CGFloat advance = 0.0f;
    for (int pageNumber = 1; pageNumber <= pageCount; pageNumber++) {
        CGPDFPageRef page = CGPDFDocumentGetPage(document, pageNumber);
        CGPDFTextStringRef text = CGPDFPageCopyTextString(page);
        if (text == NULL) {
            continue;
        }
        int length = (int)CGPDFTextStringGetLength(text);
        int capacity = length << 1;
        float spaceFactor = [(id)self hasSpaces:text] ? 1.0f : 0.09f;
        int allocSize = length << 2;
        UniChar *chars = calloc(1, length << 2);
        int *indices = calloc(1, length << 3);
        CGRect *rects = calloc(1, length << 5);
        CGRect box = CGPDFPageGetBoxRect(page, 0);
        int rotation = CGPDFPageGetRotationAngle(page) % 360;
        if (rotation < 0) {
            rotation += 360;
        }
        int count = 0;
        int textLength = (int)CGPDFTextStringGetLength(text);
        UniChar *charsPtr = chars;
        int *indicesPtr = indices;
        CGRect *rectsPtr = rects;
        gXFormRange.location = 0;
        gXFormRange.length = 0;
        gBoundsRange.location = 0;
        gBoundsRange.length = 0;
        BOOL horizontal = (rotation == 0 || rotation == 180) ? YES : NO;
        BOOL started = NO;
        BOOL justBroke = YES;
        for (int i = 0; i < textLength; i++) {
            if (capacity < count + 5) {
                int oldSize = allocSize;
                allocSize = oldSize << 1;
                chars = realloc(chars, oldSize << 1);
                indices = realloc(indices, oldSize << 2);
                rects = realloc(rects, oldSize << 4);
                charsPtr = chars + count;
                indicesPtr = indices + count;
                rectsPtr = rects + count;
                capacity = oldSize;
            }
            if (gBoundsRange.location > (NSUInteger)i || i == 0 ||
                gBoundsRange.location + gBoundsRange.length <= (NSUInteger)i) {
                gBounds = CGPDFTextStringGetBBoxForIndex(text, i, &gBoundsRange);
            }
            if (gXFormRange.location > (NSUInteger)i || i == 0 ||
                gXFormRange.location + gXFormRange.length <= (NSUInteger)i) {
                gXForm = CGPDFTextStringGetTransformForIndex(text, i, &gXFormRange);
                gXFormIsIdentity = CGAffineTransformIsIdentity(gXForm);
            }
            CGPoint position = CGPDFTextStringGetPositionForIndex(text, i, &advance);
            CGRect rect;
            rect.origin.x = position.x;
            rect.origin.y = gBounds.origin.y + position.y;
            rect.size.width = (advance == 0.0f) ? gBounds.size.width : advance;
            rect.size.height = gBounds.size.height;
            if (!gXFormIsIdentity) {
                rect = CGRectApplyAffineTransform(rect, gXForm);
            }
            if (!CGRectIntersectsRect(rect, box)) {
                continue;
            }
            UniChar ch = CGPDFTextStringGetCharacterAtIndex(text, i);
            if (ch != 0) {
                /* Across the text (line) and along it (flow). */
                float line = horizontal ? rect.origin.y : rect.origin.x;
                if (!started) {
                    lineStart = line;
                    started = YES;
                } else {
                    float extent = horizontal ? rect.size.height : rect.size.width;
                    float flow = horizontal ? rect.origin.x : rect.origin.y;
                    BOOL newLine;
                    if ((double)line > (double)lineStart + (double)extent ||
                        (double)line < (double)lineStart + (double)extent * -0.25) {
                        newLine = YES;
                    } else {
                        newLine = (expected > flow + lastExtent) ? YES : NO;
                    }
                    if (charsPtr <= chars) {
                        NSLog(@"We shouldn't be here (in runThroughPageText)");
                        justBroke = NO;
                    } else if (newLine) {
                        if (charsPtr[-1] != ' ') {
                            _insertChar(' ', &charsPtr, &indicesPtr, &rectsPtr, &count, rotation, -1);
                        }
                        _insertChar('\n', &charsPtr, &indicesPtr, &rectsPtr, &count, rotation, -1);
                        lineStart = line;
                        justBroke = YES;
                    } else if (flow > lastExtent * spaceFactor + expected && charsPtr[-1] != ' ') {
                        BOOL previousCJK = _isCJK(charsPtr[-1]);
                        BOOL currentCJK = _isCJK(CGPDFTextStringGetCharacterAtIndex(text, i));
                        if (!currentCJK || !previousCJK) {
                            _insertChar(' ', &charsPtr, &indicesPtr, &rectsPtr, &count, rotation, -2);
                            justBroke = YES;
                        } else {
                            justBroke = NO;
                        }
                    } else {
                        justBroke = NO;
                    }
                }
                *charsPtr = ch;
                expected = horizontal ? rect.origin.x : rect.origin.y;
                charsPtr++;
                *indicesPtr = i;
                indicesPtr++;
                CGRect *current = rectsPtr;
                current->size.width = rect.size.width;
                current->size.height = rect.size.height;
                current->origin.x = rect.origin.x;
                current->origin.y = rect.origin.y;
                rectsPtr++;
                count++;
                if (!justBroke && count > 1) {
                    /* Stretch the previous character's rectangle to meet this one. */
                    CGRect *previous = current - 1;
                    if (rotation == 0) {
                        previous->size.width = previous->size.width +
                            (current->origin.x - (previous->size.width + previous->origin.x));
                    } else if (rotation == 90) {
                        previous->size.height = previous->size.height +
                            (current->origin.y - (previous->size.height + previous->origin.y));
                    } else if (rotation == 180) {
                        previous->size.width = previous->size.width +
                            (previous->origin.x - (current->origin.x + current->size.width));
                        previous->origin.x = current->origin.x + current->size.width;
                    } else if (rotation == 270) {
                        previous->size.height = previous->size.height +
                            ((previous->origin.y - current->origin.y) - current->size.height);
                        previous->origin.y = current->origin.y + current->size.height;
                    }
                }
            }
            /* A NUL character skips the above but still advances the expected position (3GS
             * 0x1a49a -> 0x1a7da). */
            if (horizontal) {
                lastExtent = rect.size.width;
                expected += rect.size.width;
            } else {
                lastExtent = rect.size.height;
                expected += rect.size.height;
            }
        }
        UniChar *finalChars = realloc(chars, count << 1);
        int *finalIndices = realloc(indices, count << 2);
        CGRect *finalRects = realloc(rects, count << 4);
        NSString *label = [NSString stringWithCharacters:finalChars length:count];
        free(finalChars);
        free(finalIndices);
        free(finalRects);
        CGPDFTextStringRelease(text);
        UIAccessibilityPDFElement *element =
            [[UIAccessibilityPDFElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [element setPage:pageNumber - 1];
        [element setPageCount:pageCount];
        [element setAccessibilityLabel:label];
        [pages addObject:element];
        [element release];
    }
    return pages;
}

- (id)accessibilityRootElement {
    return self;
}

@end
