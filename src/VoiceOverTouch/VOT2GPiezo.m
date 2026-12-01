/* VOT2G: piezo earcons, the vot side (VOT2G_PIEZO_EARCONS=1 only; built into vot only then, by
 * scripts/m5/build_vot.sh). Not in the 3GS vot. The decisions are in VOT2GPiezo.h; this file holds the
 * IOKit calls and the worker thread that makes them, so vot's main thread (speech, audio, gestures)
 * never waits on the buzzer: it only takes a lock for a few instructions and signals the worker.
 *
 * Which devices: the add-on is offered for the iPod touch 1G only, and at run time it does anything
 * only where IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceNameMatching("buzzer")) finds
 * the service, the same lookup CoreMedia's cmsmBuzz does before it buzzes (docs/ipod1-piezo.md). That
 * check is the call's own precondition, needs no private framework, and cannot be fooled by a plist:
 * on a device without the buzzer the worker finds no service, logs that once (debug trace), and
 * exits; every later call returns at once. The audio earcons are untouched in every case. */
#ifndef VOT2G_PIEZO_HOST_TEST
#include "VOTInternal.h"
/* What vot's own declarations (src/include/vo2g_*.h) lack, for 32-bit Darwin as iPhone OS 3.1.3's
 * libSystem and CoreFoundation export it (the sizes are <sys/_types.h>'s for !__LP64__). Declared here,
 * not in the shared headers, so a vot built without the add-on compiles exactly as before. */
typedef struct _opaque_pthread_cond_t { long __sig; char __opaque[24]; } pthread_cond_t;
#define PTHREAD_COND_INITIALIZER { 0x3CB0B1BBL, { 0 } }
typedef struct _opaque_pthread_t *pthread_t;
extern int pthread_create(pthread_t *thread, const void *attr, void *(*start)(void *), void *arg);
extern int pthread_detach(pthread_t thread);
extern int pthread_cond_wait(pthread_cond_t *cond, pthread_mutex_t *mutex);
extern int pthread_cond_timedwait(pthread_cond_t *cond, pthread_mutex_t *mutex, const struct timespec *abstime);
extern int pthread_cond_broadcast(pthread_cond_t *cond);
struct timeval { long tv_sec; int tv_usec; };
extern int gettimeofday(struct timeval *tp, void *tzp);
#define ETIMEDOUT 60
extern CFBundleRef CFBundleGetMainBundle(void);
extern Boolean CFURLCreateDataAndPropertiesFromResource(CFAllocatorRef alloc, CFURLRef url, CFDataRef *resourceData,
                                                        CFDictionaryRef *properties, CFArrayRef desiredProperties,
                                                        SInt32 *errorCode);
extern CFPropertyListRef CFPropertyListCreateFromXMLData(CFAllocatorRef allocator, CFDataRef xmlData,
                                                         CFOptionFlags mutabilityOption, CFStringRef *errorString);
#define kCFPropertyListImmutable 0
#else    /* the host test (src/tests/test_piezo.m) includes this file after its own stand-ins */
#include <mach/mach.h>
#include <pthread.h>
#include <sys/time.h>
#include <errno.h>
#endif
#include "VOT2GPiezo.h"

/* IOKit's C interface (IOKit/IOKitLib.h; the iPhone SDK 3.1.3 has no IOKit headers). Linked against
 * /System/Library/Frameworks/IOKit.framework, which the iPhone OS 3.1.3 shared cache exports. */
typedef mach_port_t io_object_t;
typedef io_object_t io_service_t;
typedef io_object_t io_registry_entry_t;
extern const mach_port_t kIOMasterPortDefault;
extern CFMutableDictionaryRef IOServiceNameMatching(const char *name);
extern io_service_t IOServiceGetMatchingService(mach_port_t masterPort, CFDictionaryRef matching);
extern kern_return_t IORegistryEntrySetCFProperties(io_registry_entry_t entry, CFTypeRef properties);

#define VOT2G_PIEZO_NOT_PRIVILEGED 0xe00002c1   /* kIOReturnNotPrivileged */
#define VOT2G_PIEZO_NOT_PERMITTED  0xe00002e2   /* kIOReturnNotPermitted */

enum { kPiezoUnstarted = 0, kPiezoStarting, kPiezoReady, kPiezoOff };

static pthread_mutex_t gPiezoLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gPiezoCond = PTHREAD_COND_INITIALIZER;
static volatile int gPiezoState = kPiezoUnstarted;
static io_service_t gPiezoBuzzer;
static VOT2GPiezoTable gPiezoTable;
static VOT2GPiezoPlayer gPiezoPlayer;
static int gPiezoOutputPresent;   /* the last route vot read; kept until the worker is ready */

