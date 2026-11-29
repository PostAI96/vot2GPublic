#include "UIKAXInternal.h"

/* Milestone 6: the two element classes that both table families of UIKit.axbundle create, the old
 * UITable/UITableCell family (UIKAXTableCells.m) and the UITableView/UITableViewCell family
 * (UIKAXTableViews.m):
 *   UITableTextAccessibilityElement  the text of a cell as its own element; the label comes from a
 *                                    delegate selector, traits/language/value from an attribute
 *                                    delegate (both unretained, as on the 3GS)
 *   UIAccessibilitySpacerElement     an empty placeholder child (no methods of its own)
 * Reconstructed from the 3GS decompile (0x15714..0x158ac) and checked against the disassembly.
 * Method order follows the 3GS method list. */

@interface NSObject (UIKAXTableSharedSelectors)
- (id)_accessibilityTextViewTextOperationResponder;
- (id)performSelector:(SEL)selector;
@end

@interface UITableTextAccessibilityElement : UIAccessibilityElement {
    id _delegate;
    id _attributeDelegate;
    SEL _selector;
}
- (void)setTextDelegate:(id)delegate selector:(SEL)selector;
- (void)setTextDelegate:(id)delegate;
- (void)setAttributeDelegate:(id)delegate;
@end

@implementation UITableTextAccessibilityElement

/* Traits, language and value: the attribute delegate's when there is one, else UIAccessibilityElement's. */
- (UIAccessibilityTraits)accessibilityTraits {
    if (_attributeDelegate == nil) {
        return [super accessibilityTraits];
    }
    return [_attributeDelegate accessibilityTraits];
}

- (NSString *)accessibilityLanguage {
    if (_attributeDelegate == nil) {
        return [super accessibilityLanguage];
    }
    return [_attributeDelegate accessibilityLanguage];
}

- (CGRect)accessibilityFrame {
    return [super accessibilityFrame];
}

- (NSString *)accessibilityValue {
    if (_attributeDelegate == nil) {
        return [super accessibilityValue];
    }
    return [_attributeDelegate accessibilityValue];
}

/* Label: [delegate performSelector:selector] when both are set, else the stored label. */
- (NSString *)accessibilityLabel {
    if (_delegate == nil || _selector == NULL) {
        return [super accessibilityLabel];
    }
    return [_delegate performSelector:_selector];
}

- (id)_accessibilityTextViewTextOperationResponder {
    return [_delegate _accessibilityTextViewTextOperationResponder];
}

- (void)setAttributeDelegate:(id)delegate {
    _attributeDelegate = delegate;
}

- (void)setTextDelegate:(id)delegate {
    _delegate = delegate;
}

- (void)setTextDelegate:(id)delegate selector:(SEL)selector {
    _delegate = delegate;
    _selector = selector;
}

@end

/* An empty child the table cell code puts in place of a cell with no accessible content. */
@interface UIAccessibilitySpacerElement : UIAccessibilityElement
@end

@implementation UIAccessibilitySpacerElement
@end
