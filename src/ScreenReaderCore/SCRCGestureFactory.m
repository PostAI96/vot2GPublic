#include "ScreenReaderCore.h"

#define kSCRCSentinelTime (-3061152000.0)

@interface NSObject (SCRCGestureFactoryDelegate)
- (void)gestureTrackingCallbackWithFactory:(SCRCGestureFactory *)factory;
- (void)gestureTappingCallbackWithFactory:(SCRCGestureFactory *)factory;
- (void)gestureGutterUpCallbackWithFactory:(SCRCGestureFactory *)factory;
- (void)gestureSplitTappingCallbackWithFactory:(SCRCGestureFactory *)factory;
@end

NSString *SCRCGestureStateToString(int state) {
    (void)state;
    return nil;
}

static void _getDeltasAndSlopesForFingerState(
    SCRCFingerState fingerState,
    float *outDx,
    float *outDy,
    float *outHorizSlope,
    float *outVertSlope)
{
    *outDx = fingerState.lastPoint.x - fingerState.lastDownPoint.x;
    *outDy = fingerState.lastPoint.y - fingerState.lastDownPoint.y;
    *outHorizSlope = (*outDx != 0.0f) ? fabsf(*outDy / *outDx) : 0.0f;
    *outVertSlope = (*outDy != 0.0f) ? fabsf(*outDx / *outDy) : 0.0f;
}

static void _getDegreesAndDistanceForPoints(float *degrees, float *distance, CGPoint p1, CGPoint p2) {
    float dx = p1.x - p2.x;
    float dy = p1.y - p2.y;
    float absDx = fabsf(dx);
    float absDy = fabsf(dy);

    *distance = hypotf(absDx, absDy);

    float angle;
    if (absDx == 0.0f) {
        angle = 90.0f;
    } else {
        angle = atanf(absDy / absDx) * 57.2957763671875f;
    }

    if (dx < 0.0f) {
        if (dy > 0.0f) {
            angle = (90.0f - angle) + 90.0f;
        } else {
            angle = angle + 180.0f;
        }
    } else {
        if (dy <= 0.0f) {
            angle = (90.0f - angle) + 270.0f;
        }
    }

    float prev = *degrees;
    float wrapped = angle + floorf(prev / 360.0f) * 360.0f;
    *degrees = wrapped;

    if (angle > 270.0f) {
        if (prev > 0.0f && prev < 180.0f) {
            *degrees = angle - 360.0f;
        } else if (prev > 360.0f || prev == 0.0f) {
            *degrees = angle;
        }
    } else if (angle < 90.0f) {
        if (prev > 180.0f && prev < 360.0f) {
            *degrees = wrapped + 360.0f;
        } else if (prev <= 0.0f) {
            *degrees = angle;
        }
    }
}

static CGPoint _bestPoint(CGPoint p1, CGPoint p2, CGRect mainFrame, int mappedDirection) {
    CGRect u = CGRectUnion(CGRectMake(p1.x, p1.y, 1.0f, 1.0f),
                           CGRectMake(p2.x, p2.y, 1.0f, 1.0f));
    CGPoint out = p1;
    if (mappedDirection == 5) {
        out.x = u.origin.x + u.size.width * (u.origin.x / (mainFrame.size.width - u.size.width));
    } else if (mappedDirection == 6) {
        out.y = u.origin.y + u.size.height * (u.origin.y / (mainFrame.size.height - u.size.height));
    }
    return out;
}

@implementation SCRCGestureFactory

- (id)initWithSize:(CGSize)size delegate:(id)delegate {
    return [self initWithSize:size delegate:delegate threadKey:nil];
}

- (id)initWithSize:(CGSize)size delegate:(id)delegate threadKey:(id)threadKey {
    self = [self init];
    if (self) {
        _mainFrame = CGRectMake(0.0f, 0.0f, size.width, size.height);
        _flickVelocityThreshold = 0.9f;
        _tapVelocityThreshold = 0.35;
        _echoWaitTime = _tapVelocityThreshold;
        _requireDelayBeforeTracking = kSCRCSentinelTime;
        _gutterFrame = CGRectInset(_mainFrame, 7.5f, 7.5f);
        [self setOrientation:0];
        _maxDimension = (size.width > size.height) ? size.width : size.height;
        _stallDistance = 10.0f / _maxDimension;
        _thumbRegion = _mainFrame.size.height * (1.0f / 3.0f);

        _trackingTimer = [[SCRCTargetSelectorTimer allocWithZone:NULL]
                          initWithTarget:self
                          selector:@selector(_enterTrackingMode:)
                          threadKey:threadKey];

        if ([delegate respondsToSelector:@selector(gestureTrackingCallbackWithFactory:)]) {
            _delegate.track = delegate;
        }
        if ([delegate respondsToSelector:@selector(gestureTappingCallbackWithFactory:)]) {
            _delegate.tap = delegate;
            _tapTimer = [[SCRCTargetSelectorTimer allocWithZone:NULL]
                         initWithTarget:self
                         selector:@selector(_handleTap)
                         threadKey:threadKey];
        }
        if ([delegate respondsToSelector:@selector(gestureGutterUpCallbackWithFactory:)]) {
            _delegate.gutterUp = delegate;
            _gutterUpTimer = [[SCRCTargetSelectorTimer allocWithZone:NULL]
                              initWithTarget:self
                              selector:@selector(_handleGutterUp)
                              threadKey:threadKey];
        }
        if ([delegate respondsToSelector:@selector(gestureSplitTappingCallbackWithFactory:)]) {
            _delegate.splitTap = delegate;
            _split.factory = [[SCRCGestureFactory allocWithZone:NULL]
                              initWithSize:size
                              delegate:self
                              threadKey:threadKey];
        }
    }
    return self;
}