static void piezoLock(void *ctx) { (void)ctx; pthread_mutex_lock(&gPiezoLock); }
static void piezoUnlock(void *ctx) { (void)ctx; pthread_mutex_unlock(&gPiezoLock); }

/* A refused call (the service will not take properties from this process) switches the add-on off. */
static void piezoCheck(kern_return_t kr) {
    if (kr == (kern_return_t)VOT2G_PIEZO_NOT_PRIVILEGED || kr == (kern_return_t)VOT2G_PIEZO_NOT_PERMITTED) {
        gPiezoState = kPiezoOff;
    }
}

/* As cmsmBuzz: {hertz_millisecs: [...], repeat: false} on the "buzzer" service. */
static void piezoSend(void *ctx, const int *seq, int len) {
    CFNumberRef *nums;
    CFArrayRef array;
    CFDictionaryRef dict;
    const void *keys[2], *values[2];
    int i;
    (void)ctx;
    if (gPiezoState != kPiezoReady) {
        return;
    }
    nums = (CFNumberRef *)malloc(sizeof(CFNumberRef) * (size_t)len);
    if (nums == NULL) {
        return;
    }
    for (i = 0; i < len; i++) {
        SInt32 v = (SInt32)seq[i];
        nums[i] = CFNumberCreate(NULL, kCFNumberSInt32Type, &v);
    }
    array = CFArrayCreate(NULL, (const void **)nums, len, &kCFTypeArrayCallBacks);
    for (i = 0; i < len; i++) {
        if (nums[i] != NULL) {
            CFRelease(nums[i]);
        }
    }
    free(nums);
    if (array == NULL) {
        return;
    }
    keys[0] = CFSTR("hertz_millisecs");
    values[0] = array;
    keys[1] = CFSTR("repeat");
    values[1] = kCFBooleanFalse;
    dict = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(array);
    if (dict != NULL) {
        piezoCheck(IORegistryEntrySetCFProperties(gPiezoBuzzer, dict));
        CFRelease(dict);
    }
}

/* As cmsmBuzzStop: the CFNumber 0. */
static void piezoStop(void *ctx) {
    SInt32 zero = 0;
    CFNumberRef n;
    (void)ctx;
    if (gPiezoState != kPiezoReady) {
        return;
    }
    n = CFNumberCreate(NULL, kCFNumberSInt32Type, &zero);
    if (n != NULL) {
        piezoCheck(IORegistryEntrySetCFProperties(gPiezoBuzzer, n));
        CFRelease(n);
    }
}

/* Lock held. Up to ms milliseconds, or until a new earcon replaces the one playing. */
static int piezoWait(void *ctx, VOT2GPiezoPlayer *p, int ms) {
    struct timeval now;
    struct timespec until;
    long long ns;   /* (struct timeval's fields are long and int on 32-bit Darwin) */
    (void)ctx;
    if (ms <= 0) {
        return p->restart;
    }
    gettimeofday(&now, NULL);
    ns = (long long)now.tv_usec * 1000LL + (long long)ms * 1000000LL;
    until.tv_sec = now.tv_sec + (long)(ns / 1000000000LL);
    until.tv_nsec = (long)(ns % 1000000000LL);
    while (!p->restart) {
        if (pthread_cond_timedwait(&gPiezoCond, &gPiezoLock, &until) == ETIMEDOUT) {
            break;
        }
    }
    return p->restart;
}

static const VOT2GPiezoOps gPiezoOps = { NULL, piezoLock, piezoUnlock, piezoWait, piezoSend, piezoStop };

/* The dictionary: VoiceOverTouch.app/VoiceOverBuzzToneSequences.plist (scripts/vot2g/payload.py puts it
 * there only for the iPod touch 1G with the add-on). The host test points it elsewhere. */
static int piezoLoadTable(VOT2GPiezoTable *t) {
    CFURLRef url;
    CFDataRef data = NULL;
    CFPropertyListRef plist;
    int n = 0;
#ifdef VOT2G_PIEZO_HOST_TEST
    url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)VOT2G_PIEZO_TEST_DICTIONARY,
                                                  (CFIndex)strlen(VOT2G_PIEZO_TEST_DICTIONARY), false);
#else
    url = CFBundleCopyResourceURL(CFBundleGetMainBundle(), CFSTR("VoiceOverBuzzToneSequences"), CFSTR("plist"), NULL);
