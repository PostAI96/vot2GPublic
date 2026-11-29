#include "UIKAXInternal.h"

/* Text family: safe categories on UIKit's text classes (UITextField, UITextView, UITextContentView,
 * UIFieldEditor, UISearchField, UISearchBar, UIAlertSheetTextField, UICalloutBar(Button),
 * UITextEffectsWindow, UIPasscodeField) and the two element classes they vend,
 * UIAccessibilityTextFieldElement and UIAccessibilityTextLineElement.
 *
 * Typed-character echo: UIKit's keyboard asks the first responder -keyboardInput:shouldInsertText:
 * isMarkedText: before inserting text and -keyboardInputShouldDelete: before deleting; when UIKit
 * answers YES, UITextField and UITextView post UIAccessibilityValueChangedNotification (1005) with a
 * NULL argument, after the original method has run. vot then re-reads the focused element's value
 * (2006) and selected text range (2005) to work out what changed. The text classes answer value,
 * label, traits (TextEntry, HasTextCursor while editing, SecureTextField, autocorrection /
 * autocapitalization, UpdatesFrequently), the selected text range and the text operations; the
 * editable area of a text field is a UIAccessibilityTextFieldElement that forwards everything to the
 * field. Method order follows the 3GS method lists. */

@interface NSObject (UIKAXTextSelectors)
- (id)accessibilityUserDefinedTraits;
- (id)accessibilityUserDefinedValue;
- (id)accessibilityUserDefinedLabel;
- (id)isAccessibilityUserDefinedElement;
- (unsigned long long)unsignedLongLongValue;
- (BOOL)isFirstResponder;
- (NSRange)selectionRange;
- (void)setSelectionRange:(NSRange)range;
- (NSRange)selectedRange;
- (void)setSelectedRange:(NSRange)range;
- (void)_accessibilitySetTextSelection:(NSRange)range;
- (void)_accessibilitySetSelectedTextRange:(NSRange)range;
- (NSRange)_accessibilitySelectedTextRange;
- (BOOL)_accessibilityHasTextOperations;
- (id)_accessibilityTextOperations;
- (void)_accessibilitySelectAll;
- (void)_accessibilityPaste;
- (void)_accessibilitySelect;
- (void)_accessibilityCut;
- (void)_accessibilityCopy;
- (id)_accessibilityInternalData;
- (id)_accessibilityInternalButton;
- (int)_accessibilityCountAccessibleChildren:(id)subviews;
- (id)_accessibilityLineElements;
- (id)_accessibilityChildren;
- (id)convertNSRangeToDOMRange:(NSRange)range;
- (CGRect)firstRectForDOMRange:(id)domRange;
/* originals reached through [super ...] */
- (void)_clearButtonClicked:(id)sender;
- (void)_updateButtons;
- (BOOL)keyboardInputShouldDelete:(id)input;
- (BOOL)keyboardInput:(id)input shouldInsertText:(id)text isMarkedText:(BOOL)marked;
- (BOOL)keyboardInputChanged:(id)input;
- (void)webViewDidChange:(id)notification;
- (void)_setUpScopeBar;
- (void)setShowsOKButton:(BOOL)shows;
- (void)orderFront:(id)sender;
@end

/* This bundle's element classes (UIKAXElements.m defines the mock view). */
@interface UIAccessibilityElementMockView : UIAccessibilityElement
- (void)setView:(id)view;
@end

@interface UIAccessibilityTextFieldElement : UIAccessibilityElement
@end

@interface UIAccessibilityTextLineElement : UIAccessibilityElement {
    id _internalData; /* NSValue holding the line's NSRange in the text view's text */
}
@property (nonatomic) NSRange textRange;
@end

UIKAX_DECLARE_SAFE_CATEGORY(UITextFieldAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UITextViewAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UITextContentViewAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIFieldEditorAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UISearchFieldAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UISearchBarAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIAlertSheetTextFieldAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UICalloutBarAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UICalloutBarButtonAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UITextEffectsWindowAccessibility)
UIKAX_DECLARE_SAFE_CATEGORY(UIPasscodeFieldAccessibility)

/* ---- UITextField ----
 * A text field is a container: element 0 is the editable area (UIAccessibilityTextFieldElement),
 * then the clear button while it is shown, then an accessible right view. The array is cached in
 * UIAccessibility's object-ivar table under the field itself and dropped whenever the buttons
 * change. */

