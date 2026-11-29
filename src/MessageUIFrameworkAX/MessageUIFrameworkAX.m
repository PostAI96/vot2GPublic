#include "MUIAXInternal.h"

/* The armv6 rewrite of MessageUIFramework.axbundle (3GS __text 0xd44-0x16c0, the whole bundle:
 * 25 classes, 12 categories), loaded by UIAccessibilityLoader into any process that has
 * MessageUI.framework loaded (Mail, and every app with a mail compose sheet: Photos, Notes,
 * YouTube, Safari ...).
 *
 * What it covers: the compose sheet. The To / Cc / Bcc / Subject / From fields get their names
 * spoken before their text (the fields are tagged with an accessibility identification when the
 * sheet lays them out), recipient atoms and rows speak the recipient, the message body is a
 * text-entry element even when empty, and adding or removing a recipient posts a layout change.
 *
 * Cost per AX query: the UITextField and UITextLabel categories apply to every text field and
 * label in such a process: one NSMutableString, one -isEqualToString: on the identification and
 * super's label. Nothing runs per keystroke. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityLayoutChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitTextEntry;

@interface UIAccessibilityElement : NSObject
- (id)initWithAccessibilityContainer:(id)container;
@end

@interface NSObject (MUIAXAppMessages)
- (id)accessibilityIdentification;
- (void)accessibilitySetIdentification:(id)identification;
- (BOOL)isAccessibilityElement;
- (void)setAccessibilityLabel:(id)label;
- (void)setAccessibilityTraits:(UIAccessibilityTraits)traits;
- (void)setAccessibilityFrame:(CGRect)frame;
- (CGRect)accessibilityFrame;
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(id)event;
- (void)_setupSubjectField:(CGRect *)frame;
- (void)_layoutSubviews:(BOOL)animated changingView:(id)view toSize:(CGSize)size;
- (id)_accountLabel;
- (void)removeAddressAtIndex:(int)index;
- (void)addRecipient:(id)recipient;
@end

MUIAX_SAFE_CATEGORY_INTERFACE(AddContactButtonAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(RecipientTextFieldAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(UIMessageUITextLabelAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(HeaderLabelViewAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(ComposeBodyFieldAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(ComposeRecipientAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(MFComposeRecipientAtomAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(MailComposeViewAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(MFComposeFromViewAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(UIMessageUITextFieldAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(RecipientTableViewCellAccessibility)
MUIAX_SAFE_CATEGORY_INTERFACE(ComposeRecipientViewAccessibility)

/* Exported constant (nm: S in __TEXT,__const, value 0x2f), as on the 3GS. */
const int _AXMaxIconIndex = 47;

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.MessageUIFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AddContactButton

@implementation AddContactButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"add.button.text");
}

@end

@implementation AddContactButtonAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"AddContactButton");
}

@end

@implementation AddContactButtonAccessibility_super
@end

#pragma mark - RecipientTextField (To, Cc, Bcc; Subject)

@implementation RecipientTextFieldAccessibility (SafeCategory)

/* The field's name ("To", "Subject", "Cc", "Bcc" by identification), then its own label. */
- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    id identification = [self accessibilityIdentification];
    NSString *key = nil;
    if ([identification isEqualToString:@"toField"]) {
        key = @"to.text";
    } else if ([identification isEqualToString:@"subjectField"]) {
        key = @"subject.text";
    } else if ([identification isEqualToString:@"ccField"]) {
        key = @"cc.text";
    } else if ([identification isEqualToString:@"bccField"]) {
        key = @"bcc.text";
    }
    if (key != nil) {
        [label appendString:accessibilityLocalizedString(key)];
    }
    NSString *own = [super accessibilityLabel];
    if (own != nil) {
        [label appendString:own];
    }
    return label;
}

@end

@implementation RecipientTextFieldAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"RecipientTextField");
}

@end

@implementation RecipientTextFieldAccessibility_super
@end

