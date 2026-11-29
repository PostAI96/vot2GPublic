/* VOT2G: VOTEvent, a command (with optional touch data) for the element manager
 * (3GS vot 0x58c8-0x5be4). Type 1 = simple command, 2 = touch command. */
#include "VOTInternal.h"

enum {
    kVOTEventTypeSimple = 1,
    kVOTEventTypeTouch  = 2,
};

@implementation VOTEvent

- (double)time {
    return _time;
}

- (void)setType:(int)type {
    _type = type;
}

- (int)type {
    return _type;
}

- (void)setCommand:(int)command {
    _command = command;
}

- (int)command {
    return _command;
}

- (void)setTouchPoint:(CGPoint)point {
    _touchPoint = point;
}

- (CGPoint)touchPoint {
    return _touchPoint;
}

- (BOOL)isTouchEvent {
    return _type == kVOTEventTypeTouch;
}

- (void)setTouchVelocity:(float)velocity {
    _touchVelocity = velocity;
}

- (float)touchVelocity {
    return _touchVelocity;
}

- (void)setFingerCount:(unsigned int)count {
    _fingerCount = count;
}

- (unsigned int)fingerCount {
    return _fingerCount;
}

- (id)initWithType:(int)type {
    self = [super init];
    if (self != nil) {
        _time = CFAbsoluteTimeGetCurrent();
        _type = type;
    }
    return self;
}

- (id)objectForIndex:(unsigned long)index {
    return [_info objectForIndex:index];
}

- (void)setObject:(id)object forIndex:(unsigned long)index {
    if (_info == nil) {
        _info = [[SCRCIndexMap allocWithZone:NULL] init];
    }
    [_info setObject:object forIndex:index];
}

/* The first info map is copied; later ones are merged into it. */
- (void)setInfo:(SCRCIndexMap *)info {
    if (_info == nil) {
        _info = [info copyWithZone:NULL];
    } else {
        [_info addObjectsFromIndexMap:info];
    }
}

- (void)dealloc {
    [_info release];
    [super dealloc];
}

+ (VOTEvent *)touchEventWithCommand:(int)command point:(CGPoint)point info:(SCRCIndexMap *)info {
    VOTEvent *event = [[[self allocWithZone:NULL] initWithType:kVOTEventTypeTouch] autorelease];
    [event setCommand:command];
    [event setInfo:info];
    [event setTouchPoint:point];
    return event;
}

+ (VOTEvent *)simpleEventWithCommand:(int)command info:(SCRCIndexMap *)info {
    VOTEvent *event = [[[self allocWithZone:NULL] initWithType:kVOTEventTypeSimple] autorelease];
    [event setCommand:command];
    [event setInfo:info];
    return event;
}

@end
