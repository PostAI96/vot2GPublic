#ifndef ACCESSIBILITYSETTINGS_H
#define ACCESSIBILITYSETTINGS_H

/* /System/Library/PreferenceBundles/AccessibilitySettings.bundle/AccessibilitySettings
 * (iPhoneOS 3.1.3, NSPrincipalClass AccessibilitySettingsController), reconstructed for armv6 from
 * analysis/ghidra/core/AccessibilitySettings.c and analysis/headers_3gs/AccessibilitySettings.h.
 * Instance sizes match the 3GS: AccessibilitySettingsController 97, AccessibilityListController 96,
 * VoiceOverController 104, ZoomController 100, TripleClickController 104, AXHeaderValueCell 112,
 * VoiceOverGestureHelpView 44, VOGestureMat 33. */

#include "vo2g_prefs.h"

#ifdef __OBJC__

@class VoiceOverGestureHelpView, UILabel;

@interface AccessibilitySettingsController : PSListController {
@public
    BOOL _didConfirmDisabling;
}
- (id)AXInspectorEnabled:(PSSpecifier *)specifier;
- (void)setAXInspectorEnabled:(id)value specifier:(PSSpecifier *)specifier;
- (void)_enableAXInspector;
- (id)tripleClickStatus:(PSSpecifier *)specifier;
- (id)voiceOverTouchEnabled:(PSSpecifier *)specifier;
- (id)zoomTouchEnabled:(PSSpecifier *)specifier;
- (void)accessibilitySetPreference:(id)value specifier:(PSSpecifier *)specifier;
- (id)accessibilityPreferenceForSpecifier:(PSSpecifier *)specifier;
- (void)_handleMonoAudioEnabled:(BOOL)enabled;
- (void)_handleSpeakCorrectionsEnabled:(BOOL)enabled;
- (void)_handleInvertColorsEnabled:(BOOL)enabled;
- (void)disableOption:(NSString *)preferenceKey;
- (BOOL)confirmDisablingWithString:(NSString *)message forKey:(NSString *)iTunesKey;
- (void)alertView:(UIView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex;
- (PSSpecifier *)specifierForKey:(NSString *)key;
- (NSArray *)specifiers;
- (void)handleReloadSpecifiers;
- (void)dealloc;
- (id)initForContentSize:(CGSize)size;
@end

@interface AccessibilityListController : PSListController
- (float)preferencesTable:(UIPreferencesTable *)table heightForRow:(int)row inGroup:(int)group withProposedHeight:(float)proposed;
- (void)_handleReloadSpecifiers;
- (void)setButtonCellStatus:(BOOL)enabled forSpecifier:(PSSpecifier *)specifier;
- (void)dealloc;
- (id)initForContentSize:(CGSize)size;
@end

@interface VoiceOverController : AccessibilityListController {
@public
    PSSpecifier *_voiceOverOnSpecifier;
    VoiceOverGestureHelpView *_gestureHelpView;
}
+ (void)setVoiceOverEnabled:(BOOL)enabled;
- (id)hintsEnabled:(PSSpecifier *)specifier;
- (void)setHintsEnabled:(id)value specifier:(PSSpecifier *)specifier;
- (id)speakingRate:(PSSpecifier *)specifier;
- (void)setSpeakingRate:(id)value specifier:(PSSpecifier *)specifier;
- (id)voiceOverTouchEnabled:(PSSpecifier *)specifier;
- (void)setTypingFeedback:(id)value specifier:(PSSpecifier *)specifier;
- (id)typingFeedback:(PSSpecifier *)specifier;
- (void)startGestureHelp:(PSSpecifier *)specifier;
- (void)setVoiceOverTouchEnabled:(id)value specifier:(PSSpecifier *)specifier;
- (void)alertView:(UIView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex;
- (NSArray *)specifiers;
- (void)reloadSpecifier:(PSSpecifier *)specifier;
- (void)reload;
- (void)_voiceOverTouchEnabledChange;
- (PSSpecifier *)_specifierForKey:(NSString *)key;
- (void)dealloc;
- (id)initForContentSize:(CGSize)size;
@end

@interface ZoomController : AccessibilityListController {
@public
    PSSpecifier *_zoomOnSpecifier;
}
+ (void)setZoomEnabled:(BOOL)enabled;
- (id)zoomTouchEnabled:(PSSpecifier *)specifier;
- (void)setZoomTouchEnabled:(id)value specifier:(PSSpecifier *)specifier;
- (void)alertView:(UIView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex;
- (NSArray *)specifiers;
- (PSSpecifier *)_zoomTouchEnabledSpecifier;
@end

@interface AXHeaderValueCell : PSTableCell {
@public
    UILabel *_headerLabel;
    UILabel *_contentLabel;
}
- (void)drawTitleInRect:(CGRect)rect selected:(BOOL)selected;
- (id)initWithFrame:(CGRect)frame specifier:(PSSpecifier *)specifier;
@end

@interface TripleClickController : PSListController {
@public
    UIPreferencesTableCell *_selectedCell;
    int _selectedRow;
}
- (void)listItemSelected:(UIPreferencesTableCell *)cell;
- (id)table:(UIPreferencesTable *)table cellForRow:(int)row column:(id)column;
- (BOOL)preferencesTable:(UIPreferencesTable *)table isRow:(int)row checkedInRadioGroup:(int)group;
- (BOOL)preferencesTable:(UIPreferencesTable *)table isRadioGroup:(int)group;
- (void)dealloc;
- (NSArray *)specifiers;
@end

@interface VoiceOverGestureHelpView : UIView {
@public
    UILabel *_titleLabel;
    UILabel *_infoLabel;
}
- (void)dealloc;
- (void)hide;
- (void)show;
- (void)_gestureHelpDonePressed;
- (void)setTitleText:(NSString *)title infoText:(NSString *)info;
- (void)_accessibilitySetCurrentGesture:(NSArray *)gesture;
- (id)init;
@end

@interface VOGestureMat : UIView
- (void)_accessibilitySetCurrentGesture:(NSArray *)gesture;
- (void)drawRect:(CGRect)rect;
- (CGRect)_accessibilityGesturePracticeRegion;
- (UIAccessibilityTraits)accessibilityTraits;
- (NSString *)accessibilityLabel;
- (BOOL)isAccessibilityElement;
@end

#endif /* __OBJC__ */

#endif /* ACCESSIBILITYSETTINGS_H */
