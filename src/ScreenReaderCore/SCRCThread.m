#include "SCRCInternal.h"

#define kSCRCIdleTimeSentinel (-3061152000.0)

const double kSCRCThreadNoWait = -1.0;
const double kSCRCThreadWaitForever = 0.0;
const double kSCRCThreadWaitShort = 0.5;
const double kSCRCThreadWaitMedium = 3.0;
const double kSCRCThreadWaitLong = 6.0;

static NSLock *__RegistryLock = nil;
static NSMutableArray *__AvailableThreads = nil;
static CFMutableDictionaryRef __RegisteredThreads = NULL;
static CFMutableSetRef __StoppableThreads = NULL;
static CFAbsoluteTime __DistantFuture = 0.0;

__attribute__((visibility("hidden")))
@interface _SCRCThreadTask : NSObject {
@public
    id _target;
    SEL _selector;
    unsigned int _count;
    void *_objects[4];
    NSConditionLock *_waitLock;
    _SCRCThreadTask *_nextTask;
    unsigned int _mask;
}
- (id)initWithTarget:(id)target selector:(SEL)selector cancelMask:(unsigned long)cancelMask count:(unsigned long)count firstObject:(id)firstObject moreObjects:(va_list)moreObjects;
- (void)dealloc;
- (void)fire;
- (_SCRCThreadTask *)nextTask;
- (void)setNextTask:(_SCRCThreadTask *)task;
- (void)setWaitLock:(NSConditionLock *)lock;
@end

@implementation _SCRCThreadTask

- (id)initWithTarget:(id)target selector:(SEL)selector cancelMask:(unsigned long)cancelMask count:(unsigned long)count firstObject:(id)firstObject moreObjects:(va_list)moreObjects {
    self = [super init];
    if (self) {
        _target = [target retain];
        _selector = selector;
        _count = (unsigned int)count;
        _mask = (unsigned int)cancelMask;
        _objects[0] = NULL;
        _objects[1] = NULL;
        _objects[2] = NULL;
        _objects[3] = NULL;
        if (_count != 0) {
            _objects[0] = (firstObject != nil) ? (void *)CFRetain((CFTypeRef)firstObject) : NULL;
            for (unsigned int i = 1; i < _count && i < 4; i++) {
                void *obj = va_arg(moreObjects, void *);
                _objects[i] = (obj != NULL) ? (void *)CFRetain((CFTypeRef)obj) : NULL;
            }
        }
    }
    return self;
}

- (void)dealloc {
    [_target release];
    for (unsigned int i = 0; i < _count && i < 4; i++) {
        if (_objects[i] != NULL) {
            CFRelease((CFTypeRef)_objects[i]);
        }
    }
    if (_waitLock != nil) {
        [_waitLock lock];
        [_waitLock unlockWithCondition:1];
        [_waitLock release];
    }
    [_nextTask release];
    [super dealloc];
}

- (void)fire {
    if (_target == nil) {
        return;
    }
    void *pool = NSPushAutoreleasePool(NULL);
    @try {
        ((void (*)(id, SEL, void *, void *, void *, void *))objc_msgSend)(
            _target, _selector, _objects[0], _objects[1], _objects[2], _objects[3]);
    } @finally {
        if (_waitLock != nil) {
            [_waitLock lock];
            [_waitLock unlockWithCondition:1];
            [_waitLock release];
            _waitLock = nil;
        }
        NSPopAutoreleasePool(pool);
    }
}

- (_SCRCThreadTask *)nextTask {
    return _nextTask;
}

- (void)setNextTask:(_SCRCThreadTask *)task {
    [task retain];
    [_nextTask release];
    _nextTask = task;
}

- (void)setWaitLock:(NSConditionLock *)lock {
    if (_waitLock != lock) {
        if (_waitLock != nil) {
            [_waitLock lock];
            [_waitLock unlockWithCondition:1];
            [_waitLock release];
        }
        _waitLock = [lock retain];
    }
}

@end

static void __handler(void *info) {
    void *pool = NSPushAutoreleasePool(NULL);
    [(SCRCThread *)info _processQueue];
    NSPopAutoreleasePool(pool);
}

