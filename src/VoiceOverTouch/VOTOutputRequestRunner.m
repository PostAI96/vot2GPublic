/* VOT2G: VOTOutputRequestRunner, which plays one request's actions in order on its own thread
 * (3GS vot 0x4dd4-0x5450). Actions whose synchronization bit 0 is set (speech) make the runner wait
 * for the component's "action complete" notification; the others are fired and passed over. */
#include "VOTInternal.h"

@implementation VOTOutputRequestRunner

- (void)setIsActive:(BOOL)flag {
    _isActive = flag;
}

- (BOOL)isActive {
    return _isActive;
}

- (void)_processActions {
    NSUInteger count = [_currentActions count];
    while (_currentActionIndex < count) {
        VOTOutputAction *action = [_currentActions objectAtIndex:_currentActionIndex];
        if (![action hasBeenDispatched]) {
            id component = [[VOTOutputManager outputManager] componentForType:[action component]];
            if (component != nil && ![component isEqual:[NSNull null]]) {
                [action setHasBeenDispatched:YES];
                [component performAction:action owner:self];
                if (([action synchronization] & 1) != 0) {
                    return;   /* resumed by -_handleNotifications: */
                }
            }
        }
        _currentActionIndex++;
    }
    [_currentActions release];
    _currentActions = nil;
    _isActive = NO;
    [[VOTOutputManager outputManager] finishedOutputRequest:_currentRequest];
    [_currentRequest release];
    _currentRequest = nil;
}

- (void)_handleProcessActions:(SCRCIndexMap *)event {
    VOTOutputRequest *request = [event objectForIndex:kVOTEventKeyObject];
    NSArray *actions = [request outputActions];
    [_currentActions release];
    [_currentRequest release];
    _currentActionIndex = 0;
    _currentActions = [actions retain];
    _currentRequest = [request retain];
    [self _processActions];
}

/* 0x12: an action finished. With success (key 19) and it is the one being waited for, carry on;
 * without success the request is abandoned. 0x14: the request was stopped. */
- (void)_handleNotifications:(SCRCIndexMap *)event {
    if (_currentActions == nil) {
        return;
    }
    unsigned int notification = [[event objectForIndex:kVOTEventKeyNotification] unsignedIntValue];
    if (notification == kVOTOutputNotificationActionComplete) {
        id action = [event objectForIndex:kVOTEventKeyObject];
        if ([_currentActions indexOfObject:action] == NSNotFound) {
            return;
        }
        BOOL succeeded = [[event objectForIndex:kVOTEventKeyActionSucceeded] boolValue];
        if (succeeded) {
            if ([_currentActions objectAtIndex:_currentActionIndex] == action) {
                [self _processActions];
            }
            return;
        }
        [_currentActions release];
        _currentActions = nil;
        _isActive = succeeded;
    } else if (notification == kVOTOutputNotificationRequestStopped) {
        NSArray *actions = _currentActions;
        _currentActions = nil;
        [actions release];
    } else {
        return;
    }
    /* VOT2G: as on the 3GS, _currentRequest is not released here; the next
     * -_handleProcessActions: releases it. */
    [[VOTOutputManager outputManager] finishedOutputRequest:_currentRequest];
}

- (void)handleEvent:(SCRCIndexMap *)event {
    switch ([[event objectForIndex:kVOTEventKeyType] unsignedIntValue]) {
        case kVOTOutputEventProcessActions:
            [self _handleProcessActions:event];
            break;
        case kVOTOutputEventNotification:
            [self _handleNotifications:event];
            break;
        default:
            break;
    }
}

- (void)sendNotification:(unsigned long)notification {
    SCRCIndexMap *event = [[SCRCIndexMap allocWithZone:NULL] init];
    NSNumber *code = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:(unsigned int)notification];
    NSNumber *type = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTOutputEventNotification];
    [event setObject:code forIndex:kVOTEventKeyNotification];
    [event setObject:type forIndex:kVOTEventKeyType];
    [type release];
    [code release];
    [self performSelector:@selector(handleEvent:) withThreadKey:self count:1 objects:event];
    [event release];
}

- (void)runOutputRequest:(VOTOutputRequest *)request {
    NSNumber *type = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTOutputEventProcessActions];
    SCRCIndexMap *event = [[SCRCIndexMap allocWithZone:NULL] init];
    [event setObject:type forIndex:kVOTEventKeyType];
    [event setObject:request forIndex:kVOTEventKeyObject];
    [self performSelector:@selector(handleEvent:) withThreadKey:self waitTime:kSCRCThreadNoWait
               cancelMask:0xffffffff count:1 objects:event];
    [event release];
    [type release];
}

- (void)dealloc {
    [_currentRequest release];
    [_currentActions release];
    [super dealloc];
}

@end
