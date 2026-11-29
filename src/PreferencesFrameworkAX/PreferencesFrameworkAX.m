#include "PFAXInternal.h"

/* The armv6 rewrite of PreferencesFramework.axbundle (3GS __text 0xe6c-0x1790, the whole bundle:
 * 19 classes, 9 categories), loaded by UIAccessibilityLoader into any process that has
 * Preferences.framework loaded (Settings, and the apps whose settings panes use it).
 *
 * What it covers: the Settings rows (PSTableCell and its editable, control and static-text
 * subclasses), PSSpecifier's accessibility identification, the volume / brightness sliders, and
 * screen-change / layout-change notifications when a pane is pushed, popped or reloaded.
 *
 * Cost per AX query (for the Wi-Fi password lag investigation): -[PSTableCell accessibilityTraits]
 * does 2 KVC reads (_checked, tag); -isAccessibilityElement calls -accessibilityLabel (up to 5
 * string compares on the identification, then super). Nothing here walks subviews, rebuilds an
 * element list or runs on a keystroke; the editable cell's only override is
 * -isAccessibilityElement { return YES; }. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitButton;
extern UIAccessibilityTraits UIAccessibilityTraitSelected;

@interface PSTableCell : NSObject
@end

@interface NSObject (PFAXAppMessages)
+ (id)cellWithFrame:(CGRect)frame specifier:(id)specifier;
+ (id)_cellForSpecifier:(id)specifier defaultClass:(Class)defaultClass frame:(CGRect)frame;
- (id)initWithFrame:(CGRect)frame specifier:(id)specifier;
- (BOOL)isAccessibilityElement;
- (UIAccessibilityTraits)accessibilityTraits;
- (id)accessibilityIdentification;
- (void)accessibilitySetIdentification:(id)identification;
- (id)accessibilityLanguage;
- (void)setAccessibilityLanguage:(id)language;
- (id)propertyForKey:(NSString *)key;
- (void)accessibilityIncrement;
- (void)accessibilityDecrement;
- (void)viewWillBecomeVisible:(void *)arg;
- (BOOL)popControllerWithAnimation:(BOOL)animated;
- (void)reloadSpecifierAtIndex:(int)index animated:(BOOL)animated;
@end

PFAX_SAFE_CATEGORY_INTERFACE(PSEditableTableCellAccessibility)
PFAX_SAFE_CATEGORY_INTERFACE(PSTableCellAccessibility)
PFAX_SAFE_CATEGORY_INTERFACE(PSSpecifierAccessibility)
PFAX_SAFE_CATEGORY_INTERFACE(PSControlTableCellAccessibility)
PFAX_SAFE_CATEGORY_INTERFACE(PSStaticTextTableCellAccessibility)
PFAX_SAFE_CATEGORY_INTERFACE(UIPreferencesSliderAccessibility)
PFAX_SAFE_CATEGORY_INTERFACE(PSSetupControllerAccessibility)
PFAX_SAFE_CATEGORY_INTERFACE(PSRootControllerAccessibility)
PFAX_SAFE_CATEGORY_INTERFACE(PSListControllerAccessibility)

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.PreferencesFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXPreferencesFrameworkGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the host. */
static void _PFAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        PFAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. The 3GS creates the failover instance but registers it for no
 * class; its one method only declares -_formatTime:showHours:showSubseconds:. */
@interface AXPreferencesFrameworkGlue : NSObject
- (id)_formatTime:(double)time showHours:(BOOL *)showHours showSubseconds:(BOOL)showSubseconds;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXPreferencesFrameworkGlue

- (id)_formatTime:(double)time showHours:(BOOL *)showHours showSubseconds:(BOOL)showSubseconds {
    (void)time;
    (void)showHours;
    (void)showSubseconds;
    return nil;
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        PFAX_TRACE(@"VOT2G: +[AXPreferencesFrameworkGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _PFAXInstallSafeCategory(@"PSEditableTableCellAccessibility");
        _PFAXInstallSafeCategory(@"PSTableCellAccessibility");
        _PFAXInstallSafeCategory(@"PSSpecifierAccessibility");
        _PFAXInstallSafeCategory(@"PSControlTableCellAccessibility");
        _PFAXInstallSafeCategory(@"UIPreferencesSliderAccessibility");
        _PFAXInstallSafeCategory(@"PSRootControllerAccessibility");
        _PFAXInstallSafeCategory(@"PSListControllerAccessibility");
        _PFAXInstallSafeCategory(@"PSSetupControllerAccessibility");
        _PFAXInstallSafeCategory(@"PSStaticTextTableCellAccessibility");
        PFAX_TRACE(@"VOT2G: PreferencesFramework.axbundle initialised: failover %p, 9 safe categories", _Failover);
    }
}