#pragma mark - UITextLabel (the From label)

@implementation UIMessageUITextLabelAccessibility (SafeCategory)

/* A label with an identification (the From account label) is an element. */
- (BOOL)isAccessibilityElement {
    if ([self accessibilityIdentification] != nil) {
        return YES;
    }
    return [super isAccessibilityElement];
}

- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    if ([[self accessibilityIdentification] isEqualToString:@"fromField"]) {
        [label appendString:accessibilityLocalizedString(@"from.text")];
    }
    NSString *own = [super accessibilityLabel];
    if (own != nil) {
        [label appendString:own];
    }
    return label;
}

@end

@implementation UIMessageUITextLabelAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"UITextLabel");
}

@end

@implementation UIMessageUITextLabelAccessibility_super
@end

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
    MUIAX_INSTALL_ON(@"HeaderLabelView");
}

@end

@implementation HeaderLabelViewAccessibility_super
@end

#pragma mark - ComposeBodyField (the message body)

/* Private (nm: b): the one "message body" element, made on the first miss and kept (as on the 3GS,
 * one element for the process, container and frame from the first body field). */
static id _ComposeAreaElement = nil;

@implementation ComposeBodyFieldAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"ComposeBodyField");
}

@end

@implementation ComposeBodyFieldAccessibility_super
@end

@implementation ComposeBodyFieldAccessibility (SafeCategory)

/* An empty body has nothing to hit: answer a text-entry "message body" element covering it. */
- (id)_accessibilityHitTest:(CGPoint)point withEvent:(id)event {
    id hit = [super _accessibilityHitTest:point withEvent:event];
    if (hit == nil) {
        hit = _ComposeAreaElement;
        if (_ComposeAreaElement == nil) {
            _ComposeAreaElement = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [_ComposeAreaElement setAccessibilityLabel:accessibilityLocalizedString(@"body.message.text")];
            [_ComposeAreaElement setAccessibilityTraits:UIAccessibilityTraitTextEntry];
            [_ComposeAreaElement setAccessibilityFrame:[self accessibilityFrame]];
            hit = _ComposeAreaElement;
        }
    }
    return hit;
}

@end

#pragma mark - ComposeRecipient

@implementation ComposeRecipientAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"displayString"];
}

@end

@implementation ComposeRecipientAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"ComposeRecipient");
}

@end

@implementation ComposeRecipientAccessibility_super
@end

#pragma mark - AXMessageUIFrameworkGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the host. */
static void _MUIAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        MUIAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. The failover instance is registered for no class. */
@interface AXMessageUIFrameworkGlue : NSObject
+ (void)accessibilityInitializeBundle;
@end

@implementation AXMessageUIFrameworkGlue

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        MUIAX_TRACE(@"VOT2G: +[AXMessageUIFrameworkGlue accessibilityInitializeBundle] in %@",
                    [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _MUIAXInstallSafeCategory(@"MailComposeViewAccessibility");
        _MUIAXInstallSafeCategory(@"UIMessageUITextFieldAccessibility");
        _MUIAXInstallSafeCategory(@"RecipientTextFieldAccessibility");
        _MUIAXInstallSafeCategory(@"AddContactButtonAccessibility");
        _MUIAXInstallSafeCategory(@"UIMessageUITextLabelAccessibility");
        _MUIAXInstallSafeCategory(@"HeaderLabelViewAccessibility");
        _MUIAXInstallSafeCategory(@"ComposeBodyFieldAccessibility");
        _MUIAXInstallSafeCategory(@"MFComposeRecipientAtomAccessibility");
        _MUIAXInstallSafeCategory(@"ComposeRecipientAccessibility");
        _MUIAXInstallSafeCategory(@"MFComposeFromViewAccessibility");
        _MUIAXInstallSafeCategory(@"RecipientTableViewCellAccessibility");
        _MUIAXInstallSafeCategory(@"ComposeRecipientViewAccessibility");
        MUIAX_TRACE(@"VOT2G: MessageUIFramework.axbundle initialised: failover %p, 12 safe categories", _Failover);
    }
}

