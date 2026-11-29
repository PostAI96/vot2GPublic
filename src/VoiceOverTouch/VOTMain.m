/* VOT2G: vot's entry point and VOTMain, its SCRCArgumentParser subclass (3GS vot 0x261c-0x2bf0).
 * Options: -l logmask, -q mute speech, -n mute sounds, -h hints, -x AX inspector mode,
 * -c command help only. */
#include "VOTInternal.h"

static VOTMain *sVOTMain = nil;

int main(int argc, const char **argv) {
    SCRCArgumentParserRunWithClassName(argc, argv, "VOTMain");
    return 0;
}

@implementation VOTMain

+ (NSString *)versionString {
    return @"VoiceOverTouch.  Version 1.0.";
}

+ (NSString *)commandPath {
    return @"/System/Library/CoreServices/VoiceOverTouch.bundle/vot";
}

- (void)dealloc {
    sVOTMain = nil;
    [super dealloc];
}

- (id)_setTestMode:(id)arg {
    (void)arg;
    return [NSNumber numberWithBool:YES];
}

- (void)stop {
    [super stop];
    [VOTSharedWorkspace stop];
}

/* The Mach service name: com.apple.AXInspector in inspector mode, else com.apple.VoiceOverTouch. */
+ (NSString *)processIdentifier {
    return [VOTSharedWorkspace AXInspectorEnabled] ? @"com.apple.AXInspector" : @"com.apple.VoiceOverTouch";
}

- (id)initWithArgc:(int)argc argv:(const char **)argv {
    self = [super initWithArgc:argc argv:argv];
    if (self != nil) {
        sVOTMain = self;
        [self addOption:[NSNumber numberWithChar:'l'] argument:@"logmask" target:self action:@selector(_setLogMask:)
             argumentDescription:@"comma separated list of log masks (mask1,mask2,...)." required:NO];
        [self addOption:[NSNumber numberWithChar:'q'] argument:nil target:self action:@selector(_setMuteSpeech:)
             argumentDescription:nil required:NO];
        [self addOption:[NSNumber numberWithChar:'n'] argument:nil target:self action:@selector(_setMuteSound:)
             argumentDescription:nil required:NO];
        [self addOption:[NSNumber numberWithChar:'h'] argument:nil target:self action:@selector(_setHintsEnabled:)
             argumentDescription:nil required:NO];
        [self addOption:[NSNumber numberWithChar:'x'] argument:nil target:self action:@selector(_setAXInspectorEnabled:)
             argumentDescription:nil required:NO];
        [self addOption:[NSNumber numberWithChar:'c'] argument:nil target:self action:@selector(_setCommandHelpEnabled:)
             argumentDescription:nil required:NO];
    }
    return self;
}

/* Checks in the service if nobody holds it yet; without a launchd MachServices entry the check-in
 * fails and only the message is printed (the 3GS LaunchDaemon has none either). */
- (void)_registerMachServer {
    const char *name = [[VOTMain processIdentifier] UTF8String];
    mach_port_t port = MACH_PORT_NULL;
    bootstrap_look_up(bootstrap_port, name, &port);
    if (port == MACH_PORT_NULL) {
        mach_port_t servicePort = port;
        if (bootstrap_check_in(bootstrap_port, name, &servicePort) != KERN_SUCCESS) {
            printf("Could not check in as: %s\n", name);
        }
    }
}

- (int)run {
    int status = [super run];
    if (status == 0) {
        [SCRCException self];   /* +initialize installs ScreenReaderCore's exception handler */
        VOTWorkspace *workspace = [[VOTWorkspace allocWithZone:NULL] init];
        if (workspace != nil) {
            if (_testingMode) {
                [workspace setTestingMode:YES];
            }
            if (_axInspectorEnabled || _AXSAXInspectorEnabled()) {
                [workspace setAXInspectorEnabled:YES];
            }
            [workspace setSpeechMuted:_muteSpeech];
            [workspace setSoundMuted:_muteSound];
            if (_commandHelpEnabled) {
                [[VOTCommandHelper commandHelper] setHelpEnabled:_commandHelpEnabled];
            }
            if (_hintsEnabled || _AXSVoiceOverTouchHintsEnabled()) {
                [workspace setHintsEnabled:YES];
            }
            [self _registerMachServer];
            [workspace run];
            [workspace release];
        }
    }
    return status;
}

- (id)_setAXInspectorEnabled:(id)arg {
    NSLog(@"******** AX INSPECTOR MODE ************");
    _axInspectorEnabled = YES;
    (void)arg;
    return [NSNumber numberWithBool:YES];
}

- (id)_setCommandHelpEnabled:(id)arg {
    NSLog(@"******** Entering command help only ************");
    _commandHelpEnabled = YES;
    (void)arg;
    return [NSNumber numberWithBool:YES];
}

- (id)_setMuteSpeech:(id)arg {
    NSLog(@"******** SPEECH MUTED ************");
    _muteSpeech = YES;
    (void)arg;
    return [NSNumber numberWithBool:YES];
}

- (id)_setMuteSound:(id)arg {
    NSLog(@"******** SOUND MUTED ************");
    _muteSound = YES;
    (void)arg;
    return [NSNumber numberWithBool:YES];
}

- (id)_setHintsEnabled:(id)arg {
    NSLog(@"******** HINTS ENABLED ************");
    _hintsEnabled = YES;
    (void)arg;
    return [NSNumber numberWithBool:YES];
}

- (id)_setLogMask:(id)arg {
    _logMaskSet = YES;
    SCRCLogInitializeWithKeys([arg componentsSeparatedByString:@","]);
    return [NSNumber numberWithBool:YES];
}

@end