static void __invalidateThread(const void *value, void *context) {
    (void)context;
    SCRCThread *thread = (SCRCThread *)value;
    if (thread != nil) {
        [thread setIsInvalid:YES];
        thread->_isRegistered = NO;
        if (thread->_key != nil) {
            CFDictionaryRemoveValue(__RegisteredThreads, thread->_key);
        }
    }
}

void SCRCEnableProcessKeepAlive(BOOL enable) {
    int64_t val = enable ? 1 : 0;
    if (vproc_swap_integer(NULL, VPROC_GSK_BASIC_KEEPALIVE, &val, NULL) != NULL) {
        NSLog(@"VoiceOver could not toggle keepalive.");
    }
}

@implementation SCRCThread

+ (void)initialize {
    if (self == [SCRCThread class]) {
        __RegistryLock = [[NSLock allocWithZone:NULL] init];
        __RegisteredThreads = CFDictionaryCreateMutable(NULL, 0, NULL, &kCFTypeDictionaryValueCallBacks);
        __StoppableThreads = CFSetCreateMutable(NULL, 0, &kCFTypeSetCallBacks);
        __AvailableThreads = [[NSMutableArray allocWithZone:NULL] init];
        __DistantFuture = [[NSDate distantFuture] timeIntervalSinceReferenceDate];
    }
}

+ (id)activity {
    return nil;
}

+ (int)activeThreadCount {
    [__RegistryLock lock];
    int count = (int)CFDictionaryGetCount(__RegisteredThreads);
    [__RegistryLock unlock];
    return count;
}

+ (void)invalidateForKey:(id)key {
    [__RegistryLock lock];
    SCRCThread *thread = (SCRCThread *)CFDictionaryGetValue(__RegisteredThreads, key);
    [thread retain];
    if (thread == nil) {
        [__RegistryLock unlock];
    } else {
        CFDictionaryRemoveValue(__RegisteredThreads, key);
        CFSetRemoveValue(__StoppableThreads, thread);
        [__RegistryLock unlock];
        [thread setIsInvalid:YES];
        thread->_isRegistered = NO;
        [thread release];
    }
}

+ (double)lastStartTimeForKey:(id)key {
    [__RegistryLock lock];
    SCRCThread *thread = (SCRCThread *)CFDictionaryGetValue(__RegisteredThreads, key);
    [thread retain];
    [__RegistryLock unlock];
    if (thread == nil) {
        return 0.0;
    }
    double t = [thread lastStartTime];
    [thread release];
    return t;
}

+ (void)postStopNotification {
    [__RegistryLock lock];
    CFSetApplyFunction(__StoppableThreads, __invalidateThread, NULL);
    CFSetRemoveAllValues(__StoppableThreads);
    [__RegistryLock unlock];
}

