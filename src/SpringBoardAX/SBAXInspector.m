#include "SBAXInternal.h"

/* The Accessibility Inspector (3GS __text 0x64f0-0x8d20): with Settings' AX inspector switched on,
 * vot sends the focused element's label, hint, value, traits and frame (message 0x5e3) and
 * SpringBoard shows them in a draggable floating panel (SBAXInspectorDisplay in an
 * SBAXInspectorWindow) with a red cursor box (an SBVoiceOverTouchCursorDisplay in its own
 * SBVOTWindow). The panel's position and on/off state persist in the accessibility preferences
 * (AXInspector.frame, AXInspector.enabled). vot runs in capture mode 2 while it is on. */

@interface NSObject (SBAXInspectorMessages)
+ (void)cancelPreviousPerformRequestsWithTarget:(id)target selector:(SEL)selector object:(id)argument;
- (CGSize)contentSize;
- (CGRect)visibleBounds;
- (GSEventRef)_gsEvent;
- (void)setContentToHTMLString:(NSString *)html;
- (void)scrollRangeToVisible:(NSRange)range;
- (id)layer;
- (void)setAnchorPoint:(CGPoint)point;
- (void)setEditable:(BOOL)editable;
- (void)setDelegate:(id)delegate;
- (void)setTextLoupeVisibility:(int)visibility;
- (void)setInsertionPointWidth:(unsigned int)width;
- (void)setBecomesEditableWithGestures:(BOOL)flag;
- (void)setMarginTop:(int)margin;
- (void)setClipsToBounds:(BOOL)clips;
- (void)setTextColor:(UIColor *)color;
- (void)setFont:(id)font;
- (void)setWindowLevel:(float)level;
- (unsigned long long)unsignedLongLongValue;
@end

static NSString *const kSBAXFieldStyle =
    @"<span style='margin-right: 10px;'><font style=' overflow: hidden; word-wrap: break-word; -khtml-nbsp-mode: space; "
    @"-khtml-line-break: after-white-space; color: gray; font-family: Helvetica; font-size: 13px; font-weight: bold;'>";
static NSString *const kSBAXValueStyle =
    @"<font style='overflow: scroll; word-wrap: break-word; -khtml-nbsp-mode: space; -khtml-line-break: after-white-space; "
    @"font-family: Helvetica; font-size: 14px;'>";
static NSString *const kSBAXRowStyle = @"<span style='position: relative; left: 5px;'>";

@implementation SBAXInspectorDisplay

@synthesize inspectorDelegate = _inspectorDelegate;

- (id)inspectorDelegate {
    return _inspectorDelegate;
}

