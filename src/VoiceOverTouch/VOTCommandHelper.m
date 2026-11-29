/* VOT2G: VOTCommandHelper (3GS vot 0x1b590-0x1bc48), VoiceOver's gesture practice mode (vot -c,
 * "command help"; Settings' practice pane): while help is enabled every recognised gesture is named
 * instead of performed, gesture first, then what it would do. The workspace switches help off on a
 * Home button or lock button press. */
#include "VOTInternal.h"

static VOTCommandHelper *sVOTCommandHelper = nil;

@implementation VOTCommandHelper

@synthesize practiceElement = _practiceElement;

- (id)_stringForGesture:(int)gesture gestureType:(int)gestureType {
    (void)gesture; (void)gestureType;
    return nil;
}

- (BOOL)helpEnabled {
    return _helpEnabled;
}

- (void)setHelpEnabled:(BOOL)flag {
    _helpEnabled = flag;
}

- (CGRect)practiceRegion {
    return _practiceRegion;
}

- (void)setPracticeRegion:(CGRect)region {
    _practiceRegion = region;
}

- (void)processHelpForEvent:(VOTEvent *)event {
    [self processHelpForCommand:[event command] forGestureType:0];
}

+ (id)commandHelper {
    if (sVOTCommandHelper == nil) {
        sVOTCommandHelper = [[VOTCommandHelper allocWithZone:NULL] init];
    }
    return sVOTCommandHelper;
}

- (void)dealloc {
    [_practiceElement release];
    [super dealloc];
}

- (void)_stringsForCommand:(int)command commandString:(NSString **)commandString gestureString:(NSString **)gestureString {
    NSString *commandKey, *gestureKey;
    switch (command) {
        case kVOTCommandTracking:         commandKey = @"command.help.touchToSpeak";       gestureKey = @"gesture.help.touch"; break;
        case kVOTCommandTapAndHold:       commandKey = @"command.help.tapAndHoldMode";     gestureKey = @"gesture.help.tapAndHold"; break;
        case kVOTCommandPreviousElement:  commandKey = @"command.help.previousElement";    gestureKey = @"gesture.help.flick.left"; break;
        case kVOTCommandNextElement:      commandKey = @"command.help.nextElement";        gestureKey = @"gesture.help.flick.right"; break;
        case kVOTCommandContinueSpeaking:
        case kVOTCommandPauseSpeaking:    commandKey = @"command.help.toggleSpeech";       gestureKey = @"gesture.help.2.finger.1.tap"; break;
        case kVOTCommandReadAll:          commandKey = @"command.help.readAll";            gestureKey = @"gesture.help.2.finger.flick.down"; break;
        case kVOTCommandReadFromTop:      commandKey = @"command.help.readFromTop";        gestureKey = @"gesture.help.2.finger.flick.up"; break;
        case kVOTCommandRotorLeft:        commandKey = @"command.help.rotorLeft";          gestureKey = @"gesture.help.rotate.left"; break;
        case kVOTCommandRotorRight:       commandKey = @"command.help.rotorRight";         gestureKey = @"gesture.help.rotate.right"; break;
        case kVOTCommandRotorUp:          commandKey = @"command.help.rotorUp";            gestureKey = @"gesture.help.flick.up"; break;
        case kVOTCommandRotorDown:        commandKey = @"command.help.rotorDown";          gestureKey = @"gesture.help.flick.down"; break;
        case kVOTCommandSimpleTap:        commandKey = @"command.help.press";              gestureKey = @"gesture.help.double.tap"; break;
        case kVOTCommandStartStopToggle:  commandKey = @"command.help.startStopToggle";    gestureKey = @"gesture.help.2.finger.2.tap"; break;
        case kVOTCommandScrollUpPage:     commandKey = @"command.help.scrollUpPage";       gestureKey = @"gesture.help.3.finger.flick.down"; break;
        case kVOTCommandScrollDownPage:   commandKey = @"command.help.scrollDownPage";     gestureKey = @"gesture.help.3.finger.flick.up"; break;
        case kVOTCommandScrollLeftPage:   commandKey = @"command.help.scrollLeftPage";     gestureKey = @"gesture.help.3.finger.flick.right"; break;
        case kVOTCommandScrollRightPage:  commandKey = @"command.help.scrollRightPage";    gestureKey = @"gesture.help.3.finger.flick.left"; break;
        case kVOTCommandScrollStatus:     commandKey = @"command.help.scrollStatus";       gestureKey = @"gesture.help.3.finger.1.tap"; break;
        case kVOTCommandSelectionRight:   commandKey = @"command.help.selectionRight";     gestureKey = @"gesture.help.pinch.out"; break;
        case kVOTCommandSelectionLeft:    commandKey = @"command.help.selectionLeft";      gestureKey = @"gesture.help.pinch.in"; break;
        case kVOTCommandToggleMute:       commandKey = @"command.help.toggleMute";         gestureKey = @"gesture.help.3.finger.2.tap"; break;
        case kVOTCommandToggleScreenCurtain: commandKey = @"command.help.toggleScreenCurtain"; gestureKey = @"gesture.help.3.finger.3.tap"; break;
        default: return;
    }
    *commandString = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, commandKey, nil);
    *gestureString = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, gestureKey, nil);
}

/* Names the gesture and its command. The same command again within 1 s (or a touch right after a
 * tap and hold) is not repeated, nor is the same command while the previous one is still spoken. */
- (void)processHelpForCommand:(int)command forGestureType:(int)gestureType {
    (void)gestureType;
    NSString *commandString = nil;
    NSString *gestureString = nil;
    double now = CFAbsoluteTimeGetCurrent();
    BOOL same = (_lastCommand == command);
    if ((same || (command == kVOTCommandTracking && _lastCommand == kVOTCommandTapAndHold)) &&
        now - _lastCommandOutputTime < 1.0) {
        return;
    }
    if (same && [[VOTOutputManager outputManager] isSpeaking]) {
        return;
    }
    [self _stringsForCommand:command commandString:&commandString gestureString:&gestureString];
    VOTOutputRequest *request = [[VOTOutputRequest allocWithZone:NULL] init];
    if (gestureString != nil) {
        [request addString:gestureString];
    }
    if (commandString != nil) {
        [request addString:commandString];
    }
    [request send];
    [request release];
    if (_practiceElement != nil) {
        NSArray *info = [[NSArray allocWithZone:NULL] initWithObjects:gestureString, commandString, nil];
        [_practiceElement setGesturePracticeInfo:info];
        [info release];
    }
    _lastCommand = command;
    _lastCommandOutputTime = now;
}

@end