+ (double)_performSelector:(SEL)selector
             withThreadKey:(id)key
                  onTarget:(id)target
                  waitTime:(double)waitTime
                cancelMask:(unsigned long)cancelMask
                     count:(unsigned long)count
               firstObject:(id)firstObject
               moreObjects:(va_list)moreObjects {
    if (key == nil) {
        return 0.0;
    }

    double lastStartTime = 0.0;
    _SCRCThreadTask *task = [[_SCRCThreadTask allocWithZone:NULL]
        initWithTarget:target
              selector:selector
            cancelMask:cancelMask
                 count:count
           firstObject:firstObject
           moreObjects:moreObjects];
    NSConditionLock *waitLock = nil;
    if (waitTime >= 0.0) {
        waitLock = [[NSConditionLock allocWithZone:NULL] initWithCondition:0];
        [task setWaitLock:waitLock];
    }

    [__RegistryLock lock];
    @try {
        SCRCThread *thread = (SCRCThread *)CFDictionaryGetValue(__RegisteredThreads, key);
        if (thread == nil) {
            CFIndex availCount = CFArrayGetCount((CFArrayRef)__AvailableThreads);
            if (availCount == 0) {
                thread = [[SCRCThread allocWithZone:NULL] _initWithKey:key task:task];
                [task release];
                task = nil;
            } else {
                CFIndex idx = availCount - 1;
                thread = [(SCRCThread *)CFArrayGetValueAtIndex((CFArrayRef)__AvailableThreads, idx) retain];
                [thread _setKey:key];
                CFArrayRemoveValueAtIndex((CFMutableArrayRef)__AvailableThreads, idx);
            }
            CFDictionaryAddValue(__RegisteredThreads, key, thread);
            thread->_isRegistered = YES;
            [thread release];
        }
        if (task != nil) {
            [thread _enqueueTask:task cancelMask:cancelMask lastStartTime:&lastStartTime];
        }
    } @finally {
        [__RegistryLock unlock];
    }

    [task release];

    if (waitLock != nil) {
        if (waitTime == 0.0) {
            [waitLock lockWhenCondition:1];
            [waitLock unlock];
        } else {
            NSDate *deadline = [[NSDate allocWithZone:NULL] initWithTimeIntervalSinceNow:waitTime];
            if ([waitLock lockWhenCondition:1 beforeDate:deadline]) {
                [waitLock unlock];
            }
            [deadline release];
        }
        [waitLock release];
    }

    return lastStartTime;
}

- (id)init {
    return [self _initWithKey:nil task:nil];
}

- (id)_initWithKey:(id)key task:(id)task {
    self = [super init];
    if (self) {
        _key = key;
        _queueLock = [[NSLock allocWithZone:NULL] init];
        _description = [[key threadDescription] retain];
        [NSThread detachNewThreadSelector:@selector(_runThread:) toTarget:self withObject:task];
    }
    return self;
}

- (void)dealloc {
    [_queueLock lock];
    [_description release];
    _description = nil;
    _SCRCThreadTask *oldHead = (_SCRCThreadTask *)_queue.first;
    _queue.first = nil;
    _queue.last = nil;
    CFRunLoopSourceRef oldSource = _source;
    _source = NULL;
    _isInvalid = YES;
    NSLock *lock = _queueLock;
    _queueLock = nil;
    [lock unlock];
    [lock release];
    [oldHead release];
    if (oldSource != NULL) {
        CFRelease(oldSource);
    }
    [super dealloc];
}

- (void)_setName:(NSString *)name {
    [_nsThread setName:name];
}

- (void)setName:(NSString *)name {
    [self performSelector:@selector(_setName:) onTarget:self count:1 objects:name];
}

- (void)_setKey:(id)key {
    if (key != nil) {
        [_description release];
        _description = [[key threadDescription] retain];
        _descriptionChanged = YES;
    }
    _key = key;
}

- (void)_runThread:(id)initialTask {
    void *startupPool = NSPushAutoreleasePool(NULL);
    CFRunLoopRef rl = CFRunLoopGetCurrent();
    _nsThread = [NSThread currentThread];
    NSMutableDictionary *dict = [_nsThread threadDictionary];
    if (dict != nil) {
        CFDictionarySetValue((CFMutableDictionaryRef)dict, CFSTR("SCRCThreadKey"), self);
    }
    [_nsThread setName:_description];
    [initialTask fire];

    CFRunLoopSourceContext ctx = { 0, self, NULL, NULL, NULL, NULL, NULL, NULL, NULL, __handler };
    CFRunLoopSourceRef src = CFRunLoopSourceCreate(NULL, 0, &ctx);
    CFRunLoopAddSource(rl, src, kCFRunLoopDefaultMode);
    CFRunLoopSourceSignal(src);

    [_queueLock lock];
    _runLoop = rl;
    _source = src;
    [_queueLock unlock];
    NSPopAutoreleasePool(startupPool);

    while (![self isInvalid]) {
        void *iterPool = NSPushAutoreleasePool(NULL);
        CFRunLoopRunSpecific(_runLoop, kCFRunLoopDefaultMode, __DistantFuture, true);
        NSPopAutoreleasePool(iterPool);
    }
}

- (BOOL)isInvalid {
    return _isInvalid;
}

