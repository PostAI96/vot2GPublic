#include "UIKAXInternal.h"

/* Milestone 6: the UITableView family of UIKit.axbundle (iPhone OS 3.1.3), the tables of Settings,
 * Phone, Mail, Contacts, Music and SMS:
 *   UITableViewAccessibility (Accessibility)  on UITableView: the table is a container of one element
 *                                  per row (UITableViewCellAccessibilityElement) plus one per section
 *                                  header and footer (UITableViewSectionElement), indexed through an
 *                                  index map built by -accessibilityElementCount
 *   _AXTableViewInternal           the table's data (row elements, index map, section elements)
 *   UITableViewCellAccessibility (SafeCategory) on UITableViewCell: the cell is a container of its
 *                                  text (UITableTextAccessibilityElement, UIKAXTableShared.m), its
 *                                  accessible subviews (mock views), the edit and delete-confirmation
 *                                  controls and the detail disclosure button
 *   _AXTableViewCellInternal       the cell's data
 *   UITableViewCellAccessibilityElement  the row element: binds to the live cell of its index path, or
 *                                  makes one with -_createPreparedCellForRowAtIndexPath:
 *   UITableViewSectionElement, UITableSectionPart  section headers and footers
 *   UITableViewIndex, UITableViewCellEditControl, UITableViewCellDeleteConfirmationControl,
 *   UITableViewCellReorderControl and UITableViewController (method-less; UIKAXEmptyCategories.c)
 * Reconstructed from the 3GS decompile and checked against the annotated 3GS disassembly function by
 * function (Ghidra dropped message sends here, for example the hand-over of the text element in
 * -_accessibilityReuseChildren:forMockParent:, and the leading underscore of
 * -_visibleHeaderViewForSection:). Per-object data lives in UIAccessibility's object-ivar table keyed
 * by the object itself (UIAccessibilityObjectIvarForKey / UIAccessibilitySetObjectIvarForKey), as on
 * the 3GS. Method order follows the 3GS method lists. */

@class UITableViewCellAccessibilityElement;

@protocol UIAccessibilityElementMockViewDelegateProtocol
- (void)updateMockView:(id)mockView;
@end

/* UIKAXElements.m (Milestone 5); only the methods sent here. */
@interface UIAccessibilityElementMockView : UIAccessibilityElement
- (void)setView:(id)view;
- (id)view;
- (void)setDelegate:(id)delegate;
@end

/* UIKAXTableShared.m */
@interface UITableTextAccessibilityElement : UIAccessibilityElement
- (void)setTextDelegate:(id)delegate selector:(SEL)selector;
- (void)setTextDelegate:(id)delegate;
- (void)setAttributeDelegate:(id)delegate;
@end

@interface UIRemoveControl : UIView
@end

/* NSDictionary adopts NSFastEnumeration in Foundation; vo2g_objc.h does not say so. */
@interface NSDictionary (UIKAXTableViewsEnumeration) <NSFastEnumeration>
@end

@interface NSIndexPath (UIKAXTableViewsSelectors)
+ (id)indexPathForRow:(NSUInteger)row inSection:(NSUInteger)section;
@end

typedef struct {
    CGFloat top, left, bottom, right;
} UIKAXEdgeInsets;

#ifdef __cplusplus
extern "C" {
#endif
extern NSString *UIApplicationDidChangeStatusBarOrientationNotification; /* UIKit */
extern NSString *UIDeviceOrientationDidChangeNotification;              /* UIKit */
extern NSString *UITableViewIndexSearch;                                 /* UIKit */
extern const CGRect CGRectZero;                                          /* CoreGraphics */
extern CGRect CGRectIntersection(CGRect r1, CGRect r2);
extern bool CGRectContainsPoint(CGRect rect, CGPoint point);
extern CGFloat CGRectGetMinX(CGRect rect);
extern CGFloat CGRectGetMaxX(CGRect rect);
extern CGFloat CGRectGetMinY(CGRect rect);
extern CGFloat CGRectGetMaxY(CGRect rect);
extern int abs(int value);
#ifdef __cplusplus
}
#endif

@interface NSObject (UIKAXTableViewsSelectors)
/* UIAccessibility (NSObject (NSObjectAccessibility)) */
- (id)accessibilityUserDefinedLabel;
- (NSArray *)_accessibilitySupplementaryHeaderViews;
- (NSArray *)_accessibilitySupplementaryFooterViews;
- (id)_accessibilityHitTestSupplementaryViews:(NSArray *)views point:(CGPoint)point withEvent:(UIEvent *)event;
/* UIAccessibilityElement (UITableViewCellChildExtensions), UIViewAccessibility.m */
- (BOOL)representsSubview;
- (BOOL)elementMatchesSubview:(id)subview;
- (float)initialYOffset;
/* UITableView (3.1.3 types, 2G dump encodings) */
- (id)indexPathForCell:(id)cell;
- (NSInteger)globalRowForRowAtIndexPath:(id)indexPath;
- (id)indexPathForRowAtGlobalRow:(NSInteger)row;
- (NSInteger)numberOfSections;
- (NSInteger)numberOfRowsInSection:(NSInteger)section;
- (id)_createPreparedCellForRowAtIndexPath:(id)indexPath;
- (BOOL)_delegateWantsHeaderForSection:(NSInteger)section;
- (BOOL)_delegateWantsFooterForSection:(NSInteger)section;
- (BOOL)_delegateWantsCustomHeaderForSection:(NSInteger)section;
- (BOOL)_delegateWantsCustomFooterForSection:(NSInteger)section;
- (BOOL)_delegateWantsHeaderTitleForSection:(NSInteger)section;
- (BOOL)_delegateWantsFooterTitleForSection:(NSInteger)section;
- (id)_visibleHeaderViewForSection:(NSInteger)section;
- (id)_visibleFooterViewForSection:(NSInteger)section;
- (CGRect)rectForSection:(NSInteger)section;
- (CGRect)rectForHeaderInSection:(NSInteger)section;
- (CGRect)rectForFooterInSection:(NSInteger)section;
- (CGRect)rectForRowAtIndexPath:(id)indexPath;
- (id)indexPathForRowAtPoint:(CGPoint)point;
- (id)cellForRowAtIndexPath:(id)indexPath;
- (id)indexPathsForVisibleRows;
- (id)dataSource;
- (UIKAXEdgeInsets)contentInset;
- (void)scrollRectToVisible:(CGRect)rect animated:(BOOL)animated;
- (void)scrollToRowAtIndexPath:(id)indexPath atScrollPosition:(int)position animated:(BOOL)animated;
- (void)setEditing:(BOOL)editing animated:(BOOL)animated;
- (void)reloadData;
- (void)reloadRowsAtIndexPaths:(NSArray *)indexPaths withRowAnimation:(int)animation;
- (void)deleteRowsAtIndexPaths:(NSArray *)indexPaths withRowAnimation:(int)animation;
- (void)insertRowsAtIndexPaths:(NSArray *)indexPaths withRowAnimation:(int)animation;
- (void)reloadSections:(id)sections withRowAnimation:(int)animation;
- (void)deleteSections:(id)sections withRowAnimation:(int)animation;
- (void)insertSections:(id)sections withRowAnimation:(int)animation;
- (void)setTableHeaderViewShouldAutoHide:(BOOL)autoHide;
- (void)_endReorderingForCell:(id)cell wasCancelled:(BOOL)cancelled animated:(BOOL)animated;
- (void)_reorderPositionChangedForCell:(id)cell;
- (id)initWithFrame:(CGRect)frame style:(int)style;
/* the table's data source and delegate */
- (id)tableView:(id)tableView viewForHeaderInSection:(NSInteger)section;
- (id)tableView:(id)tableView viewForFooterInSection:(NSInteger)section;
- (id)tableView:(id)tableView titleForHeaderInSection:(NSInteger)section;
- (id)tableView:(id)tableView titleForFooterInSection:(NSInteger)section;
/* UITableViewCell, UIView, UIControl, UIApplication */
- (BOOL)showingDeleteConfirmation;
- (id)_currentAccessoryView:(BOOL)flag;
- (void)deleteConfirmationControlWasCancelled:(id)control;
- (void)deleteConfirmationControlWasClicked:(id)control;
- (void)editControlWasClicked:(id)control;
- (void)_selectSectionForTouch:(id)touch withEvent:(id)event;
- (void)_sendActionsForEvents:(int)events withEvent:(id)event;
- (int)orientation;
- (int)statusBarOrientation;
- (id)window;
- (CGRect)convertRect:(CGRect)rect toView:(id)view;
- (CGPoint)convertPoint:(CGPoint)point fromView:(id)view;
- (NSArray *)subviews;
- (void)removeFromSuperview;
/* Foundation */
- (id)copyWithZone:(void *)zone;
- (id)mutableCopyWithZone:(void *)zone;
- (NSUInteger)indexOfObjectIdenticalTo:(id)object;
- (void)removeObjectIdenticalTo:(id)object;
- (id)arrayByAddingObjectsFromArray:(NSArray *)array;
- (void)removeObserver:(id)observer name:(NSString *)name object:(id)object;
/* NSIndexPath (UIKitAdditions); UITableViewSectionElement answers -section too */
- (NSInteger)row;
- (NSInteger)section;
/* this file */
- (id)_accessibilityInternalData;
- (void)_accessibilityClearChildren;
- (void)_accessibilityUpdateVisibleCellFrames;
- (void)accessibilityUpdateVisibleCellFrames;
- (void)accessibilityUpdateChildrenFrames;
- (id)accessibilityTableViewCellElementAtGlobalRow:(NSInteger)row;
- (id)accessibilityTableViewSectionElementAtSection:(NSInteger)section isHeader:(BOOL)isHeader;
- (id)accessibilityCellForRowAtIndexPath:(id)indexPath;
- (void)accessibilityFindMockParentForTableViewCell:(id)cell;
- (void)setReusableCellsEnabled:(BOOL)enabled;
- (id)_accessibilityHeaderElement;
- (id)_accessibilityFooterElement;
- (id)_accessibilityChildren;
- (id)_accessibilityRetrieveTableViewCellText;
- (BOOL)_accessibilityIsRemoveConfirmVisible;
- (BOOL)_accessibilityIsRemoveControlVisible;
- (void)_accessibilityHandleRemoveConfirm;
- (void)_accessibilityHandleRemoveSwitch;
- (void)_accessibilityUpdateRemoveControl;
- (id)_accessibilityIndexPath;
- (void)_setAccessibilityMockParent:(id)parent;
- (id)_accessibilityMockParent;
- (void)_accessibilityReuseChildren:(id)cell forMockParent:(id)parent;
- (void)registerMockChild:(id)child;
- (void)unregisterMockChild:(id)child;
- (void)unregisterAllChildren;
- (id)tableViewCell;
- (id)realTableViewCell;
- (void)setTableViewCell:(id)cell;
- (id)indexPath;
- (BOOL)isHeader;
- (id)accessibilityChildren;
- (void)_appendTextChildWithTitle:(id)title;
- (void)_accessibilityBumpValue:(BOOL)up;
- (BOOL)_accessibilityHasTextOperations;
- (void)_accessibilitySelectAll;
- (void)_accessibilityPaste;
- (void)_accessibilitySelect;
- (void)_accessibilityCut;
- (void)_accessibilityCopy;
- (id)_accessibilityTextOperations;
- (id)_accessibilityTextViewTextOperationResponder;
@end