- (void)dealloc {
    [_trackingTimer invalidate];
    [_trackingTimer release];
    [_tapTimer invalidate];
    [_tapTimer release];
    [_gutterUpTimer invalidate];
    [_gutterUpTimer release];
    [_split.factory release];
    [super dealloc];
}

- (void)setFlickSpeed:(float)speed {
    if (speed < -1.0f) {
        speed = -1.0f;
    } else if (speed > 1.0f) {
        speed = 1.0f;
    }
    _flickVelocityThreshold = speed * 0.6f + 0.9f;
}

- (float)flickSpeed {
    return (_flickVelocityThreshold - 0.9f) / 0.6f;
}

- (void)setTapSpeed:(float)speed {
    if (speed < -1.0f) {
        speed = -1.0f;
    } else if (speed > 1.0f) {
        speed = 1.0f;
    }
    double val = 0.35 + (double)speed * -0.15;
    _tapVelocityThreshold = val;
    _echoWaitTime = val;
}

- (float)tapSpeed {
    return (float)((0.35 - _tapVelocityThreshold) / 0.15);
}

- (void)setOrientation:(int)orientation {
    [_split.factory setOrientation:orientation];
    _orientation = orientation;
    _directions[0] = 0;
    switch (orientation) {
        case 1:
            _directions[1] = 2; _directions[2] = 1;
            _directions[3] = 4; _directions[4] = 3;
            _directions[5] = 5; _directions[6] = 6;
            _axisFlipper.horizontal = -1.0f;
            _axisFlipper.vertical = -1.0f;
            break;
        case 2:
            _directions[1] = 3; _directions[2] = 4;
            _directions[3] = 2; _directions[4] = 1;
            _directions[5] = 6; _directions[6] = 5;
            _axisFlipper.horizontal = -1.0f;
            _axisFlipper.vertical = 1.0f;
            break;
        case 3:
            _directions[1] = 4; _directions[2] = 3;
            _directions[3] = 1; _directions[4] = 2;
            _directions[5] = 6; _directions[6] = 5;
            _axisFlipper.horizontal = 1.0f;
            _axisFlipper.vertical = -1.0f;
            break;
        default:
            _directions[1] = 1; _directions[2] = 2;
            _directions[3] = 3; _directions[4] = 4;
            _directions[5] = 5; _directions[6] = 6;
            _axisFlipper.horizontal = 1.0f;
            _axisFlipper.vertical = 1.0f;
            break;
    }
}

- (int)orientation {
    return _orientation;
}

- (unsigned int)absoluteFingerCount {
    return _absoluteFingerCount;
}

- (unsigned int)fingerCount {
    return _fingerCount;
}

- (unsigned int)tapCount {
    return _tapCount;
}

- (BOOL)tapIsDown {
    return _tap.down;
}

- (double)tapInterval {
    return _tap.thisTime - _tap.lastTime;
}

- (float)distance {
    if (_split.active) {
        return [_split.factory distance];
    }
    return _distance;
}

- (float)velocity {
    if (_split.active) {
        return [_split.factory velocity];
    }
    return _finger[0].velocity.average;
}

- (float)vector {
    if (_split.active) {
        return [_split.factory vector];
    }
    CGPoint start = [self startLocation];
    CGPoint end = [self endLocation];
    float deg = 0.0f;
    float dist = 0.0f;
    _getDegreesAndDistanceForPoints(
        &deg,
        &dist,
        CGPointMake(1.0f - end.x, end.y),
        CGPointMake(1.0f - start.x, start.y));
    return deg;
}

- (int)direction {
    if (_split.active) {
        return [_split.factory direction];
    }
    return _directions[_direction];
}

- (int)gestureState {
    if (_split.active) {
        return _split.state;
    }
    return _state;
}

- (NSString *)gestureStateString {
    (void)[self gestureState];
    return nil;
}

- (void)reset {
    [_split.factory reset];
    _state = 0;
    _direction = 0;
    _fingerCount = 0;
    _lastFingerCount = 0;
}

