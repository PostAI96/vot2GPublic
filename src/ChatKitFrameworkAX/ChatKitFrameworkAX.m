#include "CKAXInternal.h"

/* The armv6 rewrite of ChatKitFramework.axbundle (3GS __text 0x7f0-0x13c0, the whole bundle:
 * 29 classes, 14 categories), loaded by UIAccessibilityLoader into any process that has
 * ChatKit.framework loaded (Messages; Photos loads it to send a picture).
 *
 * What it covers: the Messages conversation list rows ("<from>, <date>, <summary>, "), the
 * transcript's message balloons ("<buddy | you> said: <text>" from the balloon formats; picture
 * and file balloons too), the message entry field, the compose / photo / send / failed buttons,
 * the sending progress, and loading CalendarUI / PhotoLibrary (so their .axbundles load) before
 * the transcript opens a vCal viewer or photo picker.
 *
 * Cost per AX query: a balloon label does 1-3 KVC reads, 2 localized-string lookups and one
 * -stringWithFormat:; a conversation row 3 KVC reads and 3 labels. Nothing runs per keystroke. */

extern UIAccessibilityTraits UIAccessibilityTraitImage;
extern id UIApp;
extern NSString *UISystemRootDirectory(void);

@interface NSObject (CKAXAppMessages)
- (id)accessibilityIdentification;
- (void)setAccessibilityLabel:(id)label;
- (CGRect)accessibilityFrame;
- (UIAccessibilityTraits)accessibilityTraits;
- (NSInteger)integerValue;
- (int)orientation;
- (void)setFailed:(BOOL)failed;
- (BOOL)shouldAutorotateToInterfaceOrientation:(int)orientation;
- (void)_showVCalViewerForRow:(int)row;
- (void)_showPhotoScrollerForTranscriptStartingAtRow:(int)row;
- (void)_showPhotoPickerWithSourceType:(unsigned int)sourceType;
- (void)actionSheet:(id)actionSheet clickedButtonAtIndex:(int)index;
@end

