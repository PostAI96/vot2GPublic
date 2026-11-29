#include "MobilePhoneAXInternal.h"

/* MobilePhone.axbundle, part 3 (3GS __text 0x14b8-0x2988): Recents, Favourites, Voicemail, the
 * in-call screen and the call summary. Linked after MobilePhoneAX.m (glue, app label) so the classes
 * come in the 3GS __objc_classlist order; method order inside each category follows the 3GS method
 * lists. Format strings were taken from the thumb disassembly where Ghidra dropped them. */

/* Exported (nm: S, __DATA,__const), as on the 3GS: the keys of the call dictionaries the call
 * summary reads. */
NSString *const kTimeStringForDisplay = @"TimeStringForDisplay";
NSString *const kTimeValue = @"kTimeValue";
NSString *const kTimeUnits = @"kTimeUnits";
NSString *const kRecentCallType = @"RecentCallType";
NSString *const kRecentCallDuration = @"RecentCallDuration";
NSString *const kRecentCallDate = @"RecentCallDate";

#pragma mark - Recents

APPAX_DECLARE_SAFE_CATEGORY(RecentCallCellAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(RecentCallCellAccessibility, @"RecentCallCell")

@implementation RecentCallCellAccessibility (SafeCategory)

/* "<Incoming|Outgoing|Missed|Unsuccessful>: <name>, [(<n> calls), ]<number label>, Last call: <date>",
 * as an AXAttributedString: the name (when it contains digits) carries the phone-number token over
 * its range plus one character, and the date carries the date label's own token. */
- (id)accessibilityTableViewCellText {
    id name = [self safeValueForKey:@"_name"];
    id countString = [self safeValueForKey:@"_countString"];
    id numberLabel = [self safeValueForKey:@"_numberLabel"];
    double date = [[self safeValueForKey:@"_date"] doubleValue];
    int callType = [[self safeValueForKey:@"_callType"] intValue];

    id dateLabel = [[UIDateLabel allocWithZone:NULL] init];
    [dateLabel setTimeInterval:date];
    id dateText = [dateLabel accessibilityLabel];
    id dateToken = nil;
    if ([dateText isAXAttributedString]) {
        id attributes = [dateText attributesAtIndex:0 effectiveRange:NULL];
        if ([attributes count] != 0) {
            dateToken = [[attributes allKeys] lastObject];
        }
    }
    [dateLabel release];

    NSString *typeKey;
    if (callType == 2) {
        typeKey = @"call.outgoing";
    } else if (callType == 3) {
        typeKey = @"call.missed";
    } else if (callType == 1) {
        typeKey = @"call.incoming";
    } else {
        typeKey = @"call.failed";
    }
    NSString *type = accessibilityLocalizedString(typeKey);
    NSString *text;
    if ([countString length] == 0) {
        text = [type stringByAppendingFormat:accessibilityLocalizedString(@"recent.call.format.nocount"), name, numberLabel,
                                             dateText];
    } else {
        NSString *formatKey = ([countString intValue] == 1) ? @"recent.call.format.count.one"
                                                            : @"recent.call.format.count.many";
        text = [type stringByAppendingFormat:accessibilityLocalizedString(formatKey), name, countString, numberLabel,
                                             dateText];
    }

    NSRange nameRange = {NSNotFound, 0};
    if (name != nil) {
        NSRange digits = [name rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]];
        if (digits.location != NSNotFound) {
            nameRange = [text rangeOfString:name];
            nameRange.length = nameRange.length + 1;
        }
    }
    NSRange dateRange = {NSNotFound, 0};
    if (dateText != nil) {
        dateRange = [text rangeOfString:dateText];
    }
    AXAttributedString *cellText = [AXAttributedString axAttributedStringWithString:text];
    if (nameRange.location != NSNotFound) {
        [cellText setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenPhoneNumber withRange:nameRange];
    }
    if (dateToken != nil && dateRange.location != NSNotFound) {
        [cellText setAttribute:(id)kCFBooleanTrue forKey:dateToken withRange:dateRange];
    }
    return cellText;
}

