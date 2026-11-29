#include "UIKAXInternal.h"

/* Milestone 6: the old table family of UIKit.axbundle, the pre-2.0 UITable / UITableCell classes that
 * 3.1.3 still uses for UIPreferencesTable (Preferences-style tables), UISimpleTableCell, the date
 * picker's UIDateTableCell, UICompletionTable and the remove (delete) controls:
 *   safe categories   UITable (category "Accessibility"), UITableCell, UITableCellDisclosureView,
 *                     UIPreferencesTable, UIPreferencesTableCell ("Accessibility"),
 *                     UIPreferencesTextTableCell, UISimpleTableCell, UIDateTableCell,
 *                     UICompletionTable, UIRemoveControl, UIRemoveControlMinusButton,
 *                     UIRemoveControlTextButton
 *   classes           _AXTableInternal (a table's element cache), _AXTableCellInternal (a cell's
 *                     children), UITableCellAccessibilityElement (one element per table row)
 *   plain categories  UITable (AXPrivate) -visibleRows, UIPreferencesTableCell (PrivateAX)
 *                     -usesBlueDisclosureCircle (both read UIKit ivars directly)
 *
 * How a UITable is read: the table is a container of one UITableCellAccessibilityElement per row
 * (cached by row number in _AXTableInternal). The row element finds the real cell (the visible one,
 * or a prepared off-screen one) and forwards label/value/traits/children to it. A cell is a container
 * of its children, built once by -_accessibilityChildren and cached in _AXTableCellInternal: one
 * UITableTextAccessibilityElement carrying the cell text (plus the text of its UILabels), a
 * UIAccessibilityElementMockView for each accessible subview, the remove control's minus button and
 * delete-confirmation button while shown, or a single spacer element when the cell has nothing.
 *
 * Reconstructed from the 3GS decompile (analysis/ghidra/core/UIKit_axbundle.c) and checked against the
 * disassembly (every CFString, the float arithmetic, comparisons, loops and message order). Method
 * order in each category follows the 3GS method lists. */

/* The element classes defined in UIKAXTableShared.m and UIKAXElements.m that this family creates. */
@interface UITableTextAccessibilityElement : UIAccessibilityElement
- (void)setTextDelegate:(id)delegate selector:(SEL)selector;
- (void)setTextDelegate:(id)delegate;
- (void)setAttributeDelegate:(id)delegate;
@end
@interface UIAccessibilitySpacerElement : UIAccessibilityElement
@end
@interface UIAccessibilityElementMockView : UIAccessibilityElement
- (void)setView:(UIView *)view;
- (UIView *)view;
@end

/* UIKit classes this family names (UITable, UITableCell, UIPreferencesTableCell and
 * UIPreferencesTextTableCell are declared in UIKAXInternal.h). Layout is never relied on. */
@interface UISimpleTableCell : UITableCell
@end
@interface UIImageAndTextTableCell : UITableCell
@end
@interface UIRemoveControl : UIView
@end

/* UIKit ivar offsets the two plain categories read directly, as the 3GS does through
 * _nl_symbol_ptr (both are exported by the 2G UIKit: sdk/tbd UIKit.tbd). */
extern const long UIKAXIvarUITableVisibleRows __asm__("_OBJC_IVAR_$_UITable._visibleRows");
extern const long UIKAXIvarUIPreferencesTableCellBlueDisclosureCircle
    __asm__("_OBJC_IVAR_$_UIPreferencesTableCell._blueDisclosureCircle");

@interface NSObject (UIKAXTableCellsSelectors)
/* UIAccessibility (NSObject (NSObjectAccessibility) and friends) */
- (id)accessibilityUserDefinedLabel;
- (NSArray *)_accessibilitySupplementaryHeaderViews;
- (id)_accessibilityHitTestSupplementaryViews:(NSArray *)views point:(CGPoint)point withEvent:(UIEvent *)event;
- (NSRange)_accessibilitySelectedTextRange;
- (void)_accessibilitySetSelectedTextRange:(NSRange)range;
/* UIAccessibilityElement (UITableViewCellChildExtensions), UIViewAccessibility.m */
- (float)initialYOffset;
/* this family */
- (id)_accessibilityInternalData;
- (id)_accessibilityAccessoryView;
- (void)_accessibilityUpdateVisibleCellFrames;
- (void)accessibilityUpdateVisibleCellFrames;
- (void)accessibilityUpdateChildrenFrames;
- (id)accessibilityTableViewCellText;
- (NSArray *)_accessibilityChildren;
- (NSString *)_accessibilityTextContent;
- (void)_accessibilityUpdatePrimaryElement;
- (void)_accessibilityHandleRemoveConfirm;
- (BOOL)_accessibilityIsRemoveConfirmVisible;
- (void)_accessibilityHandleRemoveSwitch;
- (void)_accessibilityClearChildren;
- (void)_accessibilityReuseChildren:(id)otherCell forMockParent:(id)mockParent;
- (void)_setAccessibilityMockParent:(id)mockParent;
- (id)_accessibilityMockParent;
- (void)registerMockChild:(id)child;
- (void)unregisterMockChild:(id)child;
- (NSRange)visibleRows;
/* UIKit 3.1.3 (types from the 2G UIKit dump) */
- (NSInteger)numberOfRows;
- (NSInteger)numberOfColumns;
- (NSInteger)rowAtPoint:(CGPoint)point;
- (id)cellAtRow:(NSInteger)row column:(NSInteger)column;
- (id)visibleCellForRow:(NSInteger)row column:(NSInteger)column;
- (id)createPreparedCellForRow:(NSInteger)row column:(NSInteger)column;
- (CGRect)frameOfCellAtRow:(NSInteger)row column:(NSInteger)column;
- (void)scrollRowToVisible:(NSInteger)row;
- (void)reloadData;
- (void)enableRowDeletion:(BOOL)enable animated:(BOOL)animated;
- (int)orientation;
- (void)_releaseRemoveControl;
- (id)createRemoveControl;
- (void)setChecked:(BOOL)checked;
- (void)_disclosureClicked:(id)sender;
- (void)showRemoveButton:(BOOL)show animated:(BOOL)animated;
- (void)setRemoveConfirmationVisible:(BOOL)visible animated:(BOOL)animated;
- (void)_showDeleteConfirmation:(id)sender;
- (void)_doRemove:(id)sender;
- (id)table:(id)table cellForRow:(int)row column:(id)column reusing:(id)reusing;
- (void)_removePiecesFromSuperview:(id)pieces finished:(id)finished context:(id)context;
- (void)_fadeCellOutAnimationDidStopAndFixOutlines:(id)animation finished:(id)finished context:(id)context;
- (void)_fadeCellOutAnimationDidStop:(id)animation finished:(id)finished context:(id)context;
- (unsigned int)_elementForColumn:(int)column;
/* Foundation */
- (id)mutableCopy;
- (void)removeObjectIdenticalTo:(id)anObject;
- (id)initWithInteger:(NSInteger)value;
@end

