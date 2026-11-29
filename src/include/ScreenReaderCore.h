#ifndef SCREENREADERCORE_H
#define SCREENREADERCORE_H

#include "vo2g_objc.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    unsigned int samples;
    float fifo[50];
    int fifoIndex;
    float sum;
    float average;
    float current;
} SCRCMathAverageValue;

typedef struct SCRCFingerState {
    unsigned int identifier;
    int xDirection;
    int yDirection;
    SCRCMathAverageValue velocity;
    SCRCMathAverageValue slopeRise;
    SCRCMathAverageValue slopeRun;
    SCRCMathAverageValue distance;
    float velocityDistance;
    BOOL dragStalled;
    CGPoint startPoint;
    CGPoint lastPoint;
    CGPoint lastDownPoint;
} SCRCFingerState;

extern const double kSCRCThreadNoWait;
extern const double kSCRCThreadWaitForever;
extern const double kSCRCThreadWaitShort;
extern const double kSCRCThreadWaitMedium;
extern const double kSCRCThreadWaitLong;

extern BOOL SCRCLogMaskThread;
extern BOOL SCRCLogMaskUIElement;

extern void SCRCArgumentParserRunWithClassName(int argc, const char **argv, const char *className);
extern void SCRCEnableProcessKeepAlive(BOOL enable);
#ifdef __OBJC__
extern NSString *SCRCGestureStateToString(int state);
extern void SCRCLogInitializeWithKeys(NSArray *keys);
#endif
extern void SCRCMathClearAverage(SCRCMathAverageValue *average);
extern float SCRCMathGetAverage(SCRCMathAverageValue *average);
extern float SCRCMathGetDistanceBetweenPoints(CGPoint p1, CGPoint p2);
extern void SCRCMathGetVectorAndDistanceForPoints(float *vector, float *distance, CGPoint p1, CGPoint p2);
extern void SCRCMathUpdateAverage(SCRCMathAverageValue *average, float value, unsigned int maxSamples);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

@class _SCRCThreadTask, SCRCGestureFinger, SCRCTargetSelectorTimer;

@interface SCRCThread : NSObject {
@public
    struct {
        id first;
        id last;
    } _queue;
    id _queueLock;
    CFRunLoopSourceRef _source;
    CFRunLoopRef _runLoop;
    id _key;
    BOOL _isInvalid;
    BOOL _isRegistered;
    BOOL _isTimerSet;
    double _lastStartTime;
    NSString *_description;
    BOOL _descriptionChanged;
    NSThread *_nsThread;
}
+ (void)initialize;
+ (id)activity;
+ (int)activeThreadCount;
+ (void)invalidateForKey:(id)key;
+ (double)lastStartTimeForKey:(id)key;
+ (void)postStopNotification;
+ (double)_performSelector:(SEL)selector withThreadKey:(id)key onTarget:(id)target waitTime:(double)waitTime cancelMask:(unsigned long)cancelMask count:(unsigned long)count firstObject:(id)firstObject moreObjects:(va_list)moreObjects;
- (id)init;
- (id)_initWithKey:(id)key task:(id)task;
- (void)dealloc;
- (void)_setName:(NSString *)name;
- (void)setName:(NSString *)name;
- (void)_setKey:(id)key;
- (void)_runThread:(id)initialTask;
- (BOOL)isInvalid;
- (void)setIsInvalid:(BOOL)isInvalid;
- (double)lastStartTime;
- (void)_processQueueFromTimer;
- (void)_processQueue;
- (void)_enqueueTask:(_SCRCThreadTask *)task cancelMask:(unsigned long)cancelMask lastStartTime:(double *)lastStartTime;
- (double)_performSelector:(SEL)selector onTarget:(id)target cancelMask:(unsigned long)cancelMask count:(unsigned long)count firstObject:(id)firstObject moreObjects:(va_list)moreObjects;
- (double)performSelector:(SEL)selector onTarget:(id)target cancelMask:(unsigned long)cancelMask count:(unsigned long)count objects:(id)firstObject, ...;
- (double)performSelector:(SEL)selector onTarget:(id)target count:(unsigned long)count objects:(id)firstObject, ...;
@end