/* One HTML row per non-empty field: a grey bold caption and the value. */
- (void)setAXInfo:(NSDictionary *)info {
    static NSString *LabelDivLabel = nil;
    static NSString *LabelDivHint = nil;
    static NSString *LabelDivValue = nil;
    static NSString *LabelDivTraits = nil;
    static NSString *LabelDivFrame = nil;
    if ([self alpha] == 0.0f) {
        [self setAlpha:1.0f];
    }
    NSString *label = [info objectForKey:@"Label"];
    NSString *hint = [info objectForKey:@"Hint"];
    NSString *value = [info objectForKey:@"Value"];
    NSString *frameString = [info objectForKey:@"Frame"];
    CGRect frame = NSRectFromString(frameString);
    UIAccessibilityTraits traits = [[info objectForKey:@"Traits"] unsignedLongLongValue];
    NSMutableString *html = [[NSMutableString allocWithZone:NULL] init];
    NSString *piece;
    if ([label length] != 0) {
        if (LabelDivLabel == nil) {
            LabelDivLabel = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@%@", kSBAXFieldStyle,
                                                                          accessibilityLocalizedString(@"label"), @"</span></font>"];
        }
        piece = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@%@", kSBAXValueStyle, label, @"</font>"];
        [html appendFormat:@"   %@%@%@%@%@", kSBAXRowStyle, LabelDivLabel, piece, @"<br>", @"</span>"];
        [piece release];
    }
    if ([hint length] != 0) {
        if (LabelDivHint == nil) {
            LabelDivHint = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@%@", kSBAXFieldStyle,
                                                                         accessibilityLocalizedString(@"hint"), @"</span></font>"];
        }
        piece = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@%@", kSBAXValueStyle, hint, @"</font>"];
        [html appendFormat:@"   %@%@%@%@%@", kSBAXRowStyle, LabelDivHint, piece, @"<br>", @"</span>"];
        [piece release];
    }
    if ([value length] != 0) {
        if (LabelDivValue == nil) {
            LabelDivValue = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@%@", kSBAXFieldStyle,
                                                                          accessibilityLocalizedString(@"value"), @"</span></font>"];
        }
        piece = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@%@", kSBAXValueStyle, value, @"</font>"];
        [html appendFormat:@"   %@%@%@%@%@", kSBAXRowStyle, LabelDivValue, piece, @"<br>", @"</span>"];
        [piece release];
    }
    if (traits != UIAccessibilityTraitNone) {
        if (LabelDivTraits == nil) {
            LabelDivTraits = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@%@", kSBAXFieldStyle,
                                                                           accessibilityLocalizedString(@"traits"), @"</span></font>"];
        }
        NSString *names = [self _traitStrings:traits];
        if ([names length] != 0) {
            piece = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@%@", kSBAXValueStyle, names, @"</font>"];
            [html appendFormat:@"   %@%@%@%@%@", kSBAXRowStyle, LabelDivTraits, piece, @"<br>", @"</span>"];
            [piece release];
        }
    }
    if ([frameString length] != 0) {
        if (LabelDivFrame == nil) {
            LabelDivFrame = [[NSString allocWithZone:NULL] initWithFormat:@"%@%@%@", kSBAXFieldStyle,
                                                                          accessibilityLocalizedString(@"frame"), @"</span></font>"];
        }
        piece = [[NSString allocWithZone:NULL] initWithFormat:@"%@{{%.0f, %.0f}, {%.0f, %.0f}}%@", kSBAXValueStyle,
                                                              (double)frame.origin.x, (double)frame.origin.y,
                                                              (double)frame.size.width, (double)frame.size.height, @"</font>"];
        [html appendFormat:@"   %@%@%@%@%@", kSBAXRowStyle, LabelDivFrame, piece, @"<br>", @"</span>"];
        [piece release];
    }
    [_textLabel setContentToHTMLString:html];
    [_textLabel scrollRangeToVisible:NSMakeRange(0, 1)];
    [html release];
}

- (NSString *)_traitStrings:(UIAccessibilityTraits)traits {
    NSMutableString *names = [[NSMutableString allocWithZone:NULL] init];
    if ((traits & UIAccessibilityTraitButton) != 0) {
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.button")];
    }
    if ((traits & UIAccessibilityTraitLink) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.link")];
    }
    if ((traits & UIAccessibilityTraitSearchField) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.searchfield")];
    }
    if ((traits & UIAccessibilityTraitImage) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.image")];
    }
    if ((traits & UIAccessibilityTraitSelected) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.selected")];
    }
    if ((traits & UIAccessibilityTraitPlaysSound) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.playssound")];
    }
    if ((traits & UIAccessibilityTraitKeyboardKey) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.keyboardkey")];
    }
    if ((traits & UIAccessibilityTraitStaticText) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.statictext")];
    }
    if ((traits & UIAccessibilityTraitSummaryElement) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.summaryelement")];
    }
    if ((traits & UIAccessibilityTraitNotEnabled) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.notenabled")];
    }
    if ((traits & UIAccessibilityTraitUpdatesFrequently) != 0) {
        if ([names length] != 0) {
            [names appendString:@", "];
        }
        [names appendFormat:@"%@", accessibilityLocalizedString(@"trait.updatesfrequently")];
    }
    return [names autorelease];
}

- (void)clear {
    NSMutableString *empty = [[NSMutableString allocWithZone:NULL] initWithFormat:@""];
    [_textLabel setContentToHTMLString:empty];
    [empty release];
}