/* ---- _AXTableInternal: a UITable's row elements, keyed by NSNumber row ---- */

@interface _AXTableInternal : NSObject {
    NSMutableDictionary *_children;
    id _accessoryView;
}
@property (nonatomic, assign) id accessoryView;
@property (nonatomic, readonly) NSMutableDictionary *children;
@end

@implementation _AXTableInternal

@synthesize accessoryView = _accessoryView;
@synthesize children = _children;

- (void)dealloc {
    [_children release];
    [super dealloc];
}

- (id)init {
    self = [super init];
    if (self != nil) {
        _children = [[NSMutableDictionary allocWithZone:NULL] init];
    }
    return self;
}

@end

/* ---- UITableCellAccessibilityElement: one row of a UITable ----
 * The container is the UITable. The element does not keep the row's cell alive beyond what it needs:
 * -tableCell answers the visible cell when there is one, else a prepared off-screen cell made once. */

@interface UITableCellAccessibilityElement : UIAccessibilityElement {
    unsigned int _row;
    unsigned int _column;
    UITableCell *_tableCell;
    BOOL _usingRealTableCell;
    NSMutableArray *_mockChildren;
}
@property (nonatomic, retain) UITableCell *tableCell;
@property (nonatomic) unsigned int column;
@property (nonatomic) unsigned int row;
- (id)realTableCell;
- (void)unregisterAllChildren;
@end

/* Its children's ivars are reached directly by the UITableCell category, as on the 3GS. */
@interface _AXTableCellInternal : NSObject {
@public
    NSMutableArray *children;
    id text;
    id accessoryButton;
    id removeMinusButton;
    id removeConfirmButton;
    NSMutableArray *mockSubviews;
    UITableCellAccessibilityElement *mockParent;
}
@end

@implementation _AXTableCellInternal

- (void)dealloc {
    [mockSubviews release];
    [children release];
    [super dealloc];
}

/* The 3GS does not test the result of [super init] here. */
- (id)init {
    self = [super init];
    children = [[NSMutableArray allocWithZone:NULL] initWithCapacity:0];
    mockSubviews = [[NSMutableArray allocWithZone:NULL] initWithCapacity:0];
    return self;
}

@end

@implementation UITableCellAccessibilityElement

@synthesize row = _row;
@synthesize column = _column;
@synthesize tableCell = _tableCell;

/* Counts, children, text range, element-ness, traits, value and label: the cell's. */
- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[self tableCell] indexOfAccessibilityElement:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    id child = [[self tableCell] accessibilityElementAtIndex:index];
    [self accessibilityUpdateChildrenFrames];
    return child;
}

- (NSInteger)accessibilityElementCount {
    return [[self tableCell] accessibilityElementCount];
}

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    [[self tableCell] _accessibilitySetSelectedTextRange:range];
}

- (BOOL)isAccessibilityElement {
    return [[self tableCell] isAccessibilityElement];
}

- (NSString *)description {
    id cell = [self tableCell];
    unsigned int row = [self row];
    return [NSString stringWithFormat:@"UITableCellElement (%@) %d - %@", cell, row, [self accessibilityLabel]];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [[self tableCell] accessibilityTraits];
}

/* An element row answers itself; a container row hit-tests its cell. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if ([self isAccessibilityElement]) {
        return self;
    }
    return [[self tableCell] _accessibilityHitTest:point withEvent:event];
}

- (NSString *)accessibilityValue {
    return [[self tableCell] accessibilityValue];
}

- (NSString *)accessibilityLabel {
    return [[self tableCell] accessibilityLabel];
}

- (void)dealloc {
    [self unregisterAllChildren];
    UIAccessibilitySetObjectIvarForKey(NULL, _tableCell);
    [_tableCell release];
    _tableCell = nil;
    [super dealloc];
}

- (void)unregisterMockChild:(id)child {
    if (child == nil) {
        return;
    }
    if ([child accessibilityContainer] == self) {
        [child setAccessibilityContainer:nil];
    }
    [_mockChildren removeObjectIdenticalTo:child];
}

/* Take a child over from its previous mock parent and remember it (once). */
- (void)registerMockChild:(id)child {
    if (child == nil) {
        return;
    }
    id container = [child accessibilityContainer];
    if (container != self && [container respondsToSelector:@selector(unregisterMockChild:)]) {
        [container unregisterMockChild:child];
    }
    if (_mockChildren == nil) {
        _mockChildren = [[NSMutableArray allocWithZone:NULL] init];
    }
    if (![_mockChildren containsObject:child]) {
        [_mockChildren addObject:child];
    }
}

- (void)unregisterAllChildren {
    for (id child in _mockChildren) {
        if ([child accessibilityContainer] == self) {
            [child setAccessibilityContainer:nil];
        }
    }
    [_mockChildren release];
    _mockChildren = nil;
}

- (id)realTableCell {
    return [[self accessibilityContainer] cellAtRow:_row column:_column];
}

