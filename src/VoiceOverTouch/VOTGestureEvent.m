/* VOT2G: VOTGestureEvent (3GS vot 0x14964-0x14bd8), the ScreenReaderCore gesture event vot builds
 * from each touch record SpringBoard forwards (SpringBoard.axbundle captures the touches and posts
 * them to vot as AX notification 1003; -[VOTWorkspace _handleGSEventWithData:] lands here).
 *
 * Only hand events (record type 3001) with a hand-info payload of type 1, 2, 5 or 6 become gesture
 * events. A finger is added for every path whose proximity byte has bit 1 set, at its normalized
 * location (VOTNormalizePoint: 0..1 of the screen), identified by the path index; pressure and
 * radius are ignored. Type 6 adds no fingers at all. */
#include "VOTInternal.h"

enum {
    kVOTGSEventTypeHand = 3001,          /* 0xbb9 */
    kVOTGSRecordHeaderSize = 0x34,       /* the hand info follows the header */
    kVOTGSFlagFellThruToDevice = 1u << 24,   /* record flags (+0x28), byte +0x2b bit 0 */
    kVOTGSFlagSimulatesPress = 1u << 25,
    kVOTGSPathTouching = 0x02,           /* pathProximity bit 1 */
};

@implementation VOTGestureEvent

- (VOTGSEventRecord *)eventRecord {
    return _eventRecord;
}

- (BOOL)didFallThruToDevice {
    return (_eventRecord->flags & kVOTGSFlagFellThruToDevice) ? YES : NO;
}

- (BOOL)eventSimulatesPress {
    return ((unsigned int)_eventRecord->flags & kVOTGSFlagSimulatesPress) ? YES : NO;
}

- (id)_initWithDeviceIdentifier:(unsigned int)deviceIdentifier andEventRecord:(VOTGSEventRecord *)record {
    self = [self initWithDeviceIdentifier:deviceIdentifier];
    if (self != nil) {
        [self setEventRecord:record];
    }
    return self;
}

+ (id)gestureEventWithGSEventRecord:(VOTGSEventRecord *)record {
    if (record->infoSize == 0 || record->type != kVOTGSEventTypeHand) {
        return nil;
    }
    int handType = ((VOTGSHandInfo *)((char *)record + kVOTGSRecordHeaderSize))->type;
    if (handType != 1 && handType != 6 && handType != 2 && handType != 5) {
        return nil;
    }
    return [[[VOTGestureEvent allocWithZone:NULL] _initWithDeviceIdentifier:1 andEventRecord:record] autorelease];
}

- (void)dealloc {
    [self setEventRecord:NULL];
    [super dealloc];
}

/* Copies the record and its hand info; the window location (+0x10) replaces the location (+0x08). */
- (void)setEventRecord:(VOTGSEventRecord *)record {
    if (_eventRecord != NULL) {
        free(_eventRecord);
    }
    _eventRecord = NULL;
    _eventRecordData = NULL;
    _eventRecordDataLength = 0;
    if (record == NULL) {
        return;
    }
    if (_eventRecord == NULL) {
        _eventRecord = calloc(1, record->infoSize + kVOTGSRecordHeaderSize);
    }
    memcpy(_eventRecord, record, record->infoSize + kVOTGSRecordHeaderSize);
    if (record->infoSize != 0) {
        _eventRecordData = (VOTGSHandInfo *)((char *)_eventRecord + kVOTGSRecordHeaderSize);
        _eventRecordDataLength = record->infoSize;
    }
    _eventRecord->location = _eventRecord->windowLocation;
    [self _addFingerInformation];
}

- (void)_addFingerInformation {
    if (_eventRecordData == NULL || _eventRecordData->type == 6) {
        return;
    }
    for (unsigned int i = 0; i < _eventRecordData->pathCount; i++) {
        VOTGSPathInfo *path = &_eventRecordData->paths[i];
        if (path->pathProximity & kVOTGSPathTouching) {
            CGPoint location;
            VOTNormalizePoint(&location, path->pathLocation);
            [self addFingerWithIdentifier:_eventRecordData->paths[i].pathIndex location:location];
        }
    }
}

@end