- (void)setInspectorDelegate:(id)delegate {
    _inspectorDelegate = delegate;
    [_closeButton addTarget:delegate action:@selector(closeButtonPressed) forEvents:0x40];   /* touch up inside */
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(id)event {
    (void)touches; (void)event;
    _startDragPoint = CGPointZero;
}

- (void)touchesEnded:(NSSet *)touches withEvent:(id)event {
    (void)touches; (void)event;
    _startDragPoint = CGPointZero;
}

/* Dragging the panel moves the inspector by the finger's travel. */
- (void)touchesMoved:(NSSet *)touches withEvent:(id)event {
    (void)touches;
    CGPoint location = GSEventGetLocationInWindow([event _gsEvent]);
    [_inspectorDelegate moveInspector:CGPointMake(location.x - _startDragPoint.x, location.y - _startDragPoint.y)];
    _startDragPoint = location;
}

- (void)touchesBegan:(NSSet *)touches withEvent:(id)event {
    (void)touches;
    _startDragPoint = GSEventGetLocationInWindow([event _gsEvent]);
}

- (void)dealloc {
    [super dealloc];
}

- (void)_stoppedToggleAnimation {
}

- (CGRect)_inspectorBarFrame {
    CGRect frame = [self frame];
    return CGRectIntegral(CGRectMake(10.0f, 10.0f, frame.size.width - 20.0f, 30.0f));
}

- (CGRect)_textViewFrame {
    CGRect frame = [self frame];
    CGRect bar = [self _inspectorBarFrame];
    float height = frame.size.height - 30.0f - 10.0f - 20.0f;
    float maxY = CGRectGetMaxY(bar);
    return CGRectIntegral(CGRectMake(10.0f, maxY + height * -0.5f, frame.size.width - 20.0f - 5.0f, height));
}

- (BOOL)textContentViewShouldBeginEditing:(id)view {
    (void)view;
    return NO;
}

- (BOOL)_accessibilityIgnoresMouseEvents {
    return YES;
}

/* Off: only the bar and a dimmed close box (the minimized background); on: the full panel. */
- (void)setDisplayEnabled:(BOOL)enabled {
    if (!enabled) {
        [UIView beginAnimations:@"Rotate" context:NULL];
        [UIView setAnimationDuration:0.1];
        [_closeButton setAlpha:0.5f];
        [UIView commitAnimations];
        [_miniBackground setAlpha:1.0f];
        [_fullBackground setAlpha:0.0f];
        [self hideDisplayView];
    } else {
        [UIView beginAnimations:@"Normal" context:NULL];
        [UIView setAnimationDuration:0.1];
        [_closeButton setAlpha:1.0f];
        [UIView commitAnimations];
        [_miniBackground setAlpha:0.0f];
        [_fullBackground setAlpha:1.0f];
        [self showDisplayView];
    }
}

- (void)showDisplayView {
    [_textLabel setAlpha:1.0f];
}

- (void)hideDisplayView {
    [_textLabel setAlpha:0.0f];
}

- (BOOL)pointInside:(CGPoint)point withEvent:(id)event {
    (void)event;
    return CGRectContainsPoint(CGRectInset([self bounds], 10.0f, 10.0f), point);
}

- (BOOL)pointInsideInspectorBar:(CGPoint)point withEvent:(id)event {
    (void)event;
    CGRect bounds = [self bounds];
    return CGRectContainsPoint(CGRectMake(0.0f, 0.0f, bounds.size.width, 30.0f), point);
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self != nil) {
        [self setBackgroundColor:[UIColor clearColor]];
        [self setUserInteractionEnabled:YES];

        UIImage *image = [[UIImage allocWithZone:NULL] initWithContentsOfFile:[accessibilityBundle() pathForResource:@"full-background"
                                                                                                             ofType:@"png"]];
        _fullBackground = [[UIImageView allocWithZone:NULL] initWithImage:image];
        [image release];
        [self addSubview:_fullBackground];
        [_fullBackground release];

        image = [[UIImage allocWithZone:NULL] initWithContentsOfFile:[accessibilityBundle() pathForResource:@"minimized-background"
                                                                                                    ofType:@"png"]];
        _miniBackground = [[UIImageView allocWithZone:NULL] initWithImage:image];
        [image release];
        [_miniBackground setAlpha:0.0f];
        [self addSubview:_miniBackground];
        [_miniBackground release];

        image = [[UIImage allocWithZone:NULL] initWithContentsOfFile:[accessibilityBundle() pathForResource:@"closebox" ofType:@"png"]];
        CGSize boxSize = [image size];
        UIImageView *box = [[UIImageView allocWithZone:NULL] initWithImage:image];
        [image release];
        _closeButton = (UIButton *)[[UIControl allocWithZone:NULL]
            initWithFrame:CGRectIntegral(CGRectMake(15.0f, (30.0f - boxSize.height) * 0.5f + 5.0f, boxSize.width, boxSize.height))];
        [_closeButton addSubview:box];
        [box release];
        [self addSubview:_closeButton];
        [_closeButton release];

        UILabel *title = [[UILabel allocWithZone:NULL] initWithFrame:CGRectIntegral(CGRectMake(30.0f, 5.0f, frame.size.width - 60.0f, 30.0f))];
        [title setText:accessibilityLocalizedString(@"ax.inspector")];
        [title setShadowColor:[UIColor colorWithRed:0.0f green:0.0f blue:0.0f alpha:1.0f]];
        [title setBackgroundColor:[UIColor clearColor]];
        [title setTextAlignment:1];
        [title setTextColor:[UIColor whiteColor]];
        [title setFont:[UIFont systemFontOfSize:15.0f]];
        [self addSubview:title];
        [title release];

        _textLabel = (UITextContentView *)[[SBAXTextContentView allocWithZone:NULL] initWithFrame:[self _textViewFrame]];
        [[(id)_textLabel layer] setAnchorPoint:CGPointMake(0.5f, 0.0f)];
        [(id)_textLabel setBackgroundColor:[UIColor clearColor]];
        [(id)_textLabel setTextColor:[UIColor whiteColor]];
        [(id)_textLabel setEditable:NO];
        [(id)_textLabel setFont:[UIFont systemFontOfSize:13.0f]];
        [(id)_textLabel setDelegate:self];
        [(id)_textLabel setTextLoupeVisibility:1];
        [(id)_textLabel setInsertionPointWidth:0];
        [(id)_textLabel setBecomesEditableWithGestures:NO];
        [(id)_textLabel setIsAccessibilityElement:NO];
        [(id)_textLabel setMarginTop:0];
        [self addSubview:(UIView *)_textLabel];
        [(id)_textLabel release];
        [self setClipsToBounds:YES];
    }
    return self;
}