/* The cell this row reads from (3GS 0x123c8):
 *  - a visible cell that is not the one held: hold it; when nothing was held before, forget the
 *    cell's cached children and make this element their mock parent; else move the old cell's
 *    children over to it and forget the old cell's; "using the real cell" from then on;
 *  - no visible cell and nothing held: ask the table for a prepared cell for this row, hold it, take
 *    it out of the view hierarchy and let it build its children for this element;
 *  - no visible cell: "not using the real cell".
 * 3GS quirk kept: the visible cell is sent -retain and never released here (0x1240c..0x12410; only
 * the previously held cell's extra retain is balanced at 0x124d4). Fixing it would let UITable
 * cells be freed while their children (registered with this element, unretained as mock parent)
 * may still point at them, a state the 3GS never reaches; the cells are long-lived anyway. */
- (UITableCell *)tableCell {
    id table = [self accessibilityContainer];
    id visible = [[table visibleCellForRow:_row column:_column] retain];
    id held = [_tableCell retain];
    if (visible == nil) {
        if (held == nil) {
            [self setTableCell:[[self accessibilityContainer] createPreparedCellForRow:_row column:_column]];
            [_tableCell removeFromSuperview];
            [_tableCell _accessibilityReuseChildren:held forMockParent:self];
        }
        _usingRealTableCell = NO;
    } else if (visible != held) {
        [self setTableCell:visible];
        if (held != nil) {
            [visible _accessibilityReuseChildren:held forMockParent:self];
            UIAccessibilitySetObjectIvarForKey(NULL, held);
        } else {
            UIAccessibilitySetObjectIvarForKey(NULL, visible);
            [visible _setAccessibilityMockParent:self];
        }
        _usingRealTableCell = YES;
    }
    [held release];
    return _tableCell;
}

/* Lay the cell's child elements out on the row: each UIAccessibilityElement child keeps its stored
 * offset from the cell's top (along x when the interface is rotated by 90 degrees either way).
 * Nothing happens for a cell whose frame is smaller than 1x1 or that is not a container. */
- (void)accessibilityUpdateChildrenFrames {
    id cell = [self tableCell];
    CGRect cellFrame = [cell accessibilityFrame];
    if (cellFrame.size.width < 1.0f && cellFrame.size.height < 1.0f) {
        return;
    }
    int orientation = [UIApp orientation];
    NSInteger count = [cell accessibilityElementCount];
    if (count == 0x7fffffff) {
        return;
    }
    for (NSInteger i = 0; i != count; i++) {
        id child = [cell accessibilityElementAtIndex:i];
        if (![child isKindOfClass:[UIAccessibilityElement class]]) {
            continue;
        }
        CGRect frame = [child accessibilityFrame];
        if (orientation == -90 || orientation == 90) {
            frame.origin.x = cellFrame.origin.x + [child initialYOffset];
        } else {
            frame.origin.y = cellFrame.origin.y + [child initialYOffset];
        }
        [child setAccessibilityFrame:frame];
    }
}

/* Scroll only when the row is within two rows of either edge of the visible range (or outside it). */
- (void)accessibilityScrollToVisible {
    id table = [self accessibilityContainer];
    NSRange visible = [table visibleRows];
    if (_row >= visible.location + visible.length - 2 || _row < visible.location + 2) {
        [table scrollRowToVisible:_row];
        [table accessibilityUpdateVisibleCellFrames];
    }
}

- (NSRange)_accessibilitySelectedTextRange {
    return [[self tableCell] _accessibilitySelectedTextRange];
}

/* The row's frame in the table, converted to the window and then to screen coordinates. */
- (CGRect)accessibilityFrame {
    id table = [self accessibilityContainer];
    CGRect frame = [table frameOfCellAtRow:_row column:_column];
    id window = [table window];
    frame = [table convertRect:frame toView:window];
    return [window convertRect:frame toWindow:nil];
}

@end

/* ---- UITable ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UITableAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableAccessibility, @"UITable")

@implementation UITableAccessibility (Accessibility)

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* "Rows first to last of count", for a scroll by page (nil unless at least two rows are visible). */
- (NSString *)_accessibilityScrollStatus {
    [self safeValueForKey:@"_updateVisibleCellsImmediatelyIfNecessary"];
    NSRange visible = [self visibleRows];
    if (visible.length <= 1) {
        return nil;
    }
    NSInteger count = [self accessibilityElementCount];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"table.scrollbypage.status"),
                                      visible.location + 1, visible.location + visible.length, count];
}

