/* VOT2G: VOTOutputComponent, the base class of the speech, sound and text output components, and
 * VOTOutputTextComponent (3GS vot 0x3d6c-0x3ff8, 0x5508-0x55e8).
 *
 * Each component runs on its own SCRCThread (thread key = the component). The request runner calls
 * -performAction:owner:, which queues event 6 to -handleEvent:; when the action is done the
 * component reports back to the runner (the owner) with -notifyActionComplete:. */
#include "VOTInternal.h"

@implementation VOTOutputComponent

- (void)setCurrentOutputActionID:(unsigned long long)actionID {
    _currentOutputActionID = actionID;
}

- (void)preprocessAction:(VOTOutputAction *)action {
    (void)action;
}

- (void)handleEvent:(SCRCIndexMap *)event {
    (void)event;
}

/* info: {11: finished action, 13: owner, 19: success, ...}. Sent to the owner's thread as
 * {1: 5 (notification), 10: 0x12 (action complete), 14: action, ...}. */
- (void)notifyActionComplete:(SCRCIndexMap *)info {
    id owner = [info objectForIndex:kVOTEventKeyOwner];
    if (owner == nil) {
        return;
    }
    if (info == nil) {
        info = [[[SCRCIndexMap allocWithZone:NULL] init] autorelease];
    }
    NSNumber *notification = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTOutputNotificationActionComplete];
    NSNumber *type = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTOutputEventNotification];
    [info setObject:[info objectForIndex:kVOTEventKeyCompletedAction] forIndex:kVOTEventKeyObject];
    [info setObject:notification forIndex:kVOTEventKeyNotification];
    [info setObject:type forIndex:kVOTEventKeyType];
    [type release];
    [notification release];
    [owner performSelector:@selector(handleEvent:) withThreadKey:owner count:1 objects:info];
}

- (void)performAction:(VOTOutputAction *)action owner:(id)owner {
    [self preprocessAction:action];
    [self setCurrentOutputActionID:[action outputActionID]];
    NSNumber *type = [[NSNumber allocWithZone:NULL] initWithUnsignedInt:kVOTOutputEventPerformAction];
    SCRCIndexMap *event = [[SCRCIndexMap allocWithZone:NULL] init];
    [event setObject:type forIndex:kVOTEventKeyType];
    [event setObject:action forIndex:kVOTEventKeyObject];
    [event setObject:owner forIndex:kVOTEventKeyOwner];
    [event setObject:[[action outputRequest] language] forIndex:kVOTEventKeyLanguage];
    [self performSelector:@selector(handleEvent:) withThreadKey:self waitTime:kSCRCThreadNoWait
               cancelMask:0xffffffff count:1 objects:event];
    [event release];
    [type release];
}

@end

/* Text display actions have nowhere to go on the iPhone (the 3GS has no braille display either):
 * the component reports each one complete straight away. */
@implementation VOTOutputTextComponent

- (void)_handlePerformAction:(SCRCIndexMap *)event {
    SCRCIndexMap *info = [[SCRCIndexMap allocWithZone:NULL] init];
    [info setObject:[event objectForIndex:kVOTEventKeyObject] forIndex:kVOTEventKeyObject];
    [info setObject:[event objectForIndex:kVOTEventKeyOwner] forIndex:kVOTEventKeyOwner];
    [self notifyActionComplete:info];
    [info release];
}

- (void)handleEvent:(SCRCIndexMap *)event {
    if ([[event objectForIndex:kVOTEventKeyType] unsignedIntValue] == kVOTOutputEventPerformAction) {
        [self _handlePerformAction:event];
    }
}

@end