@end

/* The panel's text view hands touches to the panel (so it can be dragged) while its content fits. */
@implementation SBAXTextContentView

- (void)touchesCancelled:(NSSet *)touches withEvent:(id)event {
    if ([self contentSize].height < [self visibleBounds].size.height) {
        [[self superview] touchesCancelled:touches withEvent:event];
    } else {
        [super touchesCancelled:touches withEvent:event];
    }
}

- (void)touchesEnded:(NSSet *)touches withEvent:(id)event {
    if ([self contentSize].height < [self visibleBounds].size.height) {
        [[self superview] touchesEnded:touches withEvent:event];
    } else {
        [super touchesEnded:touches withEvent:event];
    }
}

- (void)touchesMoved:(NSSet *)touches withEvent:(id)event {
    if ([self contentSize].height < [self visibleBounds].size.height) {
        [[self superview] touchesMoved:touches withEvent:event];
    } else {
        [super touchesMoved:touches withEvent:event];
    }
}

- (void)touchesBegan:(NSSet *)touches withEvent:(id)event {
    if ([self contentSize].height < [self visibleBounds].size.height) {
        [[self superview] touchesBegan:touches withEvent:event];
    } else {
        [super touchesBegan:touches withEvent:event];
    }
}

- (BOOL)canBecomeFirstResponder {
    return NO;
}

@end

@implementation SBAXInspector

- (void)setAccessibilityInfo:(NSDictionary *)info {
    if (info == nil || [info count] == 0 || ![self isInspectorEnabled]) {
        setEventLocationOffset(CGPointZero);
        [_cursorDisplay setIsHidden:YES];
        [_inspectorDisplay clear];
    } else {
        CGRect frame = NSRectFromString([info objectForKey:@"Frame"]);
        setEventLocationOffset(CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)));
        [_cursorDisplay setIsHidden:NO];
        [_cursorDisplay setCursorFrame:frame];
        [_inspectorWindow setAlpha:1.0f];
        [_inspectorDisplay setAXInfo:info];
    }
}