@interface NSString (SCRCThread)
- (NSString *)threadDescription;
@end

@interface NSObject (SCRCThread)
+ (double)performSelector:(SEL)selector withThreadKey:(id)key waitTime:(double)waitTime cancelMask:(unsigned long)cancelMask count:(unsigned long)count objects:(id)firstObject, ...;
+ (double)performSelector:(SEL)selector withThreadKey:(id)key count:(unsigned long)count objects:(id)firstObject, ...;
- (NSString *)threadDescription;
- (double)performSelector:(SEL)selector withThreadKey:(id)key waitTime:(double)waitTime cancelMask:(unsigned long)cancelMask count:(unsigned long)count objects:(id)firstObject, ...;
- (double)performSelector:(SEL)selector withThreadKey:(id)key count:(unsigned long)count objects:(id)firstObject, ...;
- (id)valueForKeyPathOnMainThread:(NSString *)keyPath;
- (id)copyValueForKeyPathOnMainThread:(NSString *)keyPath;
- (id)_getRetainedValueForKeyPathOnMainThread:(NSString *)keyPath copy:(BOOL)copy;
- (void)_scr_safeGetValueForKeyPath:(NSMutableDictionary *)dict;
- (void)_scr_safeGetValueForKeyPath:(NSMutableDictionary *)dict lock:(NSLock *)lock;
- (id)valueForKeyPath:(NSString *)keyPath forThreadKey:(id)threadKey;
- (id)valueForKeyPath:(NSString *)keyPath forThreadKey:(id)threadKey waitTime:(double)waitTime;
@end

@interface NSThread (SCRCThread)
+ (NSString *)stackBacktrace;
- (void)registerForStopNotification;
- (void)unregisterForStopNotification;
- (BOOL)shouldStop;
@end

@interface SCRCException : NSObject
+ (void)initialize;
@end

@interface NSException (SCRCExceptionPrivate)
- (NSString *)_crashReporterString;
@end

@interface SCRCIndexMap : NSObject <NSCopying> {
    CFMutableDictionaryRef _map;
}
- (id)init;
- (id)initWithObjects:(id *)objects andIndexes:(unsigned int *)indexes count:(unsigned long)count;
- (id)_initWithIndexMap:(SCRCIndexMap *)indexMap;
- (id)_initAndDeepCopyIndexMap:(SCRCIndexMap *)indexMap;
- (void)dealloc;
- (id)copyWithZone:(NSZone *)zone;
- (id)deepCopyWithZone:(NSZone *)zone;
- (void)setObject:(id)object forIndex:(unsigned long)index;
- (void)removeObjectForIndex:(unsigned long)index;
- (void)removeAllObjects;
- (id)objectForIndex:(unsigned long)index;
- (unsigned long)count;
- (unsigned int *)_createIndexesWithSize:(unsigned int *)size;
- (void)addObjectsFromIndexMap:(SCRCIndexMap *)indexMap;
- (NSString *)description;
@end

@interface SCRCTargetSelector : NSObject {
    id _target;
    SEL _selector;
}
+ (id)targetSelectorWithTarget:(id)target selector:(SEL)selector;
- (id)initWithTarget:(id)target selector:(SEL)selector;
- (id)target;
- (SEL)selector;
@end

@interface SCRCTargetSelectorTimer : SCRCTargetSelector {
    CFRunLoopTimerRef _timer;
    id _key;
    BOOL _isCancelled;
    BOOL _isPending;
    id _object;
    NSLock *_lock;
}
+ (void)initialize;
+ (void)_runThread;
- (id)initWithTarget:(id)target selector:(SEL)selector;
- (id)initWithTarget:(id)target selector:(SEL)selector threadKey:(id)threadKey;
- (void)invalidate;
- (void)dealloc;
- (void)dispatchAfterDelay:(NSTimeInterval)delay;
- (void)dispatchAfterDelay:(NSTimeInterval)delay withObject:(id)object;
- (void)cancel;
- (BOOL)isCancelled;
- (BOOL)isPending;
- (id)threadKey;
- (void)_dispatch;
- (void)_dispatchMainThread;
- (void)_dispatchSCRCThread;
@end

