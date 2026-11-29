/* VOT2G: VOTSound, one AudioServices system sound loaded from VoiceOverTouch.app
 * (3GS vot 0x55e8-0x58c8). The sound path is relative to the app's resources, e.g.
 * "Sounds/ScreenChange.aiff". */
#include "VOTInternal.h"

/* AudioServices property IDs as the 3GS passes them. */
#define kVOTSystemSoundVolumeProperty     0x7373766cU   /* 'ssvl' */
#define kVOTSystemSoundPlayAlwaysProperty 0x61637421U   /* 'act!' */

@implementation VOTSound

- (void)setDelegate:(id)delegate {
    _delegate = delegate;
}

- (id)delegate {
    return _delegate;
}

- (void)setOwner:(id)owner {
    _owner = owner;
}

- (id)owner {
    return _owner;
}

- (VOTOutputAction *)action {
    return _action;
}

- (void)_finishedPlaying {
    [[self delegate] sound:self didFinishPlaying:YES];
}

- (void)setAction:(VOTOutputAction *)action {
    [action retain];
    [_action release];
    _action = action;
}

- (id)initWithSoundPath:(NSString *)soundPath {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    if (soundPath == nil) {
        _soundID = 0;
        [self release];
        return nil;
    }
    NSString *resources = [[NSBundle bundleForClass:[self class]] resourcePath];
    NSURL *url = [[NSURL allocWithZone:NULL] initFileURLWithPath:[NSString stringWithFormat:@"%@/%@", resources, soundPath]
                                                     isDirectory:NO];
    OSStatus status = AudioServicesCreateSystemSoundID((CFURLRef)url, (SystemSoundID *)&_soundID);
    [url release];
    if (status != 0) {
        _soundID = 0;
        [self release];
        return nil;
    }
    return self;
}

- (void)setVolume:(float)volume {
    AudioServicesSetProperty(kVOTSystemSoundVolumeProperty, sizeof(SystemSoundID), &_soundID, sizeof(volume), &volume);
}

- (void)dealloc {
    if (_soundID != 0) {
        AudioServicesRemoveSystemSoundCompletion(_soundID);
        AudioServicesDisposeSystemSoundID(_soundID);
    }
    [_action release];
    [super dealloc];
}

- (void)play {
    if ([VOTSharedWorkspace soundMuted]) {
        return;
    }
    UInt32 always = 1;
    AudioServicesSetProperty(kVOTSystemSoundPlayAlwaysProperty, sizeof(SystemSoundID), &_soundID, sizeof(always), &always);
    AudioServicesPlaySystemSound(_soundID);
}

@end
