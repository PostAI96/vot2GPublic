#include "NOTESAXInternal.h"

/* MobileNotes.axbundle, the rest of the 3GS bundle (__text 0x1314-0x18e0): the notes list rows and
 * date view, the Notes buttons (to-do checkmark, email, trash, previous / next), the empty-list
 * label, screen-change notifications when a note is deleted, mailed or paged, and loading
 * MessageUI's .axbundle with MessageUI. */

typedef uint32_t UIAccessibilityNotifications;
extern UIAccessibilityNotifications UIAccessibilityScreenChangedNotification;
extern void UIAccessibilityPostNotification(UIAccessibilityNotifications notification, void *argument);
extern UIAccessibilityTraits UIAccessibilityTraitButton;
extern UIAccessibilityTraits UIAccessibilityTraitNotEnabled;

@interface UIAccessibilityLoader : NSObject
+ (NSBundle *)_loadAXBundleForBundle:(NSBundle *)bundle didLoad:(BOOL *)didLoad;
@end

@interface NSObject (NOTESAXViewMessages)
- (id)accessibilityIdentification;
- (UIAccessibilityTraits)accessibilityTraits;
+ (void)loadMessageUIIfNecessary;
- (void)deleteButtonClicked;
- (void)emailButtonClicked;
- (void)directionButtonClicked:(int)direction orNote:(id)note;
@end

NOTESAX_SAFE_CATEGORY_INTERFACE(NoteCellAccessibility)
NOTESAX_SAFE_CATEGORY_INTERFACE(NoteDateViewAccessibility)
NOTESAX_SAFE_CATEGORY_INTERFACE(NotesNavigationButtonAccessibility)
NOTESAX_SAFE_CATEGORY_INTERFACE(MobileNotesUIButtonAccessibility)
NOTESAX_SAFE_CATEGORY_INTERFACE(NotesTableViewAccessibility)
NOTESAX_SAFE_CATEGORY_INTERFACE(ResumableViewControllerAccessibility)
NOTESAX_SAFE_CATEGORY_INTERFACE(NotesDisplayControllerAccessibility)
NOTESAX_SAFE_CATEGORY_INTERFACE(NotesListControllerAccessibility)

#pragma mark - NoteCell (a note in the list)

@implementation NoteCellAccessibility

+ (void)_initializeSafeCategory {
    NOTESAX_INSTALL_ON(@"NoteCell");
}

@end

@implementation NoteCellAccessibility_super
@end

@implementation NoteCellAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton;
}

/* "<title>. <date>. " (each part only when non-empty). */
- (NSString *)accessibilityLabel {
    id title = [[self safeValueForKey:@"_titleLabel"] accessibilityLabel];
    id date = [[self safeValueForKey:@"_dateLabel"] accessibilityLabel];
    NSMutableString *label = [NSMutableString string];
    if ([title length] != 0) {
        [label appendFormat:@"%@. ", title];
    }
    if ([date length] != 0) {
        [label appendFormat:@"%@. ", date];
    }
    return label;
}

@end

#pragma mark - NoteDateView

@implementation NoteDateViewAccessibility

+ (void)_initializeSafeCategory {
    NOTESAX_INSTALL_ON(@"NoteDateView");
}

@end

@implementation NoteDateViewAccessibility_super
@end

@implementation NoteDateViewAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

/* "<friendly day>. <date>. <time>." */
- (NSString *)accessibilityLabel {
    id date = [[self safeValueForKey:@"_dateLabel"] accessibilityLabel];
    id time = [[self safeValueForKey:@"_timeLabel"] accessibilityLabel];
    id friendly = [[self safeValueForKey:@"_userFriendlyLabel"] accessibilityLabel];
    return [NSString stringWithFormat:@"%@. %@. %@.", friendly, date, time];
}

@end

#pragma mark - NotesNavigationButton

@implementation NotesNavigationButtonAccessibility (SafeCategory)

- (BOOL)isAccessibilityElement {
    return YES;
}

@end

@implementation NotesNavigationButtonAccessibility