@end

#pragma mark - PSEditableTableCell

@implementation PSEditableTableCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation PSEditableTableCellAccessibility

+ (void)_initializeSafeCategory {
    PFAX_INSTALL_ON(@"PSEditableTableCell");
}

@end

@implementation PSEditableTableCellAccessibility_super
@end

#pragma mark - PSTableCell

@implementation PSTableCellAccessibility

+ (void)_initializeSafeCategory {
    PFAX_INSTALL_ON(@"PSTableCell");
}

@end

@implementation PSTableCellAccessibility_super
@end

@implementation PSTableCellAccessibility (SafeCategory)

/* Checked rows are "selected". By the cell's tag (3GS 0x10a4, from the disassembly): tag 4
 * (a plain value row) drops the button trait when it has one; tags 1, 2 and 13 (link and button
 * rows) add it. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ([[self safeValueForKey:@"_checked"] boolValue]) {
        traits |= UIAccessibilityTraitSelected;
    }
    int tag = [[self safeValueForKey:@"tag"] intValue];
    if (tag == 4 && (traits & UIAccessibilityTraitButton) != 0) {
        traits ^= UIAccessibilityTraitButton;
    } else if ((unsigned int)(tag - 1) <= 1 || tag == 13) {
        traits |= UIAccessibilityTraitButton;
    }
    return traits;
}

- (BOOL)isAccessibilityElement {
    if ([self accessibilityLabel] != nil) {
        return YES;
    }
    return [super isAccessibilityElement];
}

/* Every way a cell is made copies the specifier's identification and language onto it. */
- (id)initWithFrame:(CGRect)frame specifier:(id)specifier {
    id cell = [super initWithFrame:frame specifier:specifier];
    [cell accessibilitySetIdentification:[specifier accessibilityIdentification]];
    [cell setAccessibilityLanguage:[specifier accessibilityLanguage]];
    return cell;
}

+ (id)cellWithFrame:(CGRect)frame specifier:(id)specifier {
    id cell = [super cellWithFrame:frame specifier:specifier];
    [cell accessibilitySetIdentification:[specifier accessibilityIdentification]];
    [cell setAccessibilityLanguage:[specifier accessibilityLanguage]];
    return cell;
}

+ (id)_cellForSpecifier:(id)specifier defaultClass:(Class)defaultClass frame:(CGRect)frame {
    id cell = [super _cellForSpecifier:specifier defaultClass:defaultClass frame:frame];
    [cell accessibilitySetIdentification:[specifier accessibilityIdentification]];
    [cell setAccessibilityLanguage:[specifier accessibilityLanguage]];
    return cell;
}

/* The Mail "add account" rows show only a logo image: name them. */
- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    NSString *key;
    if ([identification isEqualToString:@"mail-dot-mac"]) {
        key = @"mail.dotmac.text";
    } else if ([identification isEqualToString:@"mail-gmail"]) {
        key = @"mail.gmail.text";
    } else if ([identification isEqualToString:@"mail-yahoo"]) {
        key = @"mail.yahoo.text";
    } else if ([identification isEqualToString:@"mail-aol"]) {
        key = @"mail.aol.text";
    } else if ([identification isEqualToString:@"mail-exchange"]) {
        key = @"mail.exchange.text";
    } else {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(key);
}

@end

#pragma mark - PSSpecifier

@implementation PSSpecifierAccessibility

+ (void)_initializeSafeCategory {
    PFAX_INSTALL_ON(@"PSSpecifier");
}

@end

@implementation PSSpecifierAccessibility_super
@end

@implementation PSSpecifierAccessibility (SafeCategory)

