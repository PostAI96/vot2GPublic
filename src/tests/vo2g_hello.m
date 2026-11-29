#include "vo2g_objc.h"

extern int printf(const char *fmt, ...);
extern unsigned long CFGetTypeID(CFTypeRef cf);
extern unsigned long CFStringGetTypeID(void);

@interface VO2GHello : NSObject {
    int _magic;
}
- (id)initWithMagic:(int)m;
- (int)magic;
@end

@implementation VO2GHello
- (id)initWithMagic:(int)m {
    self = [super init];
    if (self) {
        _magic = m;
    }
    return self;
}
- (int)magic {
    return _magic;
}
@end

@interface VO2GSubThread : NSThread {
    int _tag;
}
- (id)initWithTag:(int)tag;
- (int)tag;
@end

@implementation VO2GSubThread
- (id)initWithTag:(int)tag {
    self = [super init];
    if (self) {
        _tag = tag;
    }
    return self;
}
- (int)tag {
    return _tag;
}
@end

int main(int argc, char **argv) {
    (void)argc;
    (void)argv;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    VO2GHello *obj = [[[VO2GHello alloc] initWithMagic:313] autorelease];
    VO2GSubThread *st = [[[VO2GSubThread alloc] initWithTag:777] autorelease];
    [st setName:@"vo2g_sub"];

    NSString *excStr = @"none";
    @try {
        @throw @"vo2g_exc_ok";
    } @catch (id e) {
        excStr = (NSString *)e;
    }

    NSString *msg = [NSString stringWithUTF8String:"VO2G armv6 toolchain OK"];
    unsigned long cfid = CFStringGetTypeID();
    unsigned long mid = CFGetTypeID((CFTypeRef)msg);
    const char *stName = [st name] ? [[st name] UTF8String] : "<nil>";

    printf("vo2g_hello: %s magic=%d cfmatch=%d subthread=%s/%d exc=%s\n",
           [msg UTF8String], [obj magic], (cfid == mid) ? 1 : 0,
           stName, [st tag], [excStr UTF8String]);
    NSLog(@"%@ magic=%d tag=%d exc=%@", msg, [obj magic], [st tag], excStr);
    [pool drain];
    return 0;
}