- (void)setIsInvalid:(BOOL)isInvalid {
    [_queueLock lock];
    _isInvalid = isInvalid;
    _SCRCThreadTask *oldHead = nil;
    if (isInvalid) {
        oldHead = (_SCRCThreadTask *)_queue.first;
        _queue.first = nil;
        _queue.last = nil;
        _lastStartTime = kSCRCIdleTimeSentinel;
        if (_runLoop != NULL) {
            CFRunLoopStop(_runLoop);
        }
    }
    [_queueLock unlock];
    [oldHead release];
}

- (double)lastStartTime {
    [_queueLock lock];
    double t = _lastStartTime;
    [_queueLock unlock];
    if (t == kSCRCIdleTimeSentinel) {
        t = 0.0;
    }
    return t;
}

- (void)_processQueueFromTimer {
    _isTimerSet = NO;
    [self _processQueue];
}

- (void)_processQueue {
    while (1) {
        [_queueLock lock];
        if (_isInvalid) {
            [_queueLock unlock];
            break;
        }
        _SCRCThreadTask *task = (_SCRCThreadTask *)_queue.first;
        if (task == nil) {
            _lastStartTime = kSCRCIdleTimeSentinel;
        } else {
            _queue.first = [[task nextTask] retain];
            [task setNextTask:nil];
            _lastStartTime = CFAbsoluteTimeGetCurrent();
            if (_queue.first == nil) {
                _queue.last = nil;
            }
        }
        if (_descriptionChanged) {
            [_nsThread setName:_description];
            _descriptionChanged = NO;
        }
        [_queueLock unlock];
        if (task == nil) {
            break;
        }
        [task fire];
        CFRelease((CFTypeRef)task);
    }

    if (_isRegistered) {
        [__RegistryLock lock];
        if (_queue.first == nil) {
            CFAbsoluteTime nextTimer = CFRunLoopGetNextTimerFireDate(_runLoop, kCFRunLoopDefaultMode);
            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            if (nextTimer <= 0.0 || nextTimer >= now + 31536000.0) {
                if (!_isInvalid) {
                    if (CFArrayGetCount((CFArrayRef)__AvailableThreads) < 6) {
                        CFArrayAppendValue((CFMutableArrayRef)__AvailableThreads, self);
                    } else {
                        [self setIsInvalid:YES];
                    }
                }
                CFDictionaryRemoveValue(__RegisteredThreads, _key);
                CFSetRemoveValue(__StoppableThreads, self);
                _isRegistered = NO;
            } else if (!_isTimerSet) {
                double delay = (nextTimer + 1.0) - now;
                if (delay < 0.1) {
                    delay = 0.1;
                }
                [self performSelector:@selector(_processQueueFromTimer) withObject:nil afterDelay:delay];
                _isTimerSet = YES;
            }
        }
        [__RegistryLock unlock];
    }
}

- (void)_enqueueTask:(_SCRCThreadTask *)task cancelMask:(unsigned long)cancelMask lastStartTime:(double *)lastStartTime {
    [_queueLock lock];
    if (_isInvalid) {
        [_queueLock unlock];
        return;
    }

    _SCRCThreadTask *oldHead = nil;
    if (cancelMask != 0) {
        oldHead = (_SCRCThreadTask *)_queue.first;
        if (oldHead != nil) {
            if (cancelMask == (unsigned long)-1) {
                _queue.first = nil;
                _queue.last = nil;
            } else {
                for (_SCRCThreadTask *cur = oldHead; cur != nil; cur = cur->_nextTask) {
                    if ((cancelMask & cur->_mask) != 0) {
                        [cur->_target release];
                        cur->_target = nil;
                    }
                }
                oldHead = nil;
            }
        }
    }

    if (_queue.first == nil) {
        _queue.first = [task retain];
        _queue.last = _queue.first;
    } else {
        [( _SCRCThreadTask *)_queue.last setNextTask:task];
        _queue.last = task;
    }

    CFRunLoopSourceRef src = _source;
    CFRunLoopRef rl = _runLoop;
    double lst = _lastStartTime;
    if (lst == kSCRCIdleTimeSentinel) {
        lst = 0.0;
    }
    if (lastStartTime != NULL) {
        *lastStartTime = lst;
    }
    [_queueLock unlock];

    if (src != NULL) {
        CFRunLoopSourceSignal(src);
    }
    if (rl != NULL) {
        CFRunLoopWakeUp(rl);
    }
    [oldHead release];
}

