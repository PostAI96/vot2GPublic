#include "AXRuntimeInternal.h"

static pthread_mutex_t sInitLock = PTHREAD_MUTEX_INITIALIZER;
static int sGlobalTimeout = 3000;

static CFTypeID __kAXValueTypeID = 0;
static Boolean __AXValueInitialized = false;

static CFTypeID __kAXUIElementTypeID = 0;
static Boolean __AXUIElementInitialized = false;

static CFTypeID __kAXObserverTypeID = 0;
static Boolean __AXObserverInitialized = false;

static CFTypeID __kAXObserverCookieTypeID = 0;

/* --- AXValue --- */

static CFHashCode __AXValueHash(CFTypeRef cf) {
    const struct __AXValue *val = (const struct __AXValue *)cf;
    const uint32_t *firstWord = (const uint32_t *)val->data;
    return (CFHashCode)((uint32_t)val->size + (uint32_t)val->type + *firstWord);
}

static Boolean __AXValueEqual(CFTypeRef cf1, CFTypeRef cf2) {
    const struct __AXValue *v1 = (const struct __AXValue *)cf1;
    const struct __AXValue *v2 = (const struct __AXValue *)cf2;
    if (v1 == NULL || v2 == NULL) {
        return false;
    }
    if (v1->type != v2->type || v1->size != v2->size) {
        return false;
    }
    return memcmp(v1->data, v2->data, v1->size) == 0;
}

static CFStringRef __AXValueCopyDescription(CFTypeRef cf) {
    const struct __AXValue *val = (const struct __AXValue *)cf;
    CFAllocatorRef alloc = CFGetAllocator(cf);
    switch (val->type) {
    case kAXValueCGPointType: {
        const CGPoint *pt = (const CGPoint *)val->data;
        return CFStringCreateWithFormat(alloc, NULL,
            CFSTR("<AXValue %p>{value = x:%f y:%f type = kAXValueCGPointType}"),
            val, (double)pt->x, (double)pt->y);
    }
    case kAXValueCGSizeType: {
        const CGSize *sz = (const CGSize *)val->data;
        return CFStringCreateWithFormat(alloc, NULL,
            CFSTR("<AXValue %p>{value = w:%f h:%f type = kAXValueCGSizeType}"),
            val, (double)sz->width, (double)sz->height);
    }
    case kAXValueCGRectType: {
        const CGRect *r = (const CGRect *)val->data;
        return CFStringCreateWithFormat(alloc, NULL,
            CFSTR("<AXValue %p>{value = x:%f y:%f w:%f h:%f type = kAXValueCGRectType}"),
            val, (double)r->origin.x, (double)r->origin.y,
            (double)r->size.width, (double)r->size.height);
    }
    case kAXValueCFRangeType: {
        const CFRange *rng = (const CFRange *)val->data;
        return CFStringCreateWithFormat(alloc, NULL,
            CFSTR("<AXValue %p>{value = location:%d length:%d type = kAXValueCFRangeType}"),
            val, (int)rng->location, (int)rng->length);
    }
    case kAXValueAXErrorType: {
        const AXError *err = (const AXError *)val->data;
        return CFStringCreateWithFormat(alloc, NULL,
            CFSTR("<AXValue %p>{value = error:%ld type = kAXValueAXErrorType}"),
            val, (long)*err);
    }
    default:
        return CFStringCreateWithFormat(alloc, NULL,
            CFSTR("<AXValue %p>{type = kAXValueIllegalType}"), val);
    }
}

static const CFRuntimeClass __AXValueClass = {
    0,
    "AXValue",
    NULL,
    NULL,
    NULL,
    __AXValueEqual,
    __AXValueHash,
    NULL,
    __AXValueCopyDescription
};

static void __AXValueInitialize(void) {
    pthread_mutex_lock(&sInitLock);
    if (!__AXValueInitialized) {
        __kAXValueTypeID = _CFRuntimeRegisterClass(&__AXValueClass);
        __AXValueInitialized = true;
    }
    pthread_mutex_unlock(&sInitLock);
}

CFTypeID AXValueGetTypeID(void) {
    if (!__AXValueInitialized) {
        __AXValueInitialize();
    }
    return __kAXValueTypeID;
}

static size_t _axValueSizeForType(AXValueType type) {
    switch (type) {
    case kAXValueCGPointType:
    case kAXValueCGSizeType:
    case kAXValueCFRangeType:
        return 8;
    case kAXValueCGRectType:
        return 16;
    case kAXValueAXErrorType:
        return 4;
    default:
        return 0;
    }
}