- (void)handleGestureEvent:(SCRCGestureEvent *)event {
    double time = [event time];
    unsigned int count = [event fingerCount];
    _absoluteFingerCount = count;

    if (_requireUp && count != 0) {
        return;
    }

    _split.fastTrack = NO;
    if (_split.factory != nil && [self _handleSplitEvent:event]) {
        _split.active = YES;
        return;
    }
    _split.active = NO;

    if (count == 0) {
        if (_gutterUpTimer != nil &&
            !CGRectContainsPoint(_gutterFrame, _finger[0].lastPoint) &&
            (time - _lastGutterDownTime > 0.25) &&
            _state == 2) {
            [_gutterUpTimer dispatchAfterDelay:0.25];
        } else {
            [self _processUpAndPost:NO];
        }
        _requireUp = NO;
        return;
    }

    if (count > 5) {
        return;
    }
    if (count == 1 && (time - _requireDelayBeforeTracking <= 0.25)) {
        return;
    }

    _tap.current = count;
    double delay = _split.fastTrack ? 0.0 : _echoWaitTime;
    _requireDelayBeforeTracking = kSCRCSentinelTime;

    if (count == _lastFingerCount) {
        _fingerCount = (unsigned short)count;
        _lastFingerCount = (unsigned short)count;
        if (count != 1) {
            _requireDelayBeforeTracking = time;
        }
        [self _drag:event];
    } else if (_lastFingerCount == 0) {
        _fingerCount = (unsigned short)count;
        _lastFingerCount = (unsigned short)count;
        [self _down:event];
        if (_gutterUpTimer != nil && [_gutterUpTimer isCancelled]) {
            if (!CGRectContainsPoint(_gutterFrame, _finger[0].lastPoint)) {
                _lastGutterDownTime = time;
            }
        }
    } else if (count < _lastFingerCount) {
        if (_state == 3) {
            _requireDelayBeforeTracking = time;
            [self _up];
            _lastFingerCount = 0;
        } else if (_state == 1 || _state == 4 || _state == 5 || _state == 6) {
            if (count == 1) {
                [self _up];
                _fingerCount = 1;
                _lastFingerCount = 1;
                _setTrackingTimer = YES;
                [_trackingTimer dispatchAfterDelay:delay withObject:[NSNumber numberWithBool:YES]];
            } else {
                _requireUp = YES;
                _requireDelayBeforeTracking = time;
                [self _up];
                _lastFingerCount = 0;
            }
        }
    } else {
        /* count > _lastFingerCount */
        if (_gutterUpTimer != nil) {
            if (![_gutterUpTimer isCancelled]) {
                [self _processUpAndPost:YES];
            }
            if (!CGRectContainsPoint(_gutterFrame, _finger[0].lastPoint)) {
                _lastGutterDownTime = time;
            }
        }
        _fingerCount = (unsigned short)count;
        _lastFingerCount = (unsigned short)count;
        [self _down:event];
    }

    [_gutterUpTimer cancel];
}