/* ======================================================================================== */
/* ---- _AXTableViewInternal: a UITableView's accessibility data ---- */

@interface _AXTableViewInternal : NSObject {
    NSMutableDictionary *_children;       /* NSIndexPath -> UITableViewCellAccessibilityElement */
    NSMutableDictionary *_indexMap;       /* NSValue(range of element indexes) -> {type, offset} */
    NSMutableDictionary *_sectionHeaders; /* NSNumber(section) -> UITableViewSectionElement */
    NSMutableDictionary *_sectionFooters;
    BOOL _reusableCellsEnabled;
    NSInteger _accessibleElementCount;
}
@property (nonatomic, readonly) NSMutableDictionary *sectionFooters;
@property (nonatomic, readonly) NSMutableDictionary *sectionHeaders;
@property (nonatomic) BOOL reusableCellsEnabled;
@property (nonatomic, readonly) NSMutableDictionary *indexMap;
@property (nonatomic, readonly) NSMutableDictionary *children;
@property (nonatomic) NSInteger accessibleElementCount;
@end

@implementation _AXTableViewInternal

@synthesize sectionFooters = _sectionFooters;
@synthesize sectionHeaders = _sectionHeaders;
@synthesize reusableCellsEnabled = _reusableCellsEnabled;
@synthesize indexMap = _indexMap;
@synthesize children = _children;
@synthesize accessibleElementCount = _accessibleElementCount;

- (void)dealloc {
    [_sectionHeaders release];
    [_sectionFooters release];
    [_indexMap release];
    [_children release];
    [super dealloc];
}

- (id)init {
    self = [super init];
    if (self != nil) {
        _children = [[NSMutableDictionary allocWithZone:NULL] init];
        _indexMap = [[NSMutableDictionary allocWithZone:NULL] init];
        _sectionHeaders = [[NSMutableDictionary allocWithZone:NULL] init];
        _sectionFooters = [[NSMutableDictionary allocWithZone:NULL] init];
    }
    return self;
}

@end

/* ---- _AXTableViewCellInternal: a UITableViewCell's accessibility data ----
 * The 3GS category code reads these ivars directly (their _OBJC_IVAR_ offsets are exported). */

@interface _AXTableViewCellInternal : NSObject {
@public
    NSMutableArray *children;     /* the cell's accessibility children, in order */
    id removeMinusButton;         /* mock view of the edit control (the red minus) */
    id text;                      /* UITableTextAccessibilityElement carrying the cell text */
    id removeConfirmButton;       /* mock view of the "Delete" confirmation control */
    id accessoryButton;           /* element of the detail disclosure button */
    NSMutableArray *mockSubviews; /* mock views of accessible subviews, kept for reuse */
    UITableViewCellAccessibilityElement *mockParent; /* the row element (the cell itself off a table) */
}
@end

@implementation _AXTableViewCellInternal

- (void)dealloc {
    [mockSubviews release];
    [children release];
    removeMinusButton = nil;
    text = nil;
    mockSubviews = nil;
    removeConfirmButton = nil;
    accessoryButton = nil;
    mockParent = nil;
    children = nil;
    [super dealloc];
}

/* 3GS quirk kept: [super init] is not checked for nil (NSObject's never fails). */
- (id)init {
    self = [super init];
    children = [[NSMutableArray allocWithZone:NULL] initWithCapacity:0];
    mockSubviews = [[NSMutableArray allocWithZone:NULL] initWithCapacity:0];
    return self;
}

@end

/* ---- element classes (implemented further down) ---- */

@interface UITableViewCellAccessibilityElement : UIAccessibilityElement {
    NSIndexPath *_indexPath;
    UITableViewCell *_tableViewCell;
    NSMutableArray *_mockChildren;
    BOOL _usingRealTableViewCell;
}
@property (nonatomic, readonly) UITableViewCell *realTableViewCell;
@property (nonatomic, retain) UITableViewCell *tableViewCell;
@property (nonatomic, retain) NSIndexPath *indexPath;
@end

@interface UITableViewSectionElement : UIAccessibilityElement <UIAccessibilityElementMockViewDelegateProtocol> {
    BOOL _isHeader;
    NSInteger _section;
    NSMutableArray *_children;
}
@property (nonatomic) BOOL isHeader;
@property (nonatomic) NSInteger section;
@end

@interface UITableSectionPart : UIAccessibilityElement
@end

/* ======================================================================================== */
/* ---- UITableView ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UITableViewAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableViewAccessibility, @"UITableView")

@implementation UITableViewAccessibility (Accessibility)

/* Read only when the table is itself an element, that is when it has no elements. */
- (NSString *)accessibilityLabel {
    if ([self accessibilityUserDefinedLabel] != nil) {
        return [self accessibilityUserDefinedLabel];
    }
    return accessibilityLocalizedString(@"uitable.emptytable.text");
}

/* Page-scroll summary: first and last visible row (1-based) and the element count; nil with fewer
 * than two visible rows. */
- (id)_accessibilityScrollStatus {
    [self safeValueForKey:@"_updateVisibleCellsImmediatelyIfNecessary"];
    NSArray *visible = [self safeValueForKey:@"indexPathsForVisibleRows"];
    if ([visible count] <= 1) {
        return nil;
    }
    NSInteger first = [(id)self globalRowForRowAtIndexPath:[visible objectAtIndex:0]];
    NSInteger last = [(id)self globalRowForRowAtIndexPath:[visible lastObject]];
    NSInteger count = [self accessibilityElementCount];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"table.scrollbypage.status"), first + 1,
                                      last + 1, count];
}

/* Binds the row element of the cell's index path to the cell (its -tableViewCell getter does it). */
- (void)accessibilityFindMockParentForTableViewCell:(id)cell {
    id indexPath = [(id)self indexPathForCell:cell];
    if (indexPath != nil) {
        NSInteger row = [(id)self globalRowForRowAtIndexPath:indexPath];
        [[self accessibilityTableViewCellElementAtGlobalRow:row] tableViewCell];
    }
}

/* Element <index>: the index-map range that holds it says row (global row = offset + position in
 * the range) or section header/footer (offset = section). The map is built by
 * -accessibilityElementCount; before that every index answers nil, as on the 3GS. */
- (id)accessibilityElementAtIndex:(NSInteger)index {
    _AXTableViewInternal *data = [self _accessibilityInternalData];
    for (NSValue *key in [data indexMap]) {
        NSRange range = [key rangeValue];
        if ((NSUInteger)(index - (NSInteger)range.location) < range.length) {
            NSDictionary *info = [[data indexMap] objectForKey:key];
            NSString *type = [info objectForKey:@"type"];
            NSInteger offset = [[info objectForKey:@"offset"] integerValue];
            if (type == nil) {
                return nil;
            }
            if ([type isEqualToString:@"row"]) {
                return [self accessibilityTableViewCellElementAtGlobalRow:offset + (index - (NSInteger)range.location)];
            }
            BOOL header = [type isEqualToString:@"header"];
            BOOL footer = [type isEqualToString:@"footer"];
            if (!footer && !header) {
                return nil;
            }
            return [self accessibilityTableViewSectionElementAtSection:offset isHeader:header];
        }
    }
    return nil;
}