UIKAX_DEFINE_SAFE_CATEGORY(UITextFieldAccessibility, @"UITextField")

@implementation UITextFieldAccessibility (SafeCategory)

/* A caret move (empty range) inside the text goes to UIKit's -setSelectionRange:; a real selection
 * goes through -_accessibilitySetTextSelection: (UIResponder's text utilities). */
- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    NSUInteger length = [[self accessibilityValue] length];
    if (range.length != 0) {
        [(id)self _accessibilitySetTextSelection:range];
        return;
    }
    if (length < range.location) {
        return;
    }
    [(id)self setSelectionRange:range];
}

- (NSRange)_accessibilitySelectedTextRange {
    return [(id)self selectionRange];
}

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitTextEntry;
    if ([[self safeValueForKey:@"isEditing"] boolValue]) {
        traits |= UIAccessibilityTraitHasTextCursor;
    }
    id userTraits = [self accessibilityUserDefinedTraits];
    if (userTraits != nil) {
        traits |= [userTraits unsignedLongLongValue];
    }
    return traits | [[self safeValueForKey:@"_accessibilityTextAreaTraits"] unsignedLongLongValue];
}

/* "<label> text field, <placeholder>"-style label from the field's text label and placeholder. */
- (NSString *)accessibilityLabel {
    id label = [self accessibilityUserDefinedLabel];
    if (label != nil) {
        return label;
    }
    id placeholder = [self safeValueForKey:@"placeholder"];
    id textLabel = [[self safeValueForKey:@"textLabel"] accessibilityLabel];
    if (textLabel == nil) {
        return placeholder;
    }
    if ([placeholder length] == 0) {
        return textLabel;
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(@"textfield.with.label"), textLabel, placeholder];
}

/* The text, or "n secure characters" for a secure field. */
- (NSString *)accessibilityValue {
    id value = [self accessibilityUserDefinedValue];
    if (value == nil) {
        value = [self safeValueForKey:@"text"];
    }
    if ((UIAccessibilityTraitSecureTextField & [self accessibilityTraits]) == UIAccessibilityTraitSecureTextField) {
        value = [(id)self _accessibilitySecureTextForString:value];
    }
    return value;
}

/* The field itself is an element only when it has no accessible button inside it; otherwise it is
 * a container of its editable area and the button. */
- (BOOL)isAccessibilityElement {
    id userElement = [self isAccessibilityUserDefinedElement];
    if (userElement != nil) {
        return [userElement boolValue];
    }
    return ([(id)self _accessibilityInternalButton] == nil) ? YES : NO;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[(id)self _accessibilityInternalData] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[(id)self _accessibilityInternalData] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    if ([[self safeValueForKey:@"isHidden"] boolValue]) {
        return 0x7fffffff;
    }
    return [[(id)self _accessibilityInternalData] count];
}

