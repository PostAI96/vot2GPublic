#include "MAPAXInternal.h"

/* The armv6 rewrite of MailAttachmentPlugin.axbundle (3GS __text 0x998-0xc50, the whole bundle: 7
 * classes, 3 categories): Mail's attachment web plug-in (on the 2G
 * /Library/Application Support/Mail/Plugins/MailAttachmentPlugin.webplugin). Attachment views
 * become buttons "<file name>. <size>." with a download / view hint. Strings come from the
 * AccessibilityMailAttachment.strings table.
 *
 * As on the 3GS this bundle also defines HeaderLabelViewAccessibility, a class MessageUIFramework
 * .axbundle defines too; both are loaded in Mail, and the Objective-C runtime keeps the first. It
 * is not in this bundle's install list. */

extern UIAccessibilityTraits UIAccessibilityTraitButton;

MAPAX_SAFE_CATEGORY_INTERFACE(HeaderLabelViewAccessibility)
MAPAX_SAFE_CATEGORY_INTERFACE(MFDownloadPluginViewAccessibility)
MAPAX_SAFE_CATEGORY_INTERFACE(MFExternPluginViewAccessibility)

#pragma mark - HeaderLabelView

@implementation HeaderLabelViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"_label"];
}

@end

@implementation HeaderLabelViewAccessibility

+ (void)_initializeSafeCategory {
    MAPAX_INSTALL_ON(@"HeaderLabelView");
}

@end

@implementation HeaderLabelViewAccessibility_super
@end

#pragma mark - MFExternPluginView and MFDownloadPluginView

@implementation MFExternPluginViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton;
}

/* "<file name>. <size>." */
- (NSString *)accessibilityLabel {
    id name = [[self safeValueForKey:@"_filename"] accessibilityLabel];
    id size = [[self safeValueForKey:@"_filesize"] accessibilityLabel];
    return [NSString stringWithFormat:@"%@. %@.", name, size];
}

- (NSString *)accessibilityHint {
    return accessibilityLocalizedString(@"view.attachment.hint");
}

@end

@implementation MFDownloadPluginViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton;
}

/* "<file name>. <size>." */
- (NSString *)accessibilityLabel {
    id name = [[self safeValueForKey:@"_filename"] accessibilityLabel];
    id size = [[self safeValueForKey:@"_filesize"] accessibilityLabel];
    return [NSString stringWithFormat:@"%@. %@.", name, size];
}

- (NSString *)accessibilityHint {
    return accessibilityLocalizedString(@"download.attachment.hint");
}

@end

@implementation MFDownloadPluginViewAccessibility

+ (void)_initializeSafeCategory {
    MAPAX_INSTALL_ON(@"MFDownloadPluginView");
}

@end

@implementation MFDownloadPluginViewAccessibility_super
@end

@implementation MFExternPluginViewAccessibility

+ (void)_initializeSafeCategory {
    MAPAX_INSTALL_ON(@"MFExternPluginView");
}

@end

@implementation MFExternPluginViewAccessibility_super
@end

#pragma mark - AXMailAttachmentGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside Mail. */
static void _MAPAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MAPAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles: MediaPlayer's .axbundle too. */
@interface AXMailAttachmentGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS: the AccessibilityMailAttachment table. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MailAttachmentPlugin.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"AccessibilityMailAttachment"];
}

@implementation AXMailAttachmentGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.MediaPlayer"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MAPAX_TRACE(@"VOT2G: +[AXMailAttachmentGlue accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _MAPAXInstallSafeCategory(@"MFDownloadPluginViewAccessibility");
        _MAPAXInstallSafeCategory(@"MFExternPluginViewAccessibility");
    }
}

@end