@interface SCRCArgumentSubcommand : NSObject {
    NSString *_subcommandName;
    NSMutableArray *_optionArray;
}
+ (id)subcommandWithName:(NSString *)name;
- (id)initWithName:(NSString *)name;
- (void)dealloc;
- (void)addOptions;
- (void)addOption:(NSNumber *)option argument:(NSString *)argument target:(id)target action:(SEL)action argumentDescription:(NSString *)description required:(BOOL)required;
- (NSArray *)optionArray;
- (NSString *)subcommandName;
- (BOOL)isEqual:(id)object;
- (NSUInteger)hash;
- (NSComparisonResult)compare:(id)other;
- (NSString *)formattedHelpHeader;
- (NSString *)formattedHelpFooter;
- (int)run;
- (void)stop;
- (void)showHelp;
@end

@interface SCRCArgumentParser : SCRCArgumentSubcommand {
    int _argc;
    char **_argv;
    NSMutableArray *_subcommandArray;
    NSMutableArray *_argumentArray;
    NSString *_appName;
    SCRCArgumentSubcommand *_subcommand;
    BOOL _isLaunchedAtLogin;
}
+ (NSString *)processIdentifier;
+ (NSString *)versionString;
+ (NSString *)commandPath;
- (id)initWithArgc:(int)argc argv:(const char **)argv;
- (void)dealloc;
- (void)setAppName:(NSString *)name;
- (NSString *)appName;
- (int)argc;
- (char **)argv;
- (BOOL)isLaunchedAtLogin;
- (NSNumber *)setRunningAtStartup:(id)arg;
- (void)addSubcommand:(SCRCArgumentSubcommand *)subcommand;
- (BOOL)parse;
- (int)run;
- (void)stop;
- (NSNumber *)_displayVersion:(id)arg;
- (NSNumber *)_displayHelp:(id)arg;
@end

@interface SCRCGestureFinger : NSObject {
    unsigned int _identifier;
    CGPoint _location;
}
- (id)initWithIdentifier:(unsigned int)identifier location:(CGPoint)location;
- (unsigned int)identifier;
- (CGPoint)location;
- (NSString *)description;
@end

@interface SCRCGestureEvent : NSObject {
    unsigned int _deviceIdentifier;
    SCRCGestureFinger *_finger[5];
    unsigned int _fingerCount;
    double _time;
    CGPoint _averageLocation;
}
- (id)initWithDeviceIdentifier:(unsigned int)deviceIdentifier;
- (void)dealloc;
- (unsigned int)deviceIdentifier;
- (double)time;
- (unsigned int)fingerCount;
- (void)addFingerWithIdentifier:(unsigned int)identifier location:(CGPoint)location;
- (void)removeFingerWithIdentifier:(unsigned int)identifier;
- (SCRCGestureFinger *)fingerAtIndex:(unsigned int)index;
- (SCRCGestureFinger *)fingerWithIdentifier:(unsigned int)identifier;
- (SCRCGestureFinger *)fingerWithoutIdentifier:(unsigned int)identifier;
- (NSArray *)fingers;
- (CGPoint)averageLocation;
- (CGRect)fingerFrame;
- (CGPoint)magneticLocation;
- (CGPoint)balancedLocation;
- (NSString *)description;
@end