- (double)_performSelector:(SEL)selector
                  onTarget:(id)target
                cancelMask:(unsigned long)cancelMask
                     count:(unsigned long)count
               firstObject:(id)firstObject
               moreObjects:(va_list)moreObjects {
    double lastStartTime = 0.0;
    _SCRCThreadTask *task = [[_SCRCThreadTask allocWithZone:NULL]
        initWithTarget:target
              selector:selector
            cancelMask:cancelMask
                 count:count
           firstObject:firstObject
           moreObjects:moreObjects];
    [self _enqueueTask:task cancelMask:cancelMask lastStartTime:&lastStartTime];
    [task release];
    return lastStartTime;
}

- (double)performSelector:(SEL)selector onTarget:(id)target cancelMask:(unsigned long)cancelMask count:(unsigned long)count objects:(id)firstObject, ... {
    va_list ap;
    va_start(ap, firstObject);
    double r = [self _performSelector:selector onTarget:target cancelMask:cancelMask count:count firstObject:firstObject moreObjects:ap];
    va_end(ap);
    return r;
}

- (double)performSelector:(SEL)selector onTarget:(id)target count:(unsigned long)count objects:(id)firstObject, ... {
    va_list ap;
    va_start(ap, firstObject);
    double r = [self _performSelector:selector onTarget:target cancelMask:0 count:count firstObject:firstObject moreObjects:ap];
    va_end(ap);
    return r;
}

@end

@implementation NSString (SCRCThread)

- (NSString *)threadDescription {
    return self;
}

@end

@implementation NSObject (SCRCThread)

+ (double)performSelector:(SEL)selector withThreadKey:(id)key waitTime:(double)waitTime cancelMask:(unsigned long)cancelMask count:(unsigned long)count objects:(id)firstObject, ... {
    va_list ap;
    va_start(ap, firstObject);
    double r = [SCRCThread _performSelector:selector withThreadKey:key onTarget:self waitTime:waitTime cancelMask:cancelMask count:count firstObject:firstObject moreObjects:ap];
    va_end(ap);
    return r;
}

+ (double)performSelector:(SEL)selector withThreadKey:(id)key count:(unsigned long)count objects:(id)firstObject, ... {
    va_list ap;
    va_start(ap, firstObject);
    double r = [SCRCThread _performSelector:selector withThreadKey:key onTarget:self waitTime:kSCRCThreadNoWait cancelMask:0 count:count firstObject:firstObject moreObjects:ap];
    va_end(ap);
    return r;
}

- (NSString *)threadDescription {
    return NSStringFromClass([self class]);
}

- (double)performSelector:(SEL)selector withThreadKey:(id)key waitTime:(double)waitTime cancelMask:(unsigned long)cancelMask count:(unsigned long)count objects:(id)firstObject, ... {
    va_list ap;
    va_start(ap, firstObject);
    double r = [SCRCThread _performSelector:selector withThreadKey:key onTarget:self waitTime:waitTime cancelMask:cancelMask count:count firstObject:firstObject moreObjects:ap];
    va_end(ap);
    return r;
}

- (double)performSelector:(SEL)selector withThreadKey:(id)key count:(unsigned long)count objects:(id)firstObject, ... {
    va_list ap;
    va_start(ap, firstObject);
    double r = [SCRCThread _performSelector:selector withThreadKey:key onTarget:self waitTime:kSCRCThreadNoWait cancelMask:0 count:count firstObject:firstObject moreObjects:ap];
    va_end(ap);
    return r;
}

- (id)valueForKeyPathOnMainThread:(NSString *)keyPath {
    return [[self _getRetainedValueForKeyPathOnMainThread:keyPath copy:NO] autorelease];
}

