#include "ABUIAXInternal.h"

/* The armv6 rewrite of AddressBookUIFramework.axbundle (3GS __text 0x1294-0x18e0, the whole bundle:
 * 15 classes, 7 categories), loaded by UIAccessibilityLoader into any process that has
 * AddressBookUI.framework loaded (Contacts, Phone, Mail, Messages, Maps, Notes ...).
 *
 * What it covers: the contact and group rows of the members list (ABMemberCell), the card's name
 * header (ABCardNameControl), banner (ABBannerView), the card's label/value rows
 * (ABPersonTableViewCell), the contact photo (ABPersonImageView), a screen-change notification
 * when a card opens, and the "no value" label of an empty card table (on UITableView).
 *
 * Cost per AX query: the UITableView category runs for every table in such a process: one
 * NSClassFromString, up to two -isKindOfClass:, and, only in a contact-card table, a KVC read plus
 * -subviews (an array copy). Nothing runs per keystroke. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitButton;
extern UIAccessibilityTraits UIAccessibilityTraitImage;
typedef int32_t ABPropertyID;
typedef const void *ABRecordRef;
extern const ABPropertyID kABPersonFirstNameProperty;
extern const ABPropertyID kABPersonLastNameProperty;
extern CFTypeRef ABRecordCopyValue(ABRecordRef record, ABPropertyID property);

@interface NSObject (ABUIAXAppMessages)
- (id)copyCompositeNameWithTagLine:(id)tagLine isPlaceholder:(BOOL *)isPlaceholder;
- (id)componentsJoinedByString:(NSString *)separator;
- (BOOL)showCardForPerson:(id)person withMemberCell:(id)cell animate:(BOOL)animate;
- (ABRecordRef)displayedPerson;
- (UIAccessibilityTraits)accessibilityTraits;
- (id)dataSource;
- (id)delegate;
- (NSArray *)subviews;
@end

ABUIAX_SAFE_CATEGORY_INTERFACE(ABMemberCellAccessibility)
ABUIAX_SAFE_CATEGORY_INTERFACE(ABCardNameControlAccessibility)
ABUIAX_SAFE_CATEGORY_INTERFACE(ABBannerViewAccessibility)
ABUIAX_SAFE_CATEGORY_INTERFACE(ABPersonTableViewCellAccessibility)
ABUIAX_SAFE_CATEGORY_INTERFACE(ABMembersViewControllerAccessibility)
ABUIAX_SAFE_CATEGORY_INTERFACE(ABPersonImageViewAccessibility)
ABUIAX_SAFE_CATEGORY_INTERFACE(AddressBookUIAccessibilityUITable)

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.AddressBookUIFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXAddressBookUIGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the host. */
static void _ABUIAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        ABUIAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's glue. The 3GS Info.plist names the principal class AXAddresBookUIGlue (sic), which
 * is no class of this bundle; what -[NSBundle principalClass] returns then was not verified
 * offline (see the notes). It is the failover target of ABAllGroup and ABCardNameControl:
 * -group, +allGroup, -compositeName and -copyCompositeNameWithTagLine:isPlaceholder: answer nil
 * for a class that lacks them. */
@interface AXAddressBookUIGlue : NSObject
- (void *)group;
+ (id)allGroup;
- (id)compositeName;
- (id)copyCompositeNameWithTagLine:(id)tagLine isPlaceholder:(BOOL *)isPlaceholder;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXAddressBookUIGlue

- (void *)group {
    return NULL;
}

+ (id)allGroup {
    return nil;
}

- (id)compositeName {
    return nil;
}

- (id)copyCompositeNameWithTagLine:(id)tagLine isPlaceholder:(BOOL *)isPlaceholder {
    (void)tagLine;
    (void)isPlaceholder;
    return nil;
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        ABUIAX_TRACE(@"VOT2G: +[AXAddressBookUIGlue accessibilityInitializeBundle] in %@",
                     [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        [_Failover handleFailoversForClassNamed:@"ABAllGroup"];
        [_Failover handleFailoversForClassNamed:@"ABCardNameControl"];
        _ABUIAXInstallSafeCategory(@"ABMemberCellAccessibility");
        _ABUIAXInstallSafeCategory(@"ABCardNameControlAccessibility");
        _ABUIAXInstallSafeCategory(@"ABBannerViewAccessibility");
        _ABUIAXInstallSafeCategory(@"ABPersonTableViewCellAccessibility");
        _ABUIAXInstallSafeCategory(@"ABMembersViewControllerAccessibility");
        _ABUIAXInstallSafeCategory(@"ABPersonImageViewAccessibility");
        _ABUIAXInstallSafeCategory(@"AddressBookUIAccessibilityUITable");
        ABUIAX_TRACE(@"VOT2G: AddressBookUIFramework.axbundle initialised: failover %p, 7 safe categories", _Failover);
    }
}

@end

/* Exported (symbol _AXAddressBookUIGlueABAllGroupClass): the ABAllGroup class, looked up once. */
Class AXAddressBookUIGlueABAllGroupClass(void) {
    static Class class = Nil;
    if (class == Nil) {
        class = NSClassFromString(@"ABAllGroup");
    }
    return class;
}

#pragma mark - ABMemberCell (a contact or group row)

@implementation ABMemberCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* A group row speaks its group name, a contact row its name pieces joined by spaces. */
- (NSString *)accessibilityLabel {
    if ([[self safeValueForKey:@"isGroup"] boolValue]) {
        return [self safeValueForKey:@"groupName"];
    }
    return [[self safeValueForKey:@"namePieces"] componentsJoinedByString:@" "];
}

@end

@implementation ABMemberCellAccessibility

+ (void)_initializeSafeCategory {
    ABUIAX_INSTALL_ON(@"ABMemberCell");
}

@end

@implementation ABMemberCellAccessibility_super
@end

#pragma mark - ABCardNameControl (the card's name header)

@implementation ABCardNameControlAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* The composite name with its tag line. VOT2G: the 3GS returns the -copy... result without a
 * release, leaking one string per AX query; it is autoreleased here. */
- (NSString *)accessibilityLabel {
    BOOL isPlaceholder;
    return [[self copyCompositeNameWithTagLine:[self safeValueForKey:@"copyTagLine"]
                                 isPlaceholder:&isPlaceholder] autorelease];
}

@end

@implementation ABCardNameControlAccessibility

+ (void)_initializeSafeCategory {
    ABUIAX_INSTALL_ON(@"ABCardNameControl");
}

@end

@implementation ABCardNameControlAccessibility_super
@end

#pragma mark - ABBannerView

@implementation ABBannerViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "<title>, <value>" (the value only after a non-empty title). */
- (NSString *)accessibilityLabel {
    id title = [self safeValueForKey:@"title"];
    id value = [self safeValueForKey:@"value"];
    NSMutableString *label = [NSMutableString string];
    if (title != nil) {
        [label appendString:title];
    }
    if ([label length] != 0 && value != nil) {
        [label appendString:@", "];
        [label appendString:value];
    }
    return label;
}

@end

@implementation ABBannerViewAccessibility

+ (void)_initializeSafeCategory {
    ABUIAX_INSTALL_ON(@"ABBannerView");
}

@end

@implementation ABBannerViewAccessibility_super
@end

#pragma mark - ABPersonTableViewCell (a card row: label and value)

@implementation ABPersonTableViewCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSString *)accessibilityValue {
    return [self safeValueForKey:@"valueText"];
}