@end

#pragma mark - MFComposeRecipientAtom

@implementation MFComposeRecipientAtomAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_recipient"] safeValueForKey:@"displayString"];
}

@end

@implementation MFComposeRecipientAtomAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"MFComposeRecipientAtom");
}

@end

@implementation MFComposeRecipientAtomAccessibility_super
@end

#pragma mark - MailComposeView (tags the fields)

@implementation MailComposeViewAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"MailComposeView");
}

@end

@implementation MailComposeViewAccessibility_super
@end

@implementation MailComposeViewAccessibility (SafeCategory)

- (void)_setupSubjectField:(CGRect *)frame {
    [super _setupSubjectField:frame];
    [[[self safeValueForKey:@"_subjectField"] safeValueForKey:@"_textField"] accessibilitySetIdentification:@"subjectField"];
}

- (void)_layoutSubviews:(BOOL)animated changingView:(id)view toSize:(CGSize)size {
    [super _layoutSubviews:animated changingView:view toSize:size];
    [[[self safeValueForKey:@"_toField"] safeValueForKey:@"_textField"] accessibilitySetIdentification:@"toField"];
    [[[self safeValueForKey:@"_ccField"] safeValueForKey:@"_textField"] accessibilitySetIdentification:@"ccField"];
    [[[self safeValueForKey:@"_bccField"] safeValueForKey:@"_textField"] accessibilitySetIdentification:@"bccField"];
}

@end

#pragma mark - MFComposeFromView

@implementation MFComposeFromViewAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"MFComposeFromView");
}

@end

@implementation MFComposeFromViewAccessibility_super
@end

@implementation MFComposeFromViewAccessibility (SafeCategory)

- (id)_accountLabel {
    id label = [super _accountLabel];
    [label accessibilitySetIdentification:@"fromField"];
    return label;
}

@end

#pragma mark - UITextField (the Subject field)

@implementation UIMessageUITextFieldAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"UITextField");
}

@end

@implementation UIMessageUITextFieldAccessibility_super
@end

@implementation UIMessageUITextFieldAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    if ([[self accessibilityIdentification] isEqualToString:@"subjectField"]) {
        [label appendString:accessibilityLocalizedString(@"subject.text")];
    }
    NSString *own = [super accessibilityLabel];
    if (own != nil) {
        [label appendString:own];
    }
    return label;
}

@end

#pragma mark - RecipientTableViewCell (address completion rows)

@implementation RecipientTableViewCellAccessibility (SafeCategory)

/* "<name>. <label>. <address>. " (each part only when present). */
- (NSString *)accessibilityLabel {
    id recipient = [self safeValueForKey:@"_recipient"];
    id name = [recipient safeValueForKey:@"displayString"];
    id address = [recipient safeValueForKey:@"address"];
    id kind = [recipient safeValueForKey:@"label"];
    NSMutableString *label = [NSMutableString string];
    if (name != nil) {
        [label appendFormat:@"%@. ", name];
    }
    if (kind != nil) {
        [label appendFormat:@"%@. ", kind];
    }
    if (address != nil) {
        [label appendFormat:@"%@. ", address];
    }
    return label;
}

@end

@implementation RecipientTableViewCellAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"RecipientTableViewCell");
}

@end

@implementation RecipientTableViewCellAccessibility_super
@end

#pragma mark - ComposeRecipientView

@implementation ComposeRecipientViewAccessibility

+ (void)_initializeSafeCategory {
    MUIAX_INSTALL_ON(@"ComposeRecipientView");
}

@end

@implementation ComposeRecipientViewAccessibility_super
@end

@implementation ComposeRecipientViewAccessibility (SafeCategory)

- (void)removeAddressAtIndex:(int)index {
    [super removeAddressAtIndex:index];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)addRecipient:(id)recipient {
    [super addRecipient:recipient];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end