- (BOOL)_handleSplitEvent:(SCRCGestureEvent *)event {
    unsigned int count = [event fingerCount];
    if (count == 0) {
        _split.timedOut = NO;
        _split.tapDead = NO;
        _split.fingerDownTime = kSCRCSentinelTime;
        _split.fingerIdentifier = 0;
        _split.isSplitting = NO;
        [_split.factory reset];
        return NO;
    }

    if (!_split.isSplitting) {
        double time = [event time];
        int curState = [self gestureState];

        if (!_split.isTapping && _split.fingerIdentifier == 0) {
            SCRCGestureFinger *f0 = [event fingerAtIndex:0];
            _split.fingerIdentifier = [f0 identifier];
            if (_split.fingerDownTime == kSCRCSentinelTime) {
                _split.fingerDownTime = time;
                _split.primaryFingerLocation = [f0 location];
            }
        }

        if (count >= 3) {
            if (!_split.timedOut) {
                if (time - _split.fingerDownTime <= 0.5) {
                    _split.timedOut = YES;
                } else if (curState <= 2 && [self velocity] < 0.15f) {
                    _split.tapDead = YES;
                    _split.isSplitting = YES;
                    _split.isTapping = NO;
                    _tap.dead = YES;
                    [event removeFingerWithIdentifier:_split.fingerIdentifier];
                    return (_split.isSplitting != NO);
                }
            }
        } else if (count == 2) {
            if (!_split.isTapping && !_split.tapDead && (time - _split.fingerDownTime > 0.5)) {
                _split.isTapping = YES;
                CGPoint tapLoc = [[event fingerWithoutIdentifier:_split.fingerIdentifier] location];
                _split.startTapLocation = tapLoc;
                _split.lastTapLocation = tapLoc;
                return (_split.isSplitting != NO);
            }
        }

        if (_split.isTapping) {
            SCRCGestureFinger *primary = [event fingerWithIdentifier:_split.fingerIdentifier];
            if (primary != nil) {
                if (count == 1) {
                    int savedState = _state;
                    [self _handleSplitTap];
                    [self reset];
                    _tap.dead = YES;
                    _fingerCount = 1;
                    _lastFingerCount = 1;
                    if (savedState == 1) {
                        _state = 2;
                        _split.fastTrack = YES;
                        _requireDelayBeforeTracking = kSCRCSentinelTime;
                    } else {
                        _state = 1;
                    }
                    _split.timedOut = NO;
                    _split.tapDead = NO;
                    return (_split.isSplitting != NO);
                } else if (count == 2) {
                    _split.lastTapLocation = [[event fingerWithoutIdentifier:_split.fingerIdentifier] location];
                    return (_split.isSplitting != NO);
                }
            } else {
                _lastFingerCount = 0;
                _split.fingerIdentifier = [[event fingerAtIndex:0] identifier];
                _split.isTapping = NO;
                if (_state == 1) {
                    _split.fastTrack = YES;
                    _requireDelayBeforeTracking = kSCRCSentinelTime;
                } else {
                    _split.fastTrack = NO;
                    _requireDelayBeforeTracking = time;
                }
                _state = 1;
            }
        }

        if (count == 1) {
            _split.timedOut = NO;
            _split.tapDead = NO;
        } else if (count > 2) {
            _split.tapDead = YES;
        }
    } else {
        SCRCGestureFinger *primary = [event fingerWithIdentifier:_split.fingerIdentifier];
        if (primary == nil) {
            _split.isSplitting = NO;
            _split.isTapping = NO;
            _split.fingerIdentifier = 0;
            _state = 1;
            [_split.factory reset];
            if (count == 1) {
                _split.timedOut = NO;
                _split.tapDead = NO;
            } else if (count > 2) {
                _split.tapDead = YES;
            }
        } else {
            CGPoint primaryLoc = [primary location];
            [event removeFingerWithIdentifier:_split.fingerIdentifier];
            [_split.factory handleGestureEvent:event];

            switch ([_split.factory gestureState]) {
                case 4: _split.state = 14; break;
                case 5: _split.state = 15; break;
                case 6: _split.state = 16; break;
                case 10: _split.state = 17; break;
                case 11: _split.state = 18; break;
                case 12: _split.state = 19; break;
                default: _split.state = 13; break;
            }

            if (count == 2) {
                if (!_split.isTapping && _split.state == 13) {
                    _split.isTapping = YES;
                }
                return (_split.isSplitting != NO);
            } else if (count > 2) {
                _split.isTapping = NO;
                _split.primaryFingerLocation = primaryLoc;
                _split.tapDead = YES;
            } else if (count == 1) {
                if (_split.isTapping) {
                    CGPoint tapLoc = [[event fingerWithoutIdentifier:_split.fingerIdentifier] location];
                    _split.startTapLocation = tapLoc;
                    _split.lastTapLocation = tapLoc;
                    [self _handleSplitTap];
                    _split.timedOut = NO;
                    _split.tapDead = NO;
                } else {
                    if (SCRCMathGetDistanceBetweenPoints(_split.primaryFingerLocation, primaryLoc) * _maxDimension > 5.0f) {
                        _split.primaryFingerLocation = primaryLoc;
                        _split.isSplitting = NO;
                        _split.timedOut = NO;
                        _split.tapDead = NO;
                        return YES;
                    }
                    _split.timedOut = NO;
                    _split.tapDead = NO;
                }
            }
        }
    }

    return (_split.isSplitting != NO);
}

- (BOOL)_handleSplitTap {
    BOOL handled = NO;
    if (_split.isTapping && (unsigned int)_state < 3) {
        float dist = SCRCMathGetDistanceBetweenPoints(_split.startTapLocation, _split.lastTapLocation) * _maxDimension;
        if (dist < 5.0f) {
            [_delegate.splitTap gestureSplitTappingCallbackWithFactory:self];
            handled = YES;
        }
    }
    _split.isTapping = NO;
    _split.startTapLocation = CGPointZero;
    _split.lastTapLocation = CGPointZero;
    return handled;
}