#endif
    if (url == NULL) {
        return 0;
    }
    if (CFURLCreateDataAndPropertiesFromResource(NULL, url, &data, NULL, NULL, NULL) && data != NULL) {
        plist = CFPropertyListCreateFromXMLData(NULL, data, kCFPropertyListImmutable, NULL);
        if (plist != NULL) {
            n = vot2g_piezo_table_from_plist(plist, t);
            CFRelease(plist);
        }
        CFRelease(data);
    }
    CFRelease(url);
    return n;
}

static void *piezoWorker(void *arg) {
    int n = 0;
    (void)arg;
    gPiezoBuzzer = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceNameMatching("buzzer"));
    if (gPiezoBuzzer != 0) {
        n = piezoLoadTable(&gPiezoTable);
    }
    if (VOT2GDebugEnabled()) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        VOT2GDebugLog(@"VOT2G: piezo earcons: buzzer service %u, %d dictionary entries", (unsigned)gPiezoBuzzer, n);
        [pool release];
    }
    pthread_mutex_lock(&gPiezoLock);
    if (gPiezoBuzzer == 0 || n == 0) {
        gPiezoState = kPiezoOff;   /* no buzzer here, or no dictionary: nothing to do, ever */
        pthread_mutex_unlock(&gPiezoLock);
        return NULL;
    }
    gPiezoPlayer.table = &gPiezoTable;
    gPiezoPlayer.output_present = gPiezoOutputPresent;
    gPiezoState = kPiezoReady;
    for (;;) {
        while (!gPiezoPlayer.active && gPiezoState == kPiezoReady) {
            pthread_cond_wait(&gPiezoCond, &gPiezoLock);
        }
        if (gPiezoState != kPiezoReady) {
            break;   /* the service refused a call */
        }
        vot2g_piezo_player_step(&gPiezoPlayer, &gPiezoOps);
    }
    pthread_mutex_unlock(&gPiezoLock);
    if (VOT2GDebugEnabled()) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        VOT2GDebugLog(@"VOT2G: piezo earcons: the buzzer refused a request; off until vot restarts");
        [pool release];
    }
    return NULL;
}

/* The first call (from whichever thread) starts the worker; it returns at once. */
static pthread_once_t gPiezoOnce = PTHREAD_ONCE_INIT;
static void piezoStartOnce(void) {
    pthread_t thread;
    gPiezoState = kPiezoStarting;
    if (pthread_create(&thread, NULL, piezoWorker, NULL) != 0) {
        gPiezoState = kPiezoOff;
        return;
    }
    pthread_detach(thread);
}

static void piezoStart(void) {
    pthread_once(&gPiezoOnce, piezoStartOnce);
}

/* -[VOTWorkspace _activeAudioRouteChanged:]: at start and on every
 * AVSystemController_ActiveAudioRouteDidChangeNotification, with AVController_ActiveAudioRouteAttribute. */
VOT_HIDDEN void VOT2GPiezoSetAudioRoute(CFTypeRef route) {
    char name[64];
    int present = 0;
    if (route != NULL && CFGetTypeID(route) == CFStringGetTypeID()) {
        if (CFStringGetCString((CFStringRef)route, name, sizeof(name), kCFStringEncodingUTF8)) {
            present = vot2g_piezo_route_has_output(name);
        } else {
            present = 1;   /* a name too long for the buffer is no empty, Speaker or Receiver route */
        }
    }
    piezoStart();
    if (gPiezoState == kPiezoOff) {
        return;
    }
    pthread_mutex_lock(&gPiezoLock);
    gPiezoOutputPresent = present;
    gPiezoPlayer.output_present = present;
    pthread_mutex_unlock(&gPiezoLock);
}

/* VOTOutputSoundComponent, right after the audio earcon: the sound's path ("Sounds/<Name>.aiff"). */
VOT_HIDDEN void VOT2GPiezoPlaySoundPath(CFStringRef path) {
    char buf[256], name[VOT2G_PIEZO_MAX_NAME];
    piezoStart();
    if (gPiezoState != kPiezoReady || path == NULL || CFGetTypeID(path) != CFStringGetTypeID()
        || !CFStringGetCString(path, buf, sizeof(buf), kCFStringEncodingUTF8)
        || !vot2g_piezo_name_from_path(buf, name, sizeof(name))) {
        return;
    }
    pthread_mutex_lock(&gPiezoLock);
    if (gPiezoState == kPiezoReady && vot2g_piezo_player_play(&gPiezoPlayer, name) != VOT2G_PIEZO_NONE) {
        pthread_cond_broadcast(&gPiezoCond);
    }
    pthread_mutex_unlock(&gPiezoLock);
}
