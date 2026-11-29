#include "ScreenReaderCore.h"

extern int printf(const char *fmt, ...);
extern int strcmp(const char *s1, const char *s2);
extern double fabs(double x);

@interface NSValue (VO2GTestRange)
- (NSRange)rangeValue;
@end

@interface NSThread (VO2GTestMain)
+ (BOOL)isMainThread;
@end

@interface SCRCTestWorker : NSObject {
@public
    NSConditionLock *_timerLock;
    int _threadCalled;
    int _argSum;
    BOOL _wasOffMain;
    int _timerFired;
    NSString *_threadName;
}
- (void)handleWork:(NSNumber *)a withSecond:(NSNumber *)b;
- (void)handleTimer:(id)obj;
- (void)gestureTrackingCallbackWithFactory:(SCRCGestureFactory *)factory;
- (void)gestureTappingCallbackWithFactory:(SCRCGestureFactory *)factory;
@end

@implementation SCRCTestWorker

- (id)init {
    self = [super init];
    if (self) {
        _timerLock = [[NSConditionLock alloc] initWithCondition:0];
    }
    return self;
}

- (void)dealloc {
    [_timerLock release];
    [_threadName release];
    [super dealloc];
}

- (void)handleWork:(NSNumber *)a withSecond:(NSNumber *)b {
    _threadCalled++;
    _argSum = (int)[a unsignedIntegerValue] + (int)[b unsignedIntegerValue];
    _wasOffMain = ![NSThread isMainThread];
    [_threadName release];
    _threadName = [[[NSThread currentThread] name] retain];
}

- (void)handleTimer:(id)obj {
    (void)obj;
    [_timerLock lock];
    _timerFired++;
    [_timerLock unlockWithCondition:1];
}

- (void)gestureTrackingCallbackWithFactory:(SCRCGestureFactory *)factory {
    (void)factory;
}

- (void)gestureTappingCallbackWithFactory:(SCRCGestureFactory *)factory {
    (void)factory;
}

@end

static int fail(const char *testName, const char *msg) {
    printf("FAIL %s: %s\n", testName, msg);
    return 1;
}