- (void)_down:(SCRCGestureEvent *)event {
    memset(_finger, 0, sizeof(_finger));
    memset(_tap.locationPerTap, 0, sizeof(_tap.locationPerTap));

    double time = [event time];
    _tap.digitsPerTap = _tap.current;
    _tap.thisTime = time;
    _tap.dead = NO;

    unsigned int i = 0;
    for (; i < 2 && i < _fingerCount; i++) {
        SCRCGestureFinger *f = [event fingerAtIndex:i];
        if (f != nil) {
            CGPoint loc = [f location];
            CGPoint pt = CGPointMake(
                _mainFrame.size.width * loc.x,
                _mainFrame.size.height - _mainFrame.size.height * loc.y);
            _finger[i].startPoint = pt;
            _finger[i].lastPoint = pt;
            _finger[i].lastDownPoint = pt;
            _finger[i].identifier = [f identifier];
            _tap.location[i] = pt;
            _tap.locationPerTap[i] = pt;
        }
    }
    for (; i < _tap.current; i++) {
        SCRCGestureFinger *f = [event fingerAtIndex:i];
        if (f == nil) {
            _tap.dead = YES;
            break;
        }
        CGPoint loc = [f location];
        CGPoint pt = CGPointMake(
            _mainFrame.size.width * loc.x,
            _mainFrame.size.height - _mainFrame.size.height * loc.y);
        _tap.location[i] = pt;
        _tap.locationPerTap[i] = pt;
    }

    _state = 1;
    _direction = 0;
    _distance = 0.0f;
    _lastDegrees = 0.0f;
    _startDegrees = 0.0f;
    _startDistance = 0.0f;
    _scaledTrackingDistance = 0.0f;
    _setTrackingTimer = NO;

    if (!_tap.down) {
        if (_tap.count < 3) {
            _tap.count++;
        }
        _tap.down = YES;
    }
    if (_tap.digits < _tap.current) {
        _tap.digits = _tap.current;
    }
    [_tapTimer dispatchAfterDelay:_tapVelocityThreshold];

    if (_fingerCount == 1) {
        if (_finger[0].lastPoint.y < _thumbRegion) {
            _scaledTrackingDistance = (1.0f - (_finger[0].lastPoint.y / _thumbRegion)) * 0.0f;
        }
        double delay;
        if (!_split.fastTrack) {
            delay = (double)(float)_echoWaitTime;
        } else {
            _tap.dead = YES;
            delay = 0.0;
        }
        _setTrackingTimer = YES;
        [_trackingTimer dispatchAfterDelay:delay];
    } else {
        [_trackingTimer cancel];
        _setTrackingTimer = NO;
        if (_fingerCount == 2) {
            _getDegreesAndDistanceForPoints(
                &_startDegrees,
                &_startDistance,
                _finger[0].lastDownPoint,
                _finger[1].lastDownPoint);
            _lastDegrees = _startDegrees;
        }
    }

    _lastDownTime = time;
    _lastTime = time;
}

