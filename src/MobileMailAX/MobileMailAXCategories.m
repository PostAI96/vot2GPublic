#include "MobileMailAXInternal.h"

/* The 14 safe categories of MobileMail.axbundle (3GS __text 0x1714-0x23c0), in the 3GS __text order;
 * method order inside each category follows the 3GS method lists. Format strings were taken from the
 * thumb disassembly where Ghidra dropped them. Category names are the 3GS ones (SafeCategory,
 * MailAccessibilitySafeCategory, MobileMailSafeCategory), and the class MailboxContentViewCellAccessibiity
 * keeps its 3GS spelling. */

#pragma mark - PSSpecifier (account type list in "Add Account")

APPAX_DECLARE_SAFE_CATEGORY(PSSpecifierMailAccessibility)

@implementation PSSpecifierMailAccessibility (MailAccessibilitySafeCategory)

/* "Yahoo Mail", "AOL Mail", ".Mac Mail" for the logo rows; nil for the others. */
- (NSString *)accessibilityLabel {
    id name = [self safeValueForKey:@"name"];
    NSString *key;
    if ([name isEqualToString:@"Yahoo!"]) {
        key = @"yahoo.cell.text";
    } else if ([name isEqualToString:@"AOL"]) {
        key = @"aol.cell.text";
    } else if ([name isEqualToString:@".Mac"]) {
        key = @"dotmac.cell.text";
    } else {
        return nil;
    }
    return accessibilityLocalizedString(key);
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(PSSpecifierMailAccessibility, @"PSSpecifier")

#pragma mark - Mailbox list and message list

APPAX_DECLARE_SAFE_CATEGORY(MailboxTableCellAccessibility)

@implementation MailboxTableCellAccessibility (SafeCategory)

/* "<name> folder, <n> unread message(s)". */
- (NSString *)accessibilityLabel {
    NSInteger unread = [[[self safeValueForKey:@"_unreadBubble"] safeValueForKey:@"_unreadCount"] integerValue];
    NSString *countFormat = accessibilityLocalizedString(unread == 1 ? @"unread.count.singular" : @"unread.count.plural");
    NSString *count = [NSString stringWithFormat:countFormat, unread];
    id name = [[self safeValueForKey:@"_mailbox"] safeValueForKey:@"displayNameUsingSpecialNames"];
    NSString *folder = [NSString stringWithFormat:accessibilityLocalizedString(@"folder.name"), name];
    return [folder stringByAppendingFormat:@", %@", count];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MailboxTableCellAccessibility, @"MailboxTableCell")

APPAX_DECLARE_SAFE_CATEGORY(MailboxContentViewCellAccessibiity)

@implementation MailboxContentViewCellAccessibiity (SafeCategory)

/* "[Unread, ]<sender>, <subject>, <date>[, Replied][, Forwarded][, <n> attachment(s)]"; the date is
 * what a scratch UIDateLabel says for the message's time interval. */
- (NSString *)accessibilityLabel {
    id subject = [self safeValueForKey:@"subject"];
    id sender = [self safeValueForKey:@"sender"];
    double interval = [[self safeValueForKey:@"interval"] doubleValue];
    BOOL unread = [[self safeValueForKey:@"isUnread"] boolValue];
    BOOL replied = [[self safeValueForKey:@"isReplied"] boolValue];
    BOOL forwarded = [[self safeValueForKey:@"isForwarded"] boolValue];
    int attachments = [[[self safeValueForKey:@"_message"] safeValueForKey:@"numberOfAttachments"] intValue];
    NSMutableString *label = [NSMutableString string];
    if (unread) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:accessibilityLocalizedString(@"unread")];
    }
    if (sender != nil) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:sender];
    }
    if (subject != nil) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:subject];
    }
    if ([label length] != 0) {
        [label appendString:@", "];
    }
    id dateLabel = [[UIDateLabel allocWithZone:NULL] initWithFrame:CGRectZero];
    [dateLabel setTimeInterval:interval];
    [label appendString:[dateLabel accessibilityLabel]];
    [dateLabel release];
    if (replied) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:accessibilityLocalizedString(@"replied")];
    }
    if (forwarded) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        [label appendString:accessibilityLocalizedString(@"forwarded")];
    }
    if (attachments > 0) {
        if ([label length] != 0) {
            [label appendString:@", "];
        }
        NSString *format = accessibilityLocalizedString(attachments == 1 ? @"attachment.count.singular"
                                                                         : @"attachment.count.plural");
        [label appendFormat:format, attachments];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

/* Selected while the message is among the list's selected messages (edit mode). */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    id selected = [[[self safeValueForKey:@"superview"] safeValueForKey:@"delegate"] safeValueForKey:@"_selectedMessages"];
    if ([selected containsObject:[self safeValueForKey:@"_message"]]) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MailboxContentViewCellAccessibiity, @"MailboxContentViewCell")

#pragma mark - Status bar (checking / updated)

APPAX_DECLARE_SAFE_CATEGORY(MailStatusProgressBarViewAccessibility)

@implementation MailStatusProgressBarViewAccessibility (SafeCategory)

/* "<status>, <percent>%" while the delegate has a status. */
- (NSString *)accessibilityLabel {
    id status = [[self safeValueForKey:@"delegate"] safeValueForKey:@"status"];
    float progress = [[[self safeValueForKey:@"delegate"] safeValueForKey:@"progress"] floatValue];
    if (status == nil) {
        return nil;
    }
    return [NSString stringWithFormat:@"%@, %1.0f%%", status, (double)progress];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MailStatusProgressBarViewAccessibility, @"MailStatusProgressBarView")

