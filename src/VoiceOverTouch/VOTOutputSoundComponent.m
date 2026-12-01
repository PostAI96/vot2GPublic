/* VOT2G: VOTOutputSoundComponent, which plays sound actions and caches one VOTSound per path
 * (3GS vot 0x9920-0x9c78). Sound actions are asynchronous (synchronization 0), and the 3GS registers
 * no AudioServices completion, so -sound:didFinishPlaying: only runs when a sound fails to load. */
#include "VOTInternal.h"

@implementation VOTOutputSoundComponent

- (void)setVolume:(float)volume {
    _volume = volume;
}

- (void)sound:(VOTSound *)sound didFinishPlaying:(BOOL)finished {
    VOTOutputAction *action = [sound action];
    id delegate = [action objectForVariant:kVOTVariantSoundDelegate];
    if (delegate != nil) {
        [delegate sound:sound didFinishPlaying:finished];
    }
    if (([action synchronization] & 1) != 0) {
        id owner = [sound owner];
        SCRCIndexMap *info = [[SCRCIndexMap allocWithZone:NULL] init];
        [info setObject:action forIndex:kVOTEventKeyCompletedAction];
        [info setObject:owner forIndex:kVOTEventKeyOwner];
        [self notifyActionComplete:info];
        [info release];
    }
}

- (void)playSoundFast:(VOTOutputAction *)action {
    VOTSound *sound = [self _findSound:action];
    [sound setDelegate:nil];
    [sound play];
#if VOT2G_PIEZO_EARCONS
    if (![VOTSharedWorkspace soundMuted]) {
        VOT2GPiezoPlaySoundPath((CFStringRef)[action soundPath]);   /* the iPod touch 1G's buzzer too */
    }
#endif
}

- (void)_handlePerformAction:(SCRCIndexMap *)event {
    VOTOutputAction *action = [event objectForIndex:kVOTEventKeyObject];
    id owner = [event objectForIndex:kVOTEventKeyOwner];
    VOTSound *sound = [self _findSound:action];
    [sound setOwner:owner];
    [sound setDelegate:self];
    [sound setVolume:_volume];
    [sound play];
#if VOT2G_PIEZO_EARCONS
    if (![VOTSharedWorkspace soundMuted]) {
        VOT2GPiezoPlaySoundPath((CFStringRef)[action soundPath]);   /* the iPod touch 1G's buzzer too */
    }
#endif
}

- (VOTSound *)_findSound:(VOTOutputAction *)action {
    NSString *path = [action soundPath];
    VOTSound *sound = [_cachedSounds objectForKey:path];
    if (sound == nil) {
        sound = [[VOTSound allocWithZone:NULL] initWithSoundPath:path];
        if (sound == nil) {
            [self sound:nil didFinishPlaying:NO];
        } else {
            [_cachedSounds setObject:sound forKey:path];
            [sound release];
        }
    }
    return sound;
}

- (void)handleEvent:(SCRCIndexMap *)event {
    if ([[event objectForIndex:kVOTEventKeyType] unsignedIntValue] == kVOTOutputEventPerformAction) {
        [self _handlePerformAction:event];
    }
}

- (void)dealloc {
    [_cachedSounds release];
    [super dealloc];
}

- (id)init {
    self = [super init];
    if (self != nil) {
        _cachedSounds = [[NSMutableDictionary allocWithZone:NULL] init];
    }
    return self;
}

@end