@end

#pragma mark - Favourites tabs, in-call display

APPAX_DECLARE_SAFE_CATEGORY(SixSquareButtonAccessibility)

@implementation SixSquareButtonAccessibility (SafeCategory)

/* The in-call buttons (mute, keypad, speaker, ...): selected while on. */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if ([[self safeValueForKey:@"selected"] boolValue]) {
        traits |= UIAccessibilityTraitSelected;
    }
    return traits;
}

- (NSString *)accessibilityLabel {
    return [self safeValueForKey:@"title"];
}

@end

APPAX_DEFINE_SAFE_CATEGORY(SixSquareButtonAccessibility, @"SixSquareButton")

APPAX_DECLARE_SAFE_CATEGORY(InCallLCDViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(InCallLCDViewAccessibility, @"InCallLCDView")

@implementation InCallLCDViewAccessibility (SafeCategory)

/* The in-call display's lines (name, number, labels, call timer), joined with ", ". */
- (NSString *)accessibilityLabel {
    id parts[6];
    parts[0] = [self safeValueForKey:@"text"];
    parts[1] = [self safeValueForKey:@"text2"];
    parts[2] = [self safeValueForKey:@"_originalLabel"];
    parts[3] = [self safeValueForKey:@"_alternateLabel"];
    parts[4] = [self safeValueForKey:@"_originalLabel2"];
    parts[5] = [self safeValueForKey:@"_alternateLabel2"];
    NSMutableString *label = [NSMutableString string];
    for (int i = 0; i != 6; i++) {
        if ([parts[i] length] != 0) {
            if ([label length] != 0) {
                [label appendString:@", "];
            }
            [label appendString:parts[i]];
        }
    }
    return label;
}

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

APPAX_DECLARE_SAFE_CATEGORY(VoicemailReflectionButtonAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(VoicemailReflectionButtonAccessibility, @"VoicemailReflectionButton")

@implementation VoicemailReflectionButtonAccessibility (SafeCategory)

/* "Set up now". */
- (NSString *)accessibilityLabel {
    return accessibilityLocalizedString(@"voicemail.setup.button");
}

@end

/* Installed on UIKit's UITextLabel: the voicemail prompt label is an element that does not ignore
 * touches. */
APPAX_DECLARE_SAFE_CATEGORY(UITextLabelAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(UITextLabelAccessibility, @"UITextLabel")

@implementation UITextLabelAccessibility (MobilePhoneSafeCategory)

- (BOOL)isAccessibilityElement {
    if ([[self accessibilityIdentification] isEqualToString:@"voicemailPrompt"]) {
        return YES;
    }
    return [super isAccessibilityElement];
}

- (BOOL)_accessibilityIgnoresMouseEvents {
    if ([[self accessibilityIdentification] isEqualToString:@"voicemailPrompt"]) {
        return NO;
    }
    return [super _accessibilityIgnoresMouseEvents];
}

@end

#pragma mark - Favourites, Voicemail

APPAX_DECLARE_SAFE_CATEGORY(SpeedDialCellAccessibility)

@implementation SpeedDialCellAccessibility (SafeCategory)

/* "<name>, <label>". */
- (id)accessibilityTableViewCellText {
    id title = [[self safeValueForKey:@"_titleTextLabel"] accessibilityLabel];
    id label = [[self safeValueForKey:@"_labelTextLabel"] accessibilityLabel];
    NSMutableString *text = [NSMutableString string];
    if ([title length] != 0) {
        [text appendString:title];
    }
    if ([text length] != 0 && [label length] != 0) {
        [text appendString:@", "];
        [text appendString:label];
    }
    return text;
}

@end

APPAX_DEFINE_SAFE_CATEGORY(SpeedDialCellAccessibility, @"SpeedDialCell")

APPAX_DECLARE_SAFE_CATEGORY(VoicemailCellAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(VoicemailCellAccessibility, @"VoicemailCell")

@implementation VoicemailCellAccessibility (SafeCategory)

/* "New voicemail from <name> on <date>", "[Playing|Paused ]Voicemail from <name> on <date>", or just
 * the name when the message has no date. */
- (id)accessibilityTableViewCellText {
    id name = [self safeValueForKey:@"_displayName"];
    BOOL unread = [[self safeValueForKey:@"showUnreadMarker"] boolValue];
    int playStatus = [[self safeValueForKey:@"playStatus"] intValue];
    double date = [[self safeValueForKey:@"_date"] doubleValue];
    id dateLabel = [[UIDateLabel allocWithZone:NULL] init];
    [dateLabel setTimeInterval:date];
    id dateText = [dateLabel accessibilityLabel];
    [dateLabel release];
    NSString *status = nil;
    if (playStatus == 1) {
        status = accessibilityLocalizedString(@"voicemail.isplaying");
    } else if (playStatus == 2) {
        status = accessibilityLocalizedString(@"voicemail.ispaused");
    }
    if (date == 0.0) {
        return name;
    }
    if (!unread) {
        if (status != nil) {
            return [NSString stringWithFormat:accessibilityLocalizedString(@"voicemail.old.playstatus"), status, name,
                                              dateText];
        }
        return [NSString stringWithFormat:accessibilityLocalizedString(@"voicemail.old"), name, dateText];
    }
    return [NSString stringWithFormat:accessibilityLocalizedString(@"voicemail.new"), name, dateText];
}

@end

APPAX_DECLARE_SAFE_CATEGORY(VoicemailOfflineViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(VoicemailOfflineViewAccessibility, @"VoicemailOfflineView")

@implementation VoicemailOfflineViewAccessibility (SafeCategory)

- (id)initWithWidth:(float)width dueToRoaming:(BOOL)roaming {
    id view = [super initWithWidth:width dueToRoaming:roaming];
    [[view safeValueForKey:@"_unavailableLabel"] accessibilitySetIdentification:@"unavailableLabel"];
    return view;
}

@end

/* Installed on UIKit's UIThreePartButton: the number field's delete key reads "Delete". */
APPAX_DECLARE_SAFE_CATEGORY(UIPhoneThreePartButtonAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(UIPhoneThreePartButtonAccessibility, @"UIThreePartButton")

@implementation UIPhoneThreePartButtonAccessibility (MobilePhoneSafeCategory)

- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    if (identification != nil && [identification isEqualToString:@"lcdDeleteButton"]) {
        return accessibilityLocalizedString(@"delete.title");
    }
    return [super accessibilityLabel];
}

@end

#pragma mark - Call summary (Recents > info)

APPAX_DECLARE_SAFE_CATEGORY(CallSummaryHeaderViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(CallSummaryHeaderViewAccessibility, @"CallSummaryHeaderView")

@implementation CallSummaryHeaderViewAccessibility (SafeCategory)

- (NSInteger)indexOfAccessibilityElement:(id)element {
    return (NSInteger)[[self _accessibilityChildren] indexOfObject:element];
}

- (id)accessibilityElementAtIndex:(NSInteger)index {
    return [[self _accessibilityChildren] objectAtIndex:index];
}

- (NSInteger)accessibilityElementCount {
    return (NSInteger)[[self _accessibilityChildren] count];
}

- (void)dealloc {
    UIAccessibilitySetObjectIvarForKey(NULL, self);
    [super dealloc];
}

/* Up to two elements, built once and cached as an object ivar keyed by the view: "Incoming: <calls>"
 * over the upper part and "Outgoing: <calls>" below the second header.
 * VOT2G: the 3GS sends -_secondHeaderYPoint through objc_msgSend_stret and reads the y of a CGPoint
 * from an uninitialised stack buffer, although the app's method returns a float on the 3GS and on the
 * 2G alike (f8@0:4 in both MobilePhone executables; with the stret call the method also ran with the
 * buffer as self). Here it is sent as the float-returning method it is and that value is used as the
 * second header's y. */
- (id)_accessibilityChildren {
    NSMutableArray *children = UIAccessibilityObjectIvarForKey(self);
    if (children == nil) {
        children = [[NSMutableArray allocWithZone:NULL] init];
        UIAccessibilitySetObjectIvarForKey(children, self);
        [children release];
        id incomingKeys = [self safeValueForKey:@"_orderedIncomingCallDateKeys"];
        id outgoingKeys = [self safeValueForKey:@"_orderedOutgoingCallDateKeys"];
        CGRect frame = [self accessibilityFrame];
        CGFloat height = frame.size.height;
        CGFloat secondHeaderY = [self _secondHeaderYPoint];
        if ([incomingKeys count] != 0) {
            NSMutableString *label = [NSMutableString string];
            [label appendString:accessibilityLocalizedString(@"call.incoming")];
            id calls = [self _accessibilityStringForCalls:incomingKeys
                                       withDateDictionary:[self safeValueForKey:@"_incomingCallTimesByDate"]];
            if (calls != nil) {
                [label appendString:calls];
            }
            UIAccessibilityElement *element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [element setAccessibilityLabel:label];
            height = height - (secondHeaderY + frame.origin.y);
            frame.size.height = height;
            [element setAccessibilityFrame:frame];
            [children addObject:element];
            [element release];
        }
        if ([outgoingKeys count] != 0) {
            NSMutableString *label = [NSMutableString string];
            [label appendString:accessibilityLocalizedString(@"call.outgoing")];
            id calls = [self _accessibilityStringForCalls:outgoingKeys
                                       withDateDictionary:[self safeValueForKey:@"_outgoingCallTimesByDate"]];
            if (calls != nil) {
                [label appendString:calls];
            }
            frame.origin.y = frame.origin.y + secondHeaderY;
            UIAccessibilityElement *element = [[UIAccessibilityElement allocWithZone:NULL] initWithAccessibilityContainer:self];
            [element setAccessibilityLabel:label];
            frame.size.height = height - secondHeaderY;
            [element setAccessibilityFrame:frame];
            [children addObject:element];
            [element release];
        }
    }
    return children;
}

/* "<date>. Calls: <call>, <call>, " for each date key. */
- (id)_accessibilityStringForCalls:(id)keys withDateDictionary:(id)dictionary {
    NSMutableString *text = [NSMutableString string];
    for (id key in keys) {
        [text appendFormat:@"%@. ", key];
        [text appendString:accessibilityLocalizedString(@"calls")];
        for (id call in [dictionary valueForKey:key]) {
            [text appendFormat:@"%@, ", [self _accessibilityStringForCallDictionary:call]];
        }
    }
    return text;
}

/* "<time>, " then "Missed: , " / "Canceled: , " / "Unsuccessful: , " (types 3, 4, 0), or for a
 * completed call "<duration value>, <units>," from the view's own -_formatTimeInterval:. */
- (id)_accessibilityStringForCallDictionary:(id)call {
    NSMutableString *text = [NSMutableString string];
    id time = [call valueForKey:@"TimeStringForDisplay"];
    if (time != nil) {
        [text appendFormat:@"%@, ", time];
    }
    int type = [[call valueForKey:@"RecentCallType"] intValue];
    NSString *key;
    if (type == 3) {
        key = @"call.missed";
    } else if (type == 4) {
        key = @"call.canceled";
    } else if (type != 0) {
        int duration = (int)[[call valueForKey:@"RecentCallDuration"] doubleValue];
        id formatted = [self _formatTimeInterval:duration];
        [text appendFormat:@"%@, %@,", [formatted valueForKey:@"kTimeValue"], [formatted valueForKey:@"kTimeUnits"]];
        return text;
    } else {
        key = @"call.failed";
    }
    [text appendFormat:@"%@, ", accessibilityLocalizedString(key)];
    return text;
}

@end

#pragma mark - In-call screen, audio route, voicemail

APPAX_DECLARE_SAFE_CATEGORY(InCallControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(InCallControllerAccessibility, @"InCallController")

@implementation InCallControllerAccessibility (SafeCategory)

/* The in-call keypad appearing or going away re-lays out the screen. */
- (void)_keypadDualBottomBarFadedOut {
    [super _keypadDualBottomBarFadedOut];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_keypadFieldFadedOut {
    [super _keypadFieldFadedOut];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_dualDismissButtonClicked:(id)sender {
    [super _dualDismissButtonClicked:sender];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)_revealKeypadWithDuration:(float)duration label:(id)label {
    [super _revealKeypadWithDuration:duration label:label];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

- (void)viewWillBeDisplayed {
    [super viewWillBeDisplayed];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

APPAX_DECLARE_SAFE_CATEGORY(AudioDeviceViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(AudioDeviceViewAccessibility, @"AudioDeviceView")

@implementation AudioDeviceViewAccessibility (SafeCategory)

- (void)showTable {
    [super showTable];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

@end

APPAX_DECLARE_SAFE_CATEGORY(VoicemailMailboxControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(VoicemailMailboxControllerAccessibility, @"VoicemailMailboxController")

@implementation VoicemailMailboxControllerAccessibility (SafeCategory)

/* The empty voicemail list reads "No voicemails". */
- (id)init {
    id controller = [super init];
    if (controller != nil) {
        [[controller safeValueForKey:@"_table"] setAccessibilityLabel:accessibilityLocalizedString(@"voicemail.list.empty")];
    }
    return controller;
}

@end

APPAX_DECLARE_SAFE_CATEGORY(VoicemailGreetingViewAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(VoicemailGreetingViewAccessibility, @"VoicemailGreetingView")

@implementation VoicemailGreetingViewAccessibility (SafeCategory)

- (void)_controlsFinishedAnimatingUp {
    [super _controlsFinishedAnimatingUp];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, NULL);
}

/* The greeting's playback slider reads "Greeting position"; speech stops for the playback. */
- (void)_showCustomGreetingControls:(BOOL)show animating:(BOOL)animating {
    [super _showCustomGreetingControls:show animating:animating];
    [[[self safeValueForKey:@"_controlsView"] safeValueForKey:@"progressControl"]
        setAccessibilityLabel:accessibilityLocalizedString(@"greeting.playback.slider")];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, (void *)kAXAnnouncementTypeStopSpeech);
}

- (void)voicemailControlsView:(id)view buttonClicked:(int)button {
    [super voicemailControlsView:view buttonClicked:button];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, (void *)kAXAnnouncementTypeStopSpeech);
}

@end

APPAX_DECLARE_SAFE_CATEGORY(VoicemailNavigationControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(VoicemailNavigationControllerAccessibility, @"VoicemailNavigationController")

@implementation VoicemailNavigationControllerAccessibility (SafeCategory)

/* The voicemail playback slider reads "Voicemail position". */
- (id)controlsView {
    id view = [super controlsView];
    [[view safeValueForKey:@"progressControl"] setAccessibilityLabel:accessibilityLocalizedString(@"voicemail.playback.slider")];
    return view;
}

@end

APPAX_DECLARE_SAFE_CATEGORY(AVControllerAccessibility)
APPAX_DEFINE_SAFE_CATEGORY(AVControllerAccessibility, @"AVController")

@implementation AVControllerAccessibility (SafeCategory)

/* VoiceOver stops talking when a voicemail starts playing. */
- (BOOL)play:(id *)error {
    BOOL played = [super play:error];
    if ([[self attributeForKey:AVController_ClientNameAttribute] isEqualToString:@"Voicemail"]) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, (void *)kAXAnnouncementTypeStopSpeech);
    }
    return played;
}

@end