CKAX_SAFE_CATEGORY_INTERFACE(ChatKitUINavigationButtonAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(ChatKitUIButtonAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(ChatKitUIPushButtonAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKTextViewAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKMessageCellAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKSendingProgressViewAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKConversationListCellAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKTranscriptTableViewAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKGenericFileBalloonViewAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKImageBalloonViewAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKSimpleBalloonViewAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKConversationListControllerAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(MailToolbarButtonAccessibility)
CKAX_SAFE_CATEGORY_INTERFACE(CKTranscriptControllerAccessibility)

#pragma mark - accessibilityLocalizedString

/* Exported (symbol _accessibilityLocalizedString), as on the 3GS. */
NSString *accessibilityLocalizedString(NSString *key) {
    static NSBundle *axBundle = nil;
    if (axBundle == nil) {
        axBundle = [NSBundle bundleWithIdentifier:@"com.apple.ChatKitFramework.axbundle"];
        if (axBundle == nil) {
            return nil;
        }
    }
    return [axBundle localizedStringForKey:key value:@"" table:@"Accessibility"];
}

#pragma mark - AXChatKitGlue

/* VOT2G: __Failover is initialised data (nm: D) on the 3GS; keep it in __DATA,__data rather than
 * zero-fill so the symbol type matches too. */
__attribute__((section("__DATA,__data"))) id _Failover = nil;

/* VOT2G: UIAccessibilityInstallSafeCategory() raises when the category class does not exist; a
 * category class missing from this build would be skipped (and traced) instead. Every class of the
 * 3GS bundle is in this build, so the guard never fires; it stays as protection inside the host. */
static void _CKAXInstallSafeCategory(NSString *categoryName) {
    if (NSClassFromString(categoryName) == Nil) {
        CKAX_TRACE(@"VOT2G: safe category %@ is not in this build, skipped", categoryName);
        return;
    }
    UIAccessibilityInstallSafeCategory(categoryName);
}

/* The bundle's NSPrincipalClass. +accessibilityBundles: AddressBookUI's and MessageUI's .axbundles
 * as well (the array stops at the first framework that is not loaded). */
@interface AXChatKitGlue : NSObject
+ (NSArray *)accessibilityBundles;
+ (void)accessibilityInitializeBundle;
@end

@implementation AXChatKitGlue

+ (NSArray *)accessibilityBundles {
    return [NSArray arrayWithObjects:[NSBundle bundleWithIdentifier:@"com.apple.AddressBookUI"],
                                     [NSBundle bundleWithIdentifier:@"com.apple.messageui"], nil];
}

+ (void)accessibilityInitializeBundle {
    if (_Failover == nil) {
        CKAX_TRACE(@"VOT2G: +[AXChatKitGlue accessibilityInitializeBundle] in %@",
                   [[NSBundle mainBundle] bundleIdentifier]);
        _Failover = [[self allocWithZone:NULL] init];
        _CKAXInstallSafeCategory(@"CKConversationListCellAccessibility");
        _CKAXInstallSafeCategory(@"CKMessageCellAccessibility");
        _CKAXInstallSafeCategory(@"CKSimpleBalloonViewAccessibility");
        _CKAXInstallSafeCategory(@"CKImageBalloonViewAccessibility");
        _CKAXInstallSafeCategory(@"CKGenericFileBalloonViewAccessibility");
        _CKAXInstallSafeCategory(@"CKTranscriptTableViewAccessibility");
        _CKAXInstallSafeCategory(@"CKSendingProgressViewAccessibility");
        _CKAXInstallSafeCategory(@"ChatKitUIPushButtonAccessibility");
        _CKAXInstallSafeCategory(@"ChatKitUINavigationButtonAccessibility");
        _CKAXInstallSafeCategory(@"ChatKitUIButtonAccessibility");
        _CKAXInstallSafeCategory(@"CKConversationListControllerAccessibility");
        _CKAXInstallSafeCategory(@"MailToolbarButtonAccessibility");
        _CKAXInstallSafeCategory(@"CKTranscriptControllerAccessibility");
        CKAX_TRACE(@"VOT2G: ChatKitFramework.axbundle initialised: failover %p, 13 safe categories", _Failover);
    }
}

@end

#pragma mark - The compose, photo and send buttons

@implementation ChatKitUINavigationButtonAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"UINavigationButton");
}

@end

@implementation ChatKitUINavigationButtonAccessibility_super
@end

@implementation ChatKitUINavigationButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"composeButton"]) {
        return accessibilityLocalizedString(@"compose.button.text");
    }
    return [super accessibilityLabel];
}

@end

@implementation ChatKitUIButtonAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"UIButton");
}

@end

@implementation ChatKitUIButtonAccessibility_super
@end

@implementation ChatKitUIButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"photoButton"]) {
        return accessibilityLocalizedString(@"photo.button.text");
    }
    return [super accessibilityLabel];
}

@end

@implementation ChatKitUIPushButtonAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"UIPushButton");
}

@end

@implementation ChatKitUIPushButtonAccessibility_super
@end

@implementation ChatKitUIPushButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"sendButton"]) {
        return accessibilityLocalizedString(@"send.button.text");
    }
    return [super accessibilityLabel];
}

@end

#pragma mark - CKTextView (the message entry field)

@implementation CKTextViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityValue {
    return [self safeValueForKey:@"text"];
}

- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"textview.message");
}

/* The field's frame widened by 6 points (3GS 0xb6c, from the disassembly): in landscape
 * (-[UIApplication orientation] is 90 or -90) x - 6 and width + 6, else y - 6 and height + 6. */
