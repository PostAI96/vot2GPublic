#include "SBAXInternal.h"

/* The VoiceOver window and its cursor (3GS __text 0x5388-0x5a90), with the two small categories
 * the 3GS compiled between them (TPTopLockBar, SBAppContextHostView). */

/* The VoiceOver cursor: a white-and-black rounded rectangle drawn around the focused element. */
@implementation SBVoiceOverTouchCursorDisplay

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGSize size = _cursorFrame.size;
    if (size.width == CGSizeZero.width && size.height == CGSizeZero.height) {
        return;
    }
    CGRect outline = CGRectMake(2.0f, 2.0f, size.width - 4.0f, size.height - 4.0f);
    UIBezierPath *path = [UIBezierPath roundedRectBezierPath:outline withRoundedCorners:0xff withCornerRadius:5.0f];
    float lineWidth = (outline.size.height < 3.0f) ? 0.5f : 2.0f;
    if (_bgColor != nil) {
        [_bgColor set];
        [path fill];
    }
    [path setLineWidth:lineWidth];
    [[UIColor whiteColor] set];
    [path stroke];
    CGRect inner = CGRectInset(outline, 0.75f, 0.75f);
    path = [UIBezierPath roundedRectBezierPath:inner withRoundedCorners:0xff withCornerRadius:5.0f];
    [path setLineWidth:lineWidth];
    [[UIColor blackColor] set];
    [path stroke];
}

- (void)setCursorFrame:(CGRect)frame {
    [UIView beginAnimations:@"CursorMove" context:NULL];
    [UIView setAnimationDuration:0.035];
    [UIView setAnimationCurve:3];
    [self setSize:frame.size];
    [self setOrigin:frame.origin];
    [UIView commitAnimations];
    _cursorFrame = frame;
}

- (void)_orderIn {
    [UIView beginAnimations:@"CursorShow" context:NULL];
    [UIView setAnimationDuration:0.05];
    [UIView setAnimationCurve:3];
    [self setAlpha:_cachedAlpha];
    [UIView commitAnimations];
}

- (void)_orderOut {
    _cachedAlpha = [self alpha];
    [UIView beginAnimations:@"CursorHide" context:NULL];
    [UIView setAnimationDuration:0.05];
    [UIView setAnimationCurve:3];
    [self setAlpha:0.0f];
    [UIView commitAnimations];
}

- (BOOL)isHidden {
    return _isHidden;
}

- (void)setIsHidden:(BOOL)hidden {
    if (_isHidden && !hidden) {
        _isHidden = NO;
        [self _orderIn];
    } else if (!_isHidden && hidden) {
        _isHidden = YES;
        [self _orderOut];
    }
}

- (BOOL)ignoresMouseEvents {
    return YES;
}

/* Keeps the colour for -drawRect: only; the view itself stays clear. */
- (void)setBackgroundColor:(UIColor *)color {
    [color retain];
    [_bgColor release];
    _bgColor = color;
}

@end

@implementation SBTPTopLockBarAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"TPTopLockBar");
}

@end

@implementation SBTPTopLockBarAccessibility_super
@end

@implementation SBTPTopLockBarAccessibility (SafeCategory)

- (UIAccessibilityTraits)accessibilityTraits {
    return UIAccessibilityTraitButton;
}

- (NSString *)accessibilityLabel {
    if ([[self accessibilityIdentification] isEqualToString:@"powerDownLock"]) {
        return accessibilityLocalizedString(@"powerdown.lock");
    }
    return [super accessibilityLabel];
}

@end

@implementation SBAppContextHostViewAccessibility

+ (void)_initializeSafeCategory {
    SBAX_INSTALL_ON(@"SBAppContextHostView");
}

@end

@implementation SBAppContextHostViewAccessibility_super
@end

@implementation SBAppContextHostViewAccessibility (SafeCategory)

/* An app's hosted view lets touches through to AX hit testing only while it hosts a context. */
- (BOOL)_accessibilityIgnoresMouseEvents {
    return [[self safeValueForKey:@"_contexts"] count] == 0;
}

@end

/* The VoiceOver window: full screen, one level below the HUD, never key, never hit-tested. */
@implementation SBVOTWindow

+ (id)createWindow {
    CGSize screen = [UIHardware mainScreenSize];
    CGRect frame = CGRectMake(0.0f, 0.0f, screen.width, screen.height);
    SBVOTWindow *window = [[SBVOTWindow allocWithZone:NULL] initWithContentRect:frame];
    [window makeWindowIgnorable];
    [window setLevel:UIHUDWindowLevel - 1.0f];
    [window setBecomeKeyOnOrderFront:NO];
    [window setEnabled:NO];
    [window orderFront:self];
    [window setOpaque:NO];
    [window setAlpha:1.0f];
    [window setBackgroundColor:[UIColor clearColor]];
    SBVoiceOverTouchContentView *content = [[SBVoiceOverTouchContentView allocWithZone:NULL] initWithFrame:frame];
    [content setBackgroundColor:[UIColor clearColor]];
    [content setAlpha:1.0f];
    [content setEnabled:NO];
    [content setOpaque:NO];
    [window setContentView:content];
    [content release];
    return window;
}

- (void)makeWindowIgnorable {
}

- (BOOL)_ignoresHitTest {
    return YES;
}

- (BOOL)acceptsGlobalPoint:(CGPoint)point {
    (void)point;
    return NO;
}

@end

@implementation SBVoiceOverTouchContentView

- (BOOL)ignoresMouseEvents {
    return YES;
}

@end