AXValueRef AXValueCreate(AXValueType theType, const void *valuePtr) {
    if (valuePtr == NULL) {
        return NULL;
    }
    size_t sz = _axValueSizeForType(theType);
    if (sz == 0) {
        return NULL;
    }
    if (!__AXValueInitialized) {
        __AXValueInitialize();
    }
    struct __AXValue *val = (struct __AXValue *)_CFRuntimeCreateInstance(NULL, __kAXValueTypeID, (CFIndex)(sz + 8), NULL);
    if (val != NULL) {
        val->type = theType;
        val->size = sz;
        bcopy(valuePtr, val->data, sz);
    }
    return val;
}

AXValueType AXValueGetType(AXValueRef value) {
    if (value != NULL && CFGetTypeID(value) == AXValueGetTypeID()) {
        return ((const struct __AXValue *)value)->type;
    }
    return kAXValueIllegalType;
}

Boolean AXValueGetValue(AXValueRef value, AXValueType theType, void *valuePtr) {
    AXValueType actual = AXValueGetType(value);
    if (actual != theType || valuePtr == NULL) {
        return false;
    }
    size_t sz = _axValueSizeForType(actual);
    if (sz == 0) {
        return false;
    }
    bcopy(((const struct __AXValue *)value)->data, valuePtr, sz);
    return true;
}

/* --- AXUIElement --- */

static void __AXUIElementDeallocate(CFTypeRef cf) {
    (void)cf;
}

static Boolean __AXUIElementEqual(CFTypeRef cf1, CFTypeRef cf2) {
    const struct __AXUIElement *e1 = (const struct __AXUIElement *)cf1;
    const struct __AXUIElement *e2 = (const struct __AXUIElement *)cf2;
    if (e1 == NULL || e2 == NULL) {
        return false;
    }
    if (e1->uid != e2->uid) {
        return false;
    }
    return e1->pid == e2->pid;
}

static CFHashCode __AXUIElementHash(CFTypeRef cf) {
    const struct __AXUIElement *elem = (const struct __AXUIElement *)cf;
    return (CFHashCode)((uint32_t)elem->uid + (uint32_t)elem->pid);
}

static CFStringRef __AXUIElementCopyDescription(CFTypeRef cf) {
    const struct __AXUIElement *elem = (const struct __AXUIElement *)cf;
    CFAllocatorRef alloc = CFGetAllocator(cf);
    return CFStringCreateWithFormat(alloc, NULL,
        CFSTR("<AXUIElement %p> {pid=%d}"), elem, (int)elem->pid);
}

void _serializeBufferDestructor(void *ptr) {
    if (ptr != NULL) {
        munmap(ptr, 0x1000);
    }
}

static const CFRuntimeClass __AXUIElementClass = {
    0,
    "AXUIElement",
    NULL,
    NULL,
    __AXUIElementDeallocate,
    __AXUIElementEqual,
    __AXUIElementHash,
    NULL,
    __AXUIElementCopyDescription
};

static void __AXUIElementInitialize(void) {
    pthread_mutex_lock(&sInitLock);
    if (!__AXUIElementInitialized) {
        __kAXUIElementTypeID = _CFRuntimeRegisterClass(&__AXUIElementClass);
        __AXUIElementInitialized = true;
        gSerializeBufferKey = 0;
        pthread_key_create(&gSerializeBufferKey, _serializeBufferDestructor);
    }
    pthread_mutex_unlock(&sInitLock);
}

CFTypeID AXUIElementGetTypeID(void) {
    if (!__AXUIElementInitialized) {
        __AXUIElementInitialize();
    }
    return __kAXUIElementTypeID;
}

AXUIElementRef _AXUIElementCreateInternal(pid_t pid, uint64_t uid) {
    if (!__AXUIElementInitialized) {
        __AXUIElementInitialize();
    }
    struct __AXUIElement *elem = (struct __AXUIElement *)_CFRuntimeCreateInstance(NULL, __kAXUIElementTypeID, 16, NULL);
    if (elem != NULL) {
        elem->uid = uid;
        if (pid == sSystemWideServerPID) {
            pid = 0;
        }
        elem->pid = pid;
        elem->timeoutMs = 0;
    }
    return elem;
}

pid_t _AXUIElementValidate(AXUIElementRef element, Boolean *isSystemWide, uint64_t *uid, int *timeoutMs) {
    if (element == NULL || CFGetTypeID(element) != __kAXUIElementTypeID) {
        return -1;
    }
    const struct __AXUIElement *elem = (const struct __AXUIElement *)element;
    *isSystemWide = (elem->pid == 0) ? 1 : 0;
    *uid = elem->uid;
    int t = elem->timeoutMs;
    if (t == 0) {
        t = sGlobalTimeout;
    }
    *timeoutMs = t;
    return elem->pid;
}

