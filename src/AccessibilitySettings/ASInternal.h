#ifndef AS_INTERNAL_H
#define AS_INTERNAL_H

/* Private declarations for AccessibilitySettings.bundle: the UIKit classes and methods it calls
 * that the shared headers do not declare yet. */

#include "AccessibilitySettings.h"
#include "libAccessibility.h"
#include "UIAccessibility.h"

#ifdef __cplusplus
extern "C" {
#endif

extern void CFNotificationCenterRemoveEveryObserver(CFNotificationCenterRef center, const void *observer);

#ifdef __cplusplus
}
#endif

@class UIImage;

#ifdef __cplusplus
extern "C" {
#endif
extern UIImage *UIImageGetPinstripe(void);
#ifdef __cplusplus
}
#endif

@interface UIImage : NSObject
- (void)drawAsPatternInRect:(CGRect)rect;
@end

@interface UIColor : NSObject
+ (UIColor *)blackColor;
+ (UIColor *)whiteColor;
+ (UIColor *)clearColor;
+ (UIColor *)infoTextOverPinStripeTextColor;
@end

@interface UIFont : NSObject
+ (UIFont *)systemFontOfSize:(CGFloat)fontSize;
+ (UIFont *)boldSystemFontOfSize:(CGFloat)fontSize;
@end

@interface UILabel : UIView
- (void)setText:(NSString *)text;
- (void)setFont:(UIFont *)font;
- (void)setColor:(UIColor *)color;
- (void)setShadowColor:(UIColor *)color;
- (void)setShadowOffset:(CGSize)offset;
- (void)setNumberOfLines:(NSInteger)lines;
- (void)setTextAlignment:(int)alignment;
- (void)setLineBreakMode:(int)mode;
- (void)setOpaque:(BOOL)opaque;
- (CGSize)sizeThatFits:(CGSize)size;
- (CGSize)textSizeForWidth:(CGFloat)width;
@end

@interface UIAlertView : UIView
- (id)initWithTitle:(NSString *)title message:(NSString *)message delegate:(id)delegate cancelButtonTitle:(NSString *)cancelButtonTitle otherButtonTitles:(NSString *)otherButtonTitles, ...;
- (void)setRunsModal:(BOOL)runsModal;
- (void)show;
- (NSInteger)firstOtherButtonIndex;
- (NSInteger)cancelButtonIndex;
- (void)dismissWithClickedButtonIndex:(NSInteger)buttonIndex animated:(BOOL)animated;
@end

@interface UINavigationItem : NSObject
- (id)initWithTitle:(NSString *)title;
- (void)setHidesBackButton:(BOOL)hides;
- (void)setRightBarButtonItem:(id)item;
@end

@interface UIBarButtonItem : NSObject
- (id)initWithBarButtonSystemItem:(int)systemItem target:(id)target action:(SEL)action;
@end

@interface UINavigationBar : UIView
- (void)pushNavigationItem:(UINavigationItem *)item animated:(BOOL)animated;
@end

@interface UIView (ASAnimationDecls)
+ (void)beginAnimations:(NSString *)animationID;
+ (void)setAnimationDuration:(NSTimeInterval)duration;
+ (void)commitAnimations;
@end

@interface UIApplication (ASDecls)
+ (BOOL)isRunningInStoreDemoMode;
- (UIWindow *)keyWindow;
@end

@interface NSString (ASUIStringDrawingDecls)
- (CGSize)sizeWithFont:(UIFont *)font constrainedToSize:(CGSize)size lineBreakMode:(int)lineBreakMode;
@end

@interface NSNumber (ASDecls)
+ (NSNumber *)numberWithInteger:(NSInteger)value;
- (NSInteger)integerValue;
@end

/* Shared helper (exported, like on the 3GS): localized string from the bundle's .strings tables. */
#ifdef __cplusplus
extern "C" {
#endif
extern NSString *accessibilitySettingLocalizedStringForKey(NSString *key, NSString *table);
#ifdef __cplusplus
}
#endif

/* Strings shared by several controllers. */
#define AS_TABLE_ACCESSIBILITY      @"Accessibility"
#define AS_TABLE_VOICEOVER          @"VoiceOverSettings"
#define AS_TABLE_ZOOM               @"ZoomSettings"
#define AS_TABLE_TRIPLECLICK        @"TripleClickSettings"

/* Ghidra labels these cf_newline_s_ and cf___. Recovered as "\n" -> "" from how the same two
 * labels are used across the stack (SCRCIndexMap -description, VoiceServices descriptions,
 * -localizedStringForKey:value:table: default values); not checked against the 3GS __cfstring. */
#define AS_NEWLINE                  @"\n"
#define AS_EMPTY                    @""

/* Geometry constants from the 3GS code (VFP immediates). */
#define AS_CELL_WIDTH_FRACTION      0.98f
#define AS_LABEL_FONT_SIZE          19.0f
#define AS_LABEL_HEIGHT             22.0f

#endif /* AS_INTERNAL_H */