int main(int argc, const char **argv) {
    (void)argc;
    (void)argv;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    /* 1. SCRCMath */
    float d = SCRCMathGetDistanceBetweenPoints(CGPointMake(0.0f, 0.0f), CGPointMake(3.0f, 4.0f));
    if (fabs((double)d - 5.0) > 1e-4) {
        return fail("SCRCMath", "distance != 5.0");
    }
    float vec = 0.0f, dist = 0.0f;
    SCRCMathGetVectorAndDistanceForPoints(&vec, &dist, CGPointMake(0.0f, 0.0f), CGPointMake(0.0f, 10.0f));
    if (fabs((double)dist - 10.0) > 1e-4) {
        return fail("SCRCMath", "vector distance != 10.0");
    }
    SCRCMathAverageValue avg;
    SCRCMathClearAverage(&avg);
    SCRCMathUpdateAverage(&avg, 10.0f, 5);
    SCRCMathUpdateAverage(&avg, 20.0f, 5);
    float a = SCRCMathGetAverage(&avg);
    if (fabs((double)a - 15.0) > 1e-4) {
        return fail("SCRCMath", "average != 15.0");
    }
    printf("PASS SCRCMath: dist=%.2f vec=%.2f avg=%.2f\n", (double)d, (double)vec, (double)a);

    /* 2. SCRCIndexMap */
    SCRCIndexMap *map = [[SCRCIndexMap alloc] init];
    [map setObject:@"alpha" forIndex:10];
    [map setObject:@"beta" forIndex:20];
    if ([map count] != 2 || ![[map objectForIndex:10] isEqualToString:@"alpha"]) {
        return fail("SCRCIndexMap", "count or lookup mismatch");
    }
    SCRCIndexMap *copied = [map copyWithZone:NULL];
    SCRCIndexMap *deepCopied = [map deepCopyWithZone:NULL];
    NSString *desc = [map description];
    if ([copied count] != 2 || [deepCopied count] != 2 || [desc length] == 0) {
        return fail("SCRCIndexMap", "copy/deepCopy/description failed");
    }
    printf("PASS SCRCIndexMap: count=%lu deep=%lu\n", [map count], [deepCopied count]);
    [copied release];
    [deepCopied release];
    [map release];

    /* 3. SCRCThread */
    SCRCTestWorker *worker = [[SCRCTestWorker alloc] init];
    NSString *tKey = @"vo2g.test.thread";
    [worker performSelector:@selector(handleWork:withSecond:)
              withThreadKey:tKey
                   waitTime:kSCRCThreadWaitForever
                 cancelMask:0
                      count:2
                    objects:[NSNumber numberWithBool:YES], [NSNumber numberWithChar:41]];
    int activeCnt = [SCRCThread activeThreadCount];
    if (worker->_threadCalled != 1 || worker->_argSum != 42 || !worker->_wasOffMain || activeCnt < 1) {
        return fail("SCRCThread", "worker execution or activeThreadCount failed");
    }
    printf("PASS SCRCThread: called=%d sum=%d offMain=%d active=%d name=%s\n",
           worker->_threadCalled, worker->_argSum, worker->_wasOffMain ? 1 : 0, activeCnt,
           worker->_threadName ? [worker->_threadName UTF8String] : "<nil>");

    /* 4. SCRCTargetSelectorTimer */
    SCRCTargetSelectorTimer *timer = [[SCRCTargetSelectorTimer alloc]
        initWithTarget:worker
              selector:@selector(handleTimer:)
             threadKey:tKey];
    [timer dispatchAfterDelay:0.05];
    NSDate *deadline = [[NSDate alloc] initWithTimeIntervalSinceNow:2.0];
    BOOL gotTimer = [worker->_timerLock lockWhenCondition:1 beforeDate:deadline];
    [deadline release];
    if (gotTimer) {
        [worker->_timerLock unlock];
    }
    [timer cancel];
    [timer invalidate];
    [timer release];
    [SCRCThread invalidateForKey:tKey];
    if (!gotTimer || worker->_timerFired != 1) {
        return fail("SCRCTargetSelectorTimer", "timer did not fire within 2s");
    }
    printf("PASS SCRCTargetSelectorTimer: fired=%d\n", worker->_timerFired);

    /* 5. SCRCRegularExpression */
    URegularExpression *rx = [SCRCRegularExpression createRegularExpressionFromString:@"[0-9]+"];
    if (!rx) {
        return fail("SCRCRegularExpression", "failed to compile regex");
    }
    NSArray *matches = [SCRCRegularExpression matchedRangesForString:@"abc 123 def 456" withRegularExpression:rx];
    if ([matches count] != 2) {
        return fail("SCRCRegularExpression", "expected 2 matches");
    }
    NSRange r0 = [[matches objectAtIndex:0] rangeValue];
    NSRange r1 = [[matches objectAtIndex:1] rangeValue];
    if (r0.location != 4 || r0.length != 3 || r1.location != 12 || r1.length != 3) {
        return fail("SCRCRegularExpression", "range mismatch");
    }
    printf("PASS SCRCRegularExpression: matches=%lu r0=(%lu,%lu) r1=(%lu,%lu)\n",
           (unsigned long)[matches count], (unsigned long)r0.location, (unsigned long)r0.length,
           (unsigned long)r1.location, (unsigned long)r1.length);

    /* 6. NSCharacterSet(SCRCCharacterSetExtras) */
    id wsSet = [NSCharacterSet whitespaceNewlineAndSpecialCharacterSet];
    id wbSet = [NSCharacterSet wordBreakCharacterSet];
    if (wsSet == nil || wbSet == nil) {
        return fail("NSCharacterSetExtras", "returned nil character set");
    }
    printf("PASS NSCharacterSetExtras: both non-nil\n");

    /* 7. SCRCGestureEvent + SCRCGestureFactory */
    id stateStr = SCRCGestureStateToString(1);
    (void)stateStr;
    SCRCGestureFactory *gf = [[SCRCGestureFactory alloc]
        initWithSize:CGSizeMake(320.0f, 480.0f)
            delegate:worker
           threadKey:@"vo2g.test.gesture"];
    SCRCGestureEvent *evDown = [[SCRCGestureEvent alloc] initWithDeviceIdentifier:1];
    [evDown addFingerWithIdentifier:1 location:CGPointMake(160.0f, 240.0f)];
    CGPoint avgPt = [evDown averageLocation];
    if ([evDown fingerCount] != 1 || fabs((double)avgPt.x - 160.0) > 1e-3 || fabs((double)avgPt.y - 240.0) > 1e-3) {
        return fail("SCRCGestureEvent", "fingerCount or averageLocation mismatch");
    }
    [gf handleGestureEvent:evDown];
    SCRCGestureEvent *evUp = [[SCRCGestureEvent alloc] initWithDeviceIdentifier:1];
    [gf handleGestureEvent:evUp];
    unsigned int fc = [gf fingerCount];
    int gstate = [gf gestureState];
    [SCRCThread invalidateForKey:@"vo2g.test.gesture"];
    [gf reset];
    [evDown release];
    [evUp release];
    [gf release];
    printf("PASS SCRCGesture: evAvg=(%.1f,%.1f) gfFingers=%u gfState=%d\n",
           (double)avgPt.x, (double)avgPt.y, fc, gstate);

    /* 8. SCRCArgumentParser / SCRCArgumentSubcommand */
    const char *fakeArgv[] = { "test_scrc", NULL };
    SCRCArgumentParser *parser = [[SCRCArgumentParser alloc] initWithArgc:1 argv:fakeArgv];
    [parser setAppName:@"test_scrc"];
    SCRCArgumentSubcommand *sub = [SCRCArgumentSubcommand subcommandWithName:@"status"];
    [sub addOption:[NSNumber numberWithBool:YES]
          argument:@"v"
            target:worker
            action:@selector(handleTimer:)
    argumentDescription:@"verbose"
          required:NO];
    [parser addSubcommand:sub];
    if (![[parser appName] isEqualToString:@"test_scrc"] || [parser argc] != 1) {
        return fail("SCRCArgumentParser", "appName or argc mismatch");
    }
    printf("PASS SCRCArgumentParser: appName=%s argc=%d\n", [[parser appName] UTF8String], [parser argc]);
    [parser release];

    /* 9. NSThread(SCRCThread) stackBacktrace */
    NSString *bt = [NSThread stackBacktrace];
    if (bt == nil || [bt length] == 0) {
        return fail("stackBacktrace", "empty backtrace");
    }
    printf("PASS stackBacktrace: len=%lu\n", (unsigned long)[bt length]);

    [worker release];
    [pool drain];
    printf("ALL ScreenReaderCore TESTS PASSED\n");
    return 0;
}