- (id)accessibilityTableViewCellText {
    return [self safeValueForKey:@"labelText"];
}

@end

@implementation ABPersonTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    ABUIAX_INSTALL_ON(@"ABPersonTableViewCell");
}

@end

@implementation ABPersonTableViewCellAccessibility_super
@end

#pragma mark - ABMembersViewController

@implementation ABMembersViewControllerAccessibility

+ (void)_initializeSafeCategory {
    ABUIAX_INSTALL_ON(@"ABMembersViewController");
}

@end

@implementation ABMembersViewControllerAccessibility_super
@end

@implementation ABMembersViewControllerAccessibility (SafeCategory)

/* Opening a card is a new screen. */
- (BOOL)showCardForPerson:(id)person withMemberCell:(id)cell animate:(BOOL)animate {
    BOOL shown = [super showCardForPerson:person withMemberCell:cell animate:animate];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
    return shown;
}

@end

#pragma mark - ABPersonImageView (the contact photo)

@implementation ABPersonImageViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "Photo for <first> <last>" when the view shows a person's photo; "add photo" while editing a
 * card without one; otherwise nil. VOT2G: the 3GS never releases the two ABRecordCopyValue()
 * results (two strings leaked per AX query); they are autoreleased here. */
- (NSString *)accessibilityLabel {
    ABRecordRef person = [self displayedPerson];
    id image = [self safeValueForKey:@"_personImage"];
    if (person != NULL && image != nil) {
        id first = [(id)ABRecordCopyValue(person, kABPersonFirstNameProperty) autorelease];
        id last = [(id)ABRecordCopyValue(person, kABPersonLastNameProperty) autorelease];
        if (first != nil || last != nil) {
            NSString *name = [NSString stringWithFormat:@"%@ %@", first != nil ? first : @"", last != nil ? last : @""];
            return [NSString stringWithFormat:accessibilityLocalizedString(@"photo.for.text"), name];
        }
    }
    if ([[self safeValueForKey:@"_isEditing"] boolValue]) {
        return accessibilityLocalizedString(@"add.photo.button");
    }
    return nil;
}

/* Always an image; also a button while the card is being edited. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ([[self safeValueForKey:@"_isEditing"] boolValue]) {
        traits |= UIAccessibilityTraitButton;
    }
    return traits | UIAccessibilityTraitImage;
}

@end

@implementation ABPersonImageViewAccessibility

+ (void)_initializeSafeCategory {
    ABUIAX_INSTALL_ON(@"ABPersonImageView");
}

@end

@implementation ABPersonImageViewAccessibility_super
@end

#pragma mark - AddressBookUIAccessibilityUITable (UITableView)

@implementation AddressBookUIAccessibilityUITable

+ (void)_initializeSafeCategory {
    ABUIAX_INSTALL_ON(@"UITableView");
}

@end

@implementation AddressBookUIAccessibilityUITable_super
@end

@implementation AddressBookUIAccessibilityUITable (SafeCategory)

/* An empty contact-card table speaks its "no value" label (when it is on screen in the table)
 * instead of the generic table label. */
- (NSString *)accessibilityLabel {
    Class dataSourceClass = NSClassFromString(@"ABPersonTableViewDataSource");
    id owner = [self dataSource];
    if (![owner isKindOfClass:dataSourceClass]) {
        owner = [self delegate];
        if (![owner isKindOfClass:dataSourceClass]) {
            return [super accessibilityLabel];
        }
    }
    if (owner != nil) {
        id noValueLabel = [owner safeValueForKey:@"noValueLabel"];
        if ([[self subviews] containsObject:noValueLabel]) {
            NSString *label = [noValueLabel accessibilityLabel];
            if (label != nil) {
                return label;
            }
        }
    }
    return [super accessibilityLabel];
}

@end
