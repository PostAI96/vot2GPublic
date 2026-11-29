#include "ScreenReaderCore.h"

static volatile BOOL __HaveTimerRunLoop = NO;
static CFRunLoopRef __TimerRunLoop = NULL;

#define kTimerDistantInterval 630720000.0

@implementation SCRCTargetSelector

+ (id)targetSelectorWithTarget:(id)target selector:(SEL)selector {
    return [[[self allocWithZone:NULL] initWithTarget:target selector:selector] autorelease];
}

- (id)initWithTarget:(id)target selector:(SEL)selector {
    self = [self init];
    _target = target;
    _selector = selector;
    return self;
}

- (id)target {
    return _target;
}

- (SEL)selector {
    return _selector;
}

@end

static void __handlerMainThread(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [(SCRCTargetSelectorTimer *)info _dispatchMainThread];
    [pool release];
}

static void __handlerSCRCThread(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [(SCRCTargetSelectorTimer *)info _dispatchSCRCThread];
    [pool release];
}

static void __handler(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [(SCRCTargetSelectorTimer *)info _dispatch];
    [pool release];
}

@implementation SCRCTargetSelectorTimer

+ (void)initialize {
    if (self == [SCRCTargetSelectorTimer class]) {
        [NSThread detachNewThreadSelector:@selector(_runThread) toTarget:self withObject:nil];
    }
}

+ (void)_runThread {
    __TimerRunLoop = CFRunLoopGetCurrent();
    CFRunLoopTimerContext ctx = { 0, self, NULL, NULL, NULL };
    CFRunLoopTimerRef timer = CFRunLoopTimerCreate(
        NULL,
        CFAbsoluteTimeGetCurrent() + kTimerDistantInterval,
        kTimerDistantInterval,
        0,
        0,
        __handlerMainThread,
        &ctx);
    CFRunLoopAddTimer(__TimerRunLoop, timer, kCFRunLoopCommonModes);
    __sync_synchronize();
    __HaveTimerRunLoop = YES;
    CFRunLoopRunSpecific(__TimerRunLoop, kCFRunLoopDefaultMode, kTimerDistantInterval, false);
    CFRunLoopTimerInvalidate(timer);
    CFRelease(timer);
}

- (id)initWithTarget:(id)target selector:(SEL)selector {
    return [self initWithTarget:target selector:selector threadKey:nil];
}

- (id)initWithTarget:(id)target selector:(SEL)selector threadKey:(id)threadKey {
    self = [super initWithTarget:target selector:selector];
    if (self) {
        _key = threadKey;
        _isCancelled = YES;
        if ([NSStringFromSelector(selector) hasSuffix:@":"]) {
            _lock = [[NSLock alloc] init];
        }

        CFRunLoopTimerContext ctx = { 0, self, NULL, NULL, NULL };
        CFRunLoopTimerCallBack callout;
        if (_key == nil) {
            callout = __handlerMainThread;
        } else if ([_key isKindOfClass:[SCRCThread class]]) {
            callout = __handlerSCRCThread;
        } else {
            callout = __handler;
        }

        _timer = CFRunLoopTimerCreate(
            NULL,
            CFAbsoluteTimeGetCurrent() + kTimerDistantInterval,
            kTimerDistantInterval,
            0,
            0,
            callout,
            &ctx);

        while (!__HaveTimerRunLoop) {
            usleep(50000);
        }
        CFRunLoopAddTimer(__TimerRunLoop, _timer, kCFRunLoopCommonModes);
    }
    return self;
}

- (void)invalidate {
    if (_timer != NULL) {
        CFRunLoopTimerInvalidate(_timer);
        CFRelease(_timer);
        _timer = NULL;
    }
    _isCancelled = YES;
    _isPending = NO;
    if (_lock != nil) {
        [_lock lock];
        NSLock *lock = _lock;
        id obj = _object;
        _lock = nil;
        _object = nil;
        [lock unlock];
        [lock release];
        [obj release];
    }
}

- (void)dealloc {
    [self invalidate];
    [super dealloc];
}

- (void)dispatchAfterDelay:(NSTimeInterval)delay {
    if (_lock != nil) {
        [_lock lock];
        id old = _object;
        _object = nil;
        [_lock unlock];
        [old release];
    }
    _isCancelled = NO;
    _isPending = YES;
    CFRunLoopTimerSetNextFireDate(_timer, CFAbsoluteTimeGetCurrent() + delay);
}

- (void)dispatchAfterDelay:(NSTimeInterval)delay withObject:(id)object {
    if (_lock != nil) {
        [object retain];
        [_lock lock];
        id old = _object;
        _object = object;
        [_lock unlock];
        [old release];
    }
    _isCancelled = NO;
    _isPending = YES;
    CFRunLoopTimerSetNextFireDate(_timer, CFAbsoluteTimeGetCurrent() + delay);
}

- (void)cancel {
    if (!_isCancelled) {
        _isCancelled = YES;
        CFRunLoopTimerSetNextFireDate(_timer, CFAbsoluteTimeGetCurrent() + kTimerDistantInterval);
        if (_lock != nil) {
            [_lock lock];
            id old = _object;
            _object = nil;
            [_lock unlock];
            [old release];
        }
    }
}

- (BOOL)isCancelled {
    return _isCancelled;
}

- (BOOL)isPending {
    return _isPending;
}

- (id)threadKey {
    return _key;
}

- (void)_dispatchMainThread {
    id obj = nil;
    if (_lock != nil) {
        [_lock lock];
        obj = _object;
        _object = nil;
        [_lock unlock];
    }
    [_target performSelectorOnMainThread:_selector withObject:obj waitUntilDone:NO];
    _isPending = NO;
    [obj release];
}

- (void)_dispatchSCRCThread {
    id obj = nil;
    if (_lock != nil) {
        [_lock lock];
        obj = _object;
        _object = nil;
        [_lock unlock];
    }
    [_key performSelector:_selector onTarget:_target count:1 objects:obj];
    _isPending = NO;
    [obj release];
}

- (void)_dispatch {
    id obj = nil;
    if (_lock != nil) {
        [_lock lock];
        obj = _object;
        _object = nil;
        [_lock unlock];
    }
    [_target performSelector:_selector withThreadKey:_key count:1 objects:obj];
    _isPending = NO;
    [obj release];
}

@end