/* A translucent red cursor box in its own VoiceOver-style window. */
- (void)_createCursorDisplay {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _cursorWindow = [SBVOTWindow createWindow];
    _cursorDisplay = [[SBVoiceOverTouchCursorDisplay allocWithZone:NULL] initWithFrame:CGRectZero];
    [_cursorDisplay setBackgroundColor:[UIColor clearColor]];
    [_cursorDisplay setAlpha:0.75f];
    [_cursorDisplay setOpaque:NO];
    [_cursorDisplay setBackgroundColor:[UIColor colorWithRed:1.0f green:0.0f blue:0.0f alpha:0.25f]];
    [_cursorDisplay setUserInteractionEnabled:NO];
    [[[_cursorWindow subviews] lastObject] addSubview:_cursorDisplay];
    [_cursorDisplay release];
    [CATransaction setDisableActions:NO];
    [CATransaction commit];
}

- (void)toggleInspector {
    [self setInspectorEnabled:!_isInspectorOn];
}

- (void)setInspectorEnabled:(BOOL)enabled {
    if (!enabled) {
        [_inspectorDisplay setDisplayEnabled:NO];
    } else {
        [_inspectorDisplay setDisplayEnabled:YES];
        [_cursorDisplay setCursorFrame:CGRectZero];
    }
    [_cursorDisplay setIsHidden:!enabled];
    _isInspectorOn = enabled;
    [self _saveInspectorPosition:[_inspectorDisplay frame]];
}

- (void)closeButtonPressed {
    [self toggleInspector];
}

/* Moves the panel by delta unless that would push it more than 50 points off the screen. */
- (void)moveInspector:(CGPoint)delta {
    CGRect frame = [_inspectorDisplay frame];
    CGSize screen = [UIHardware mainScreenSize];
    /* 3GS quirk kept: four edge values computed and discarded. */
    (void)CGRectGetMaxX(frame);
    (void)CGRectGetMinX(frame);
    (void)CGRectGetMaxY(frame);
    (void)CGRectGetMinY(frame);
    frame.origin.x += delta.x;
    frame.origin.y += delta.y;
    int orientation = [UIApp _accessibilityApplicationOrientation];
    BOOL outside;
    if (orientation == 3 || orientation == 4 || orientation != 2) {
        outside = CGRectGetMaxX(frame) - 50.0f < 0.0f || CGRectGetMaxY(frame) - 50.0f < 0.0f ||
                  CGRectGetMinY(frame) + 50.0f > screen.height || CGRectGetMinX(frame) + 50.0f > screen.width;
    } else {
        outside = CGRectGetMaxX(frame) - 50.0f < 0.0f || CGRectGetMinY(frame) - 50.0f < 0.0f ||
                  CGRectGetMaxY(frame) + 50.0f > screen.height || CGRectGetMinX(frame) + 50.0f > screen.width;
    }
    if (!outside) {
        frame = CGRectIntegral(frame);
        [CATransaction begin];
        [CATransaction setDisableActions:NO];
        [CATransaction setAnimationDuration:0.01];
        [_inspectorDisplay setFrame:frame];
        [CATransaction commit];
        [CATransaction flush];
        [self _saveInspectorPosition:frame];
    }
}

/* Written one second after the last change. */
- (void)_saveInspectorPosition:(CGRect)frame {
    [NSThread cancelPreviousPerformRequestsWithTarget:self selector:@selector(_writeInspectorFrame:) object:nil];
    [self performSelector:@selector(_writeInspectorFrame:) withObject:NSStringFromCGRect(frame) afterDelay:1.0];
}

- (void)_writeInspectorFrame:(NSString *)frame {
    CFPreferencesSetAppValue(CFSTR("AXInspector.enabled"), _isInspectorOn ? kCFBooleanTrue : kCFBooleanFalse,
                             kAXSAccessibilityPreferenceDomain);
    CFPreferencesSetAppValue(CFSTR("AXInspector.frame"), (CFStringRef)frame, kAXSAccessibilityPreferenceDomain);
    CFPreferencesAppSynchronize(kAXSAccessibilityPreferenceDomain);
}

- (BOOL)_storedInspectorEnabled {
    Boolean valid = true;
    BOOL enabled = CFPreferencesGetAppBooleanValue(CFSTR("AXInspector.enabled"), kAXSAccessibilityPreferenceDomain, &valid);
    if (!valid) {
        enabled = YES;
    }
    return enabled;
}

