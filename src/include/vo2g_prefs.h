#ifndef VO2G_PREFS_H
#define VO2G_PREFS_H

/* Minimal iPhoneOS 3.1.3 Preferences.framework (and the old UIKit UIPreferencesTable family it is
 * built on) for AccessibilitySettings.bundle.
 *
 * Only the ivars the 3GS bundle touches are named (_rootController/_parentController,
 * _table/_specifiers/_groups, PSSpecifier's public ivars); clang reaches them through the
 * _OBJC_IVAR_$ offset symbols exported by the 2G Preferences.framework, so their real offsets are
 * resolved at run time. The trailing uint32_t padding reproduces the 3.1.3 instance sizes recorded
 * in analysis/headers_3gs/AccessibilitySettings.h (PSListController = 0x60 bytes, PSTableCell =
 * 0x68 bytes), so our subclasses keep the 3GS instanceStart/instanceSize. */

#include "vo2g_uikit.h"

#ifdef __OBJC__

#ifdef __cplusplus
extern "C" {
#endif
extern NSString *PSKeyNameKey;
extern NSString *PSValueKey;
extern NSString *PSTableCellHeightKey;
#ifdef __cplusplus
}
#endif

/* PSSpecifier cell types (3.x). */
enum {
    PSGroupCell = 0,
    PSLinkCell = 1,
    PSLinkListCell = 2,
    PSListItemCell = 3,
    PSTitleValueCell = 4,
    PSSliderCell = 5,
    PSSwitchCell = 6
};

/* UIKit's pre-UITableView preferences table, still used by Preferences.framework on 3.1.3. */
@interface UIPreferencesTable : UIView
- (id)viewAtColumn:(int)column row:(int)row;
- (BOOL)getGroup:(int *)group row:(int *)row ofPreferencesTableCell:(id)cell;
@end

@interface UIPreferencesTableCell : UITableViewCell
- (void)setChecked:(BOOL)checked;
- (void)setEnabled:(BOOL)enabled;
- (int)tag;
- (void)setTarget:(id)target;
- (void)setAction:(SEL)action;
- (void)setDrawsBackground:(BOOL)draws;
@end

@interface PSSpecifier : NSObject {
@public
    id target;
    SEL getter;
    SEL setter;
    SEL action;
    Class detailControllerClass;
    int cellType;
}
- (NSMutableDictionary *)properties;
- (id)propertyForKey:(NSString *)key;
- (void)setProperty:(id)value forKey:(NSString *)key;
@end

@interface PSTableCell : UIPreferencesTableCell {
@package
    uint32_t _vo2g_PSTableCell_ivars[(0x68 - 0x24) / 4];
}
- (id)initWithFrame:(CGRect)frame specifier:(PSSpecifier *)specifier;
- (void)setCellOutline:(BOOL)outline;
@end

@interface PSViewController : NSObject {
@public
    id _rootController;
    id _parentController;
}
- (id)initForContentSize:(CGSize)size;
@end

@interface PSListController : PSViewController {
@public
    UIPreferencesTable *_table;
    NSArray *_specifiers;
    NSMutableArray *_groups;
@package
    uint32_t _vo2g_PSListController_ivars[(0x60 - 0x18) / 4];
}
- (id)initForContentSize:(CGSize)size;
- (void)dealloc;
- (NSArray *)specifiers;
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)plistName target:(id)target;
- (void)reload;
- (void)reloadSpecifiers;
- (void)reloadSpecifier:(PSSpecifier *)specifier;
- (float)preferencesTable:(UIPreferencesTable *)table heightForRow:(int)row inGroup:(int)group withProposedHeight:(float)proposed;
- (id)table:(UIPreferencesTable *)table cellForRow:(int)row column:(id)column;
@end

#endif /* __OBJC__ */

#endif /* VO2G_PREFS_H */