+ (void)_initializeSafeCategory {
    NOTESAX_INSTALL_ON(@"NotesNavigationButton");
}

@end

@implementation NotesNavigationButtonAccessibility_super
@end

#pragma mark - UIButton (the Notes toolbar buttons)

@implementation MobileNotesUIButtonAccessibility

+ (void)_initializeSafeCategory {
    NOTESAX_INSTALL_ON(@"UIButton");
}

@end

@implementation MobileNotesUIButtonAccessibility_super
@end

@implementation MobileNotesUIButtonAccessibility (SafeCategory)

/* A disabled previous / next button is "dimmed". */
- (UIAccessibilityTraits)accessibilityTraits {
    UIAccessibilityTraits traits = [super accessibilityTraits];
    if (![[self safeValueForKey:@"isEnabled"] boolValue]) {
        id identification = [self accessibilityIdentification];
        if ([identification isEqualToString:@"LeftButton"] || [identification isEqualToString:@"RightButton"]) {
            traits |= UIAccessibilityTraitNotEnabled;
        }
    }
    return traits;
}

- (NSString *)accessibilityLabel {
    id identification = [self accessibilityIdentification];
    NSString *key;
    if ([identification isEqualToString:@"checkmarkButton"]) {
        key = @"todo.checkmark.button";
    } else if ([identification isEqualToString:@"EmailButton"]) {
        key = @"email.button.text";
    } else if ([identification isEqualToString:@"TrashButton"]) {
        key = @"trash.button.text";
    } else if ([identification isEqualToString:@"LeftButton"]) {
        key = @"left.button.text";
    } else if ([identification isEqualToString:@"RightButton"]) {
        key = @"right.button.text";
    } else {
        return [super accessibilityLabel];
    }
    return accessibilityLocalizedString(key);
}

@end

#pragma mark - NotesTableView

@implementation NotesTableViewAccessibility

+ (void)_initializeSafeCategory {
    NOTESAX_INSTALL_ON(@"NotesTableView");
}

@end

@implementation NotesTableViewAccessibility_super
@end

@implementation NotesTableViewAccessibility (SafeCategory)

/* An empty list speaks its "No Notes" label. */
- (NSString *)accessibilityLabel {
    NSString *label = [[self safeValueForKey:@"_emptyContentLabel"] accessibilityLabel];
    if ([label length] == 0) {
        label = [super accessibilityLabel];
    }
    return label;
}

@end

#pragma mark - ResumableViewController

@implementation ResumableViewControllerAccessibility

+ (void)_initializeSafeCategory {
    NOTESAX_INSTALL_ON(@"ResumableViewController");
}

@end

@implementation ResumableViewControllerAccessibility_super
@end

@implementation ResumableViewControllerAccessibility (SafeCategory)

/* Once Notes has loaded MessageUI, load its .axbundle too. */
+ (void)loadMessageUIIfNecessary {
    [super loadMessageUIIfNecessary];
    BOOL didLoad = NO;
    [UIAccessibilityLoader _loadAXBundleForBundle:[NSBundle bundleWithIdentifier:@"com.apple.messageui"] didLoad:&didLoad];
}

@end

#pragma mark - NotesDisplayController and NotesListController

@implementation NotesDisplayControllerAccessibility

+ (void)_initializeSafeCategory {
    NOTESAX_INSTALL_ON(@"NotesDisplayController");
}

@end

@implementation NotesDisplayControllerAccessibility_super
@end

@implementation NotesDisplayControllerAccessibility (SafeCategory)

- (void)deleteButtonClicked {
    [super deleteButtonClicked];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

- (void)emailButtonClicked {
    [super emailButtonClicked];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end

@implementation NotesListControllerAccessibility

+ (void)_initializeSafeCategory {
    NOTESAX_INSTALL_ON(@"NotesListController");
}

@end

@implementation NotesListControllerAccessibility_super
@end

@implementation NotesListControllerAccessibility (SafeCategory)

/* Paging to the previous / next note is a new screen. */
- (void)directionButtonClicked:(int)direction orNote:(id)note {
    [super directionButtonClicked:direction orNote:note];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, NULL);
}

@end
