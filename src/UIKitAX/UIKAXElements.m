#include "UIKAXInternal.h"

/* Elements: UIAccessibilityElementMockView and UIAccessibilityElementMockSlider (UIAccessibilityElement
 * subclasses that stand in for a view the accessibility tree cannot use directly), the protocol their
 * delegates adopt, UIOldSliderControl (UIOldSliderControlAccessibility), and the safe category on
 * WebCore's AccessibilityObjectWrapper. Method order follows the 3GS method lists. */

/* (UIAccessibilityElement's real 8-byte layout is restored in UIKAXInternal.h, see VOT2G note there.) */

/* UIOldSliderControl's ivars read directly by the 3GS category, through UIKit's exported
 * _OBJC_IVAR_$_UIOldSliderControl._value / ._minValue / ._maxValue offsets (sdk/tbd UIKit.tbd has all
 * three; 2G offsets 0x6c, 0x74, 0x78). Only these are declared: the layout comes from the symbols. */
@interface UIOldSliderControl : UIControl {
    float _value;
    float _minValue;
    float _maxValue;
}
@end

@protocol UIAccessibilityElementMockViewDelegateProtocol
- (void)updateMockView:(id)mockView;
@end

@interface NSObject (UIKAXElementsSelectors)
- (void)accessibilityIncrement;
- (void)accessibilityDecrement;
- (void)_accessibilitySetSelectedTextRange:(NSRange)range;
- (NSRange)_accessibilitySelectedTextRange;
- (void)accessibilityZoomOutAtPoint:(CGPoint)point;
- (void)accessibilityZoomInAtPoint:(CGPoint)point;
- (id)_accessibilityWebDocumentView;
- (void)_accessibilityDecrementMockSlider:(id)slider;
- (void)_accessibilityIncrementMockSlider:(id)slider;
- (void)_accessibilityBumpValue:(BOOL)increase;
- (void)_setValue:(float)value andSendAction:(BOOL)sendAction;
- (float)value;
- (id)mainFrame;
- (id)frameView;
- (id)webFrame;
- (void)selectNSRange:(NSRange)range;
- (NSRange)selectedNSRange;
@end

#ifdef __cplusplus
extern "C" {
#endif
extern void WebThreadLock(void); /* WebCore */
#ifdef __cplusplus
}
#endif

/* ---- UIAccessibilityElementMockView: forwards everything to the view it wraps ---- */

@interface UIAccessibilityElementMockView : UIAccessibilityElement {
    UIView *_view;
    id<UIAccessibilityElementMockViewDelegateProtocol> _delegate;
}
@property (nonatomic, assign) id<UIAccessibilityElementMockViewDelegateProtocol> delegate;
@property (nonatomic, retain) UIView *view;
- (void)revalidate;
@end

@implementation UIAccessibilityElementMockView

@synthesize delegate = _delegate;
@synthesize view = _view;

- (NSInteger)indexOfAccessibilityElement:(id)element {
    [self revalidate];
    return [_view indexOfAccessibilityElement:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    [self revalidate];
    return [_view accessibilityElementAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    [self revalidate];
    return [_view accessibilityElementCount];
}

- (NSString *)description {
    return [NSString stringWithFormat:@"$%@$ %@", _view, [super description]];
}

- (NSInteger)accessibilityCompareGeometry:(id)other {
    return [_view accessibilityCompareGeometry:other];
}

- (void)dealloc {
    [_view setAccessibilityContainer:nil];
    [_view release];
    [super dealloc];
}

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    [_view _accessibilitySetSelectedTextRange:range];
}

- (NSRange)_accessibilitySelectedTextRange {
    return [_view _accessibilitySelectedTextRange];
}

- (void)accessibilityDecrement {
    [self revalidate];
    [_view accessibilityDecrement];
}

- (void)accessibilityIncrement {
    [self revalidate];
    [_view accessibilityIncrement];
}

- (NSString *)accessibilityHint {
    [self revalidate];
    return [_view accessibilityHint];
}

- (UIAccessibilityTraits)accessibilityTraits {
    [self revalidate];
    return [_view accessibilityTraits] | UIAccessibilityTraitUpdatesFrequently;
}

/* The view's frame, or the container's when the view has none. */
- (CGRect)accessibilityFrame {
    [self revalidate];
    CGRect frame = [_view accessibilityFrame];
    if (CGRectIsEmpty(frame)) {
        frame = [[self accessibilityContainer] accessibilityFrame];
    }
    return frame;
}

- (CGPoint)accessibilityCenterPoint {
    [self revalidate];
    return [_view accessibilityCenterPoint];
}

- (NSString *)accessibilityValue {
    [self revalidate];
    return [_view accessibilityValue];
}

- (NSString *)accessibilityLabel {
    [self revalidate];
    return [_view accessibilityLabel];
}

- (BOOL)isAccessibilityElement {
    [self revalidate];
    return [_view isAccessibilityElement];
}

/* A view that has left its superview is stale: ask the delegate for a fresh one. */
- (void)revalidate {
    if (_delegate != nil && [_view superview] == nil) {
        [_delegate updateMockView:self];
    }
}

- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return [_view _accessibilityHitTest:point withEvent:event];
}