- (void)_drag:(SCRCGestureEvent *)event {
    SCRCGestureFinger *f0 = [event fingerWithIdentifier:_finger[0].identifier];
    if (f0 == nil) {
        if ([event fingerCount] == 0) {
            _tap.dead = YES;
            return;
        }
        f0 = [event fingerAtIndex:0];
    }

    double time = [event time];
    CGPoint localPoints[2] = { CGPointZero, CGPointZero };
    SCRCGestureFinger *fingers[2] = { f0, nil };

    if ([event fingerCount] >= 2) {
        fingers[1] = [event fingerWithIdentifier:_finger[1].identifier];
        if (fingers[1] == nil) {
            fingers[1] = [event fingerAtIndex:1];
        }
    }

    double dt = time - _lastTime;
    for (int i = 0; i < 2; i++) {
        if (fingers[i] == nil) {
            continue;
        }
        CGPoint loc = [fingers[i] location];
        CGPoint pt = CGPointMake(
            _mainFrame.size.width * loc.x,
            _mainFrame.size.height - _mainFrame.size.height * loc.y);
        float dx = pt.x - _finger[i].lastPoint.x;
        float dy = pt.y - _finger[i].lastPoint.y;
        float dist = hypotf(dx, dy);

        SCRCMathUpdateAverage(&_finger[i].distance, dist, 50);
        SCRCMathUpdateAverage(&_finger[i].slopeRun, dx, 50);
        SCRCMathUpdateAverage(&_finger[i].slopeRise, dy, 50);
        float vel = (dt != 0.0) ? ((dist / _maxDimension) / (float)dt) : 0.0f;
        SCRCMathUpdateAverage(&_finger[i].velocity, vel, 50);

        _finger[i].velocityDistance += _finger[i].distance.average;

        if (_finger[i].slopeRun.average < 0.0f) {
            _finger[i].xDirection = 1;
        } else if (_finger[i].slopeRun.average > 0.0f) {
            _finger[i].xDirection = 2;
        } else {
            _finger[i].xDirection = 0;
        }

        if (_finger[i].slopeRise.average > 0.0f) {
            _finger[i].yDirection = 3;
        } else if (_finger[i].slopeRise.average < 0.0f) {
            _finger[i].yDirection = 4;
        } else {
            _finger[i].yDirection = 0;
        }

        _finger[i].lastPoint = pt;
        localPoints[i] = pt;
    }

    BOOL killTap = NO;
    CGPoint pt0 = localPoints[0];

    if (_fingerCount == 1) {
        [self _updateStartWithPoint:pt0 time:time];
        if (_state != 2 && _finger[0].velocity.average > _flickVelocityThreshold) {
            _state = 3;
        }
        _distance = _finger[0].distance.average / _maxDimension;

        float dx = 0.0f, dy = 0.0f, hSlope = 0.0f, vSlope = 0.0f;
        _getDeltasAndSlopesForFingerState(_finger[0], &dx, &dy, &hSlope, &vSlope);

        if (!_setTrackingTimer && (_state == 1 || _state == 3)) {
            if (_split.fastTrack) {
                _setTrackingTimer = YES;
                [_trackingTimer dispatchAfterDelay:0.0];
            } else {
                float totalDist = hypotf(dx, dy);
                if ((totalDist > _scaledTrackingDistance && (double)_finger[0].velocity.average > 0.2) ||
                    (totalDist > 2.0f * _scaledTrackingDistance)) {
                    _setTrackingTimer = YES;
                    [_trackingTimer dispatchAfterDelay:_echoWaitTime];
                }
            }
        } else if (_state == 2) {
            _getDeltasAndSlopesForFingerState(_finger[0], &dx, &dy, &hSlope, &vSlope);
            if (hSlope < 1.0f && fabsf(dx) > 8.0f) {
                _direction = 5;
                _distance = ((pt0.x - _finger[0].lastDownPoint.x) / _maxDimension) * _axisFlipper.horizontal;
                _finger[0].lastDownPoint = _finger[0].lastPoint;
            } else if (vSlope < 1.0f && fabsf(dy) > 8.0f) {
                _direction = 6;
                _distance = ((pt0.y - _finger[0].lastDownPoint.y) / _maxDimension) * _axisFlipper.vertical;
                _finger[0].lastDownPoint = _finger[0].lastPoint;
            }
        }
    } else if (_fingerCount == 2) {
        float curDist = 0.0f;
        _getDegreesAndDistanceForPoints(&_lastDegrees, &curDist, localPoints[0], localPoints[1]);
        float deltaDist = curDist - _startDistance;

        float dx0, dy0, hs0, vs0;
        float dx1, dy1, hs1, vs1;
        _getDeltasAndSlopesForFingerState(_finger[0], &dx0, &dy0, &hs0, &vs0);
        _getDeltasAndSlopesForFingerState(_finger[1], &dx1, &dy1, &hs1, &vs1);

        if (_state == 5) {
            _distance = deltaDist / _maxDimension;
        } else {
            float deltaDeg = _startDegrees - _lastDegrees;
            if (_state == 4) {
                _distance = deltaDeg / 360.0f;
            } else if (_state == 6) {
                if (_direction == 5) {
                    _distance = ((pt0.x - _finger[0].lastDownPoint.x) / _maxDimension) * _axisFlipper.horizontal;
                } else if (_direction == 6) {
                    _distance = ((pt0.y - _finger[0].lastDownPoint.y) / _maxDimension) * _axisFlipper.vertical;
                }
            } else {
                float signDx0 = _finger[0].lastPoint.x - _finger[0].lastDownPoint.x;
                float signDx1 = _finger[1].lastPoint.x - _finger[1].lastDownPoint.x;
                float signDy0 = _finger[0].lastPoint.y - _finger[0].lastDownPoint.y;
                float signDy1 = _finger[1].lastPoint.y - _finger[1].lastDownPoint.y;

                if (hs0 < 1.0f && fabsf(dx0) > 8.0f && hs1 < 1.0f && fabsf(dx1) > 8.0f &&
                    ((signDx0 < 0.0f) == (signDx1 < 0.0f))) {
                    _state = 6;
                    _direction = 5;
                    _distance = ((pt0.x - _finger[0].lastDownPoint.x) / _maxDimension) * _axisFlipper.horizontal;
                } else if (vs0 < 1.0f && fabsf(dy0) > 4.0f && vs1 < 1.0f && fabsf(dy1) > 4.0f &&
                           ((signDy0 < 0.0f) == (signDy1 < 0.0f))) {
                    _state = 6;
                    _direction = 6;
                    _distance = ((pt0.y - _finger[0].lastDownPoint.y) / _maxDimension) * _axisFlipper.vertical;
                } else if ((double)fabsf(deltaDist) > (double)fabsf(curDist) / 2.75 &&
                           (double)fabsf(deltaDeg) < (750.0 / ((double)fabsf(curDist) + 25.0) + 4.0)) {
                    _state = 5;
                    _distance = deltaDist / _maxDimension;
                } else if (curDist > 17.0f &&
                           (double)fabsf(deltaDeg) > (650.0 / (double)fabsf(curDist) + 4.0)) {
                    _state = 4;
                    _distance = deltaDeg / 360.0f;
                } else if (fabsf(deltaDeg) > 12.0f || fabsf(deltaDist) > 7.8f) {
                    killTap = YES;
                }
            }
        }
    } else {
        /* _fingerCount > 2 */
        if (_state == 6) {
            if (_direction == 5) {
                _distance = ((pt0.x - _finger[0].lastDownPoint.x) / _maxDimension) * _axisFlipper.horizontal;
            } else if (_direction == 6) {
                _distance = ((pt0.y - _finger[0].lastDownPoint.y) / _maxDimension) * _axisFlipper.vertical;
            }
        } else {
            float dx0, dy0, hs0, vs0;
            float dx1, dy1, hs1, vs1;
            _getDeltasAndSlopesForFingerState(_finger[0], &dx0, &dy0, &hs0, &vs0);
            _getDeltasAndSlopesForFingerState(_finger[1], &dx1, &dy1, &hs1, &vs1);

            float signDx0 = _finger[0].lastPoint.x - _finger[0].lastDownPoint.x;
            float signDx1 = _finger[1].lastPoint.x - _finger[1].lastDownPoint.x;
            float signDy0 = _finger[0].lastPoint.y - _finger[0].lastDownPoint.y;
            float signDy1 = _finger[1].lastPoint.y - _finger[1].lastDownPoint.y;

            if (hs0 < 1.0f && fabsf(dx0) > 8.0f && hs1 < 1.0f && fabsf(dx1) > 8.0f &&
                ((signDx0 < 0.0f) == (signDx1 < 0.0f))) {
                _state = 6;
                _direction = 5;
                _distance = ((pt0.x - _finger[0].lastDownPoint.x) / _maxDimension) * _axisFlipper.horizontal;
            } else if (vs0 < 1.0f && fabsf(dy0) > 4.0f && vs1 < 1.0f && fabsf(dy1) > 4.0f &&
                       ((signDy0 < 0.0f) == (signDy1 < 0.0f))) {
                _state = 6;
                _direction = 6;
                _distance = ((pt0.y - _finger[0].lastDownPoint.y) / _maxDimension) * _axisFlipper.vertical;
            }
        }
    }

    if (!_tap.dead && (killTap || (_state != 1 && _state != 3))) {
        _split.tapDead = (_fingerCount != 1);
        _tap.dead = YES;
    } else if ((time - _lastGutterDownTime < 0.25) &&
               (_finger[0].velocityDistance / _maxDimension > 0.01f)) {
        _tap.gutter = YES;
    }

    _lastTime = time;
}

