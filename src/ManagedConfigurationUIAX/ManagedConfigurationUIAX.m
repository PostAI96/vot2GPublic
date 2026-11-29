#include "MCUIAXInternal.h"

/* The armv6 rewrite of ManagedConfigurationUI.axbundle (3GS __text 0x1408-0x1a20, the whole bundle:
 * 11 classes, 5 categories): the configuration-profile screens of Settings (General > Profile;
 * on the 2G /System/Library/PreferenceBundles/ManagedConfigurationUI.bundle, code in the dyld
 * shared cache). Profile header, description, "more details" and list rows speak their name,
 * organisation and trust state. */

@interface NSObject (MCUIAXAppMessages)
- (void)setAccessibilityLabel:(id)label;
- (void)drawRect:(CGRect)rect withTitle:(id)title firstLabel:(id)firstLabel firstValue:(id)firstValue
     secondLabel:(id)secondLabel secondValue:(id)secondValue;
@end

MCUIAX_SAFE_CATEGORY_INTERFACE(MCDetailsHeaderCellAccessibility)
MCUIAX_SAFE_CATEGORY_INTERFACE(MCDetailsDescriptionTableAccessibility)
MCUIAX_SAFE_CATEGORY_INTERFACE(MCMoreDetailsContentViewAccessibility)
MCUIAX_SAFE_CATEGORY_INTERFACE(MCMoreDetailsCellAccessibility)
MCUIAX_SAFE_CATEGORY_INTERFACE(MCBlobListCellAccessibility)

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside Settings. */
static void _MCUIAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MCUIAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

@interface AXManagedConfigurationUIGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.ManagedConfigurationUI.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

@implementation AXManagedConfigurationUIGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray array];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MCUIAX_TRACE(@"VOT2G: +[AXManagedConfigurationUIGlue accessibilityInitializeBundle] in %@",
                     [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _MCUIAXInstallSafeCategory(@"MCDetailsHeaderCellAccessibility");
        _MCUIAXInstallSafeCategory(@"MCDetailsDescriptionTableAccessibility");
        _MCUIAXInstallSafeCategory(@"MCMoreDetailsCellAccessibility");
        _MCUIAXInstallSafeCategory(@"MCMoreDetailsContentViewAccessibility");
        _MCUIAXInstallSafeCategory(@"MCBlobListCellAccessibility");
    }
}

@end

#pragma mark - MCDetailsHeaderCell

@implementation MCDetailsHeaderCellAccessibility (SafeCategory)

/* "<name>, <organisation>, <trusted | not trusted | unsigned>, " (the trust text from
 * ManagedConfigurationUI.framework's own ManagedConfigurationUI.strings). */
- (id)accessibilityTableViewCellText {
    NSMutableString *text = [NSMutableString string];
    id name = [self safeValueForKey:@"_displayName"];
    id organization = [self safeValueForKey:@"_organizationName"];
    BOOL trusted = [[self safeValueForKey:@"_isTrusted"] boolValue];
    BOOL isSigned = [[self safeValueForKey:@"_isSigned"] boolValue];
    if (name != nil) {
        [text appendFormat:@"%@, ", name];
    }
    if (organization != nil) {
        [text appendFormat:@"%@, ", organization];
    }
    NSBundle *framework = [NSBundle bundleWithIdentifier:@"com.apple.ManagedConfigurationUI"];
    NSString *key = trusted ? @"TRUSTED_PROFILE" : (isSigned ? @"NOT_TRUSTED_PROFILE" : @"UNSIGNED_PROFILE");
    [text appendFormat:@"%@, ", [framework localizedStringForKey:key value:@"" table:@"ManagedConfigurationUI"]];
    return text;
}

@end

@implementation MCDetailsHeaderCellAccessibility

+ (void)_initializeSafeCategory {
    MCUIAX_INSTALL_ON(@"MCDetailsHeaderCell");
}

@end

@implementation MCDetailsHeaderCellAccessibility_super
@end

#pragma mark - MCDetailsDescriptionTable

@implementation MCDetailsDescriptionTableAccessibility (SafeCategory)

/* "<label>: <value>." for each pair of the _information array. */
- (id)accessibilityTableViewCellText {
    NSMutableString *text = [NSMutableString string];
    NSArray *information = [self safeValueForKey:@"_information"];
    NSUInteger count = [information count];
    for (NSUInteger index = 0; index < count; index += 2) {
        id label = [information objectAtIndex:index];
        id value = [information objectAtIndex:index + 1];
        if (label != nil && value != nil) {
            [text appendFormat:@"%@: %@.", label, value];
        }
    }
    return text;
}

@end

@implementation MCDetailsDescriptionTableAccessibility

+ (void)_initializeSafeCategory {
    MCUIAX_INSTALL_ON(@"MCDetailsDescriptionTable");
}

@end

@implementation MCDetailsDescriptionTableAccessibility_super
@end

#pragma mark - MCMoreDetailsContentView and MCMoreDetailsCell

@implementation MCMoreDetailsContentViewAccessibility

+ (void)_initializeSafeCategory {
    MCUIAX_INSTALL_ON(@"MCMoreDetailsContentView");
}

@end

@implementation MCMoreDetailsContentViewAccessibility_super
@end

@implementation MCMoreDetailsContentViewAccessibility (SafeCategory)

/* The view draws its text; keep what it drew as its label ("<title>. <label>. <value>. ..."). */
- (void)drawRect:(CGRect)rect withTitle:(id)title firstLabel:(id)firstLabel firstValue:(id)firstValue
     secondLabel:(id)secondLabel secondValue:(id)secondValue {
    [super drawRect:rect withTitle:title firstLabel:firstLabel firstValue:firstValue secondLabel:secondLabel
        secondValue:secondValue];
    NSMutableString *label = [NSMutableString string];
    if (title != nil) {
        [label appendFormat:@"%@. ", title];
    }
    if (firstLabel != nil) {
        [label appendFormat:@"%@. ", firstLabel];
    }
    if (firstValue != nil) {
        [label appendFormat:@"%@. ", firstValue];
    }
    if (secondLabel != nil) {
        [label appendFormat:@"%@. ", secondLabel];
    }
    if (secondValue != nil) {
        [label appendFormat:@"%@. ", secondValue];
    }
    [self setAccessibilityLabel:label];
}

@end

@implementation MCMoreDetailsCellAccessibility

+ (void)_initializeSafeCategory {
    MCUIAX_INSTALL_ON(@"MCMoreDetailsCell");
}

@end

@implementation MCMoreDetailsCellAccessibility_super
@end

@implementation MCMoreDetailsCellAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSString *label = [[self safeValueForKey:@"_contentView"] accessibilityLabel];
    if (label == nil) {
        label = [[self safeValueForKey:@"_payloadHandler"] safeValueForKey:@"detailDescription"];
    }
    return label;
}

@end

#pragma mark - MCBlobListCell

@implementation MCBlobListCellAccessibility (SafeCategory)

/* "<name>, <organisation>, " (each part only when non-empty). */
- (NSString *)accessibilityLabel {
    id name = [self safeValueForKey:@"_displayName"];
    id organization = [self safeValueForKey:@"_organization"];
    NSMutableString *label = [NSMutableString string];
    if ([name length] != 0) {
        [label appendFormat:@"%@, ", name];
    }
    if ([organization length] != 0) {
        [label appendFormat:@"%@, ", organization];
    }
    return label;
}

@end

@implementation MCBlobListCellAccessibility

+ (void)_initializeSafeCategory {
    MCUIAX_INSTALL_ON(@"MCBlobListCell");
}

@end

@implementation MCBlobListCellAccessibility_super
@end