- (CGPoint)convertPoint:(CGPoint)point fromView:(UIView *)view {
    return [_view convertPoint:point fromView:view];
}

/* The wrapped view's accessibility container becomes this element's container. */
- (void)setView:(UIView *)view {
    [view setAccessibilityContainer:nil];
    [view retain];
    [_view release];
    _view = view;
    [view setAccessibilityContainer:[self accessibilityContainer]];
}

@end

/* ---- UIAccessibilityElementMockSlider: an adjustable element whose delegate moves the value ---- */

@interface UIAccessibilityElementMockSlider : UIAccessibilityElement {
    UIView *_view;
    id _delegate;
}
@property (nonatomic, assign) id delegate;
@property (nonatomic, retain) UIView *view;
@end

@implementation UIAccessibilityElementMockSlider

@synthesize delegate = _delegate;
@synthesize view = _view;

/* As on the 3GS there is no -dealloc: the retained _view is never released (kept for metadata
 * parity; a mock slider lives as long as the control that vends it). */

- (void)accessibilityDecrement {
    if ([_delegate respondsToSelector:@selector(_accessibilityDecrementMockSlider:)]) {
        [_delegate _accessibilityDecrementMockSlider:self];
    }
}

- (void)accessibilityIncrement {
    if ([_delegate respondsToSelector:@selector(_accessibilityIncrementMockSlider:)]) {
        [_delegate _accessibilityIncrementMockSlider:self];
    }
}

/* Adjustable, plus "not enabled" / "updates frequently" when the view or the element has them. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitNone;
    UIAccessibilityTraits viewTraits = [_view accessibilityTraits];
    UIAccessibilityTraits ownTraits = [super accessibilityTraits];
    if ((UIAccessibilityTraitNotEnabled & (viewTraits | ownTraits)) == UIAccessibilityTraitNotEnabled) {
        traits |= UIAccessibilityTraitNotEnabled;
    }
    if ((UIAccessibilityTraitUpdatesFrequently & (viewTraits | ownTraits)) == UIAccessibilityTraitUpdatesFrequently) {
        traits |= UIAccessibilityTraitUpdatesFrequently;
    }
    return UIAccessibilityTraitIncremental | traits;
}

- (CGRect)accessibilityFrame {
    CGRect frame = [_view accessibilityFrame];
    if (CGRectIsEmpty(frame)) {
        frame = [[self accessibilityContainer] accessibilityFrame];
    }
    return frame;
}

- (void)setView:(UIView *)view {
    [view setAccessibilityContainer:nil];
    [view retain];
    [_view release];
    _view = view;
    [view setAccessibilityContainer:[self accessibilityContainer]];
}

@end

/* ---- UIOldSliderControl (UIOldSliderControlAccessibility): adjustable, steps of 1/8 of the range,
 * value spoken as a percentage ---- */

@implementation UIOldSliderControl (UIOldSliderControlAccessibility)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (void)accessibilityDecrement {
    if ([[self safeValueForKey:@"isUserInteractionEnabled"] boolValue]) {
        [self _accessibilityBumpValue:NO];
    }
}