/* The cached header or footer element of a section, made on first use. */
- (id)accessibilityTableViewSectionElementAtSection:(NSInteger)section isHeader:(BOOL)isHeader {
    _AXTableViewInternal *data = [self _accessibilityInternalData];
    NSNumber *key = [NSNumber numberWithInteger:section];
    UITableViewSectionElement *element =
        [(isHeader ? [data sectionHeaders] : [data sectionFooters]) objectForKey:key];
    if (element == nil) {
        element = [[UITableViewSectionElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [element setIsHeader:isHeader];
        [element setSection:section];
        [(isHeader ? [data sectionHeaders] : [data sectionFooters]) setObject:element forKey:key];
        [element release];
    }
    return element;
}

/* The cached row element of a global row, keyed by its index path; nil past the last row. */
- (id)accessibilityTableViewCellElementAtGlobalRow:(NSInteger)row {
    _AXTableViewInternal *data = [self _accessibilityInternalData];
    id indexPath = [(id)self indexPathForRowAtGlobalRow:row];
    if (indexPath == nil) {
        return nil;
    }
    UITableViewCellAccessibilityElement *element = [[data children] objectForKey:indexPath];
    if (element == nil) {
        element = [[UITableViewCellAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
        [element setIndexPath:indexPath];
        [[data children] setObject:element forKey:indexPath];
        [element release];
    }
    return element;
}

/* Reordering ends: the rows moved, so drop every element and post LayoutChanged. */
- (void)_endReorderingForCell:(id)cell wasCancelled:(BOOL)cancelled animated:(BOOL)animated {
    [super _endReorderingForCell:cell wasCancelled:cancelled animated:animated];
    [self _accessibilityClearChildren];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* While a row is dragged: a click (reorder sound announcement) each time the target row changes. */
- (void)_reorderPositionChangedForCell:(id)cell {
    id support = [self safeValueForKey:@"_reorderingSupport"];
    id before = [support safeValueForKey:@"_targetIndexPath"];
    [super _reorderPositionChangedForCell:cell];
    if (![before isEqual:[support safeValueForKey:@"_targetIndexPath"]]) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, (void *)kAXAnnouncementTypeReorderSound);
    }
}

/* Index of a row or section element: the start of its index-map range plus its row in the section
 * (rows) or the range start (header/footer); NSNotFound for anything else. */
- (NSInteger)indexOfAccessibilityElement:(id)element {
    _AXTableViewInternal *data = [self _accessibilityInternalData];
    BOOL isRow = [element isKindOfClass:[UITableViewCellAccessibilityElement class]];
    BOOL isSection = [element isKindOfClass:[UITableViewSectionElement class]];
    if (!isSection && !isRow) {
        return NSNotFound;
    }
    for (NSValue *key in [data indexMap]) {
        NSDictionary *info = [[data indexMap] objectForKey:key];
        NSString *type = [info objectForKey:@"type"];
        NSInteger offset = [[info objectForKey:@"offset"] integerValue];
        NSRange range = [key rangeValue];
        if (isSection && offset == [element section]) {
            if ([type isEqualToString:@"header"] && [element isHeader]) {
                return (NSInteger)range.location;
            }
            if ([type isEqualToString:@"footer"] && ![element isHeader]) {
                return (NSInteger)range.location;
            }
        }
        if (isRow && [type isEqualToString:@"row"]) {
            id indexPath = [element indexPath];
            NSInteger globalRow = [(id)self globalRowForRowAtIndexPath:indexPath];
            if ((NSUInteger)(globalRow - offset) < range.length) {
                return [indexPath row] + (NSInteger)range.location;
            }
        }
    }
    return NSNotFound;
}

/* Builds the index map once: per section an optional header element, one range of rows (offset =
 * global row of the first), an optional footer element; the count is cached with it. */
- (NSInteger)accessibilityElementCount {
    _AXTableViewInternal *data = [self _accessibilityInternalData];
    if ([[data indexMap] count] != 0) {
        return [data accessibleElementCount];
    }
    NSInteger sections = [(id)self numberOfSections];
    NSInteger count = 0;
    NSInteger globalRow = 0;
    for (NSInteger section = 0; section != sections; section++) {
        NSInteger rowStart = count;
        if ([(id)self _delegateWantsHeaderForSection:section]) {
            NSMutableDictionary *map = [data indexMap];
            rowStart = count + 1;
            NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:@"header", @"type",
                                               [NSNumber numberWithInteger:section], @"offset", nil];
            [map setObject:info forKey:[NSValue valueWithRange:NSMakeRange(count, 1)]];
        }
        NSInteger rows = [(id)self numberOfRowsInSection:section];
        NSInteger rowEnd = rows + rowStart;
        if (rows > 0) {
            NSMutableDictionary *map = [data indexMap];
            NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:@"row", @"type",
                                               [NSNumber numberWithInteger:globalRow], @"offset", nil];
            [map setObject:info forKey:[NSValue valueWithRange:NSMakeRange(rowStart, rowEnd - rowStart)]];
        }
        count = rowEnd;
        if ([(id)self _delegateWantsFooterForSection:section]) {
            count = rowEnd + 1;
            NSMutableDictionary *map = [data indexMap];
            NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:@"footer", @"type",
                                               [NSNumber numberWithInteger:section], @"offset", nil];
            [map setObject:info forKey:[NSValue valueWithRange:NSMakeRange(rowEnd, 1)]];
        }
        globalRow += rows;
    }
    [data setAccessibleElementCount:count];
    return count;
}

/* Hit test inside the table: supplementary header views (table header), footer views, the section
 * index, then the row under the point (its element hit-tests its children), else the section header
 * or footer under it; the table itself when nothing else is there. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (![self pointInside:point withEvent:event]) {
        return nil;
    }
    [self accessibilityElementCount];
    id hit = [self _accessibilityHitTestSupplementaryViews:[self _accessibilitySupplementaryHeaderViews]
                                                     point:point
                                                 withEvent:event];
    if (hit != nil) {
        return hit;
    }
    hit = [self _accessibilityHitTestSupplementaryViews:[self _accessibilitySupplementaryFooterViews]
                                                  point:point
                                              withEvent:event];
    if (hit != nil) {
        return hit;
    }
    id index = [self safeValueForKey:@"_index"];
    if (index != nil) {
        CGPoint indexPoint = [index convertPoint:point fromView:self];
        id indexHit = [index _accessibilityHitTest:indexPoint withEvent:event];
        if (indexHit == index) {
            return indexHit;
        }
    }
    id indexPath = [(id)self indexPathForRowAtPoint:point];
    NSInteger globalRow = [(id)self globalRowForRowAtIndexPath:indexPath];
    if (indexPath != nil) {
        if ([(id)self cellForRowAtIndexPath:indexPath] == nil) {
            return self;
        }
        if (globalRow == NSNotFound) {
            return nil;
        }
        id element = [self accessibilityTableViewCellElementAtGlobalRow:globalRow];
        [element accessibilityUpdateChildrenFrames];
        if (element == nil) {
            return nil;
        }
        return [element _accessibilityHitTest:point withEvent:event];
    }
    NSInteger sections = [(id)self numberOfSections];
    NSInteger section = 0;
    for (; section < sections; section++) {
        if (CGRectContainsPoint([(id)self rectForSection:section], point)) {
            break;
        }
    }
    if (section == sections) {
        return self;
    }
    if (CGRectContainsPoint([(id)self rectForHeaderInSection:section], point)) {
        hit = [[self accessibilityTableViewSectionElementAtSection:section isHeader:YES] _accessibilityHitTest:point
                                                                                                    withEvent:event];
        if (hit != nil) {
            return hit;
        }
    }
    if (!CGRectContainsPoint([(id)self rectForFooterInSection:section], point)) {
        return self;
    }
    hit = [[self accessibilityTableViewSectionElementAtSection:section isHeader:NO] _accessibilityHitTest:point
                                                                                                withEvent:event];
    return (hit != nil) ? hit : self;
}

- (id)_accessibilityHeaderElement {
    return [self safeValueForKey:@"tableHeaderView"];
}

- (id)_accessibilityFooterElement {
    return [self safeValueForKey:@"tableFooterView"];
}

/* VOT2G: the 3GS removes the observer for UIDeviceOrientationDidChangeNotification here, but
 * -initWithFrame:style: below registered it for UIApplicationDidChangeStatusBarOrientationNotification,
 * so that registration outlived the table (a rotation after the table is freed would message freed
 * memory unless UIKit's own dealloc removes all of the table's observers). The 3GS call is kept and
 * the matching name is removed too; removing an observer that is not registered does nothing. */
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:UIDeviceOrientationDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIApplicationDidChangeStatusBarOrientationNotification
                                                  object:nil];
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* The table is an element (labelled "empty table") only when it has no elements. */
- (BOOL)isAccessibilityElement {
    return [self accessibilityElementCount] == 0;
}

/* Re-places the children of every visible row. 3GS quirk kept: the section loops enumerate the
 * dictionaries, that is their NSNumber keys, so the message goes to the keys, where
 * NSObject (AXTableChildren) answers it with nothing (the section elements' own method is empty too). */
- (void)_accessibilityUpdateVisibleCellFrames {
    for (id indexPath in [self safeValueForKey:@"indexPathsForVisibleRows"]) {
        NSInteger row = [(id)self globalRowForRowAtIndexPath:indexPath];
        [[self accessibilityTableViewCellElementAtGlobalRow:row] accessibilityUpdateChildrenFrames];
    }
    _AXTableViewInternal *data = [self _accessibilityInternalData];
    for (id key in [data sectionHeaders]) {
        [key accessibilityUpdateChildrenFrames];
    }
    for (id key in [data sectionFooters]) {
        [key accessibilityUpdateChildrenFrames];
    }
}

