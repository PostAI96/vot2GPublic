/* VOT2G: VOTOutputAction, one unit of output (a string to speak, a sound, or text for the display)
 * with optional "variants" (index -> object) that tune how it is rendered (3GS vot 0x3830-0x3d6c). */
#include "VOTInternal.h"

@implementation VOTOutputAction

- (unsigned long long)outputActionID {
    return _outputActionID;
}

- (NSString *)soundPath {
    return _soundPath;
}

- (NSString *)string {
    return _string;
}

- (BOOL)hasBeenDispatched {
    return _hasBeenDispatched;
}

- (void)setHasBeenDispatched:(BOOL)flag {
    _hasBeenDispatched = flag;
}

- (int)synchronization {
    return _synchronization;
}

- (void)setSynchronization:(int)synchronization {
    _synchronization = synchronization;
}

- (int)component {
    return _component;
}

- (BOOL)wasDivided {
    return _wasDivided;
}

- (void)setWasDivided:(BOOL)flag {
    _wasDivided = flag;
}

- (void)setOutputRequest:(VOTOutputRequest *)request {
    _outputRequest = request;   /* not retained: the request owns its actions */
}

- (VOTOutputRequest *)outputRequest {
    return _outputRequest;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"%x [_component: %d] String: %@, Sound: %@, variants: %@",
            (unsigned int)(uintptr_t)self, _component, _string, _soundPath, _variants];
}

- (id)objectForVariant:(int)variant {
    return [_variants objectForIndex:(unsigned long)variant];
}

- (void)setObject:(id)object forVariant:(int)variant {
    if (object == nil) {
        return;
    }
    if (_variants == nil) {
        _variants = [[SCRCIndexMap allocWithZone:NULL] init];
    }
    [_variants setObject:object forIndex:(unsigned long)variant];
}

- (void)setString:(NSString *)string {
    [string retain];
    [_string release];
    _string = string;
}

- (void)_setSoundPath:(NSString *)soundPath {
    [soundPath retain];
    [_soundPath release];
    _soundPath = soundPath;
}

- (void)dealloc {
    [_variants release];
    [_string release];
    [_soundPath release];
    [super dealloc];
}

/* A copy is a new action (fresh ID) with the same content; the request link is not copied. */
- (id)copyWithZone:(NSZone *)zone {
    VOTOutputAction *copy = [[VOTOutputAction allocWithZone:zone] init];
    copy->_component = _component;
    copy->_string = [_string copyWithZone:zone];
    copy->_soundPath = [_soundPath copyWithZone:zone];
    copy->_hasBeenDispatched = _hasBeenDispatched;
    copy->_synchronization = _synchronization;
    copy->_variants = [_variants copyWithZone:zone];
    copy->_outputActionID = [VOTOutputAction newOutputActionID];
    return copy;
}

- (id)initWithTextDisplay:(NSString *)string {
    self = [super init];
    if (self != nil) {
        _component = kVOTOutputComponentText;
        [self setString:string];
        _outputActionID = [VOTOutputAction newOutputActionID];
    }
    return self;
}

- (id)initWithSoundPath:(NSString *)soundPath {
    self = [super init];
    if (self != nil) {
        _component = kVOTOutputComponentSound;
        [self _setSoundPath:soundPath];
        _outputActionID = [VOTOutputAction newOutputActionID];
    }
    return self;
}

/* Speech actions are synchronous (bit 0): the runner waits for them before the next action. */
- (id)initWithString:(NSString *)string {
    self = [super init];
    if (self != nil) {
        _component = kVOTOutputComponentSpeech;
        [self setString:string];
        [self setSynchronization:1];
        _outputActionID = [VOTOutputAction newOutputActionID];
    }
    return self;
}

/* Two rand() calls, as on the 3GS: high word = first | sign of second, low word = second. */
+ (unsigned long long)newOutputActionID {
    unsigned int high = (unsigned int)rand();
    int low = rand();
    high |= (unsigned int)(low >> 31);
    return ((unsigned long long)high << 32) | (unsigned int)low;
}

@end