- (id)_accessibilityInternalData {
    NSMutableArray *data = UIAccessibilityObjectIvarForKey(self);
    if (data == nil) {
        data = [[NSMutableArray allocWithZone:NULL] init];
        id editArea = [[UIAccessibilityTextFieldElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [data addObject:editArea];
        [editArea release];
        id clearButton = [self safeValueForKey:@"_clearButton"];
        id button = [(id)self _accessibilityInternalButton];
        if (clearButton != nil && [clearButton superview] != nil) {
            [clearButton accessibilitySetIdentification:@"UIClearButton"];
            [data addObject:clearButton];
        }
        if (clearButton != button && button != nil) {
            [data addObject:button];
        }
        UIAccessibilitySetObjectIvarForKey(data, self);
        [data release];
    }
    return data;
}

/* The clear button while it is visible and on screen, else an accessible right view, else nil. */
- (id)_accessibilityInternalButton {
    id clearButton = [self safeValueForKey:@"_clearButton"];
    if ([clearButton alpha] > 0.0f && [clearButton superview] != nil) {
        return clearButton;
    }
    if ([[self safeValueForKey:@"_showsRightView"] boolValue]) {
        id rightView = [self safeValueForKey:@"rightView"];
        if ([rightView isAccessibilityElement]) {
            return rightView;
        }
    }
    return nil;
}

- (void)_clearButtonClicked:(id)sender {
    [super _clearButtonClicked:sender];
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* Layout changed only when the number of accessible subviews (buttons) changed. */
- (void)_updateButtons {
    int before = [(id)self _accessibilityCountAccessibleChildren:[self safeValueForKey:@"subviews"]];
    [super _updateButtons];
    int after = [(id)self _accessibilityCountAccessibleChildren:[self safeValueForKey:@"subviews"]];
    if (before != after) {
        UIAccessibilitySetObjectIvarForKey(NULL, self);
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (int)_accessibilityCountAccessibleChildren:(id)subviews {
    int count = 0;
    for (id subview in subviews) {
        if ([subview isAccessibilityElement] ||
            ([subview accessibilityElementCount] > 0 && [subview accessibilityElementCount] != 0x7fffffff)) {
            count++;
        }
    }
    return count;
}

/* Typed-character echo: a deletion UIKit accepts posts ValueChanged (1005), argument NULL. */
- (BOOL)keyboardInputShouldDelete:(id)input {
    BOOL accepted = [super keyboardInputShouldDelete:input];
    if (accepted) {
        UIAccessibilityPostNotification(UIAccessibilityValueChangedNotification, NULL);
    }
    return accepted;
}

/* Typed-character echo: an insertion UIKit accepts posts ValueChanged (1005), argument NULL. */
- (BOOL)keyboardInput:(id)input shouldInsertText:(id)text isMarkedText:(BOOL)marked {
    BOOL accepted = [super keyboardInput:input shouldInsertText:text isMarkedText:marked];
    if (accepted) {
        UIAccessibilityPostNotification(UIAccessibilityValueChangedNotification, NULL);
    }
    return accepted;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

@end

/* ---- UITextView ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UITextViewAccessibility, @"UITextView")

@implementation UITextViewAccessibility (SafeCategory)

/* No line elements on the 3GS: a text view is one element. */
- (id)_accessibilityLineElements {
    return nil;
}

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    id text = [self accessibilityValue];
    if (text == nil) {
        text = [self accessibilityLabel];
    }
    if (range.length != 0) {
        [(id)self _accessibilitySetTextSelection:range];
        return;
    }
    if ([text length] < range.location) {
        return;
    }
    [(id)self setSelectedRange:range];
}

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitTextEntry;
    if ([[self safeValueForKey:@"m_webView"] isFirstResponder]) {
        traits |= UIAccessibilityTraitHasTextCursor;
    }
    if ([self accessibilityUserDefinedTraits] != nil) {
        traits |= [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
    }
    return traits | [[self safeValueForKey:@"_accessibilityTextAreaTraits"] unsignedLongLongValue];
}

- (BOOL)isAccessibilityElement {
    if ([self isAccessibilityUserDefinedElement] != nil) {
        return [[self isAccessibilityUserDefinedElement] boolValue];
    }
    return ([[(id)self _accessibilityLineElements] count] == 0) ? YES : NO;
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    NSArray *lines = [(id)self _accessibilityLineElements];
    if ((NSUInteger)index < [lines count]) {
        return [lines objectAtIndex:index];
    }
    return nil;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[(id)self _accessibilityLineElements] indexOfObject:element];
}

- (NSString *)accessibilityValue {
    id value;
    if ([self accessibilityUserDefinedValue] == nil) {
        value = [self safeValueForKey:@"text"];
    } else {
        value = [self accessibilityUserDefinedValue];
    }
    if ((UIAccessibilityTraitSecureTextField & [self accessibilityTraits]) == UIAccessibilityTraitSecureTextField) {
        value = [(id)self _accessibilitySecureTextForString:value];
    }
    return value;
}

/* Rotor text operations (cut/copy/paste/select) are sent to the text view's web view. */
- (id)_accessibilityTextViewTextOperationResponder {
    return [self safeValueForKey:@"webView"];
}

/* Typed-character echo: a deletion UIKit accepts posts ValueChanged (1005), argument NULL. */
- (BOOL)keyboardInputShouldDelete:(id)input {
    BOOL accepted = [super keyboardInputShouldDelete:input];
    if (accepted) {
        UIAccessibilityPostNotification(UIAccessibilityValueChangedNotification, NULL);
    }
    return accepted;
}

/* Typed-character echo: an insertion UIKit accepts posts ValueChanged (1005), argument NULL. */
- (BOOL)keyboardInput:(id)input shouldInsertText:(id)text isMarkedText:(BOOL)marked {
    BOOL accepted = [super keyboardInput:input shouldInsertText:text isMarkedText:marked];
    if (accepted) {
        UIAccessibilityPostNotification(UIAccessibilityValueChangedNotification, NULL);
    }
    return accepted;
}

- (BOOL)keyboardInputChanged:(id)input {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    return [super keyboardInputChanged:input];
}

- (void)webViewDidChange:(id)notification {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super webViewDidChange:notification];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* VoiceOver's double-tap lands just inside the top-left corner (5 points in). */
- (CGPoint)accessibilityCenterPoint {
    CGRect frame = [self accessibilityFrame];
    CGPoint center;
    center.x = frame.origin.x + 5.0f;
    center.y = frame.origin.y + 5.0f;
    return center;
}

- (NSRange)_accessibilitySelectedTextRange {
    return [(id)self selectedRange];
}

/* A +1 line element for `range`, framed on the text's first rect for it (from the WebFrame,
 * m_frame), widened by 3 and heightened by 5 points. Only reached by line-element code, which the
 * 3GS never enables (-_accessibilityLineElements is nil). */
- (id)_accessibilityCreateElementForRange:(NSRange)range {
    id frame = [self safeValueForKey:@"m_frame"];
    UIAccessibilityTextLineElement *line =
        [[UIAccessibilityTextLineElement allocWithZone:NULL] initWithAccessibilityContainer:self];
    [line setTextRange:range];
    id domRange = [frame convertNSRangeToDOMRange:[line textRange]];
    CGRect rect = [frame firstRectForDOMRange:domRange];
    CGRect bounds = [self accessibilityFrame];
    rect.origin.x = rect.origin.x + bounds.origin.x;
    rect.origin.y = rect.origin.y + bounds.origin.y;
    rect.size.width = rect.size.width + 3.0f;
    rect.size.height = rect.size.height + 5.0f;
    [line setAccessibilityFrame:rect];
    return line;
}

- (NSRange)_accessibilityCurrentSelectionRange {
    return [(id)self selectedRange];
}

@end

/* ---- UITextContentView ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UITextContentViewAccessibility, @"UITextContentView")

@implementation UITextContentViewAccessibility (SafeCategory)

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    id text = [self accessibilityValue];
    if (text == nil) {
        text = [self accessibilityLabel];
    }
    if (range.length != 0) {
        [(id)self _accessibilitySetTextSelection:range];
        return;
    }
    if ([text length] < range.location) {
        return;
    }
    [(id)self setSelectedRange:range];
}

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitTextEntry;
    if ([[self safeValueForKey:@"m_webView"] isFirstResponder]) {
        traits |= UIAccessibilityTraitHasTextCursor;
    }
    id userTraits = [self accessibilityUserDefinedTraits];
    if (userTraits != nil) {
        traits |= [userTraits unsignedLongLongValue];
    }
    return traits | [[self safeValueForKey:@"_accessibilityTextAreaTraits"] unsignedLongLongValue];
}

- (BOOL)isAccessibilityElement {
    id userElement = [self isAccessibilityUserDefinedElement];
    if (userElement == nil) {
        return YES;
    }
    return [userElement boolValue];
}

- (NSString *)accessibilityValue {
    id value = [self accessibilityUserDefinedValue];
    if (value == nil) {
        value = [self safeValueForKey:@"text"];
    }
    if ((UIAccessibilityTraitSecureTextField & [self accessibilityTraits]) == UIAccessibilityTraitSecureTextField) {
        value = [(id)self _accessibilitySecureTextForString:value];
    }
    return value;
}

- (BOOL)keyboardInputChanged:(id)input {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    return [super keyboardInputChanged:input];
}

- (void)webViewDidChange:(id)notification {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super webViewDidChange:notification];
}

- (id)_accessibilityTextViewTextOperationResponder {
    return [self safeValueForKey:@"webView"];
}

- (NSRange)_accessibilityCurrentSelectionRange {
    return [(id)self selectedRange];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

- (NSRange)_accessibilitySelectedTextRange {
    return [(id)self selectedRange];
}

@end

/* ---- UIFieldEditor: the field editor inside a text field is never an element itself ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIFieldEditorAccessibility, @"UIFieldEditor")

@implementation UIFieldEditorAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

/* ---- UISearchField: a text field that is also a search field ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UISearchFieldAccessibility, @"UISearchField")

@implementation UISearchFieldAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = UIAccessibilityTraitSearchField | UIAccessibilityTraitTextEntry;
    if ([[self safeValueForKey:@"isEditing"] boolValue]) {
        traits |= UIAccessibilityTraitHasTextCursor;
    }
    if ([self accessibilityUserDefinedTraits] != nil) {
        traits |= [[self accessibilityUserDefinedTraits] unsignedLongLongValue];
    }
    return traits | [[self safeValueForKey:@"_accessibilityTextAreaTraits"] unsignedLongLongValue];
}

@end

/* ---- UISearchBar: tag its scope bar so the segmented control can be recognised ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UISearchBarAccessibility, @"UISearchBar")

@implementation UISearchBarAccessibility (SafeCategory)

- (void)_setUpScopeBar {
    [super _setUpScopeBar];
    [[self safeValueForKey:@"_scopeBar"] accessibilitySetIdentification:@"scopeBar"];
}

@end

/* ---- UIAlertSheetTextField: hidden alert text fields take no touches ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UIAlertSheetTextFieldAccessibility, @"UIAlertSheetTextField")

@implementation UIAlertSheetTextFieldAccessibility (SafeCategory)

- (BOOL)_accessibilityIgnoresMouseEvents {
    return [[self safeValueForKey:@"isHidden"] boolValue] ? YES : NO;
}

@end

/* ---- UICalloutBar (the Cut/Copy/Paste bubble): hit testing passes through the bar ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UICalloutBarAccessibility, @"UICalloutBar")

@implementation UICalloutBarAccessibility (SafeCategory)

- (BOOL)_accessibilityIgnoresMouseEvents {
    return YES;
}

@end

/* ---- UICalloutBarButton: each visible callout button is an element ---- */

UIKAX_DEFINE_SAFE_CATEGORY(UICalloutBarButtonAccessibility, @"UICalloutBarButton")

@implementation UICalloutBarButtonAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return [[self safeValueForKey:@"isHidden"] boolValue] ? NO : YES;
}

@end

/* ---- UITextEffectsWindow (the keyboard's window) ----
 * Bringing the keyboard window to the front must not read as a screen change: the next
 * ScreenChanged notification (1000), which UIWindowAccessibility's -_orderFrontWithoutMakingKey would
 * post, is suppressed. */

UIKAX_DEFINE_SAFE_CATEGORY(UITextEffectsWindowAccessibility, @"UITextEffectsWindow")

@implementation UITextEffectsWindowAccessibility (SafeCategory)

- (void)orderFront:(id)sender {
    _UIAccessibilityIgnoreNextNotification(UIAccessibilityScreenChangedNotification);
    [super orderFront:sender];
}

@end

/* ---- UIPasscodeField (the lock-screen passcode boxes) ----
 * A container of one element for the boxes ("Passcode field, n digits" style, from the field's
 * label) and, while shown, the OK button through a mock view. */

UIKAX_DEFINE_SAFE_CATEGORY(UIPasscodeFieldAccessibility, @"UIPasscodeField")

@implementation UIPasscodeFieldAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[(id)self _accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[(id)self _accessibilityChildren] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return [[(id)self _accessibilityChildren] count];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

- (void)setShowsOKButton:(BOOL)shows {
    [super setShowsOKButton:shows];
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (id)_accessibilityChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        UIAccessibilityElement *field = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [field setAccessibilityLabel:[self accessibilityLabel]];
        [field setAccessibilityFrame:[self accessibilityFrame]];
        [children addObject:field];
        [field release];
        if ([[self safeValueForKey:@"showsOKButton"] boolValue]) {
            UIAccessibilityElementMockView *okButton =
                [[UIAccessibilityElementMockView allocWithZone:NULL] initWithAccessibilityContainer:self];
            [okButton setView:[self safeValueForKey:@"_okButton"]];
            [children addObject:okButton];
            [okButton release];
        }
    }
    return children;
}

/* The OK button is hit by the touch's location in the window (the GS event's), checked first. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    GSEventRef gsEvent = [event _gsEvent];
    CGPoint location = CGPointMake(0.0f, 0.0f);
    if (gsEvent != NULL) {
        location = GSEventGetLocationInWindow(gsEvent);
    }
    NSArray *children = [(id)self _accessibilityChildren];
    if ([children count] == 2) {
        id okButton = [children objectAtIndex:1];
        if (CGRectContainsPoint([okButton accessibilityFrame], location)) {
            return okButton;
        }
    }
    return [super _accessibilityHitTest:point withEvent:event];
}

- (NSString *)accessibilityLabel {
    NSInteger fields = [[self safeValueForKey:@"numberOfEntryFields"] integerValue];
    NSString *key = ([[self safeValueForKey:@"stringValue"] length] == 0) ? @"secure.password.field.empty"
                                                                          : @"secure.password.field";
    return [NSString stringWithFormat:accessibilityLocalizedString(key), fields];
}

@end

/* ---- UIAccessibilityTextFieldElement: the editable area of a UITextField ----
 * Everything is forwarded to the field (its container); the frame leaves 20 points at the right
 * edge for the clear button. */

@implementation UIAccessibilityTextFieldElement

- (BOOL)_accessibilityHasTextOperations {
    return [[self accessibilityContainer] _accessibilityHasTextOperations];
}

- (void)_accessibilitySelectAll {
    [[self accessibilityContainer] _accessibilitySelectAll];
}

- (void)_accessibilityPaste {
    [[self accessibilityContainer] _accessibilityPaste];
}

- (void)_accessibilitySelect {
    [[self accessibilityContainer] _accessibilitySelect];
}

- (void)_accessibilityCut {
    [[self accessibilityContainer] _accessibilityCut];
}

- (void)_accessibilityCopy {
    [[self accessibilityContainer] _accessibilityCopy];
}

- (id)_accessibilityTextOperations {
    return [[self accessibilityContainer] _accessibilityTextOperations];
}

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    [[self accessibilityContainer] _accessibilitySetSelectedTextRange:range];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [[self accessibilityContainer] accessibilityTraits];
}

- (NSString *)accessibilityLabel {
    return [[self accessibilityContainer] accessibilityLabel];
}

- (NSString *)accessibilityValue {
    return [[self accessibilityContainer] accessibilityValue];
}

- (CGRect)accessibilityFrame {
    CGRect frame = [[self accessibilityContainer] accessibilityFrame];
    frame.size.width = frame.size.width - 20.0f;
    return frame;
}

- (NSRange)_accessibilitySelectedTextRange {
    return [[self accessibilityContainer] _accessibilitySelectedTextRange];
}

@end

/* ---- UIAccessibilityTextLineElement: one line of a text view (see -_accessibilityCreateElementForRange:) ---- */

@implementation UIAccessibilityTextLineElement

- (NSString *)accessibilityHint {
    return [[self accessibilityContainer] accessibilityHint];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [[self accessibilityContainer] accessibilityTraits];
}

- (void)setTextRange:(NSRange)range {
    id value = [[NSValue valueWithRange:range] retain];
    [_internalData release];
    _internalData = value;
}

- (void)dealloc {
    [_internalData release];
    [super dealloc];
}

/* 3GS quirk kept: a location inside the line is made absolute, but the line's own length is
 * passed on (the requested length is ignored). */
- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    NSRange line = [_internalData rangeValue];
    if (range.location <= line.length) {
        line.location = range.location + line.location;
    }
    [[self accessibilityContainer] _accessibilitySetSelectedTextRange:line];
}

- (NSRange)_accessibilitySelectedTextRange {
    return [[self accessibilityContainer] _accessibilitySelectedTextRange];
}

/* The line's text, or nil when the line runs past the container's text. */
- (NSString *)accessibilityValue {
    id text = [[self accessibilityContainer] accessibilityValue];
    NSRange line = [_internalData rangeValue];
    if ([text length] < line.location + line.length) {
        return nil;
    }
    return [text substringWithRange:[_internalData rangeValue]];
}

- (NSRange)textRange {
    return [_internalData rangeValue];
}

@end