- (void)accessibilityUpdateVisibleCellFrames {
    [self performSelector:@selector(_accessibilityUpdateVisibleCellFrames) withObject:nil afterDelay:0.0];
}

/* The table's frame minus the part a visible table header covers on screen, on the side the header
 * sits for the status bar orientation. 3GS quirks kept: the cut is the whole-number distance between
 * the edges, and in orientations 2 and 4 the origin moves to the header's far edge. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    id header = [self _accessibilityHeaderElement];
    if ([header alpha] > 0.0f) {
        CGRect headerFrame = [header accessibilityFrame];
        CGSize screen = GSMainScreenSize();
        CGRect onScreen = CGRectIntersection(CGRectMake(0.0f, 0.0f, screen.width, screen.height), headerFrame);
        if (!(onScreen.size.width < 1.0f) && !(onScreen.size.height < 1.0f)) {
            switch ([UIApp statusBarOrientation]) {
            case 1: {
                CGFloat edge = CGRectGetMaxY(headerFrame);
                CGFloat delta = frame.origin.y - edge;
                frame.origin.y = edge;
                frame.size.height -= (float)abs((int)delta);
                break;
            }
            case 2: {
                CGFloat edge = CGRectGetMinY(headerFrame);
                CGFloat delta = CGRectGetMaxY(frame) - edge;
                frame.origin.y = edge;
                frame.size.height -= (float)abs((int)delta);
                break;
            }
            case 3: {
                CGFloat edge = CGRectGetMaxX(headerFrame);
                CGFloat delta = frame.origin.x - edge;
                frame.origin.x = edge;
                frame.size.width -= (float)abs((int)delta);
                break;
            }
            case 4: {
                CGFloat edge = CGRectGetMinX(headerFrame);
                CGFloat delta = CGRectGetMaxX(frame) - edge;
                frame.origin.x = edge;
                frame.size.width -= (float)abs((int)delta);
                break;
            }
            default:
                break;
            }
        }
    }
    return frame;
}

- (id)_accessibilityInternalData {
    id data = UIAccessibilityObjectIvarForKey(self);
    if (data == nil) {
        data = [[_AXTableViewInternal allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(data, self);
        [data release];
    }
    return data;
}

/* Drops every row and section element and the index map; vot re-reads the table. */
- (void)_accessibilityClearChildren {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* A cell for an index path that is not on screen, made with reuse switched off. */
- (id)accessibilityCellForRowAtIndexPath:(id)indexPath {
    if (indexPath == nil) {
        return nil;
    }
    if ((NSUInteger)[indexPath section] >= (NSUInteger)[(id)self numberOfSections]) {
        return nil;
    }
    if ((NSUInteger)[indexPath row] >= (NSUInteger)[(id)self numberOfRowsInSection:[indexPath section]]) {
        return nil;
    }
    [self setReusableCellsEnabled:NO];
    id cell = [(id)self _createPreparedCellForRowAtIndexPath:indexPath];
    [self setReusableCellsEnabled:YES];
    return cell;
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    [super setEditing:editing animated:animated];
    [self _accessibilityClearChildren];
}

/* While the accessibility server runs no cell is ever reused, so every row keeps its own cell and
 * its row element stays bound to it (3GS behaviour; it costs memory in long tables). */
- (id)dequeueReusableCellWithIdentifier:(id)identifier {
    (void)identifier;
    return nil;
}

/* With accessibility on, a table header never hides itself. */
- (void)setTableHeaderViewShouldAutoHide:(BOOL)autoHide {
    if (_UIAccessibilityIsEnabled()) {
        [super setTableHeaderViewShouldAutoHide:NO];
    } else {
        [super setTableHeaderViewShouldAutoHide:autoHide];
    }
}

- (void)setReusableCellsEnabled:(BOOL)enabled {
    [UIAccessibilityObjectIvarForKey(self) setReusableCellsEnabled:enabled];
}

- (void)reloadData {
    [super reloadData];
    id data = UIAccessibilityObjectIvarForKey(self);
    if (data != nil && [[data children] count] != 0) {
        [self _accessibilityClearChildren];
    }
}

- (void)reloadRowsAtIndexPaths:(NSArray *)indexPaths withRowAnimation:(int)animation {
    [super reloadRowsAtIndexPaths:indexPaths withRowAnimation:animation];
    [self _accessibilityClearChildren];
}

- (void)deleteRowsAtIndexPaths:(NSArray *)indexPaths withRowAnimation:(int)animation {
    [super deleteRowsAtIndexPaths:indexPaths withRowAnimation:animation];
    [self _accessibilityClearChildren];
}

- (void)insertRowsAtIndexPaths:(NSArray *)indexPaths withRowAnimation:(int)animation {
    [super insertRowsAtIndexPaths:indexPaths withRowAnimation:animation];
    [self _accessibilityClearChildren];
}

- (void)reloadSections:(id)sections withRowAnimation:(int)animation {
    [super reloadSections:sections withRowAnimation:animation];
    [self _accessibilityClearChildren];
}

- (void)deleteSections:(id)sections withRowAnimation:(int)animation {
    [super deleteSections:sections withRowAnimation:animation];
    [self _accessibilityClearChildren];
}

- (void)insertSections:(id)sections withRowAnimation:(int)animation {
    [super insertSections:sections withRowAnimation:animation];
    [self _accessibilityClearChildren];
}

- (NSArray *)_accessibilitySupplementaryFooterViews {
    id footer = [self _accessibilityFooterElement];
    return (footer != nil) ? [NSArray arrayWithObject:footer] : nil;
}

- (NSArray *)_accessibilitySupplementaryHeaderViews {
    id header = [self _accessibilityHeaderElement];
    return (header != nil) ? [NSArray arrayWithObject:header] : nil;
}

/* Added by this category (the 2G UIKit has no -[UITableView _handleDeviceOrientationChange:]; only
 * UIWindow has one) for the observer -initWithFrame:style: registers: after a status bar rotation the
 * elements are rebuilt, without a LayoutChanged of their own. */
- (void)_handleDeviceOrientationChange:(id)notification {
    (void)notification;
    _UIAccessibilityIgnoreNextNotification(UIAccessibilityLayoutChangedNotification);
    [self _accessibilityClearChildren];
}

- (id)initWithFrame:(CGRect)frame style:(int)style {
    id table = [super initWithFrame:frame style:style];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_handleDeviceOrientationChange:)
                                                 name:UIApplicationDidChangeStatusBarOrientationNotification
                                               object:nil];
    return table;
}

@end

/* ======================================================================================== */
/* ---- UITableViewCell ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UITableViewCellAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableViewCellAccessibility, @"UITableViewCell")

/* -_accessibilityChildren looks the edit and delete-confirmation control classes up once by name. */
static Class _DeleteSwitchClass = Nil;
static Class _DeleteConfirmClass = Nil;

@implementation UITableViewCellAccessibility (SafeCategory)

/* A cell is a container, never an element itself. */
- (BOOL)isAccessibilityElement {
    return NO;
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    NSArray *children = [self _accessibilityChildren];
    if (index < 0 || (NSUInteger)index >= [children count]) {
        return nil;
    }
    return [children objectAtIndex:index];
}

/* Index of a child, or of the mock view standing for a view. */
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
    return NSNotFound;
}

- (NSInteger)accessibilityElementCount {
    return [[self _accessibilityChildren] count];
}

- (void)deleteConfirmationControlWasCancelled:(id)control {
    [super deleteConfirmationControlWasCancelled:control];
    [self _accessibilityUpdateRemoveControl];
}

- (void)deleteConfirmationControlWasClicked:(id)control {
    [super deleteConfirmationControlWasClicked:control];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)editControlWasClicked:(id)control {
    [super editControlWasClicked:control];
    [self _accessibilityUpdateRemoveControl];
}

/* The cell's children, built once and cached (rebuilt when the edit control appeared or went away):
 * the text element (label from -_accessibilityRetrieveTableViewCellText, else the texts of the UILabel
 * subviews joined with ", "; value, traits and hint from the cell), one mock view per accessible
 * subview or accessibility container among the cell's and content view's subviews (a plain view is
 * looked into, its subviews in geometric order), the edit and delete-confirmation controls, and the
 * detail disclosure button. All of them have the row element (mock parent) as their container. */