- (void)accessibilityIncrement {
    if ([[self safeValueForKey:@"isUserInteractionEnabled"] boolValue]) {
        [self _accessibilityBumpValue:YES];
    }
}

- (void)_accessibilityBumpValue:(BOOL)increase {
    float step = (_maxValue - _minValue) * 0.125f;
    float value = increase ? _value + step : _value - step;
    [self _setValue:value andSendAction:YES];
}

- (NSString *)accessibilityValue {
    float percent = (([self value] - _minValue) * 100.0f) / (_maxValue - _minValue);
    return [NSString stringWithFormat:accessibilityLocalizedString(@"percent.value.formatter"), (double)percent];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitIncremental;
}

@end

/* ---- AccessibilityObjectWrapper (WebCore's AX element for web content) ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIKitAccessibilityObjectWrapper)
UIKAX_DEFINE_SAFE_CATEGORY(UIKitAccessibilityObjectWrapper, @"AccessibilityObjectWrapper")

@implementation UIKitAccessibilityObjectWrapper (SafeCategory)

- (void)accessibilityZoomOutAtPoint:(CGPoint)point {
    [[(id)self _accessibilityWebDocumentView] accessibilityZoomOutAtPoint:point];
}

- (void)accessibilityZoomInAtPoint:(CGPoint)point {
    [[(id)self _accessibilityWebDocumentView] accessibilityZoomInAtPoint:point];
}

/* The element's own language, else the web document view's (remembered on the element). */
- (NSString *)accessibilityLanguage {
    NSString *language = [super accessibilityLanguage];
    if ([language length] == 0) {
        language = [[(id)self _accessibilityWebDocumentView] accessibilityLanguage];
        if (language != nil) {
            [self setAccessibilityLanguage:language];
        }
    }
    return language;
}

/* WebCore's answer, refined to the outermost UIWebDocumentView found walking up (through the
 * WebView's accessibility container, otherwise through superviews). */
- (id)_accessibilityWebDocumentView {
    Class documentViewClass = [UIWebDocumentView class];
    Class webViewClass = NSClassFromString(@"WebView");
    id view = [super _accessibilityWebDocumentView];
    id result = view;
    while (view != nil) {
        if ([view isKindOfClass:documentViewClass]) {
            result = view;
        }
        if ([view isKindOfClass:webViewClass]) {
            view = [view accessibilityContainer];
        } else {
            view = [view safeValueForKey:@"superview"];
        }
    }
    return result;
}

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    WebThreadLock();
    [[[[[[(id)self _accessibilityWebDocumentView] safeValueForKey:@"_webView"] mainFrame] frameView] webFrame]
        selectNSRange:range];
}

- (NSRange)_accessibilitySelectedTextRange {
    WebThreadLock();
    return [[[[[[(id)self _accessibilityWebDocumentView] safeValueForKey:@"_webView"] mainFrame] frameView] webFrame]
        selectedNSRange];
}

- (NSString *)description {
    return [NSString stringWithFormat:@"%@[%x] L:[%@] V:[%@] F:[%@]", [self class], (unsigned int)self,
                                      [self accessibilityLabel], [self accessibilityValue],
                                      NSStringFromCGRect([self accessibilityFrame])];
}

/* Switches (On/Off traits) are touched one point inside their top-left corner (bottom-left in
 * landscape-left, status bar orientation 4) rather than at their centre. */
- (CGPoint)accessibilityCenterPoint {
    UIAccessibilityTraits traits = [self accessibilityTraits];
    if ((traits & UIAccessibilityTraitOn) == 0 && (traits & UIAccessibilityTraitOff) == 0) {
        return [super accessibilityCenterPoint];
    }
    CGRect frame = [self accessibilityFrame];
    CGPoint point;
    if ([UIApp statusBarOrientation] == 4) {
        point.x = frame.origin.x + 1.0f;
        point.y = CGRectGetMaxY(frame) - 1.0f;
    } else {
        point.x = frame.origin.x + 1.0f;
        point.y = frame.origin.y + 1.0f;
    }
    return point;
}

@end