/* A specifier's plist can set "accessibilityIdentification". */
- (id)accessibilityIdentification {
    id identification = [self propertyForKey:@"accessibilityIdentification"];
    if (identification == nil) {
        identification = [super accessibilityIdentification];
    }
    return identification;
}

@end

#pragma mark - PSControlTableCell and PSStaticTextTableCell

@implementation PSControlTableCellAccessibility (SafeCategory)

/* Increment / decrement go to the row's control (its slider). */
- (void)accessibilityDecrement {
    [[self safeValueForKey:@"_control"] accessibilityDecrement];
}

- (void)accessibilityIncrement {
    [[self safeValueForKey:@"_control"] accessibilityIncrement];
}

/* Control rows are not buttons. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ((traits & UIAccessibilityTraitButton) != 0) {
        traits ^= UIAccessibilityTraitButton;
    }
    return traits;
}

@end

@implementation PSControlTableCellAccessibility

+ (void)_initializeSafeCategory {
    PFAX_INSTALL_ON(@"PSControlTableCell");
}

@end

@implementation PSControlTableCellAccessibility_super
@end

@implementation PSStaticTextTableCellAccessibility

+ (void)_initializeSafeCategory {
    PFAX_INSTALL_ON(@"PSStaticTextTableCell");
}

@end

@implementation PSStaticTextTableCellAccessibility_super
@end

@implementation PSStaticTextTableCellAccessibility (SafeCategory)

/* Static text rows are not buttons. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ((traits & UIAccessibilityTraitButton) != 0) {
        traits ^= UIAccessibilityTraitButton;
    }
    return traits;
}

@end

#pragma mark - UISlider (in a Settings row)

@implementation UIPreferencesSliderAccessibility

+ (void)_initializeSafeCategory {
    PFAX_INSTALL_ON(@"UISlider");
}

@end

@implementation UIPreferencesSliderAccessibility_super
@end

@implementation UIPreferencesSliderAccessibility (SafeCategory)

/* A slider inside the sound-volume or brightness row is named after it. */
- (NSString *)accessibilityLabel {
    id superview = [self safeValueForKey:@"superview"];
    if ([superview isKindOfClass:[PSTableCell class]]) {
        id identification = [superview accessibilityIdentification];
        if ([identification isEqualToString:@"sound-volume"]) {
            return accessibilityLocalizedString(@"sound.volume.control");
        }
        if ([identification isEqualToString:@"brightness"]) {
            return accessibilityLocalizedString(@"brightness.control");
        }
    }
    return [super accessibilityLabel];
}

@end

#pragma mark - PSSetupController, PSRootController, PSListController

@implementation PSSetupControllerAccessibility

+ (void)_initializeSafeCategory {
    PFAX_INSTALL_ON(@"PSSetupController");
}

@end

@implementation PSSetupControllerAccessibility_super
@end

@implementation PSRootControllerAccessibility

+ (void)_initializeSafeCategory {
    PFAX_INSTALL_ON(@"PSRootController");
}

@end

@implementation PSRootControllerAccessibility_super
@end

@implementation PSSetupControllerAccessibility (SafeCategory)

- (void)viewWillBecomeVisible:(void *)arg {
    [super viewWillBecomeVisible:arg];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

@implementation PSRootControllerAccessibility (SafeCategory)

/* VOT2G: the 3GS returns whatever r0 holds after UIAccessibilityPostNotification() (a void call),
 * so its BOOL result is undefined; return super's result instead. The notification is unchanged. */
- (BOOL)popControllerWithAnimation:(BOOL)animated {
    BOOL popped = [super popControllerWithAnimation:animated];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    return popped;
}

@end

@implementation PSListControllerAccessibility

+ (void)_initializeSafeCategory {
    PFAX_INSTALL_ON(@"PSListController");
}

@end

@implementation PSListControllerAccessibility_super
@end

@implementation PSListControllerAccessibility (SafeCategory)

- (void)reloadSpecifierAtIndex:(int)index animated:(BOOL)animated {
    [super reloadSpecifierAtIndex:index animated:animated];
    if ([self safeValueForKey:@"_specifiers"] != nil) {
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
    }
}

- (void)viewWillBecomeVisible:(void *)arg {
    [super viewWillBecomeVisible:arg];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end