- (id)_accessibilityChildren {
    if (_DeleteSwitchClass == Nil) {
        _DeleteSwitchClass = NSClassFromString(@"UITableViewCellEditControl");
        _DeleteConfirmClass = NSClassFromString(@"UITableViewCellDeleteConfirmationControl");
    }
    _AXTableViewCellInternal *data = [self _accessibilityInternalData];
    if ([data->children count] != 0) {
        if ([self _accessibilityIsRemoveControlVisible]) {
            if (data->removeMinusButton != nil) {
                return data->children;
            }
        } else if (data->removeMinusButton == nil) {
            return data->children;
        }
        /* the edit control came or went: start again, keeping the mock parent */
        id parent = data->mockParent;
        [self _accessibilityClearChildren];
        data = [self _accessibilityInternalData];
        data->mockParent = parent;
    }
    id container = [self accessibilityContainer];
    if (data->mockParent == nil) {
        if ([container isKindOfClass:[UITableView class]]) {
            [container accessibilityFindMockParentForTableViewCell:self];
            data = UIAccessibilityObjectIvarForKey(self);
            if (data->mockParent == nil) {
                return nil;
            }
        } else if (data->mockParent == nil) {
            data->mockParent = (id)self;
        }
    }
    CGRect parentFrame = [data->mockParent accessibilityFrame];
    id hint = [self accessibilityHint];
    id cellText = [self _accessibilityRetrieveTableViewCellText];
    UITableTextAccessibilityElement *textElement = data->text;
    if (textElement == nil) {
        textElement = [[[UITableTextAccessibilityElement allocWithZone:NULL]
            initWithAccessibilityContainer:data->mockParent] autorelease];
    } else {
        [textElement setAccessibilityLabel:nil];
    }
    [data->mockParent registerMockChild:textElement];
    BOOL hasText;
    if ([cellText length] != 0) {
        [textElement setAccessibilityLabel:cellText];
        [textElement setTextDelegate:self selector:@selector(_accessibilityRetrieveTableViewCellText)];
        [textElement setAccessibilityValue:[self accessibilityValue]];
        [textElement setAccessibilityTraits:[self accessibilityTraits]];
        [textElement setAttributeDelegate:self];
        hasText = YES;
    } else {
        [textElement setAttributeDelegate:self];
        hasText = NO;
    }
    NSArray *oldMocks = [data->mockSubviews copyWithZone:NULL];
    [data->mockSubviews removeAllObjects];
    NSMutableArray *subviews = [[self safeValueForKey:@"subviews"] mutableCopyWithZone:NULL];
    id contentView = [self safeValueForKey:@"contentView"];
    for (id view in [contentView subviews]) {
        if ([subviews indexOfObjectIdenticalTo:view] == NSNotFound) {
            [subviews addObject:view];
        }
    }
    NSUInteger textIndex = [data->children count];
    [[self safeValueForKey:@"accessoryType"] intValue]; /* read and unused on the 3GS */
    id accessoryView = [self safeValueForKey:@"_accessoryView"];
    [subviews sortUsingSelector:@selector(accessibilityCompareGeometry:)];
    id removeConfirmationButton = [[self safeValueForKey:@"_removeControl"] safeValueForKey:@"_removeConfirmationButton"];
    BOOL labelAppended = NO;
    NSUInteger reuseIndex = 0;
    /* [subviews count] is re-read on every pass: plain views append their subviews. */
    for (NSUInteger i = 0; i < [subviews count]; i++) {
        id view = [subviews objectAtIndex:i];
        if (view == removeConfirmationButton) {
            continue;
        }
        if ([view isKindOfClass:[UIRemoveControl class]] || [view isKindOfClass:_DeleteSwitchClass] ||
            [view isKindOfClass:_DeleteConfirmClass] || view == accessoryView) {
            continue;
        }
        if ([view isKindOfClass:[UILabel class]]) {
            if (hasText) {
                continue;
            }
            NSString *labelText = [view text];
            if ([labelText length] == 0) {
                continue;
            }
            if ([[textElement accessibilityLabel] length] != 0) {
                [textElement setAccessibilityLabel:[[textElement accessibilityLabel] stringByAppendingFormat:@", %@",
                                                                                                           labelText]];
            } else {
                [textElement setAccessibilityLabel:labelText];
            }
            labelAppended = YES;
            continue;
        }
        if ([view isAccessibilityElement] && [view alpha] > 0.0f) {
            id mock = nil;
            if (reuseIndex < [oldMocks count]) {
                mock = [oldMocks objectAtIndex:reuseIndex];
            }
            if (mock == nil) {
                mock = [[UIAccessibilityElementMockView allocWithZone:NULL] initWithAccessibilityContainer:data->mockParent];
                [data->children addObject:mock];
                [mock release];
                [data->mockParent registerMockChild:mock];
            }
            /* 3GS quirk kept: a reused mock view gets its new view but is not added to the children. */
            [mock setView:view];
            [data->mockSubviews addObject:mock];
            reuseIndex++;
            continue;
        }
        if ([view isAccessibilityElement]) {
            continue;
        }
        NSInteger count = [view accessibilityElementCount];
        if ((NSUInteger)(count - 1) <= 0x7ffffffdU) {
            /* an accessibility container (1 .. NSNotFound-1 elements) */
            id mock = [[UIAccessibilityElementMockView allocWithZone:NULL] initWithAccessibilityContainer:data->mockParent];
            [mock setIsAccessibilityElement:NO];
            [mock setView:view];
            [data->children addObject:mock];
            [data->mockParent registerMockChild:mock];
            [data->mockSubviews addObject:mock];
            [mock release];
        } else {
            for (id subview in [[view subviews] sortedArrayUsingSelector:@selector(accessibilityCompareGeometry:)]) {
                if ([subviews indexOfObjectIdenticalTo:subview] == NSNotFound) {
                    [subviews addObject:subview];
                }
            }
        }
    }
    [subviews release];
    [oldMocks release];
    int orientation = [UIApp orientation];
    if (labelAppended || hasText) {
        [textElement setAccessibilityFrame:parentFrame];
        if (textIndex == [data->children count]) {
            [data->children addObject:textElement];
        } else {
            [data->children insertObject:textElement atIndex:textIndex];
        }
        data->text = textElement;
        [textElement setAccessibilityHint:hint];
    }
    [self _accessibilityHandleRemoveSwitch];
    [self _accessibilityHandleRemoveConfirm];
    /* A detail disclosure button (accessory type 2) gets its own element; the text element is
     * narrowed by its width (its height in landscape, frames being in device coordinates). */
    if ([[self safeValueForKey:@"accessoryType"] intValue] == 2) {
        id accessory = [self _currentAccessoryView:NO];
        if (accessory != nil) {
            id element = data->accessoryButton;
            if (element == nil) {
                element = [[[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:data->mockParent]
                    autorelease];
            }
            [element setAccessibilityLabel:[accessory accessibilityLabel]];
            [element setAccessibilityTraits:[accessory accessibilityTraits]];
            [element setAccessibilityFrame:[accessory accessibilityFrame]];
            [data->children addObject:element];
            data->accessoryButton = element;
            [data->mockParent registerMockChild:element];
            BOOL landscape = (orientation == -90 || orientation == 90);
            CGRect accessoryFrame = [element accessibilityFrame];
            CGFloat cut = (landscape ? accessoryFrame.size.height : accessoryFrame.size.width) + 0.0f;
            if (cut > 0.0f && data->text != nil) {
                CGRect textFrame = [data->text accessibilityFrame];
                if (landscape) {
                    textFrame.size.height -= cut;
                } else {
                    textFrame.size.width -= cut;
                }
                [data->text setAccessibilityFrame:textFrame];
            }
        }
    }
    return data->children;
}

/* The cell's text: a user-set label, else -accessibilityTableViewCellText (UIAccessibility's NSObject
 * default answers nil), else the cell's own label when it is not an element, else its text. */
- (id)_accessibilityRetrieveTableViewCellText {
    if ([self accessibilityUserDefinedLabel] != nil) {
        return [self accessibilityUserDefinedLabel];
    }
    id cellText = [self safeValueForKey:@"accessibilityTableViewCellText"];
    if ([cellText length] == 0 && ![self isAccessibilityElement]) {
        cellText = [self accessibilityLabel];
    }
    if ([cellText length] == 0) {
        cellText = [self safeValueForKey:@"text"];
    }
    return cellText;
}

/* Hit test among the children: the smallest child whose frame holds the point; when none does and
 * the cell is in a table view, the last child with a non-negative size. A container child is then
 * asked in turn (in view coordinates when it is a view or mock view). */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (event != nil) {
        point = _UIAccessibilityScreenPointForEvent(event);
    }
    float minWidth = 3.4028235e38f; /* FLT_MAX */
    float minHeight = 3.4028235e38f;
    CGSize zero = CGSizeZero;
    id best = nil;
    id last = nil;
    for (id child in [self _accessibilityChildren]) {
        CGRect frame = [child accessibilityFrame];
        float width = frame.size.width;
        float height = frame.size.height;
        if (CGRectContainsPoint(frame, point) && !(minWidth < width) && minHeight >= height) {
            minHeight = height;
            best = child;
            minWidth = width;
        }
        if (!(width < zero.width) && height >= zero.height) {
            last = child;
        }
    }
    if (best == nil) {
        if (![[self safeValueForKey:@"superview"] isKindOfClass:[UITableView class]]) {
            return nil;
        }
        if (last == nil) {
            return nil;
        }
        best = last;
    }
    if ([best isAccessibilityElement]) {
        return best;
    }
    if ([best isKindOfClass:[UIView class]] || [best isKindOfClass:[UIAccessibilityElementMockView class]]) {
        point = [self convertPoint:point fromView:nil];
    }
    id hit = [best _accessibilityHitTest:point withEvent:event];
    return (hit != nil) ? hit : best;
}