/* One cached UITableCellAccessibilityElement per row (column 0). */
- (id)accessibilityElementAtIndex:(NSInteger)index {
    NSMutableDictionary *children = [[self _accessibilityInternalData] children];
    NSNumber *key = [[NSNumber allocWithZone:NULL] initWithInteger:index];
    id element = [children objectForKey:key];
    if (element == nil) {
        element = [[UITableCellAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [element setRow:index];
        [element setColumn:0];
        [children setObject:element forKey:key];
        [element release];
    }
    [key release];
    return element;
}

/* 3GS quirk kept: the index is row * numberOfColumns + column, while -accessibilityElementAtIndex:
 * treats the index as the row (the same thing for the one-column tables 3.1.3 uses). */
- (NSInteger)indexOfAccessibilityElement:(id)element {
    if (![element isKindOfClass:[UITableCellAccessibilityElement class]]) {
        return 0x7fffffff;
    }
    unsigned int row = [element row];
    unsigned int column = [element column];
    return row * [self numberOfColumns] + column;
}

- (NSInteger)accessibilityElementCount {
    NSInteger rows = [self numberOfRows];
    return rows * [self numberOfColumns];
}

- (NSString *)accessibilityLabel {
    if ([self accessibilityUserDefinedLabel] == nil) {
        return accessibilityLocalizedString(@"uitable.emptytable.text");
    }
    return [self accessibilityUserDefinedLabel];
}

/* A table with no visible cells is an element of its own ("empty table"); otherwise a container,
 * unless it has no rows. */
- (BOOL)isAccessibilityElement {
    if ([[self safeValueForKey:@"_visibleCells"] count] == 0) {
        return YES;
    }
    return ([self accessibilityElementCount] == 0) ? YES : NO;
}

- (void)_accessibilityUpdateVisibleCellFrames {
    NSRange visible = [self visibleRows];
    for (NSUInteger row = visible.location; row < visible.location + visible.length; row++) {
        [[self accessibilityElementAtIndex:row] accessibilityUpdateChildrenFrames];
    }
}

/* Deferred to the next run-loop turn. */
- (void)accessibilityUpdateVisibleCellFrames {
    [self performSelector:@selector(_accessibilityUpdateVisibleCellFrames) withObject:nil afterDelay:0.0];
}

/* With an accessory view (above the rows) the frame starts below it, shortened by the distance
 * (truncated to a whole number of points); else it starts no higher than the first row (height kept). */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    id accessory = [self _accessibilityAccessoryView];
    if (accessory != nil) {
        CGFloat maxY = CGRectGetMaxY([accessory accessibilityFrame]);
        int distance = (int)(frame.origin.y - maxY);
        if (distance < 0) {
            distance = -distance;
        }
        frame.origin.y = maxY;
        frame.size.height = frame.size.height - (float)distance;
    } else if ([self accessibilityElementCount] > 0) {
        CGRect first = [[self accessibilityElementAtIndex:0] accessibilityFrame];
        if (first.origin.y > frame.origin.y) {
            frame.origin.y = first.origin.y;
        }
    }
    return frame;
}

- (id)_accessibilityAccessoryView {
    return [self safeValueForKey:@"accessoryView"];
}

/* Inside the table: the accessory view, else the row under the point (its children laid out first),
 * else the table itself; outside: nil. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (![self pointInside:point withEvent:event]) {
        return nil;
    }
    id hit = [self _accessibilityHitTestSupplementaryViews:[self _accessibilitySupplementaryHeaderViews]
                                                    point:point
                                                withEvent:event];
    if (hit != nil) {
        return hit;
    }
    NSInteger row = [self rowAtPoint:point];
    if (row == 0x7fffffff) {
        return self;
    }
    id element = [self accessibilityElementAtIndex:row];
    [element accessibilityUpdateChildrenFrames];
    return [element _accessibilityHitTest:point withEvent:event];
}

/* The per-table element cache (_AXTableInternal), stored with UIAccessibilitySetObjectIvarForKey. */
- (id)_accessibilityInternalData {
    id data = UIAccessibilityObjectIvarForKey(self);
    if (data == nil) {
        data = [[_AXTableInternal allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(data, self);
        [data release];
    }
    return data;
}

/* New data: drop the cached row elements, then tell vot the layout changed (before the reload). */
- (void)reloadData {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    [super reloadData];
}

- (void)enableRowDeletion:(BOOL)enable animated:(BOOL)animated {
    [super enableRowDeletion:enable animated:animated];
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (NSArray *)_accessibilitySupplementaryHeaderViews {
    id accessory = [self _accessibilityAccessoryView];
    if (accessory == nil) {
        return nil;
    }
    return [NSArray arrayWithObject:accessory];
}

@end

/* UITable (AXPrivate): UITable's _visibleRows ivar (the 3GS reads it directly). */
@implementation UITable (AXPrivate)

- (NSRange)visibleRows {
    return *(NSRange *)((char *)self + UIKAXIvarUITableVisibleRows);
}

@end

/* ---- UITableCell ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UITableCellAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableCellAccessibility, @"UITableCell")

@implementation UITableCellAccessibility (SafeCategory)

/* A cell is never an element itself: it is a container of its children. */
- (BOOL)isAccessibilityElement {
    return NO;
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityChildren] objectAtIndex:index];
}

/* Position of the child, or of the mock element standing for the given view. */
- (NSInteger)indexOfAccessibilityElement:(id)element {
    NSInteger index = 0;
    for (id child in [self _accessibilityChildren]) {
        if ([child isEqual:element]) {
            return index;
        }
        if ([child isKindOfClass:[UIAccessibilityElementMockView class]] && [[child view] isEqual:element]) {
            return index;
        }
        index++;
    }
    return 0x7fffffff;
}

- (NSInteger)accessibilityElementCount {
    return [[self _accessibilityChildren] count];
}

/* Build the children once (3GS 0xb474): see the file comment. The text element is reused when the
 * cell had one; it takes the cell text (-accessibilityTableViewCellText, or the title of a plain
 * UISimpleTableCell / UIImageAndTextTableCell) with the cell's value, hint and traits, or else the
 * text of the cell's UILabels joined by ", ". Subviews are walked in geometric order; a view that is
 * not an element has its own subviews appended to the walk.
 * 3GS quirks kept: the mock-view reuse index advances for every subview walked (not only for mock
 * views), and twice for a mock view; a mock view taken from the previous set is given its new view
 * but not added to the children again. */
- (NSArray *)_accessibilityChildren {
    _AXTableCellInternal *data = [self _accessibilityInternalData];
    if ([data->children count] != 0) {
        return data->children;
    }
    if (data->mockParent == nil) {
        data->mockParent = (UITableCellAccessibilityElement *)self;
    }
    CGRect parentFrame = [data->mockParent accessibilityFrame];
    NSString *textContent = [self _accessibilityTextContent];
    UITableTextAccessibilityElement *textElement = data->text;
    if (textElement == nil) {
        textElement = [[[UITableTextAccessibilityElement allocWithZone:NULL]
            initWithAccessibilityContainer:data->mockParent] autorelease];
        [textElement setAccessibilityFrame:parentFrame];
    } else {
        [textElement setAccessibilityLabel:nil];
    }
    BOOL hasTextContent;
    if ([textContent length] != 0) {
        [textElement setTextDelegate:self selector:@selector(_accessibilityTextContent)];
        [textElement setAccessibilityLabel:textContent];
        [textElement setAccessibilityValue:[self accessibilityValue]];
        [textElement setAccessibilityHint:[self accessibilityHint]];
        [textElement setAccessibilityTraits:[self accessibilityTraits]];
        [textElement setAttributeDelegate:self];
        hasTextContent = YES;
    } else {
        [textElement setAttributeDelegate:self];
        hasTextContent = NO;
    }
    NSMutableArray *subviews = [[self safeValueForKey:@"subviews"] mutableCopy];
    NSUInteger childCountBefore = [data->children count];
    NSArray *previousMocks = [data->mockSubviews copyWithZone:NULL];
    [data->mockSubviews removeAllObjects];
    [subviews sortUsingSelector:@selector(accessibilityCompareGeometry:)];
    id confirmButton = [[self safeValueForKey:@"removeControl"] safeValueForKey:@"_removeConfirmationButton"];
    BOOL labelAdded = NO;
    NSUInteger mockIndex = 0;
    for (NSUInteger i = 0; i < [subviews count]; i++) {
        id view = [subviews objectAtIndex:i];
        if ([view isKindOfClass:[UIRemoveControl class]] || view == confirmButton) {
            continue;
        }
        if ([view isKindOfClass:[UILabel class]]) {
            if (!hasTextContent) {
                NSString *text = [view text];
                if ([text length] != 0) {
                    if ([[textElement accessibilityLabel] length] != 0) {
                        [textElement setAccessibilityLabel:[[textElement accessibilityLabel]
                                                               stringByAppendingFormat:@", %@", text]];
                    } else {
                        [textElement setAccessibilityLabel:text];
                    }
                    labelAdded = YES;
                }
            }
        } else if ([view isAccessibilityElement] && [view alpha] > 0.0f) {
            id mock;
            if (mockIndex >= [previousMocks count] || (mock = [previousMocks objectAtIndex:mockIndex]) == nil) {
                mock = [[UIAccessibilityElementMockView allocWithZone:NULL] initWithAccessibilityContainer:data->mockParent];
                [data->children addObject:mock];
                [mock release];
                [data->mockParent registerMockChild:mock];
            }
            [mock setView:view];
            [data->mockSubviews addObject:mock];
            mockIndex++;
        } else if (![view isAccessibilityElement]) {
            [subviews addObjectsFromArray:[[view subviews] sortedArrayUsingSelector:@selector(accessibilityCompareGeometry:)]];
        }
        mockIndex++;
    }
    [subviews release];
    [previousMocks release];
    if (labelAdded || hasTextContent) {
        if (childCountBefore == [data->children count]) {
            [data->children addObject:textElement];
        } else {
            [data->children insertObject:textElement atIndex:childCountBefore];
        }
        data->text = textElement;
    }
    [self _accessibilityHandleRemoveSwitch];
    [self _accessibilityHandleRemoveConfirm];
    if ([data->children count] == 0) {
        UIAccessibilitySpacerElement *spacer =
            [[UIAccessibilitySpacerElement allocWithZone:NULL] initWithAccessibilityContainer:data->mockParent];
        [spacer setAccessibilityFrame:parentFrame];
        [spacer accessibilitySetIdentification:@"SPACER"];
        [spacer setAccessibilityTraits:UIAccessibilityTraitSpacer];
        if (spacer != nil) {
            [data->children addObject:spacer];
        }
        [spacer release];
        [data->mockParent registerMockChild:spacer];
        [data->mockSubviews removeAllObjects];
        data->text = nil;
    }
    return data->children;
}

/* The cell text: -accessibilityTableViewCellText, else the title of a cell that is exactly a
 * UISimpleTableCell or a UIImageAndTextTableCell. */
- (NSString *)_accessibilityTextContent {
    NSString *text = [self safeValueForKey:@"accessibilityTableViewCellText"];
    if ([text length] == 0 && [self isMemberOfClass:[UISimpleTableCell class]]) {
        text = [self title];
    }
    if ([text length] == 0 && [self isMemberOfClass:[UIImageAndTextTableCell class]]) {
        text = [self title];
    }
    return text;
}

/* Copy the cell's current hint and traits onto its text element (after a check-mark change). */
- (void)_accessibilityUpdatePrimaryElement {
    _AXTableCellInternal *data = [self _accessibilityInternalData];
    id textElement = data->text;
    if (textElement == nil) {
        return;
    }
    [textElement setAccessibilityHint:[self accessibilityHint]];
    [textElement setAccessibilityTraits:[self accessibilityTraits]];
}

/* The delete-confirmation button is a child while it is shown: the text element narrows by its
 * width, and widens again when it goes away. */
- (void)_accessibilityHandleRemoveConfirm {
    _AXTableCellInternal *data = [self _accessibilityInternalData];
    id removeControl = [self safeValueForKey:@"removeControl"];
    if ([self _accessibilityIsRemoveConfirmVisible]) {
        id confirm = data->removeConfirmButton;
        if (confirm == nil) {
            confirm = [[UIAccessibilityElementMockView allocWithZone:NULL] initWithAccessibilityContainer:data->mockParent];
            [data->children addObject:confirm];
            [confirm release];
            data->removeConfirmButton = confirm;
        }
        [confirm setView:[removeControl safeValueForKey:@"removeConfirmationView"]];
        if (data->text != nil) {
            CGRect frame = [data->text accessibilityFrame];
            frame.size.width = frame.size.width - [confirm accessibilityFrame].size.width;
            [data->text setAccessibilityFrame:frame];
        }
    } else if (data->removeConfirmButton != nil) {
        if (data->text != nil) {
            CGRect frame = [data->text accessibilityFrame];
            frame.size.width = frame.size.width + [data->removeConfirmButton accessibilityFrame].size.width;
            [data->text setAccessibilityFrame:frame];
        }
        [data->children removeObjectIdenticalTo:data->removeConfirmButton];
        data->removeConfirmButton = nil;
    }
}

- (BOOL)_accessibilityIsRemoveConfirmVisible {
    if (![[self safeValueForKey:@"isRemoveControlVisible"] boolValue]) {
        return NO;
    }
    return [[[self safeValueForKey:@"removeControl"] safeValueForKey:@"isRemoveConfirmationVisible"] boolValue];
}

/* The remove control's minus button is the first child while it is shown: the text element moves
 * right and narrows by its width, and back when it goes away (two frame reads, as on the 3GS). */
- (void)_accessibilityHandleRemoveSwitch {
    _AXTableCellInternal *data = [self _accessibilityInternalData];
    id removeControl = [self safeValueForKey:@"removeControl"];
    BOOL visible = [[self safeValueForKey:@"isRemoveControlVisible"] boolValue];
    if (visible) {
        id minus = data->removeMinusButton;
        if (minus == nil) {
            minus = [[UIAccessibilityElementMockView allocWithZone:NULL] initWithAccessibilityContainer:data->mockParent];
            if ([data->children count] == 0) {
                [data->children addObject:minus];
            } else {
                [data->children insertObject:minus atIndex:0];
            }
            [minus release];
            data->removeMinusButton = minus;
        }
        [minus setView:[removeControl safeValueForKey:@"_minusButton"]];
        if (data->text != nil) {
            CGRect frame = [data->text accessibilityFrame];
            frame.size.width = frame.size.width - [minus accessibilityFrame].size.width;
            frame.origin.x = frame.origin.x + [minus accessibilityFrame].size.width;
            [data->text setAccessibilityFrame:frame];
        }
    } else if (data->removeMinusButton != nil) {
        if (data->text != nil) {
            CGRect frame = [data->text accessibilityFrame];
            frame.size.width = frame.size.width + [data->removeMinusButton accessibilityFrame].size.width;
            frame.origin.x = frame.origin.x - [data->removeMinusButton accessibilityFrame].size.width;
            [data->text setAccessibilityFrame:frame];
        }
        [data->children removeObjectIdenticalTo:data->removeMinusButton];
        data->removeMinusButton = nil;
    }
}

- (id)accessibilityTableViewCellText {
    return nil;
}

- (void)_setAccessibilityMockParent:(id)mockParent {
    _AXTableCellInternal *data = [self _accessibilityInternalData];
    data->mockParent = mockParent;
}

/* The per-cell children cache (_AXTableCellInternal), stored with UIAccessibilitySetObjectIvarForKey. */
- (id)_accessibilityInternalData {
    id data = UIAccessibilityObjectIvarForKey(self);
    if (data == nil) {
        data = [[_AXTableCellInternal allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(data, self);
        [data release];
    }
    return data;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* Rebuild the children keeping the minus button's element. 3GS quirk kept: this bundle never sends it
 * to a UITableCell (only UIRemoveControl's -setRemoveConfirmationVisible:animated: reaches the
 * superview by key-value coding), and with no previous minus button element the replacement would be
 * nil (NSMutableArray raises), as on the 3GS. */
- (void)_accessibilityUpdateRemoveControl {
    _AXTableCellInternal *data = [self _accessibilityInternalData];
    id previousMinus = [data->removeMinusButton retain];
    [self _accessibilityClearChildren];
    [self _accessibilityChildren];
    data = [self _accessibilityInternalData];
    if (data->removeMinusButton != nil) {
        NSUInteger index = [data->children indexOfObject:data->removeMinusButton];
        [data->children replaceObjectAtIndex:index withObject:previousMinus];
        data->removeMinusButton = previousMinus;
    }
    [previousMinus release];
}

- (void)_releaseRemoveControl {
    [super _releaseRemoveControl];
    [self _accessibilityClearChildren];
}

- (id)createRemoveControl {
    id removeControl = [super createRemoveControl];
    [self _accessibilityClearChildren];
    return removeControl;
}

/* Take over another cell's children for a new mock parent (when a row element moves between cells):
 * a lone spacer is kept when this cell has no text either; the text element (its label delegate now
 * this cell) and the accessory element are carried over and registered with the mock parent; then the
 * children are rebuilt. */
- (void)_accessibilityReuseChildren:(id)otherCell forMockParent:(id)mockParent {
    if (otherCell == self) {
        return;
    }
    _AXTableCellInternal *data = [self _accessibilityInternalData];
    data->mockParent = mockParent;
    _AXTableCellInternal *other = UIAccessibilityObjectIvarForKey(otherCell);
    if (other == nil) {
        return;
    }
    [data->children removeAllObjects];
    data->removeConfirmButton = nil;
    data->removeMinusButton = nil;
    if ([other->children count] == 1) {
        id first = [other->children objectAtIndex:0];
        if ([[first accessibilityIdentification] isEqualToString:@"SPACER"] &&
            [[self _accessibilityTextContent] length] == 0) {
            [data->children addObject:first];
        }
    }
    data->text = [[other->text retain] autorelease];
    [data->text setTextDelegate:self];
    [mockParent registerMockChild:data->text];
    data->accessoryButton = [[other->accessoryButton retain] autorelease];
    [mockParent registerMockChild:data->accessoryButton];
    [self _accessibilityChildren];
}

/* Forget the children (they are rebuilt on the next query) and tell vot the layout changed. */
- (void)_accessibilityClearChildren {
    _AXTableCellInternal *data = [self _accessibilityInternalData];
    [data->children removeAllObjects];
    [data->mockSubviews removeAllObjects];
    data->removeConfirmButton = nil;
    data->removeMinusButton = nil;
    data->accessoryButton = nil;
    data->text = nil;
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* An element cell answers itself when the point is in its frame. A container cell answers the
 * smallest child containing the point; failing that, inside a UITable, the child whose centre is
 * nearest (or the last child); elsewhere nil. With an event the point is the event's screen point. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (event != nil) {
        point = _UIAccessibilityScreenPointForEvent(event);
    }
    if ([self isAccessibilityElement]) {
        if (!CGRectContainsPoint([self accessibilityFrame], point)) {
            return nil;
        }
        return self;
    }
    NSArray *children = [self _accessibilityChildren];
    id best = nil;
    id nearest = nil;
    float bestWidth = 3.4028235e+38f;
    float bestHeight = 3.4028235e+38f;
    float nearestDistance = 3.4028235e+38f;
    for (id child in children) {
        CGRect frame = [child accessibilityFrame];
        if (CGRectContainsPoint(frame, point) && bestWidth >= frame.size.width &&
            bestHeight >= frame.size.height) {
            bestHeight = frame.size.height;
            best = child;
            nearest = nil;
            bestWidth = frame.size.width;
        }
        if (best == nil) {
            float dx = CGRectGetMidX(frame) - point.x;
            float dy = CGRectGetMidY(frame) - point.y;
            float distance = (float)__builtin_sqrt((double)dy * (double)dy + (double)dx * (double)dx);
            if (nearestDistance > distance) {
                nearestDistance = distance;
                nearest = child;
            }
        }
    }
    if (best != nil) {
        return best;
    }
    if (![[self safeValueForKey:@"superview"] isKindOfClass:[UITable class]]) {
        return best;
    }
    if (nearest != nil) {
        return nearest;
    }
    return [children lastObject];
}

/* User traits are UIAccessibility's; a selected cell adds Selected. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ([[self safeValueForKey:@"isSelected"] boolValue]) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

- (id)_accessibilityMockParent {
    _AXTableCellInternal *data = [self _accessibilityInternalData];
    return data->mockParent;
}

- (void)unregisterMockChild:(id)child {
    (void)child;
}

- (void)registerMockChild:(id)child {
    (void)child;
}

@end

/* ---- UITableCellDisclosureView: the ">" or blue disclosure button of a cell ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UITableCellDisclosureViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableCellDisclosureViewAccessibility, @"UITableCellDisclosureView")

@implementation UITableCellDisclosureViewAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"disclosure.button.text");
}

/* An element only in a table cell, when it is a preferences cell's blue disclosure circle or the
 * cell's disclosure style is 1. */
- (BOOL)isAccessibilityElement {
    id cell = [self safeValueForKey:@"superview"];
    if (![cell isKindOfClass:[UITableCell class]]) {
        return NO;
    }
    if ([cell isKindOfClass:[UIPreferencesTableCell class]] &&
        [[cell safeValueForKey:@"usesBlueDisclosureCircle"] boolValue]) {
        return YES;
    }
    return ([[cell safeValueForKey:@"disclosureStyle"] integerValue] == 1) ? YES : NO;
}

@end

/* ---- UIPreferencesTableCell ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIPreferencesTableCellAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIPreferencesTableCellAccessibility, @"UIPreferencesTableCell")

@implementation UIPreferencesTableCellAccessibility (Accessibility)

- (id)accessibilityTableViewCellText {
    return [self safeValueForKey:@"title"];
}

- (NSString *)accessibilityValue {
    return [[self safeValueForKey:@"valueTextLabel"] accessibilityLabel];
}

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ([[self safeValueForKey:@"isChecked"] boolValue]) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

- (void)setChecked:(BOOL)checked {
    [super setChecked:checked];
    [self _accessibilityUpdatePrimaryElement];
}

/* The disclosure button opens another screen. */
- (void)_disclosureClicked:(id)sender {
    [super _disclosureClicked:sender];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

/* UIPreferencesTableCell (PrivateAX): the _blueDisclosureCircle bit field (bit 5 of the byte at its
 * ivar offset, 2G and 3GS layout alike), read directly as on the 3GS. */
@implementation UIPreferencesTableCell (PrivateAX)

- (BOOL)usesBlueDisclosureCircle {
    return (((const unsigned char *)self)[UIKAXIvarUIPreferencesTableCellBlueDisclosureCircle] >> 5) & 1;
}

@end

/* ---- UIPreferencesTextTableCell: a preferences cell holding a text field (the field answers) ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIPreferencesTextTableCellAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIPreferencesTextTableCellAccessibility, @"UIPreferencesTextTableCell")

@implementation UIPreferencesTextTableCellAccessibility (SafeCategory)

- (NSRange)_accessibilitySelectedTextRange {
    return [[self safeValueForKey:@"textField"] _accessibilitySelectedTextRange];
}

- (void)_accessibilitySetSelectedTextRange:(NSRange)range {
    [[self safeValueForKey:@"textField"] _accessibilitySetSelectedTextRange:range];
}

/* The field's traits (read twice when the field exists, as on the 3GS), Selected while checked,
 * always TextEntry. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [[self safeValueForKey:@"textField"] accessibilityTraits];
    if ([self safeValueForKey:@"textField"] != nil) {
        traits |= [[self safeValueForKey:@"textField"] accessibilityTraits];
    }
    if ([[self safeValueForKey:@"isChecked"] boolValue]) {
        traits |= UIAccessibilityTraitSelected;
    }
    return UIAccessibilityTraitTextEntry | traits;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[self safeValueForKey:@"textField"] indexOfAccessibilityElement:element];
}

/* The field's child, re-parented to this cell. */
- (id)accessibilityElementAtIndex:(NSInteger)index {
    id child = [[self safeValueForKey:@"textField"] accessibilityElementAtIndex:index];
    [child setAccessibilityContainer:self];
    return child;
}

- (NSInteger)accessibilityElementCount {
    return [[self safeValueForKey:@"textField"] accessibilityElementCount];
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"textField"] accessibilityLabel];
}

- (NSString *)accessibilityValue {
    return [[self safeValueForKey:@"textField"] accessibilityValue];
}

- (BOOL)isAccessibilityElement {
    return [[self safeValueForKey:@"textField"] isAccessibilityElement];
}

- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    id field = [self safeValueForKey:@"textField"];
    CGPoint local = [field convertPoint:point fromView:(UIView *)(id)self];
    return [field _accessibilityHitTest:local withEvent:event];
}

@end

/* ---- UIRemoveControl and its two buttons ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIRemoveControlTextButtonAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIRemoveControlTextButtonAccessibility, @"UIRemoveControlTextButton")

/* The "Delete" confirmation button. */
@implementation UIRemoveControlTextButtonAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton;
}

- (NSString *)accessibilityLabel {
    id label = [self safeValueForKey:@"label"];
    if (label == nil) {
        return accessibilityLocalizedString(@"uiremove.control.text.button.text");
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

UIKAX_DECLARE_SAFE_CATEGORY(UIRemoveControlMinusButtonAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIRemoveControlMinusButtonAccessibility, @"UIRemoveControlMinusButton")

/* The red minus: a button that is On while rotated (confirmation showing), else Off. */
@implementation UIRemoveControlMinusButtonAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits state = [[self safeValueForKey:@"isRotated"] boolValue] ? UIAccessibilityTraitOn
                                                                                  : UIAccessibilityTraitOff;
    return UIAccessibilityTraitButton | state;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"remove.control.text");
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

UIKAX_DECLARE_SAFE_CATEGORY(UIRemoveControlAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIRemoveControlAccessibility, @"UIRemoveControl")

@implementation UIRemoveControlAccessibility (SafeCategory)

/* 3GS quirk kept: the minus button is always shown without animation (animated: passed as NO). */
- (void)showRemoveButton:(BOOL)show animated:(BOOL)animated {
    (void)animated;
    [super showRemoveButton:show animated:NO];
}

- (void)_showDeleteConfirmation:(id)sender {
    [super _showDeleteConfirmation:sender];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* Lets the cell (the superview) rebuild its children around the confirmation button; sent by
 * key-value coding, so a superview without -_accessibilityUpdateRemoveControl only logs. */
- (void)setRemoveConfirmationVisible:(BOOL)visible animated:(BOOL)animated {
    [super setRemoveConfirmationVisible:visible animated:animated];
    [[self safeValueForKey:@"superview"] safeValueForKey:@"_accessibilityUpdateRemoveControl"];
}

- (void)_doRemove:(id)sender {
    [super _doRemove:sender];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

/* ---- UISimpleTableCell ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UISimpleTableCellAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UISimpleTableCellAccessibility, @"UISimpleTableCell")

@implementation UISimpleTableCellAccessibility (SafeCategory)

- (id)accessibilityTableViewCellText {
    id title = [self safeValueForKey:@"title"];
    if (title == nil) {
        return [super accessibilityLabel];
    }
    return title;
}

/* Not enabled when the cell has neither an icon nor a title; no traits otherwise. */
- (UIAccessibilityTraits)accessibilityTraits {
    if ([self safeValueForKey:@"iconImageView"] == nil && [self safeValueForKey:@"title"] == nil) {
        return UIAccessibilityTraitNotEnabled;
    }
    return 0;
}

@end

/* ---- UIDateTableCell: one row of a date picker wheel ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIDateTableCellAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIDateTableCellAccessibility, @"UIDateTableCell")

@implementation UIDateTableCellAccessibility (SafeCategory)

/* The row's text (its own label, else the title label), and inside a UIDatePickerView the unit of
 * its column: in count-down mode (3) "<value> <hour or minute label>" for the hour (element 0x20)
 * and minute (0x40) columns; in time mode (0) the hours format, or "<value> minute(s)"; other columns
 * in time mode get an empty unit; other modes and columns answer the plain text. */
- (NSString *)accessibilityLabel {
    NSString *label = [super accessibilityLabel];
    if (label == nil) {
        label = [[self safeValueForKey:@"titleTextLabel"] accessibilityLabel];
    }
    id table = [self safeValueForKey:@"nextResponder"];
    id picker = [table delegate];
    if (![picker isKindOfClass:NSClassFromString(@"UIDatePickerView")]) {
        return label;
    }
    unsigned int mode = [[picker safeValueForKey:@"datePickerMode"] unsignedIntValue];
    NSUInteger column = [[picker safeValueForKey:@"tables"] indexOfObject:table];
    unsigned int element = [picker _elementForColumn:column];
    id unit;
    if (mode == 3) {
        NSString *key;
        if (element == 0x20) {
            key = @"hourLabel";
        } else if (element == 0x40) {
            key = @"minuteLabel";
        } else {
            return label;
        }
        unit = [[picker safeValueForKey:key] accessibilityLabel];
        if (unit == nil) {
            return label;
        }
    } else {
        if (mode != 0) {
            return label;
        }
        if (element == 0x20) {
            NSString *hours = [NSString stringWithFormat:accessibilityLocalizedString(@"date.picker.hours"), label];
            if (hours != nil) {
                return hours;
            }
            unit = nil;
        } else if (element == 0x40) {
            if ([label intValue] == 1) {
                unit = accessibilityLocalizedString(@"date.picker.minutes.singular");
            } else {
                unit = accessibilityLocalizedString(@"date.picker.minutes.plural");
            }
        } else {
            unit = @"";
        }
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(@"date.picker.row.format"), label, unit];
}

@end

/* ---- UICompletionTable: the suggestion table under a text field ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UICompletionTableAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UICompletionTableAccessibility, @"UICompletionTable")

/* UITable asks its data source for -table:cellForRow:column: when it prepares an off-screen cell for
 * an element; UICompletionTable only implements the reusing variant, so this adds the plain one. */
@implementation UICompletionTableAccessibility (SafeCategory)

- (id)table:(id)table cellForRow:(int)row column:(id)column {
    return [self table:table cellForRow:row column:column reusing:nil];
}

@end

/* ---- UIPreferencesTable: a row fading out or its pieces going away changes the layout ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UIPreferencesTableAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UIPreferencesTableAccessibility, @"UIPreferencesTable")

@implementation UIPreferencesTableAccessibility (SafeCategory)

- (void)_removePiecesFromSuperview:(id)pieces finished:(id)finished context:(id)context {
    [super _removePiecesFromSuperview:pieces finished:finished context:context];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_fadeCellOutAnimationDidStopAndFixOutlines:(id)animation finished:(id)finished context:(id)context {
    [super _fadeCellOutAnimationDidStopAndFixOutlines:animation finished:finished context:context];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_fadeCellOutAnimationDidStop:(id)animation finished:(id)finished context:(id)context {
    [super _fadeCellOutAnimationDidStop:animation finished:finished context:context];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end