- (CGRect)accessibilityFrame {
    CGRect frame = [super accessibilityFrame];
    if ([UIApp orientation] == -90 || [UIApp orientation] == 90) {
        frame.origin.x -= 6.0f;
        frame.size.width += 6.0f;
    } else {
        frame.origin.y -= 6.0f;
        frame.size.height += 6.0f;
    }
    return frame;
}

@end

@implementation CKTextViewAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKTextView");
}

@end

@implementation CKTextViewAccessibility_super
@end


#pragma mark - CKMessageCell

@implementation CKMessageCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_balloonView"] accessibilityLabel];
}

- (id)_accessibilityTextViewTextOperationResponder {
    return [self safeValueForKey:@"_balloonView"];
}

/* A failed message shows a retry button: name it. */
- (void)setFailed:(BOOL)failed {
    [super setFailed:failed];
    [[self safeValueForKey:@"_failedButton"] setAccessibilityLabel:accessibilityLocalizedString(@"failure.button.text")];
}

@end

@implementation CKMessageCellAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKMessageCell");
}

@end

@implementation CKMessageCellAccessibility_super
@end


#pragma mark - CKSendingProgressView

@implementation CKSendingProgressViewAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKSendingProgressView");
}

@end

@implementation CKSendingProgressViewAccessibility_super
@end

@implementation CKSendingProgressViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* The progress as a percentage (progressValue * 100, a float) through the format string. */
- (NSString *)accessibilityLabel {
    float progress = [[self safeValueForKey:@"progressValue"] floatValue];
    return [NSString stringWithFormat:accessibilityLocalizedString(@"message.send.progress.format"),
                                      (double)(progress * 100.0f)];
}

@end

#pragma mark - CKConversationListCell (a conversation row)

@implementation CKConversationListCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

/* "<from>, <date>, <summary>, " (each part only when non-empty). */
- (id)accessibilityTableViewCellText {
    id from = [[self safeValueForKey:@"_fromLabel"] accessibilityLabel];
    id date = [[self safeValueForKey:@"_dateLabel"] accessibilityLabel];
    id summary = [[self safeValueForKey:@"_summaryLabel"] accessibilityLabel];
    NSMutableString *text = [NSMutableString string];
    if ([from length] != 0) {
        [text appendFormat:@"%@, ", from];
    }
    if ([date length] != 0) {
        [text appendFormat:@"%@, ", date];
    }
    if ([summary length] != 0) {
        [text appendFormat:@"%@, ", summary];
    }
    return text;
}

@end

@implementation CKConversationListCellAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKConversationListCell");
}

@end

@implementation CKConversationListCellAccessibility_super
@end

#pragma mark - CKTranscriptTableView

@implementation CKTranscriptTableViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

@end

@implementation CKTranscriptTableViewAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKTranscriptTableView");
}

@end

@implementation CKTranscriptTableViewAccessibility_super
@end

#pragma mark - Message balloons

/* The balloon's format by its orientation: 0 the buddy's message, 1 yours, otherwise the generic
 * balloon format (looked up first, as on the 3GS). */
static NSString *_messageFormatForOrientation(NSInteger orientation) {
    NSString *format = accessibilityLocalizedString(@"balloon.message.format");
    if (orientation == 0) {
        format = accessibilityLocalizedString(@"balloon.buddy.message.format");
    } else if (orientation == 1) {
        format = accessibilityLocalizedString(@"balloon.your.message.format");
    }
    return format;
}

@implementation CKSimpleBalloonViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSString *)accessibilityLabel {
    NSString *format = _messageFormatForOrientation([[self safeValueForKey:@"orientation"] integerValue]);
    return [NSString stringWithFormat:format, [self safeValueForKey:@"_text"]];
}

@end

@implementation CKImageBalloonViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

- (NSString *)accessibilityLabel {
    NSString *format = _messageFormatForOrientation([[self safeValueForKey:@"orientation"] integerValue]);
    return [NSString stringWithFormat:format, @""];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return [super accessibilityTraits] | UIAccessibilityTraitImage;
}

@end