- (id)copyValueForKeyPathOnMainThread:(NSString *)keyPath {
    return [self _getRetainedValueForKeyPathOnMainThread:keyPath copy:YES];
}

- (id)_getRetainedValueForKeyPathOnMainThread:(NSString *)keyPath copy:(BOOL)copy {
    NSMutableDictionary *dict = [[NSMutableDictionary allocWithZone:NULL] initWithCapacity:2];
    [dict setObject:keyPath forKey:@"keyPath"];
    if (copy) {
        [dict setObject:[NSNumber numberWithBool:YES] forKey:@"copy"];
    }
    [self performSelectorOnMainThread:@selector(_scr_safeGetValueForKeyPath:) withObject:dict waitUntilDone:YES];
    id val = [[dict objectForKey:@"value"] retain];
    [dict release];
    return val;
}

- (void)_scr_safeGetValueForKeyPath:(NSMutableDictionary *)dict {
    [self _scr_safeGetValueForKeyPath:dict lock:nil];
}

- (void)_scr_safeGetValueForKeyPath:(NSMutableDictionary *)dict lock:(NSLock *)lock {
    [lock lock];
    NSString *keyPath = [[dict objectForKey:@"keyPath"] retain];
    BOOL shouldCopy = [[dict objectForKey:@"copy"] boolValue];
    [lock unlock];
    id val = [self valueForKeyPath:keyPath];
    [keyPath release];
    if (val != nil) {
        if (shouldCopy) {
            val = [[val copyWithZone:NULL] autorelease];
        }
        [lock lock];
        [dict setObject:val forKey:@"value"];
        [lock unlock];
    }
}

- (id)valueForKeyPath:(NSString *)keyPath forThreadKey:(id)threadKey {
    return [self valueForKeyPath:keyPath forThreadKey:threadKey waitTime:kSCRCThreadWaitShort];
}

- (id)valueForKeyPath:(NSString *)keyPath forThreadKey:(id)threadKey waitTime:(double)waitTime {
    NSLock *lock = [[NSLock allocWithZone:NULL] init];
    NSMutableDictionary *dict = [[NSMutableDictionary allocWithZone:NULL] initWithCapacity:2];
    [dict setObject:keyPath forKey:@"keyPath"];
    [self performSelector:@selector(_scr_safeGetValueForKeyPath:lock:)
            withThreadKey:threadKey
                 waitTime:waitTime
               cancelMask:0
                    count:2
                  objects:dict, lock];
    [lock lock];
    id val = [[[dict objectForKey:@"value"] retain] autorelease];
    [dict release];
    [lock unlock];
    [lock release];
    return val;
}

@end

@implementation NSThread (SCRCThread)

+ (NSString *)stackBacktrace {
    return _SCRCStackBacktraceForReturnAddresses([NSThread callStackReturnAddresses]);
}

- (void)registerForStopNotification {
    NSMutableDictionary *dict = [self threadDictionary];
    if (dict != nil) {
        const void *thread = CFDictionaryGetValue((CFDictionaryRef)dict, CFSTR("SCRCThreadKey"));
        if (thread != NULL) {
            [__RegistryLock lock];
            CFSetSetValue(__StoppableThreads, thread);
            [__RegistryLock unlock];
        }
    }
}

- (void)unregisterForStopNotification {
    NSMutableDictionary *dict = [self threadDictionary];
    if (dict != nil) {
        const void *thread = CFDictionaryGetValue((CFDictionaryRef)dict, CFSTR("SCRCThreadKey"));
        if (thread != NULL) {
            [__RegistryLock lock];
            CFSetRemoveValue(__StoppableThreads, thread);
            [__RegistryLock unlock];
        }
    }
}

- (BOOL)shouldStop {
    NSMutableDictionary *dict = [self threadDictionary];
    if (dict == nil) {
        return NO;
    }
    SCRCThread *thread = (SCRCThread *)CFDictionaryGetValue((CFDictionaryRef)dict, CFSTR("SCRCThreadKey"));
    return [thread isInvalid];
}

@end