APPAX_DECLARE_SAFE_CATEGORY(MailStatusUpdateViewAccessibility)

@implementation MailStatusUpdateViewAccessibility (SafeCategory)

/* "Updated, <date>, <time> <AM/PM>" when all four labels have text. */
- (NSString *)accessibilityLabel {
    id updated = [[self safeValueForKey:@"updatedLabel"] accessibilityLabel];
    id date = [[self safeValueForKey:@"dateLabel"] accessibilityLabel];
    id time = [[self safeValueForKey:@"timeLabel"] accessibilityLabel];
    id designator = [[self safeValueForKey:@"designatorLabel"] accessibilityLabel];
    if (updated == nil || date == nil || time == nil || designator == nil) {
        return nil;
    }
    return [NSString stringWithFormat:@"%@, %@, %@ %@", updated, date, time, designator];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MailStatusUpdateViewAccessibility, @"MailStatusUpdateView")

APPAX_DECLARE_SAFE_CATEGORY(MailStatusBarViewAccessibility)

@implementation MailStatusBarViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return [[self accessibilityLabel] length] != 0;
}

/* The label of its first subview (the progress or the "updated" view). */
- (NSString *)accessibilityLabel {
    id subviews = [self safeValueForKey:@"subviews"];
    if ([subviews count] == 0) {
        return nil;
    }
    return [[subviews objectAtIndex:0] accessibilityLabel];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MailStatusBarViewAccessibility, @"MailStatusBarView")

#pragma mark - Toolbar and navigation

/* Installed on UIKit's UISegment: the up / down arrows of a message are "Previous message" and
 * "Next message". */
APPAX_DECLARE_SAFE_CATEGORY(UIMailSegmentAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(UIMailSegmentAccessibility, @"UISegment")

@implementation UIMailSegmentAccessibility (MobileMailSafeCategory)

- (NSString *)accessibilityLabel {
    id control = [self safeValueForKey:@"superview"];
    id identification = [control accessibilityIdentification];
    if ([control isKindOfClass:[UISegmentedControl class]] && [identification isEqualToString:@"arrowControls"]) {
        id segments = [control safeValueForKey:@"_segments"];
        if ([segments count] == 2) {
            if ([segments objectAtIndex:0] == self) {
                return accessibilityLocalizedString(@"previous.message.text");
            }
            if ([segments objectAtIndex:1] == self) {
                return accessibilityLocalizedString(@"next.message.text");
            }
        }
    }
    return [super accessibilityLabel];
}

@end

/* Installed on UIKit's UIToolbarButton: Mail's transfer (move) button reads "Move". */
APPAX_DECLARE_SAFE_CATEGORY(UIMailToolbarButtonAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(UIMailToolbarButtonAccessibility, @"UIToolbarButton")

@implementation UIMailToolbarButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"transferButton"]) {
        return accessibilityLocalizedString(@"transfer.mail.button");
    }
    return [super accessibilityLabel];
}

@end

#pragma mark - Message view

APPAX_DECLARE_SAFE_CATEGORY(AddressAtomAccessibility)

@implementation AddressAtomAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton;
}

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_addressLabel"] accessibilityLabel];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(AddressAtomAccessibility, @"AddressAtom")

/* Installed on UIKit's UITextLabel: a label with an identification is always an element. */
APPAX_DECLARE_SAFE_CATEGORY(UIMailTextLabelAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(UIMailTextLabelAccessibility, @"UITextLabel")

@implementation UIMailTextLabelAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    if ([self accessibilityIdentification] != nil) {
        return YES;
    }
    return [super isAccessibilityElement];
}

@end

APPAX_DECLARE_SAFE_CATEGORY(MessageLoadButtonAccessibility)

@implementation MessageLoadButtonAccessibility (SafeCategory)

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"text"];
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MessageLoadButtonAccessibility, @"MessageLoadButton")

APPAX_DECLARE_SAFE_CATEGORY(MailButtonCellAccessibility)

@implementation MailButtonCellAccessibility (SafeCategory)

/* "Load more messages. 25 more to download. " style: each string followed by ". ". */
- (NSString *)accessibilityLabel {
    NSMutableString *label = [NSMutableString string];
    id load = [self safeValueForKey:@"loadString"];
    if (load != nil) {
        [label appendFormat:@"%@. ", load];
    }
    id counts = [self safeValueForKey:@"countsString"];
    if (counts != nil) {
        [label appendFormat:@"%@. ", counts];
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MailButtonCellAccessibility, @"MailButtonCell")

APPAX_DECLARE_SAFE_CATEGORY(MailToolbarButtonAccessibility)

@implementation MailToolbarButtonAccessibility (MailAccessibilitySafeCategory)

- (NSString *)accessibilityLabel {
    return [[self safeValueForKey:@"_titleLabel"] accessibilityLabel];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(MailToolbarButtonAccessibility, @"MailToolbarButton")

#pragma mark - Accounts

APPAX_DECLARE_SAFE_CATEGORY(AccountTableCellAccessibility)

@implementation AccountTableCellAccessibility (SafeCategory)

/* "<account>, <n> unread message(s)". */
- (NSString *)accessibilityLabel {
    NSInteger unread = [[[self safeValueForKey:@"_unreadBubble"] safeValueForKey:@"_unreadCount"] integerValue];
    NSString *countFormat = accessibilityLocalizedString(unread == 1 ? @"unread.count.singular" : @"unread.count.plural");
    NSString *count = [NSString stringWithFormat:countFormat, unread];
    return [[[self safeValueForKey:@"_accountTextLabel"] accessibilityLabel] stringByAppendingFormat:@", %@", count];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(AccountTableCellAccessibility, @"AccountTableCell")