- (void)_updateStartWithPoint:(CGPoint)point time:(double)time {
    if (_finger[0].dragStalled) {
        _lastDownTime = time;
        _finger[0].dragStalled = NO;
    }

    if (_finger[0].distance.current < _stallDistance && (time - _lastDownTime > 0.2)) {
        SCRCMathClearAverage(&_finger[0].distance);
        SCRCMathClearAverage(&_finger[0].velocity);
        _finger[0].lastDownPoint = point;
        _finger[0].startPoint = point;
        _lastDownTime = time;
        _finger[0].velocityDistance = 0.0f;
        _finger[0].dragStalled = YES;
    } else {
        _finger[0].dragStalled = NO;
    }
}

- (void)_up {
    if (_fingerCount == 1) {
        _direction = 0;
        if (_state == 2) {
            _state = 0;
            return;
        }
        if (_state == 1) {
            [_trackingTimer cancel];
            _setTrackingTimer = NO;
            _state = 0;
            return;
        }
        if (_state != 3) {
            return;
        }

        [_trackingTimer cancel];
        _setTrackingTimer = NO;
        _state = 0;

        float dx, dy, hSlope, vSlope;
        _getDeltasAndSlopesForFingerState(_finger[0], &dx, &dy, &hSlope, &vSlope);
        if (hSlope < 1.0f && fabsf(dx) > 3.6f) {
            _tap.dead = YES;
            _state = _startedInGutter ? 9 : 8;
            _direction = _finger[0].xDirection;
        } else if (vSlope < 1.0f && fabsf(dy) > 3.6f) {
            _tap.dead = YES;
            _state = 8;
            _direction = _finger[0].yDirection;
        }
    } else if (_fingerCount >= 2) {
        if (_state == 4 || _state == 5 || _state == 6) {
            _state += 6;
        }
    }
}

- (void)_processUpAndPost:(BOOL)post {
    _tap.current = 0;
    _requireDelayBeforeTracking = kSCRCSentinelTime;
    if (_lastFingerCount != 0) {
        _tap.lastTime = _tap.thisTime;
        _lastFingerCount = 0;
        [self _up];
        if (post) {
            [_delegate.gutterUp gestureGutterUpCallbackWithFactory:self];
        }
    }
    [self _updateTapState];
}

- (void)_handleGutterUp {
    [self _processUpAndPost:YES];
}

- (void)_enterTrackingMode:(id)force {
    _tap.dead = YES;
    if (_state == 1 || _state == 3 || [force boolValue]) {
        _state = 2;
        [_delegate.track gestureTrackingCallbackWithFactory:self];
    }
}

- (CGRect)_currentTapRect {
    CGRect r = CGRectMake(_tap.locationPerTap[0].x - 5.0f,
                          _tap.locationPerTap[0].y - 5.0f,
                          10.0f,
                          10.0f);
    for (unsigned int i = 1; i < _tap.digitsPerTap; i++) {
        r = CGRectUnion(r, CGRectMake(_tap.locationPerTap[i].x - 5.0f,
                                      _tap.locationPerTap[i].y - 5.0f,
                                      10.0f,
                                      10.0f));
    }
    return r;
}