- (void)_accessibilityUpdateRemoveControl {
    [self _accessibilityHandleRemoveSwitch];
    [self _accessibilityHandleRemoveConfirm];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* The "Delete" confirmation control: while it shows, a mock view of it is added to the children and
 * the text element gives up the room it takes (width; height in landscape); when it goes, the room
 * is given back and the mock view removed. */
- (void)_accessibilityHandleRemoveConfirm {
    _AXTableViewCellInternal *data = [self _accessibilityInternalData];
    if ([self _accessibilityIsRemoveConfirmVisible]) {
        id control = [[self safeValueForKey:@"_editingData"] safeValueForKey:@"_deleteConfirmationControl"];
        if (data->removeConfirmButton != nil) {
            [data->removeConfirmButton setView:control];
            return;
        }
        UIAccessibilityElementMockView *mock =
            [[UIAccessibilityElementMockView allocWithZone:NULL] initWithAccessibilityContainer:data->mockParent];
        if (mock == nil) {
            return;
        }
        [data->children addObject:mock];
        [mock release];
        data->removeConfirmButton = mock;
        [mock setView:control];
        if (data->text != nil) {
            CGRect textFrame = [data->text accessibilityFrame];
            if ([UIApp orientation] == -90 || [UIApp orientation] == 90) {
                textFrame.size.height -= [mock accessibilityFrame].size.height;
            } else {
                textFrame.size.width -= [mock accessibilityFrame].size.width;
            }
            [data->text setAccessibilityFrame:textFrame];
        }
        return;
    }
    if (data->removeConfirmButton == nil) {
        return;
    }
    if (data->text != nil) {
        CGRect textFrame = [data->text accessibilityFrame];
        if ([UIApp orientation] == -90 || [UIApp orientation] == 90) {
            textFrame.size.height += [data->removeConfirmButton accessibilityFrame].size.height;
        } else {
            textFrame.size.width += [data->removeConfirmButton accessibilityFrame].size.width;
        }
        [data->text setAccessibilityFrame:textFrame];
    }
    [data->children removeObjectIdenticalTo:data->removeConfirmButton];
    data->removeConfirmButton = nil;
}

/* The edit control (the red minus or green plus): while it shows, a mock view of it becomes the first
 * child and the text element moves past it (x and width; y and height in landscape); when it goes,
 * the text element gets the room back and the mock view is removed. */
- (void)_accessibilityHandleRemoveSwitch {
    _AXTableViewCellInternal *data = [self _accessibilityInternalData];
    if ([self _accessibilityIsRemoveControlVisible]) {
        id control = [[self safeValueForKey:@"_editingData"] safeValueForKey:@"_editControl"];
        if (data->removeMinusButton != nil) {
            [data->removeMinusButton setView:control];
            return;
        }
        UIAccessibilityElementMockView *mock =
            [[UIAccessibilityElementMockView allocWithZone:NULL] initWithAccessibilityContainer:data->mockParent];
        if (mock == nil) {
            return;
        }
        if ([data->children count] == 0) {
            [data->children addObject:mock];
        } else {
            [data->children insertObject:mock atIndex:0];
        }
        [mock release];
        data->removeMinusButton = mock;
        [mock setView:control];
        if (data->text != nil) {
            CGRect textFrame = [data->text accessibilityFrame];
            if ([UIApp orientation] == -90 || [UIApp orientation] == 90) {
                textFrame.size.height -= [mock accessibilityFrame].size.height;
                textFrame.origin.y += [mock accessibilityFrame].size.height;
            } else {
                textFrame.size.width -= [mock accessibilityFrame].size.width;
                textFrame.origin.x += [mock accessibilityFrame].size.width;
            }
            [data->text setAccessibilityFrame:textFrame];
        }
        return;
    }
    /* VOT2G: the 3GS adjusts the text frame here without checking that a minus-button element
     * exists, so in the common case (no edit control was ever shown) it adds the frame of
     * [nil accessibilityFrame], which objc_msgSend_stret leaves as whatever was on the stack. The
     * adjustment is made only when the element exists, which is what giving the room back means. */
    if (data->text != nil && data->removeMinusButton != nil) {
        CGRect textFrame = [data->text accessibilityFrame];
        if ([UIApp orientation] == -90 || [UIApp orientation] == 90) {
            textFrame.size.height += [data->removeMinusButton accessibilityFrame].size.height;
            textFrame.origin.y -= [data->removeMinusButton accessibilityFrame].size.height;
        } else {
            textFrame.size.width += [data->removeMinusButton accessibilityFrame].size.width;
            textFrame.origin.x -= [data->removeMinusButton accessibilityFrame].size.width;
        }
        [data->text setAccessibilityFrame:textFrame];
    }
    [data->children removeObjectIdenticalTo:data->removeMinusButton];
    data->removeMinusButton = nil;
}

- (BOOL)_accessibilityIsRemoveConfirmVisible {
    return [[self safeValueForKey:@"showingDeleteConfirmation"] boolValue];
}

- (BOOL)_accessibilityIsRemoveControlVisible {
    id editControl = [[self safeValueForKey:@"_editingData"] safeValueForKey:@"_editControl"];
    return [[self safeValueForKey:@"subviews"] containsObject:editControl];
}

- (id)_accessibilityIndexPath {
    _AXTableViewCellInternal *data = [self _accessibilityInternalData];
    return [data->mockParent indexPath];
}

- (void)_setAccessibilityMockParent:(id)parent {
    _AXTableViewCellInternal *data = [self _accessibilityInternalData];
    data->mockParent = parent;
}

- (id)_accessibilityMockParent {
    _AXTableViewCellInternal *data = [self _accessibilityInternalData];
    return data->mockParent;
}

- (id)_accessibilityInternalData {
    id data = UIAccessibilityObjectIvarForKey(self);
    if (data == nil) {
        data = [[_AXTableViewCellInternal allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(data, self);
        [data release];
    }
    return data;
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* A row element moved to this cell from <cell>: the text element and the detail disclosure element
 * move along (re-pointed at this cell), and so do the other children when the old cell had only
 * those (no text, no mock views); then the children are rebuilt for this cell. */
- (void)_accessibilityReuseChildren:(id)cell forMockParent:(id)parent {
    _AXTableViewCellInternal *data = [self _accessibilityInternalData];
    data->mockParent = parent;
    if (cell == self) {
        return;
    }
    _AXTableViewCellInternal *old = UIAccessibilityObjectIvarForKey(cell);
    if (old == nil) {
        return;
    }
    [data->children removeAllObjects];
    data->removeConfirmButton = nil;
    data->removeMinusButton = nil;
    data->text = [[old->text retain] autorelease];
    [data->text setTextDelegate:self];
    [parent registerMockChild:data->text];
    data->accessoryButton = [[old->accessoryButton retain] autorelease];
    [parent registerMockChild:data->accessoryButton];
    if (old->text == nil && [old->children count] != 0 && [old->mockSubviews count] == 0) {
        [data->children addObjectsFromArray:old->children];
        for (id child in data->children) {
            [child setAccessibilityContainer:parent];
            [parent registerMockChild:child];
        }
        [old->children removeAllObjects];
    }
    [self _accessibilityChildren];
}

- (void)_accessibilityClearChildren {
    _AXTableViewCellInternal *data = [self _accessibilityInternalData];
    [data->mockParent unregisterAllChildren];
    [data->children removeAllObjects];
    [data->mockSubviews removeAllObjects];
    data->removeConfirmButton = nil;
    data->removeMinusButton = nil;
    data->accessoryButton = nil;
    data->text = nil;
}

/* The cell's traits plus Selected (selected, or a checkmark accessory), Button (a disclosure
 * indicator while editing) and Highlighted. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ([[self safeValueForKey:@"isSelected"] boolValue] || [[self safeValueForKey:@"accessoryType"] intValue] == 3) {
        traits |= UIAccessibilityTraitSelected;
    }
    if ([[self safeValueForKey:@"editingAccessoryType"] intValue] == 1) {
        traits |= UIAccessibilityTraitButton;
    }
    if ([[self safeValueForKey:@"isHighlighted"] boolValue]) {
        traits |= UIAccessibilityTraitHighlighted;
    }
    return traits;
}

/* The row element registers its children with itself (below); a cell standing as its own mock
 * parent ignores the calls. */
- (void)unregisterMockChild:(id)child {
    (void)child;
}

- (void)registerMockChild:(id)child {
    (void)child;
}

@end

/* ======================================================================================== */
/* ---- UITableViewCellAccessibilityElement: the element of one table row ---- */

@implementation UITableViewCellAccessibilityElement

@dynamic realTableViewCell;
@synthesize tableViewCell = _tableViewCell;
@synthesize indexPath = _indexPath;

- (BOOL)_accessibilityHasTextOperations {
    return [[self tableViewCell] _accessibilityHasTextOperations];
}

- (void)_accessibilitySelectAll {
    [[self tableViewCell] _accessibilitySelectAll];
}

- (void)_accessibilityPaste {
    [[self tableViewCell] _accessibilityPaste];
}

- (void)_accessibilitySelect {
    [[self tableViewCell] _accessibilitySelect];
}

- (void)_accessibilityCut {
    [[self tableViewCell] _accessibilityCut];
}

- (void)_accessibilityCopy {
    [[self tableViewCell] _accessibilityCopy];
}

- (id)_accessibilityTextOperations {
    return [[self tableViewCell] _accessibilityTextOperations];
}

- (id)_accessibilityTextViewTextOperationResponder {
    return [[self tableViewCell] _accessibilityTextViewTextOperationResponder];
}

/* Moves the cell's children to where the cell is now: each child's x (landscape) or y is the cell's
 * plus the offset it had inside the cell (-initialYOffset). */
- (void)accessibilityUpdateChildrenFrames {
    CGRect cellFrame = [[self tableViewCell] accessibilityFrame];
    int orientation = [UIApp orientation];
    NSInteger count = [self accessibilityElementCount];
    for (NSInteger i = 0; i != count; i++) {
        id child = [self accessibilityElementAtIndex:i];
        if ([child isKindOfClass:[UIAccessibilityElement class]]) {
            CGRect frame = [child accessibilityFrame];
            if (orientation == 90 || orientation == -90) {
                frame.origin.x = cellFrame.origin.x + [child initialYOffset];
            } else {
                frame.origin.y = cellFrame.origin.y + [child initialYOffset];
            }
            [child setAccessibilityFrame:frame];
        }
    }
}

/* Scrolls the row to the middle of the table when it is within two rows of either end of the
 * visible rows (the first row of the table to its top, past a content inset). */
- (void)accessibilityScrollToVisible {
    id table = [self accessibilityContainer];
    NSArray *visible = [table indexPathsForVisibleRows];
    NSUInteger position = [visible indexOfObject:_indexPath];
    NSUInteger count = [visible count];
    if ((position <= 1 || position >= count - 2) && count != 1) {
        UIKAXEdgeInsets inset = [table contentInset];
        if ([_indexPath row] == 0 && [_indexPath section] == 0 && inset.top != 0.0f) {
            CGRect rect = [table rectForRowAtIndexPath:_indexPath];
            rect.origin.y -= inset.top;
            [table scrollRectToVisible:rect animated:NO];
        } else {
            [table scrollToRowAtIndexPath:_indexPath atScrollPosition:2 animated:NO];
        }
        [table accessibilityUpdateVisibleCellFrames];
    }
}

- (NSString *)description {
    return [NSString stringWithFormat:@"[%@] %@) %@ - %@", [self class], [self tableViewCell], [self indexPath],
                                      [self accessibilityLabel]];
}

/* An element row answers itself; otherwise the cell's hit test, whose element is adopted. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if ([self isAccessibilityElement]) {
        return self;
    }
    id hit = [[self tableViewCell] _accessibilityHitTest:point withEvent:event];
    if ([hit isKindOfClass:[UIAccessibilityElement class]] && [hit accessibilityContainer] != self) {
        [[hit retain] autorelease];
        [hit setAccessibilityContainer:self];
    }
    return hit;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[self tableViewCell] indexOfAccessibilityElement:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    id element = [[self tableViewCell] accessibilityElementAtIndex:index];
    BOOL isElementObject = [element isKindOfClass:[UIAccessibilityElement class]];
    if ([element isAccessibilityElement]) {
        if (!isElementObject) {
            return element;
        }
        /* a stored child standing for a subview takes the subview's current attributes */
        if ([element representsSubview]) {
            id cell = [self realTableViewCell];
            if (cell != nil) {
                NSArray *views = [[cell safeValueForKey:@"subviews"]
                    arrayByAddingObjectsFromArray:[[cell safeValueForKey:@"contentView"] subviews]];
                for (id view in views) {
                    if ([element elementMatchesSubview:view]) {
                        if (view != nil) {
                            [element setAccessibilityLabel:[view accessibilityLabel]];
                            [element setAccessibilityValue:[view accessibilityValue]];
                            [element setAccessibilityFrame:[view accessibilityFrame]];
                            [element setAccessibilityTraits:[view accessibilityTraits]];
                        }
                        break;
                    }
                }
            }
        }
    } else if (!isElementObject) {
        return element;
    }
    if ([element accessibilityContainer] != self) {
        [[element retain] autorelease];
        [element setAccessibilityContainer:self];
    }
    return element;
}

- (NSInteger)accessibilityElementCount {
    return [[self tableViewCell] accessibilityElementCount];
}

- (BOOL)isAccessibilityElement {
    return [[self tableViewCell] isAccessibilityElement];
}

/* The row's rectangle in device coordinates, CGRectZero while no live cell shows the row. */
- (CGRect)accessibilityFrame {
    if (_indexPath == nil || [self realTableViewCell] == nil) {
        return CGRectZero;
    }
    id table = [self accessibilityContainer];
    CGRect rect = [table rectForRowAtIndexPath:_indexPath];
    id window = [table window];
    rect = [table convertRect:rect toView:window];
    rect = [window convertRect:rect toWindow:nil];
    return CGRectIntegral(rect);
}

- (NSString *)accessibilityHint {
    return [[self tableViewCell] accessibilityHint];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [[self tableViewCell] accessibilityTraits];
}

- (NSString *)accessibilityValue {
    return [[self tableViewCell] accessibilityValue];
}

- (NSString *)accessibilityLabel {
    return [[self tableViewCell] accessibilityLabel];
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

/* The element remembers the children it vends so it can detach them (-unregisterAllChildren);
 * a child taken over from another row element is unregistered there first. */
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

- (void)dealloc {
    [self unregisterAllChildren];
    UIAccessibilitySetObjectIvarForKey(NULL, _tableViewCell);
    [_tableViewCell release];
    _tableViewCell = nil;
    [_indexPath release];
    _indexPath = nil;
    [super dealloc];
}

/* The cell bound to this row: the table's live cell when the row is on screen (taking the children
 * over from the cell it had, or starting the live cell's data afresh), else a prepared off-screen
 * cell made once and taken out of the view hierarchy. */
- (id)tableViewCell {
    id realCell = [self realTableViewCell];
    if (realCell == nil) {
        if (_tableViewCell == nil) {
            _tableViewCell = [[[self accessibilityContainer] accessibilityCellForRowAtIndexPath:_indexPath] retain];
            [_tableViewCell _setAccessibilityMockParent:self];
            [_tableViewCell removeFromSuperview];
        }
        _usingRealTableViewCell = NO;
        return _tableViewCell;
    }
    if (realCell == _tableViewCell && [[realCell _accessibilityIndexPath] isEqual:_indexPath]) {
        return _tableViewCell;
    }
    id oldCell = [_tableViewCell retain];
    [self setTableViewCell:realCell];
    if (oldCell == nil) {
        UIAccessibilitySetObjectIvarForKey(NULL, realCell);
        [realCell _setAccessibilityMockParent:self];
    } else {
        [realCell _accessibilityReuseChildren:oldCell forMockParent:self];
        if (oldCell != _tableViewCell) {
            UIAccessibilitySetObjectIvarForKey(NULL, oldCell);
        }
    }
    [oldCell release];
    _usingRealTableViewCell = YES;
    return _tableViewCell;
}

- (id)realTableViewCell {
    return [[self accessibilityContainer] cellForRowAtIndexPath:_indexPath];
}

@end

/* ======================================================================================== */
/* ---- UITableViewSectionElement: a section header or footer ---- */

@implementation UITableViewSectionElement

@synthesize isHeader = _isHeader;
@synthesize section = _section;

- (NSString *)description {
    return [NSString stringWithFormat:@"[%@] section: %d (isHeader: %d)", [self class], [self section],
                                      (int)[self isHeader]];
}

/* The child under the point, or nil. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(UIEvent *)event {
    NSArray *children = [self accessibilityChildren];
    CGPoint screenPoint = _UIAccessibilityScreenPointForEvent(event);
    (void)point;
    for (id child in children) {
        if (CGRectContainsPoint([child accessibilityFrame], screenPoint)) {
            return child;
        }
    }
    return nil;
}

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return [[self accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self accessibilityChildren] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return [[self accessibilityChildren] count];
}

/* Enumerates the children and does nothing with them (3GS). */
- (void)accessibilityUpdateChildrenFrames {
    for (id child in _children) {
        (void)child;
    }
}

/* Scrolls the section's first row to the middle. */
- (void)accessibilityScrollToVisible {
    id table = [self accessibilityContainer];
    id indexPath = [NSIndexPath indexPathForRow:0 inSection:_section];
    if (indexPath == nil || _section >= [table numberOfSections]) {
        return;
    }
    if ((NSUInteger)[indexPath row] < (NSUInteger)[table numberOfRowsInSection:_section]) {
        [table scrollToRowAtIndexPath:indexPath atScrollPosition:2 animated:NO];
        [table safeValueForKey:@"accessibilityUpdateVisibleCellFrames"];
    }
}

/* The header or footer children: a custom view's accessible elements (one mock view each, this
 * element being their delegate), the label of a custom UILabel, or the data source's title.
 *
 * VOT2G crash fix, a deliberate deviation from the 3GS port: the 3GS asks the table for this section's
 * header or footer as it is. SpringBoard's Spotlight table (SBSearchController) raises from
 * -tableView:viewForHeaderInSection: (in -_groupForSection:) when the section is out of date, for
 * example after the results changed, and the exception ends SpringBoard (Stephen's iPhone 2G,
 * 29 November 2026: SIGABRT four times in 13 minutes, all with this stack). So a section the table no
 * longer has gets no children, and an exception from the table, its delegate or its data source
 * gives no children instead of ending the app. scripts/m5/check_uikit_ax.sh lists the difference. */
- (id)accessibilityChildren {
    if (_children != nil) {
        return _children;
    }
    _children = [[NSMutableArray allocWithZone:NULL] init];
    id table = [self accessibilityContainer];
    NSInteger section = [self section];
    if (section < 0 || section >= [table numberOfSections]) {   /* VOT2G crash fix */
        return _children;
    }
    @try {   /* VOT2G crash fix */
        id delegate = [table delegate];
        id dataSource = [table dataSource];
        BOOL wantsCustom = _isHeader ? [table _delegateWantsCustomHeaderForSection:section]
                                     : [table _delegateWantsCustomFooterForSection:section];
        id title;
        if (wantsCustom) {
            id view = _isHeader ? [table _visibleHeaderViewForSection:section] : [table _visibleFooterViewForSection:section];
            if (view == nil) {
                view = _isHeader ? [delegate tableView:table viewForHeaderInSection:section]
                                 : [delegate tableView:table viewForFooterInSection:section];
            }
            if (![view isKindOfClass:[UILabel class]]) {
                for (id element in [self _accessibilityAccessibleElementsInView:view]) {
                    UIAccessibilityElementMockView *mock =
                        [[UIAccessibilityElementMockView alloc] initWithAccessibilityContainer:self];
                    [mock setDelegate:self];
                    [mock setView:element];
                    [_children addObject:mock];
                    [mock release];
                }
                return _children;
            }
            title = [view accessibilityLabel];
        } else {
            BOOL wantsTitle = _isHeader ? [table _delegateWantsHeaderTitleForSection:section]
                                        : [table _delegateWantsFooterTitleForSection:section];
            if (!wantsTitle) {
                return _children;
            }
            title = _isHeader ? [dataSource tableView:table titleForHeaderInSection:section]
                              : [dataSource tableView:table titleForFooterInSection:section];
        }
        [self _appendTextChildWithTitle:title];
    } @catch (NSException *exception) {   /* VOT2G crash fix: no children rather than a crash */
        (void)exception;
        [_children removeAllObjects];
    }
    return _children;
}

/* Mock-view delegate: re-points the mock views at the visible header/footer view's elements,
 * starting the list again when their number changed. */
- (void)updateMockView:(id)mockView {
    (void)mockView;
    id table = [self accessibilityContainer];
    NSInteger section = [self section];
    id view = _isHeader ? [table _visibleHeaderViewForSection:section] : [table _visibleFooterViewForSection:section];
    if (view == nil) {
        return;
    }
    NSArray *elements = [self _accessibilityAccessibleElementsInView:view];
    NSUInteger count = [elements count];
    NSUInteger had = [_children count];
    if (count != had) {
        [_children removeAllObjects];
    }
    for (NSInteger i = 0; i < (NSInteger)count; i++) {
        UIAccessibilityElementMockView *mock;
        if (count != had) {
            mock = [[UIAccessibilityElementMockView alloc] initWithAccessibilityContainer:self];
            [mock setDelegate:self];
            [_children addObject:mock];
            [mock release];
        } else {
            mock = [_children objectAtIndex:i];
        }
        [mock setView:[elements objectAtIndex:i]];
    }
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (void)_appendTextChildWithTitle:(id)title {
    UITableSectionPart *part = [[UITableSectionPart alloc] initWithAccessibilityContainer:self];
    [part setAccessibilityLabel:title];
    [_children addObject:part];
    [part release];
}

/* The section's header or footer rectangle in window coordinates. */
- (CGRect)accessibilityFrame {
    id table = [self accessibilityContainer];
    NSInteger section = [self section];
    CGRect rect = _isHeader ? [table rectForHeaderInSection:section] : [table rectForFooterInSection:section];
    return [table convertRect:rect toView:nil];
}

- (void)dealloc {
    [_children release];
    [super dealloc];
}

/* The accessibility elements under <view>, depth first, in geometric order. */
- (NSArray *)_accessibilityAccessibleElementsInView:(id)view {
    NSMutableArray *queue = [NSMutableArray arrayWithObject:view];
    NSMutableArray *elements = [NSMutableArray array];
    while ([queue count] != 0) {
        id next = [[queue lastObject] retain];
        [queue removeLastObject];
        if ([next isAccessibilityElement]) {
            [elements addObject:next];
        } else {
            [queue addObjectsFromArray:[next subviews]];
        }
        [next release];
    }
    [elements sortUsingSelector:@selector(accessibilityCompareGeometry:)];
    return elements;
}

@end

/* A section title; it covers its section element. */
@implementation UITableSectionPart

- (CGRect)accessibilityFrame {
    return [[self accessibilityContainer] accessibilityFrame];
}

@end

/* ======================================================================================== */
/* ---- UITableViewIndex: the section index strip ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UITableViewIndexAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableViewIndexAccessibility, @"UITableViewIndex")

/* The last title spoken while dragging along the strip (compared by pointer, never dereferenced). */
static id _LastLetter = nil;

@implementation UITableViewIndexAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitTableIndex | UIAccessibilityTraitIncremental;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"table.index.label");
}

/* Touching the strip: each new section title is spoken, lower case, as a key selection; the search
 * glyph is not. */
- (void)_selectSectionForTouch:(id)touch withEvent:(id)event {
    [super _selectSectionForTouch:touch withEvent:event];
    id title = [self safeValueForKey:@"selectedSectionTitle"];
    if ([title length] != 0 && title != _LastLetter && ![title isEqualToString:UITableViewIndexSearch]) {
        UIAccessibilityPostNotification(UIAccessibilityKeyboardKeySelectedNotification, [title lowercaseString]);
    }
    _LastLetter = title;
}

/* 20 points below the top of the strip, where the first title is. */
- (CGPoint)accessibilityCenterPoint {
    CGRect frame = [self accessibilityFrame];
    return CGPointMake(frame.origin.x, frame.origin.y + 20.0f);
}

- (void)accessibilityDecrement {
    [self _accessibilityBumpValue:YES];
}

- (void)accessibilityIncrement {
    [self _accessibilityBumpValue:NO];
}

/* Moves the remembered position one title down (YES) or up, speaks the title and selects its
 * section (value-changed action); past either end only an empty key selection is posted. */
- (void)_accessibilityBumpValue:(BOOL)up {
    NSMutableDictionary *state = UIAccessibilityObjectIvarForKey(self);
    if (state == nil) {
        state = [[NSMutableDictionary allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(state, self);
        [state release];
    }
    NSInteger position = [[state objectForKey:@"position"] integerValue];
    position = up ? position + 1 : position - 1;
    NSArray *titles = [self safeValueForKey:@"titles"];
    if (position < 0 || (NSUInteger)position >= [titles count]) {
        UIAccessibilityPostNotification(UIAccessibilityKeyboardKeySelectedNotification, NULL);
        return;
    }
    id title = [titles objectAtIndex:position];
    if (![title isEqualToString:UITableViewIndexSearch]) {
        UIAccessibilityPostNotification(UIAccessibilityKeyboardKeySelectedNotification, [title lowercaseString]);
    }
    [state setObject:[NSNumber numberWithInteger:position] forKey:@"position"];
    [self setValue:[NSNumber numberWithInteger:position] forKey:@"_selectedSection"];
    [(id)self _sendActionsForEvents:0x1000 withEvent:nil];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

@end

/* ======================================================================================== */
/* ---- the editing controls of a cell ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UITableViewCellEditControlAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableViewCellEditControlAccessibility, @"UITableViewCellEditControl")

@implementation UITableViewCellEditControlAccessibility (SafeCategory)

/* "Delete" / "Insert" / "Select" by the cell's editing style. */
- (NSString *)accessibilityLabel {
    NSInteger style = [[[self safeValueForKey:@"superview"] safeValueForKey:@"editingStyle"] integerValue];
    NSString *key;
    if (style == 1) {
        key = @"remove.control.text";
    } else if (style == 2) {
        key = @"insert.control.text";
    } else if (style == 3) {
        key = @"select.control.text";
    } else {
        return nil;
    }
    return accessibilityLocalizedString(key);
}

/* Button, plus On/Off: rotated (delete style 1), highlighted or selected (style 3); not-enabled
 * dropped for styles 0 and 3 when the control is enabled. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits] | UIAccessibilityTraitButton;
    NSInteger style = [[[self safeValueForKey:@"superview"] safeValueForKey:@"editingStyle"] integerValue];
    if (style == 1) {
        return traits | ([[self safeValueForKey:@"isRotated"] boolValue] ? UIAccessibilityTraitOn : UIAccessibilityTraitOff);
    }
    if (style == 3) {
        if ([[self safeValueForKey:@"isHighlighted"] boolValue] || [[self safeValueForKey:@"isSelected"] boolValue]) {
            traits |= UIAccessibilityTraitOn;
        } else {
            traits |= UIAccessibilityTraitOff;
        }
    } else if (style != 0) {
        return traits;
    }
    if ([[self safeValueForKey:@"isEnabled"] boolValue]) {
        traits &= ~UIAccessibilityTraitNotEnabled;
    }
    return traits;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

UIKAX_DECLARE_SAFE_CATEGORY(UITableViewCellDeleteConfirmationControlAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableViewCellDeleteConfirmationControlAccessibility,
                           @"UITableViewCellDeleteConfirmationControl")

@implementation UITableViewCellDeleteConfirmationControlAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitButton;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"uiremove.control.text.button.text");
}

@end

UIKAX_DECLARE_SAFE_CATEGORY(UITableViewCellReorderControlAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableViewCellReorderControlAccessibility, @"UITableViewCellReorderControl")

@implementation UITableViewCellReorderControlAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"table.view.reorder.control");
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton | UIAccessibilityTraitDraggable;
}

/* Hidden while the cell shows its delete confirmation, and while transparent. */
- (BOOL)isAccessibilityElement {
    id cell = [self safeValueForKey:@"superview"];
    if ([cell isKindOfClass:[UITableViewCell class]] && [cell showingDeleteConfirmation]) {
        return NO;
    }
    return [[self safeValueForKey:@"alpha"] floatValue] > 0.0f;
}

@end

/* ---- UITableViewController: installed, no methods (category in UIKAXEmptyCategories.c) ---- */

UIKAX_DECLARE_SAFE_CATEGORY(UITableViewControllerAccessibility)
UIKAX_DEFINE_SAFE_CATEGORY(UITableViewControllerAccessibility, @"UITableViewController")