void _AXUIElementSetGlobalTimeout(int timeoutMs) {
    if (timeoutMs < 1) {
        timeoutMs = 3000;
    }
    sGlobalTimeout = timeoutMs;
}

/* --- AXObserver --- */

static Boolean __AXObserverEqual(CFTypeRef cf1, CFTypeRef cf2) {
    const struct __AXObserver *o1 = (const struct __AXObserver *)cf1;
    const struct __AXObserver *o2 = (const struct __AXObserver *)cf2;
    return o1->port == o2->port;
}

static CFHashCode __AXObserverHash(CFTypeRef cf) {
    const struct __AXObserver *o = (const struct __AXObserver *)cf;
    return (CFHashCode)o->port;
}

static void __AXObserverDeallocate(CFTypeRef cf) {
    _AXObserverRelease((AXObserverRef)cf);
}

static CFStringRef __AXObserverCopyDescription(CFTypeRef cf) {
    const struct __AXObserver *o = (const struct __AXObserver *)cf;
    CFAllocatorRef alloc = CFGetAllocator(cf);
    return CFStringCreateWithFormat(alloc, NULL,
        CFSTR("<AXObserver %p> {pid=%d}"), o, (int)o->pid);
}

static const CFRuntimeClass __AXObserverClass = {
    0,
    "AXObserver",
    NULL,
    NULL,
    __AXObserverDeallocate,
    __AXObserverEqual,
    __AXObserverHash,
    NULL,
    __AXObserverCopyDescription
};

static void __AXObserverInitialize(void) {
    pthread_mutex_lock(&sInitLock);
    if (!__AXObserverInitialized) {
        __kAXObserverTypeID = _CFRuntimeRegisterClass(&__AXObserverClass);
        __AXObserverInitialized = true;
    }
    pthread_mutex_unlock(&sInitLock);
}

CFTypeID AXObserverGetTypeID(void) {
    if (!__AXObserverInitialized) {
        __AXObserverInitialize();
    }
    return __kAXObserverTypeID;
}

AXObserverRef _AXObserverCreateInternal(pid_t pid, AXObserverCallback callback) {
    if (!__AXObserverInitialized) {
        __AXObserverInitialize();
    }
    struct __AXObserver *obs = (struct __AXObserver *)_CFRuntimeCreateInstance(NULL, __kAXObserverTypeID, 20, NULL);
    if (obs != NULL) {
        obs->pid = pid;
        obs->source = NULL;
        obs->port = 0;
        obs->callback = callback;
        obs->registered = false;
    }
    return obs;
}

/* --- AXObserverCookie --- */

static Boolean __AXObserverCookieEqual(CFTypeRef cf1, CFTypeRef cf2) {
    const struct __AXObserverCookie *c1 = (const struct __AXObserverCookie *)cf1;
    const struct __AXObserverCookie *c2 = (const struct __AXObserverCookie *)cf2;
    if (c1 == NULL || c2 == NULL) {
        return false;
    }
    return c1->port == c2->port;
}

static CFHashCode __AXObserverCookieHash(CFTypeRef cf) {
    const struct __AXObserverCookie *c = (const struct __AXObserverCookie *)cf;
    return (CFHashCode)c->port;
}

static CFStringRef __AXObserverCookieCopyDescription(CFTypeRef cf) {
    const struct __AXObserverCookie *c = (const struct __AXObserverCookie *)cf;
    CFAllocatorRef alloc = CFGetAllocator(cf);
    return CFStringCreateWithFormat(alloc, NULL,
        CFSTR("<AXObserverCookie %p>{port = 0x%x, refcon = %p}"),
        c, (unsigned int)c->port, c->refcon);
}

static const CFRuntimeClass __AXObserverCookieClass = {
    0,
    "AXObserverCookie",
    NULL,
    NULL,
    NULL,
    __AXObserverCookieEqual,
    __AXObserverCookieHash,
    NULL,
    __AXObserverCookieCopyDescription
};

AXObserverCookieRef _AXObserverCookieCreate(mach_port_t port, void *refcon) {
    if (__kAXObserverCookieTypeID == 0) {
        __kAXObserverCookieTypeID = _CFRuntimeRegisterClass(&__AXObserverCookieClass);
    }
    struct __AXObserverCookie *cookie = (struct __AXObserverCookie *)_CFRuntimeCreateInstance(NULL, __kAXObserverCookieTypeID, 8, NULL);
    if (cookie != NULL) {
        cookie->port = port;
        cookie->refcon = refcon;
    }
    return cookie;
}