- (void)_updateTapState {
    if (_tap.dead) {
        _tapMultiFrame = CGRectZero;
        memset(&_tap, 0, sizeof(_tap));
        return;
    }

    _tap.down = NO;
    if (_tap.digitsPerTap == 0) {
        return;
    }

    CGRect cur = [self _currentTapRect];
    if (CGRectIsEmpty(_tap.frame)) {
        _tap.frame = cur;
    } else if (!CGRectIntersectsRect(_tap.frame, cur) && (_tap.thisTime - _tap.lastTime > (double)0.05f)) {
        _tap.dead = YES;
    } else {
        _tap.frame = CGRectUnion(_tap.frame, cur);
    }

    [self _updateMultiTapFrame];
}

- (void)_updateMultiTapFrame {
    if (_tap.dead) {
        _tapMultiFrame = CGRectZero;
    } else if (CGRectEqualToRect(_tapMultiFrame, CGRectZero)) {
        _tapMultiFrame = _tap.frame;
    } else {
        _tapMultiFrame = CGRectUnion(_tapMultiFrame, _tap.frame);
    }
}

- (void)_handleTap {
    if (!_tap.dead &&
        _tap.digits != 0 &&
        (!_tap.gutter || _tap.digits != 1) &&
        !(_tap.down && _tap.digits == 1 && _tap.count == 1) &&
        !(_tap.digits == 2 && _tap.count == 1 && _split.isTapping)) {
        _state = 7;
        _fingerCount = (unsigned short)_tap.digits;
        _tapCount = _tap.count;

        CGRect r = CGRectMake(_tap.location[0].x, _tap.location[0].y, 1.0f, 1.0f);
        for (unsigned int i = 1; i < _tap.digits; i++) {
            r = CGRectUnion(r, CGRectMake(_tap.location[i].x, _tap.location[i].y, 1.0f, 1.0f));
        }
        _tapFrame = r;
        _tap.frame = r;
        [self _updateMultiTapFrame];
        [_delegate.tap gestureTappingCallbackWithFactory:self];
        [self reset];
    }

    memset(&_tap, 0, sizeof(_tap));
    _tapMultiFrame = CGRectZero;
}

- (CGRect)mainFrame {
    return _mainFrame;
}

- (CGPoint)rawLocation {
    if (_split.active) {
        return [_split.factory rawLocation];
    }
    return CGPointMake(
        _finger[0].lastPoint.x / _mainFrame.size.width,
        (_mainFrame.size.height - _finger[0].lastPoint.y) / _mainFrame.size.height);
}

- (CGPoint)startLocation {
    if (_split.active) {
        return [_split.factory startLocation];
    }
    if (_fingerCount == 2) {
        CGPoint best = _bestPoint(
            _finger[0].startPoint,
            _finger[1].startPoint,
            _mainFrame,
            _directions[_direction]);
        return CGPointMake(
            best.x / _mainFrame.size.width,
            (_mainFrame.size.height - best.y) / _mainFrame.size.height);
    }
    return CGPointMake(
        _finger[0].startPoint.x / _mainFrame.size.width,
        (_mainFrame.size.height - _finger[0].startPoint.y) / _mainFrame.size.height);
}

- (CGPoint)endLocation {
    if (_split.active) {
        return [_split.factory endLocation];
    }
    if (_fingerCount == 2) {
        CGPoint best = _bestPoint(
            _finger[0].lastPoint,
            _finger[1].lastPoint,
            _mainFrame,
            _directions[_direction]);
        return CGPointMake(
            best.x / _mainFrame.size.width,
            (_mainFrame.size.height - best.y) / _mainFrame.size.height);
    }
    return CGPointMake(
        _finger[0].lastPoint.x / _mainFrame.size.width,
        (_mainFrame.size.height - _finger[0].lastPoint.y) / _mainFrame.size.height);
}

- (CGPoint)tapPoint {
    CGRect f = [self tapFrame];
    return CGPointMake(CGRectGetMidX(f), CGRectGetMidY(f));
}

- (CGPoint)tapPointWeightedToSides {
    float x = _tapFrame.origin.x;
    float y = _tapFrame.origin.y;
    float w = _tapFrame.size.width;
    float h = _tapFrame.size.height;
    float W = _mainFrame.size.width;
    float H = _mainFrame.size.height;

    float wx = (x + w * (x / (W - w))) / W;
    float wy = (H - (y + h * (y / (H - h)))) / H;
    return CGPointMake(wx, wy);
}

- (CGRect)tapFrame {
    return CGRectMake(
        _tapFrame.origin.x / _mainFrame.size.width,
        (_mainFrame.size.height - _tapFrame.origin.y) / _mainFrame.size.height,
        _tapFrame.size.width / _mainFrame.size.width,
        _tapFrame.size.height / _mainFrame.size.height);
}

- (CGRect)multiTapFrame {
    return CGRectMake(
        _tapMultiFrame.origin.x / _mainFrame.size.width,
        (_mainFrame.size.height - _tapMultiFrame.origin.y) / _mainFrame.size.height,
        _tapMultiFrame.size.width / _mainFrame.size.width,
        _tapMultiFrame.size.height / _mainFrame.size.height);
}

@end