@interface SCRCGestureFactory : NSObject {
    float _stallDistance;
    float _maxDimension;
    float _thumbRegion;
    int _orientation;
    int _directions[7];
    struct {
        float horizontal;
        float vertical;
    } _axisFlipper;
    float _scaledTrackingDistance;
    BOOL _setTrackingTimer;
    float _flickVelocityThreshold;
    double _tapVelocityThreshold;
    double _echoWaitTime;
    CGRect _mainFrame;
    CGRect _gutterFrame;
    double _lastTime;
    double _lastDownTime;
    double _lastGutterDownTime;
    float _lastDegrees;
    float _startDegrees;
    float _startDistance;
    BOOL _startedInGutter;
    double _requireDelayBeforeTracking;
    BOOL _requireUp;
    int _state;
    int _previousState;
    int _direction;
    SCRCFingerState _finger[2];
    unsigned int _absoluteFingerCount;
    unsigned short _fingerCount;
    unsigned short _lastFingerCount;
    float _distance;
    unsigned int _tapCount;
    CGRect _tapFrame;
    CGRect _tapMultiFrame;
    struct {
        id track;
        id tap;
        id gutterUp;
        id splitTap;
    } _delegate;
    SCRCTargetSelectorTimer *_trackingTimer;
    struct {
        BOOL down;
        BOOL dead;
        BOOL gutter;
        unsigned int current;
        unsigned int digits;
        unsigned int count;
        CGRect frame;
        CGPoint location[5];
        CGPoint locationPerTap[5];
        unsigned int digitsPerTap;
        double thisTime;
        double lastTime;
    } _tap;
    SCRCTargetSelectorTimer *_tapTimer;
    SCRCTargetSelectorTimer *_gutterUpTimer;
    struct {
        SCRCGestureFactory *factory;
        BOOL isSplitting;
        BOOL isTapping;
        BOOL fastTrack;
        BOOL tapDead;
        BOOL timedOut;
        BOOL active;
        unsigned int fingerIdentifier;
        double fingerDownTime;
        CGPoint startTapLocation;
        CGPoint lastTapLocation;
        CGPoint primaryFingerLocation;
        float tapDistance;
        int state;
    } _split;
}
- (id)initWithSize:(CGSize)size delegate:(id)delegate;
- (id)initWithSize:(CGSize)size delegate:(id)delegate threadKey:(id)threadKey;
- (void)dealloc;
- (void)setFlickSpeed:(float)speed;
- (float)flickSpeed;
- (void)setTapSpeed:(float)speed;
- (float)tapSpeed;
- (void)setOrientation:(int)orientation;
- (int)orientation;
- (unsigned int)absoluteFingerCount;
- (unsigned int)fingerCount;
- (unsigned int)tapCount;
- (BOOL)tapIsDown;
- (double)tapInterval;
- (float)distance;
- (float)velocity;
- (float)vector;
- (int)direction;
- (int)gestureState;
- (NSString *)gestureStateString;
- (void)reset;
- (void)handleGestureEvent:(SCRCGestureEvent *)event;
- (BOOL)_handleSplitEvent:(SCRCGestureEvent *)event;
- (BOOL)_handleSplitTap;
- (void)_down:(SCRCGestureEvent *)event;
- (void)_drag:(SCRCGestureEvent *)event;
- (void)_up;
- (void)_updateStartWithPoint:(CGPoint)point time:(double)time;
- (void)_processUpAndPost:(BOOL)post;
- (void)_handleGutterUp;
- (void)_enterTrackingMode:(id)force;
- (void)_handleTap;
- (void)_updateTapState;
- (void)_updateMultiTapFrame;
- (CGRect)_currentTapRect;
- (CGRect)mainFrame;
- (CGPoint)rawLocation;
- (CGPoint)startLocation;
- (CGPoint)endLocation;
- (CGPoint)tapPoint;
- (CGPoint)tapPointWeightedToSides;
- (CGRect)tapFrame;
- (CGRect)multiTapFrame;
@end

@interface SCRCRegularExpression : NSObject
+ (URegularExpression *)createRegularExpressionFromString:(NSString *)string;
+ (NSArray *)matchedRangesForString:(NSString *)string withRegularExpression:(URegularExpression *)expression;
@end

@interface NSCharacterSet (SCRCCharacterSetExtras)
+ (id)whitespaceNewlineAndSpecialCharacterSet;
+ (id)wordBreakCharacterSet;
@end

#endif /* __OBJC__ */

#endif /* SCREENREADERCORE_H */