@implementation CKGenericFileBalloonViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return NO;
}

/* "<text> <subtext>" in the balloon format. */
- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    id text = [self safeValueForKey:@"_text"];
    if ([text length] != 0) {
        [label appendString:text];
    }
    id subtext = [self safeValueForKey:@"_subtext"];
    if ([subtext length] != 0) {
        if ([label length] != 0) {
            [label appendString:@" "];
        }
        [label appendString:subtext];
    }
    NSString *format = _messageFormatForOrientation([[self safeValueForKey:@"orientation"] integerValue]);
    return [NSString stringWithFormat:format, label];
}

@end

@implementation CKGenericFileBalloonViewAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKGenericFileBalloonView");
}

@end

@implementation CKGenericFileBalloonViewAccessibility_super
@end

@implementation CKImageBalloonViewAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKImageBalloonView");
}

@end

@implementation CKImageBalloonViewAccessibility_super
@end

@implementation CKSimpleBalloonViewAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKSimpleBalloonView");
}

@end

@implementation CKSimpleBalloonViewAccessibility_super
@end

#pragma mark - CKConversationListController

@implementation CKConversationListControllerAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKConversationListController");
}

@end

@implementation CKConversationListControllerAccessibility_super
@end

@implementation CKConversationListControllerAccessibility (SafeCategory)

/* On rotation the conversation table's cached AX children are dropped (UIKit.axbundle's
 * -_accessibilityClearChildren, sent through KVC). */
- (BOOL)shouldAutorotateToInterfaceOrientation:(int)orientation {
    BOOL rotate = [super shouldAutorotateToInterfaceOrientation:orientation];
    if (rotate) {
        [[self safeValueForKey:@"_table"] safeValueForKey:@"_accessibilityClearChildren"];
    }
    return rotate;
}

@end

#pragma mark - MailToolbarButton

@implementation MailToolbarButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_titleLabel"] accessibilityLabel];
}

@end

@implementation MailToolbarButtonAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"MailToolbarButton");
}

@end

@implementation MailToolbarButtonAccessibility_super
@end

#pragma mark - CKTranscriptController (load CalendarUI / PhotoLibrary first)

@implementation CKTranscriptControllerAccessibility

+ (void)_initializeSafeCategory {
    CKAX_INSTALL_ON(@"CKTranscriptController");
}

@end

@implementation CKTranscriptControllerAccessibility_super
@end

/* Loading the framework bundle first makes NSBundleAccessibility load its .axbundle too. */
static void _loadPhotoLibraryBundle(void) {
    NSString *path = [UISystemRootDirectory() stringByAppendingPathComponent:@"System/Library/PrivateFrameworks/PhotoLibrary.framework"];
    NSBundle *bundle = [NSBundle bundleWithPath:path];
    if (![bundle isLoaded]) {
        [bundle load];
    }
}

@implementation CKTranscriptControllerAccessibility (SafeCategory)

- (void)_showVCalViewerForRow:(int)row {
    NSString *path = [UISystemRootDirectory() stringByAppendingPathComponent:@"System/Library/PrivateFrameworks/CalendarUI.framework"];
    NSBundle *bundle = [NSBundle bundleWithPath:path];
    if (![bundle isLoaded]) {
        [bundle load];
    }
    [super _showVCalViewerForRow:row];
}

- (void)_showPhotoScrollerForTranscriptStartingAtRow:(int)row {
    _loadPhotoLibraryBundle();
    [super _showPhotoScrollerForTranscriptStartingAtRow:row];
}

- (void)_showPhotoPickerWithSourceType:(unsigned int)sourceType {
    _loadPhotoLibraryBundle();
    [super _showPhotoPickerWithSourceType:sourceType];
}

- (void)actionSheet:(id)actionSheet clickedButtonAtIndex:(int)index {
    _loadPhotoLibraryBundle();
    [super actionSheet:actionSheet clickedButtonAtIndex:index];
}

@end
