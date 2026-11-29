#include "ASInternal.h"

static void _accessibilityiTunesSettings(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center;
    (void)name;
    (void)object;
    (void)userInfo;
    [(id)observer performSelector:@selector(_handleReloadSpecifiers) withObject:nil afterDelay:0.5];
}

/* Localized "headerLabel"/"contentLabel" specifier strings, with line breaks removed. */
static NSString *as_header_value_text(PSSpecifier *spec, NSString *labelKey) {
    NSString *text = accessibilitySettingLocalizedStringForKey([spec propertyForKey:labelKey], [spec propertyForKey:@"table"]);
    return [text stringByReplacingOccurrencesOfString:AS_NEWLINE withString:AS_EMPTY];
}

@implementation AccessibilityListController

/* Rows described by an AXHeaderValueCell (a bold header line plus wrapped body text) get a
 * height computed from their text; every other row keeps PSListController's height. */
- (float)preferencesTable:(UIPreferencesTable *)table heightForRow:(int)row inGroup:(int)group withProposedHeight:(float)proposed {
    int groupStart = [[_groups objectAtIndex:group] intValue];
    PSSpecifier *spec = [_specifiers objectAtIndex:row + 1 + groupStart];

    if ([spec propertyForKey:@"headerLabel"] == nil && [spec propertyForKey:@"contentLabel"] == nil) {
        return [super preferencesTable:table heightForRow:row inGroup:group withProposedHeight:proposed];
    }

    NSString *header = as_header_value_text(spec, @"headerLabel");
    NSString *content = as_header_value_text(spec, @"contentLabel");

    float cellHeight = [[spec propertyForKey:PSTableCellHeightKey] floatValue];
    if (cellHeight == 0.0f) {
        cellHeight = 40.0f;
    }
    CGSize constraint = CGSizeMake([table bounds].size.width * AS_CELL_WIDTH_FRACTION, cellHeight);

    CGFloat headerHeight = CGSizeZero.height;
    if ([header length] != 0) {
        headerHeight = [header sizeWithFont:[UIFont boldSystemFontOfSize:AS_LABEL_FONT_SIZE] constrainedToSize:constraint lineBreakMode:0].height;
    }
    CGFloat contentHeight = CGSizeZero.height;
    if ([content length] != 0) {
        contentHeight = [content sizeWithFont:[UIFont systemFontOfSize:AS_LABEL_FONT_SIZE] constrainedToSize:constraint lineBreakMode:0].height;
    }
    return contentHeight + headerHeight + 5.0f;
}

- (void)_handleReloadSpecifiers {
    [self reloadSpecifiers];
}

- (void)setButtonCellStatus:(BOOL)enabled forSpecifier:(PSSpecifier *)specifier {
    if (specifier != nil) {
        int row = (int)[_specifiers indexOfObject:specifier];
        [[_table viewAtColumn:0 row:row] setEnabled:enabled];
    }
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), self);
    [super dealloc];
}

- (id)initForContentSize:(CGSize)size {
    self = [super initForContentSize:size];
    if (self != nil) {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), self, _accessibilityiTunesSettings,
                                        kAXSiTunesAccessibilityStatusChangedNotification, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}

@end