- (CGRect)_storedInspectorFrame {
    id stored = (id)CFPreferencesCopyAppValue(CFSTR("AXInspector.frame"), kAXSAccessibilityPreferenceDomain);
    CGRect frame = CGRectZero;
    if (stored != nil && [stored isKindOfClass:[NSString class]]) {
        frame = CGRectFromString(stored);
    }
    [stored release];
    return frame;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_inspectorWindow release];
    [_cursorWindow release];
    [super dealloc];
}

- (CGRect)inspectorFrame {
    return CGRectMake(0.0f, 0.0f, 276.0f, 166.0f);
}

- (BOOL)isInspectorEnabled {
    return _isInspectorOn;
}

/* Keeps the panel upright when the interface rotates. */
- (void)_handleDeviceOrientationChange:(NSNotification *)notification {
    (void)notification;
    int orientation = [UIApp _accessibilityApplicationOrientation];
    [_inspectorDisplay setTransform:CGAffineTransformIdentity];
    CGAffineTransform transform;
    if (orientation == 3) {
        transform = CGAffineTransformMakeRotation(1.5707964f);
    } else if (orientation == 4) {
        transform = CGAffineTransformMakeRotation(-1.5707964f);
    } else if (orientation == 2) {
        transform = CGAffineTransformMakeRotation(3.1415927f);
    } else {
        transform = CGAffineTransformIdentity;
    }
    [_inspectorDisplay setTransform:transform];
    [_cursorDisplay setCursorFrame:CGRectZero];
}

- (id)init {
    self = [super init];
    if (self != nil) {
        CGSize screen = [UIHardware mainScreenSize];
        CGRect bounds = CGRectMake(0.0f, 0.0f, screen.width, screen.height);
        _inspectorWindow = [[SBAXInspectorWindow allocWithZone:NULL] initWithContentRect:bounds];
        [_inspectorWindow setWindowLevel:10001.0f];
        [_inspectorWindow makeKeyAndVisible];
        [_inspectorWindow setBackgroundColor:[UIColor clearColor]];
        [_inspectorWindow setInspector:self];
        UIView *content = [[UIView allocWithZone:NULL] initWithFrame:bounds];
        [content setBackgroundColor:nil];
        [content setAlpha:1.0f];
        [content setUserInteractionEnabled:YES];
        [_inspectorWindow setContentView:content];
        [content release];
        _inspectorDisplay = [[SBAXInspectorDisplay allocWithZone:NULL] initWithFrame:[self inspectorFrame]];
        [_inspectorDisplay setInspectorDelegate:self];
        [_inspectorDisplay setUserInteractionEnabled:YES];
        [content addSubview:_inspectorDisplay];
        [_inspectorDisplay release];
        [_inspectorWindow setInspectorDisplay:_inspectorDisplay];
        CGRect stored = CGRectIntegral([self _storedInspectorFrame]);
        if (!CGRectIsEmpty(stored)) {
            [self moveInspector:stored.origin];
        }
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_handleDeviceOrientationChange:)
                                                     name:@"SBAXStatusBarOrientationChange" object:nil];
        [self _createCursorDisplay];
        [self setInspectorEnabled:[self _storedInspectorEnabled]];
    }
    return self;
}

@end

@implementation SBAXInspectorWindow

@synthesize inspector = _inspector;

- (void)setInspector:(id)inspector {
    _inspector = inspector;
}

- (id)inspector {
    return _inspector;
}

/* The window takes touches only on the panel (only on its bar while the inspector is off). */
- (BOOL)acceptsGlobalPoint:(CGPoint)point {
    CGPoint local;
    if (![_inspector isInspectorEnabled]) {
        local = [_inspectorDisplay convertPoint:point fromView:self];
        return [_inspectorDisplay pointInsideInspectorBar:local withEvent:nil] ? YES : NO;
    }
    local = [_inspectorDisplay convertPoint:point fromView:self];
    return [_inspectorDisplay pointInside:local withEvent:nil] ? YES : NO;
}

- (void)setInspectorDisplay:(SBAXInspectorDisplay *)display {
    _inspectorDisplay = display;
}

- (BOOL)isPointInInspectorBar:(CGPoint)point {
    CGPoint local = [_inspectorDisplay convertPoint:point fromView:self];
    return [_inspectorDisplay pointInsideInspectorBar:local withEvent:nil] ? YES : NO;
}

@end
