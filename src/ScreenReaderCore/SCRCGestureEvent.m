#include "ScreenReaderCore.h"

@implementation SCRCGestureFinger

- (id)initWithIdentifier:(unsigned int)identifier location:(CGPoint)location {
    self = [super init];
    if (self) {
        _identifier = identifier;
        _location = location;
    }
    return self;
}

- (unsigned int)identifier {
    return _identifier;
}

- (CGPoint)location {
    return _location;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"Finger %2ld: x=%.2lf y=%.2lf",
            (long)_identifier, (double)_location.x, (double)_location.y];
}

@end

@implementation SCRCGestureEvent

- (id)initWithDeviceIdentifier:(unsigned int)deviceIdentifier {
    self = [super init];
    if (self) {
        _time = CFAbsoluteTimeGetCurrent();
        _deviceIdentifier = deviceIdentifier;
    }
    return self;
}

- (void)dealloc {
    for (unsigned int i = 0; i < _fingerCount; i++) {
        [_finger[i] release];
    }
    [super dealloc];
}

- (unsigned int)deviceIdentifier {
    return _deviceIdentifier;
}

- (double)time {
    return _time;
}

- (unsigned int)fingerCount {
    return _fingerCount;
}

- (void)addFingerWithIdentifier:(unsigned int)identifier location:(CGPoint)location {
    if (_fingerCount < 5) {
        _averageLocation.x += location.x;
        _averageLocation.y += location.y;
        _finger[_fingerCount] = [[SCRCGestureFinger allocWithZone:NULL] initWithIdentifier:identifier location:location];
        _fingerCount++;
    }
}

- (void)removeFingerWithIdentifier:(unsigned int)identifier {
    _averageLocation = CGPointZero;
    unsigned int kept = 0;
    unsigned int origCount = _fingerCount;
    for (unsigned int i = 0; i < origCount; i++) {
        SCRCGestureFinger *f = _finger[i];
        if ([f identifier] == identifier) {
            [f release];
            _finger[i] = nil;
        } else {
            CGPoint loc = [f location];
            _averageLocation.x += loc.x;
            _averageLocation.y += loc.y;
            if (kept != i) {
                _finger[kept] = f;
                _finger[i] = nil;
            }
            kept++;
        }
    }
    _fingerCount = kept;
}

- (SCRCGestureFinger *)fingerAtIndex:(unsigned int)index {
    return _finger[index];
}

- (SCRCGestureFinger *)fingerWithIdentifier:(unsigned int)identifier {
    for (unsigned int i = 0; i < _fingerCount; i++) {
        if ([_finger[i] identifier] == identifier) {
            return _finger[i];
        }
    }
    return nil;
}

- (SCRCGestureFinger *)fingerWithoutIdentifier:(unsigned int)identifier {
    for (unsigned int i = 0; i < _fingerCount; i++) {
        if ([_finger[i] identifier] != identifier) {
            return _finger[i];
        }
    }
    return nil;
}

- (NSArray *)fingers {
    if (_fingerCount == 0) {
        return [NSArray array];
    }
    return [(NSArray *)CFArrayCreate(kCFAllocatorDefault, (const void **)_finger, (CFIndex)_fingerCount, &kCFTypeArrayCallBacks) autorelease];
}

- (CGPoint)averageLocation {
    if (_fingerCount == 0) {
        return CGPointZero;
    }
    return CGPointMake(_averageLocation.x / (float)_fingerCount,
                       _averageLocation.y / (float)_fingerCount);
}

- (CGRect)fingerFrame {
    CGRect frame = CGRectZero;
    if (_fingerCount != 0) {
        CGPoint loc0 = [_finger[0] location];
        frame = CGRectMake(loc0.x, loc0.y, 0.0f, 0.0f);
        for (unsigned int i = 1; i < _fingerCount; i++) {
            CGPoint loc = [_finger[i] location];
            frame = CGRectUnion(frame, CGRectMake(loc.x, loc.y, 0.0f, 0.0f));
        }
    }
    return frame;
}

- (CGPoint)magneticLocation {
    CGRect f = [self fingerFrame];
    return CGPointMake(
        f.origin.x + f.size.width * (f.origin.x / (1.0f - f.size.width)),
        f.origin.y + f.size.height * (f.origin.y / (1.0f - f.size.height)));
}

- (CGPoint)balancedLocation {
    CGRect f = [self fingerFrame];
    return CGPointMake(CGRectGetMidX(f), CGRectGetMidY(f));
}

- (NSString *)description {
    NSMutableString *s = [NSMutableString stringWithFormat:@"Gesture Event: %lf, device: %ld",
                          _time, (long)_deviceIdentifier];
    for (unsigned int i = 0; i < _fingerCount; i++) {
        [s appendFormat:@"\n\t%@", _finger[i]];
    }
    return s;
}

@end
