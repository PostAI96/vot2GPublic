/* VOT2G: VOTDisplayManager, which tells SpringBoard where to draw the VoiceOver cursor
 * (3GS vot 0x102e8-0x10594). */
#include "VOTInternal.h"

@interface NSObject (VOTDisplayManagerElement)
- (void)updateFrame;
- (CGRect)frame;
@end

static VOTDisplayManager *sDisplayManager = nil;

@implementation VOTDisplayManager

+ (VOTDisplayManager *)displayManager {
    return sDisplayManager;
}

- (void)dealloc {
    [_lock release];
    [super dealloc];
}

- (id)init {
    self = [super init];
    if (self != nil) {
        _lock = [[NSLock allocWithZone:NULL] init];
    }
    return self;
}

+ (void)initialize {
    if ([VOTDisplayManager class] == self) {
        sDisplayManager = [[VOTDisplayManager allocWithZone:NULL] init];
    }
}

/* The cursor goes round the element's frame, and SpringBoard re-centres simulated touches on it.
 * A nil element hides the cursor (CGRectZero). */
- (void)setCursorFrameForElement:(id)element {
    if ([VOTSharedWorkspace AXInspectorEnabled]) {
        return;
    }
    CGRect frame = CGRectZero;
    if (element != nil) {
        [element updateFrame];
        frame = [element frame];
        CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        [[VOTSpringBoardConnection defaultConnection] setSpringBoardEventLocationOffset:center];
    }
    [self setCursorFrame:frame];
}

- (void)setCursorFrame:(CGRect)frame {
    [_lock lock];
    if (CGRectEqualToRect(frame, _cursorFrame)) {
        [_lock unlock];
        return;
    }
    _cursorFrame = frame;
    [_lock unlock];
    [[VOTSpringBoardConnection defaultConnection] setSpringBoardCursorFrame:frame];
}

@end
