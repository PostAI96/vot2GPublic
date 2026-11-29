#include "AXRuntimeInternal.h"

/* Server registration & state globals */
static CFMutableDictionaryRef gPortCache = NULL;
static AXSystemWideServerDeathCallback gSystemWideServerCallback = NULL;
static void *gSystemWideServerCallbackInfo = NULL;
static CFStringRef sSharedPrefsDomain = NULL;
static AXUIElementServerCallbacks gCallbacks;
static void *gUserData = NULL;
static Boolean gIsAPIOn = false;
static CFBundleRef sFrameworkBundle = NULL;
static Boolean gRegistered = false;
static CFRunLoopSourceRef gRunLoopSource = NULL;
static Boolean gBroadcasterRegistered = false;
static mach_port_t sDeadNamePort = 0;
static CFRunLoopSourceRef sDeadNameSource = NULL;
static CFRunLoopSourceRef gSystemWideServerBroadcastRelayerRunLoopSource = NULL;
static int sAccessibilityGid = -1;

/* =========================================================================
 * Locking, Status & Serialization Wrappers
 * ========================================================================= */

void __AXSpinLock(volatile int *lock) {
    struct timespec ts;
    if (__is_threaded != 0) {
        while (_spin_lock_try(lock) == 0) {
            ts.tv_sec = 0;
            ts.tv_nsec = 250000;
            nanosleep(&ts, NULL);
        }
    }
}

static inline void __AXSpinUnlock(volatile int *lock) {
    if (__is_threaded != 0) {
        _spin_unlock(lock);
    }
}

Boolean AXAPIEnabled(void) {
    if (sSharedPrefsDomain == NULL) {
        sSharedPrefsDomain = CPCopySharedResourcesPreferencesDomainForDomain(kAXPreferenceDomain);
    }
    return CFPreferencesGetAppBooleanValue(kAXPreferenceEnabledStatus, sSharedPrefsDomain, NULL);
}

Boolean AXIsProcessTrusted(void) {
    struct group *gr = getgrnam("accessibility");
    if (gr != NULL) {
        return (gr->gr_gid == getegid());
    }
    return false;
}

AXError AXSerializeWrapper(CFTypeRef value, Boolean includeAttributes, void *inlineBuf, uint32_t *outInlineSize, vm_address_t *outOOLAddr, uint32_t *outOOLSize) {
    (void)includeAttributes;
    if (gSerializeBufferKey == 0) {
        AXUIElementRef dummy = _AXUIElementCreateInternal(0, 0);
        if (dummy != NULL) {
            CFRelease(dummy);
        }
    }
    void *tlsBuf = pthread_getspecific(gSerializeBufferKey);
    if (tlsBuf == NULL) {
        tlsBuf = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
        if (tlsBuf == MAP_FAILED) {
            tlsBuf = NULL;
        }
        pthread_setspecific(gSerializeBufferKey, tlsBuf);
    }
    uint32_t cap = 0x1000;
    uint32_t sz = 0;
    void *buf = tlsBuf;
    AXError err = AXSerializeCFType(value, NULL, 1, &buf, &sz, &cap);
    if (err == kAXErrorSuccess) {
        if (sz <= 0x1000) {
            memcpy(inlineBuf, buf, sz);
            *outInlineSize = sz;
            return kAXErrorSuccess;
        }
        *outOOLAddr = (vm_address_t)(uintptr_t)buf;
        *outOOLSize = cap;
        pthread_setspecific(gSerializeBufferKey, NULL);
        return kAXErrorSuccess;
    }
    if (cap != 0x1000 && buf != NULL) {
        munmap(buf, cap);
        pthread_setspecific(gSerializeBufferKey, NULL);
    }
    return err;
}

AXError AXUnserializeWrapper(const void *inlineBuf, uint32_t inlineSize, vm_address_t oolAddr, uint32_t oolSize, CFTypeRef *outValue) {
    if (inlineSize == 0) {
        if (oolSize == 0) {
            return kAXErrorNoValue;
        }
        return AXUnserializeCFType(NULL, NULL, (const void *)(uintptr_t)oolAddr, oolSize, outValue);
    }
    return AXUnserializeCFType(NULL, NULL, inlineBuf, inlineSize, outValue);
}

/* =========================================================================
 * Port Cache
 * ========================================================================= */

static void _portInvalidationCallback(CFMachPortRef cfPort, void *info) {
    (void)cfPort;
    int pidKey = (int)(uintptr_t)info;
    __AXSpinLock(&gAXPortLock);
    if (gPortCache != NULL) {
        CFMachPortRef cached = (CFMachPortRef)CFDictionaryGetValue(gPortCache, (const void *)(uintptr_t)pidKey);
        if (cached != NULL) {
            mach_port_t p = CFMachPortGetPort(cached);
            if (p != 0) {
                mach_port_destroy(mach_task_self_, p);
            }
            CFDictionaryRemoveValue(gPortCache, (const void *)(uintptr_t)pidKey);
        }
    }
    __AXSpinUnlock(&gAXPortLock);
    if (pidKey == 0 && gSystemWideServerCallback != NULL) {
        gSystemWideServerCallback(gSystemWideServerCallbackInfo);
    }
}

mach_port_t _AXGetPortFromCache(pid_t pid, const char *serviceName) {
    mach_port_t resultPort = 0;
    __AXSpinLock(&gAXPortLock);
    if (gPortCache == NULL) {
        gPortCache = CFDictionaryCreateMutable(NULL, 0, NULL, &kCFTypeDictionaryValueCallBacks);
    } else {
        CFMachPortRef existing = (CFMachPortRef)CFDictionaryGetValue(gPortCache, (const void *)(uintptr_t)pid);
        if (existing != NULL) {
            resultPort = CFMachPortGetPort(existing);
            __AXSpinUnlock(&gAXPortLock);
            return resultPort;
        }
    }

    char nameBuf[60];
    memset(nameBuf, 0, sizeof(nameBuf));
    if (serviceName == NULL) {
        sprintf(nameBuf, "com.apple.iphone.axserver-%d", (int)pid);
    } else {
        strcpy(nameBuf, serviceName);
    }

    bootstrap_look_up(bootstrap_port, nameBuf, &resultPort);
    if (resultPort != 0) {
        CFMachPortContext ctx = { 0, (void *)(uintptr_t)pid, NULL, NULL, NULL };
        CFMachPortRef cfPort = CFMachPortCreateWithPort(NULL, resultPort, NULL, &ctx, NULL);
        if (cfPort != NULL) {
            if (gPortCache != NULL) {
                CFDictionarySetValue(gPortCache, (const void *)(uintptr_t)pid, cfPort);
            }
            CFMachPortSetInvalidationCallBack(cfPort, _portInvalidationCallback);
            CFRelease(cfPort);
        }
    }
    __AXSpinUnlock(&gAXPortLock);
    return resultPort;
}

static inline mach_port_t _lookupTargetPort(pid_t pid, Boolean isSystemWide) {
    return _AXGetPortFromCache(pid, isSystemWide ? "com.apple.iphone.axserver-systemwide" : NULL);
}

/* =========================================================================
 * AXUIElement Client API
 * ========================================================================= */

AXUIElementRef AXUIElementCreateSystemWide(void) {
    return _AXUIElementCreateInternal(0, kAXApplicationUID);
}

AXUIElementRef _AXUIElementCreateWithID(uint64_t uid) {
    return _AXUIElementCreateInternal(getpid(), uid);
}

AXError AXUIElementGetPid(AXUIElementRef element, pid_t *pid) {
    if (element == NULL || pid == NULL) {
        return kAXErrorIllegalArgument;
    }
    *pid = -1;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    pid_t p = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    if (p < 0) {
        return kAXErrorInvalidUIElement;
    }
    *pid = p;
    return kAXErrorSuccess;
}

AXError AXUIElementSetMessagingTimeout(AXUIElementRef element, float timeoutInSeconds) {
    if (element == NULL || timeoutInSeconds < 0.0f) {
        return kAXErrorIllegalArgument;
    }
    int ms = (int)(timeoutInSeconds * 1000.0f);
    Boolean isSys = false;
    uint64_t uid = 0;
    int oldTimeout = 0;
    pid_t p = _AXUIElementValidate(element, &isSys, &uid, &oldTimeout);
    if (isSys) {
        _AXUIElementSetGlobalTimeout(ms);
        return kAXErrorSuccess;
    }
    if (p < 1) {
        return kAXErrorInvalidUIElement;
    }
    ((struct __AXUIElement *)element)->timeoutMs = ms;
    return kAXErrorSuccess;
}

void AXUIElementRegisterSystemWideServerDeathCallback(AXSystemWideServerDeathCallback callback, void *userInfo) {
    gSystemWideServerCallback = callback;
    gSystemWideServerCallbackInfo = userInfo;
}

AXError AXUIElementCopyAttributeValue(AXUIElementRef element, uint32_t attribute, CFTypeRef *value) {
    if (element == NULL || value == NULL || attribute == 0) {
        return kAXErrorIllegalArgument;
    }
    *value = NULL;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    uint32_t migErr;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGCopyAttributeValue(0, pid, uid, attribute, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGCopyAttributeValue(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, attribute, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    if (axErr == kAXErrorSuccess) {
        axErr = AXUnserializeWrapper(inlineBuf, inlineLen, oolAddr, oolSize, value);
    }
    if (oolSize != 0 && oolAddr != 0) {
        munmap((void *)(uintptr_t)oolAddr, oolSize);
    }
    return axErr;
}

AXError AXUIElementCopyAttributeNames(AXUIElementRef element, CFArrayRef *names) {
    if (element == NULL || names == NULL) {
        return kAXErrorIllegalArgument;
    }
    *names = NULL;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    uint32_t migErr;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGCopyAttributeNames(0, pid, uid, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGCopyAttributeNames(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    if (axErr == kAXErrorSuccess) {
        axErr = AXUnserializeWrapper(inlineBuf, inlineLen, oolAddr, oolSize, (CFTypeRef *)names);
    }
    if (oolSize != 0 && oolAddr != 0) {
        munmap((void *)(uintptr_t)oolAddr, oolSize);
    }
    return axErr;
}

AXError AXUIElementCopyAttributeValues(AXUIElementRef element, uint32_t attribute, CFIndex index, CFIndex maxValues, CFArrayRef *values) {
    if (element == NULL || attribute == 0 || index < 0 || maxValues < 0 || values == NULL) {
        return kAXErrorIllegalArgument;
    }
    if (maxValues == 0) {
        *values = CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks);
        return kAXErrorSuccess;
    }
    *values = NULL;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    uint32_t migErr;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGCopyAttributeValues(0, pid, uid, attribute, index, maxValues, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGCopyAttributeValues(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, attribute, (uint32_t)index, (uint32_t)maxValues, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    if (axErr == kAXErrorSuccess) {
        axErr = AXUnserializeWrapper(inlineBuf, inlineLen, oolAddr, oolSize, (CFTypeRef *)values);
    }
    if (oolSize != 0 && oolAddr != 0) {
        munmap((void *)(uintptr_t)oolAddr, oolSize);
    }
    return axErr;
}

AXError AXUIElementGetAttributeValueCount(AXUIElementRef element, uint32_t attribute, CFIndex *count) {
    if (element == NULL || attribute == 0 || count == NULL) {
        return kAXErrorIllegalArgument;
    }
    *count = 0;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    AXError axErr = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    uint32_t migErr;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGGetAttributeValueCount(0, pid, uid, attribute, count, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGGetAttributeValueCount(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, attribute, count, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    return axErr;
}

AXError AXUIElementIsAttributeSettable(AXUIElementRef element, uint32_t attribute, Boolean *settable) {
    if (element == NULL || attribute == 0 || settable == NULL) {
        return kAXErrorIllegalArgument;
    }
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint32_t settableInt = 0;
    AXError axErr = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    uint32_t migErr;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGIsAttributeSettable(0, pid, uid, attribute, &settableInt, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGIsAttributeSettable(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, attribute, &settableInt, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    if (axErr == kAXErrorSuccess) {
        *settable = (settableInt != 0);
    }
    return axErr;
}

AXError AXUIElementSetAttributeValue(AXUIElementRef element, uint32_t attribute, CFTypeRef value) {
    if (element == NULL || attribute == 0 || value == NULL) {
        return kAXErrorIllegalArgument;
    }
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    AXError axErr = AXSerializeWrapper(value, false, inlineBuf, &inlineLen, &oolAddr, &oolSize);
    if (axErr != kAXErrorSuccess) {
        return axErr;
    }

    uint32_t migErr = 0;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGSetAttributeValue(0, pid, uid, attribute, inlineBuf, inlineLen, oolAddr, oolSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
        /* Local _AXXMIGSetAttributeValue munmaps oolAddr when oolSize != 0 */
        oolSize = 0;
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) {
            axErr = kAXErrorCannotComplete;
        } else {
            migErr = _AXMIGSetAttributeValue(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, attribute, inlineBuf, inlineLen, oolAddr, oolSize, &axErr);
        }
    }
    if (oolSize != 0 && oolAddr != 0) {
        munmap((void *)(uintptr_t)oolAddr, oolSize);
    }
    if (migErr != 0) {
        axErr = kAXErrorCannotComplete;
    }
    return axErr;
}

AXError AXUIElementCopyMultipleAttributeValues(AXUIElementRef element, CFArrayRef attributes, uint32_t options, CFArrayRef *values) {
    if (element == NULL || attributes == NULL || values == NULL) {
        return kAXErrorIllegalArgument;
    }
    if (CFGetTypeID(attributes) != CFArrayGetTypeID() || CFArrayGetCount(attributes) == 0) {
        return kAXErrorIllegalArgument;
    }
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inInline[4096], outInline[4096];
    uint32_t inInlineLen = 0, outInlineLen = 0;
    vm_address_t inOOLAddr = 0, outOOLAddr = 0;
    uint32_t inOOLSize = 0, outOOLSize = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    AXError axErr = AXSerializeWrapper(attributes, true, inInline, &inInlineLen, &inOOLAddr, &inOOLSize);
    if (axErr != kAXErrorSuccess) {
        return axErr;
    }

    uint32_t migErr = 0;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGCopyMultipleAttributeValues(
            0, pid, uid, inInline, inInlineLen, inOOLAddr, inOOLSize, options,
            outInline, &outInlineLen, &outOOLAddr, &outOOLSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
        inOOLSize = 0;
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) {
            if (inOOLSize != 0 && inOOLAddr != 0) munmap((void *)(uintptr_t)inOOLAddr, inOOLSize);
            return kAXErrorCannotComplete;
        }
        migErr = _AXMIGCopyMultipleAttributeValues(
            port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, inInline, inInlineLen, inOOLAddr, inOOLSize, options,
            outInline, &outInlineLen, &outOOLAddr, &outOOLSize, &axErr);
    }
    if (inOOLSize != 0 && inOOLAddr != 0) {
        munmap((void *)(uintptr_t)inOOLAddr, inOOLSize);
    }
    if (migErr != 0) {
        return kAXErrorCannotComplete;
    }
    if (axErr == kAXErrorSuccess) {
        axErr = AXUnserializeWrapper(outInline, outInlineLen, outOOLAddr, outOOLSize, (CFTypeRef *)values);
    }
    if (outOOLSize != 0 && outOOLAddr != 0) {
        munmap((void *)(uintptr_t)outOOLAddr, outOOLSize);
    }
    return axErr;
}

AXError AXUIElementCopyParameterizedAttributeNames(AXUIElementRef element, CFArrayRef *names) {
    if (element == NULL || names == NULL) {
        return kAXErrorIllegalArgument;
    }
    *names = NULL;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    uint32_t migErr;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGCopyParameterizedAttributeNames(0, pid, uid, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGCopyParameterizedAttributeNames(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    if (axErr == kAXErrorSuccess) {
        axErr = AXUnserializeWrapper(inlineBuf, inlineLen, oolAddr, oolSize, (CFTypeRef *)names);
    }
    if (oolSize != 0 && oolAddr != 0) {
        munmap((void *)(uintptr_t)oolAddr, oolSize);
    }
    return axErr;
}

AXError AXUIElementCopyParameterizedAttributeValue(AXUIElementRef element, uint32_t parameterizedAttribute, CFTypeRef parameter, CFTypeRef *result) {
    if (element == NULL || parameter == NULL || result == NULL) {
        return kAXErrorIllegalArgument;
    }
    *result = NULL;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inInline[4096], outInline[4096];
    uint32_t inInlineLen = 0, outInlineLen = 0;
    vm_address_t inOOLAddr = 0, outOOLAddr = 0;
    uint32_t inOOLSize = 0, outOOLSize = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    AXError axErr = AXSerializeWrapper(parameter, true, inInline, &inInlineLen, &inOOLAddr, &inOOLSize);
    if (axErr != kAXErrorSuccess) {
        return axErr;
    }

    uint32_t migErr = 0;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGCopyParameterizedAttributeValue(
            0, pid, uid, parameterizedAttribute, inInline, inInlineLen, inOOLAddr, inOOLSize,
            outInline, &outInlineLen, &outOOLAddr, &outOOLSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
        inOOLSize = 0;
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) {
            if (inOOLSize != 0 && inOOLAddr != 0) munmap((void *)(uintptr_t)inOOLAddr, inOOLSize);
            return kAXErrorCannotComplete;
        }
        migErr = _AXMIGCopyParameterizedAttributeValue(
            port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, parameterizedAttribute,
            inInline, inInlineLen, inOOLAddr, inOOLSize,
            outInline, &outInlineLen, &outOOLAddr, &outOOLSize, &axErr);
    }
    if (inOOLSize != 0 && inOOLAddr != 0) {
        munmap((void *)(uintptr_t)inOOLAddr, inOOLSize);
    }
    if (migErr != 0) {
        return kAXErrorCannotComplete;
    }
    if (axErr == kAXErrorSuccess) {
        axErr = AXUnserializeWrapper(outInline, outInlineLen, outOOLAddr, outOOLSize, result);
    }
    if (outOOLSize != 0 && outOOLAddr != 0) {
        munmap((void *)(uintptr_t)outOOLAddr, outOOLSize);
    }
    return axErr;
}

AXError AXUIElementCopyActionNames(AXUIElementRef element, CFArrayRef *names) {
    if (element == NULL || names == NULL) {
        return kAXErrorIllegalArgument;
    }
    *names = NULL;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    uint32_t migErr;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGCopyActionNames(0, pid, uid, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGCopyActionNames(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    if (axErr == kAXErrorSuccess) {
        axErr = AXUnserializeWrapper(inlineBuf, inlineLen, oolAddr, oolSize, (CFTypeRef *)names);
    }
    if (oolSize != 0 && oolAddr != 0) {
        munmap((void *)(uintptr_t)oolAddr, oolSize);
    }
    return axErr;
}

AXError AXUIElementCopyActionDescription(AXUIElementRef element, uint32_t action, CFStringRef *description) {
    if (element == NULL || description == NULL || action == 0) {
        return kAXErrorIllegalArgument;
    }
    *description = NULL;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    uint32_t migErr;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGCopyActionDescription(0, pid, uid, action, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGCopyActionDescription(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, action, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    if (axErr == kAXErrorSuccess) {
        axErr = AXUnserializeWrapper(inlineBuf, inlineLen, oolAddr, oolSize, (CFTypeRef *)description);
    }
    if (oolSize != 0 && oolAddr != 0) {
        munmap((void *)(uintptr_t)oolAddr, oolSize);
    }
    return axErr;
}

AXError AXUIElementPerformAction(AXUIElementRef element, uint32_t action) {
    if (element == NULL || action == 0) {
        return kAXErrorIllegalArgument;
    }
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    AXError axErr = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    uint32_t migErr;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGPerformAction(0, pid, uid, action, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGPerformAction(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, action, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    return axErr;
}

AXError AXUIElementPerformActionWithValue(AXUIElementRef element, uint32_t action, CFTypeRef value) {
    if (element == NULL || action == 0) {
        return kAXErrorIllegalArgument;
    }
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;

    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    AXError axErr = AXSerializeWrapper(value, true, inlineBuf, &inlineLen, &oolAddr, &oolSize);
    if (axErr != kAXErrorSuccess) {
        return axErr;
    }

    uint32_t migErr = 0;
    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGPerformActionWithValue(0, pid, uid, action, inlineBuf, inlineLen, oolAddr, oolSize, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) {
            if (oolSize != 0 && oolAddr != 0) munmap((void *)(uintptr_t)oolAddr, oolSize);
            return kAXErrorCannotComplete;
        }
        migErr = _AXMIGPerformActionWithValue(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, action, inlineBuf, inlineLen, oolAddr, oolSize, &axErr);
        if (oolSize != 0 && oolAddr != 0) munmap((void *)(uintptr_t)oolAddr, oolSize);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    return axErr;
}

static AXUIElementRef _copyApplicationAtPosition(AXUIElementRef systemWideElement, float x, float y) {
    CGPoint pt = CGPointMake(x, y);
    AXValueRef val = AXValueCreate(kAXValueCGPointType, &pt);
    CFTypeRef pidNum = NULL;
    AXError err = AXUIElementCopyParameterizedAttributeValue(systemWideElement, 1500, val, &pidNum);
    if (val != NULL) CFRelease(val);
    AXUIElementRef app = NULL;
    if (err == kAXErrorSuccess && pidNum != NULL) {
        int appPid = 0;
        if (CFNumberGetValue((CFNumberRef)pidNum, kCFNumberIntType, &appPid)) {
            app = _AXUIElementCreateInternal((pid_t)appPid, kAXApplicationUID);
        }
    }
    if (pidNum != NULL) CFRelease(pidNum);
    return app;
}

AXError AXUIElementCopyElementAtPosition(AXUIElementRef application, float x, float y, AXUIElementRef *element) {
    if (application == NULL || element == NULL) {
        return kAXErrorIllegalArgument;
    }
    *element = NULL;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    pid_t pid = _AXUIElementValidate(application, &isSys, &uid, &timeoutMs);
    if (isSys) {
        AXUIElementRef app = _copyApplicationAtPosition(application, x, y);
        if (app == NULL) return kAXErrorFailure;
        pid = _AXUIElementValidate(app, &isSys, &uid, &timeoutMs);
        CFRelease(app);
    }

    uint32_t xBits, yBits;
    memcpy(&xBits, &x, 4);
    memcpy(&yBits, &y, 4);

    pid_t outPid = 0;
    uint64_t outUid = 0;
    uint8_t unusedBuf[1024];
    uint32_t unusedLen = 0;
    AXError axErr = 0;
    uint32_t migErr;

    if (pid == getpid()) {
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGCopyElementAtPosition(0, pid, uid, xBits, yBits, &outPid, &outUid, unusedBuf, &unusedLen, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGCopyElementAtPosition(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, xBits, yBits, (uint32_t *)&outPid, &outUid, unusedBuf, &unusedLen, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    if (axErr == kAXErrorSuccess) {
        *element = _AXUIElementCreateInternal(outPid, outUid);
        if (*element == NULL) return kAXErrorFailure;
    }
    return axErr;
}

AXError AXUIElementCopyApplicationAtPosition(AXUIElementRef systemWideElement, float x, float y, AXUIElementRef *application) {
    if (systemWideElement == NULL || application == NULL) {
        return kAXErrorIllegalArgument;
    }
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    _AXUIElementValidate(systemWideElement, &isSys, &uid, &timeoutMs);
    if (!isSys) {
        return kAXErrorFailure;
    }
    *application = _copyApplicationAtPosition(systemWideElement, x, y);
    return kAXErrorSuccess;
}

/* =========================================================================
 * AXObserver Client API
 * ========================================================================= */

void _AXObserverRelease(AXObserverRef observer) {
    struct __AXObserver *obs = (struct __AXObserver *)observer;
    if (obs != NULL && obs->source != NULL) {
        CFRunLoopSourceInvalidate(obs->source);
        CFRelease(obs->source);
    }
}

AXError AXObserverCreate(pid_t application, AXObserverCallback callback, AXObserverRef *outObserver) {
    if (application < 0 || callback == NULL || outObserver == NULL) {
        return kAXErrorIllegalArgument;
    }
    integer_t qlimit = MACH_PORT_QLIMIT_LARGE;
    struct __AXObserver *obs = (struct __AXObserver *)_AXObserverCreateInternal(application, callback);
    if (obs == NULL) {
        return kAXErrorFailure;
    }
    CFRunLoopSourceRef src = MSHCreateMIGServerSource(NULL, 0, &_XXMIGAccessibilityServerDefs_subsystem, 2, 0, obs);
    if (src == NULL) {
        CFRelease(obs);
        return kAXErrorFailure;
    }
    obs->source = src;
    obs->port = MSHGetMachPortFromSource(src);
    mach_port_set_attributes(mach_task_self_, obs->port, MACH_PORT_LIMITS_INFO, &qlimit, 4);
    *outObserver = obs;
    return kAXErrorSuccess;
}

CFRunLoopSourceRef AXObserverGetRunLoopSource(AXObserverRef observer) {
    if (observer == NULL) {
        return NULL;
    }
    return ((const struct __AXObserver *)observer)->source;
}

AXError AXObserverAddNotification(AXObserverRef observer, AXUIElementRef element, uint32_t notification, void *refcon) {
    if (observer == NULL || element == NULL || notification == 0) {
        return kAXErrorIllegalArgument;
    }
    if (CFGetTypeID(observer) != AXObserverGetTypeID()) {
        return kAXErrorInvalidUIElementObserver;
    }
    struct __AXObserver *obs = (struct __AXObserver *)observer;
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    if (pid != obs->pid) {
        return kAXErrorIllegalArgument;
    }

    int registerDeadName = obs->registered ? 0 : 1;
    AXError axErr = 0;
    uint32_t migErr;
    if (pid == getpid()) {
        mach_port_mod_refs(mach_task_self_, obs->port, MACH_PORT_RIGHT_SEND, 1);
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGAddNotification(0, pid, uid, notification, obs->port, registerDeadName, (uint32_t)(uintptr_t)refcon, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(obs->pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGAddNotification(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, notification, obs->port, (uint32_t)registerDeadName, (uint32_t)(uintptr_t)refcon, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    if (axErr == kAXErrorSuccess) {
        obs->registered = true;
    }
    return axErr;
}

AXError AXObserverRemoveNotification(AXObserverRef observer, AXUIElementRef element, uint32_t notification) {
    if (observer == NULL || element == NULL || notification == 0) {
        return kAXErrorIllegalArgument;
    }
    if (CFGetTypeID(observer) != AXObserverGetTypeID()) {
        return kAXErrorInvalidUIElementObserver;
    }
    struct __AXObserver *obs = (struct __AXObserver *)observer;
    if (!obs->registered) {
        return kAXErrorActionUnsupported;
    }
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    if (pid != obs->pid) {
        return kAXErrorIllegalArgument;
    }

    AXError axErr = 0;
    uint32_t migErr;
    if (pid == getpid()) {
        mach_port_mod_refs(mach_task_self_, obs->port, MACH_PORT_RIGHT_SEND, 1);
        __AXSpinLock(&gAXPortLock);
        migErr = (uint32_t)_AXXMIGRemoveNotification(0, pid, uid, notification, obs->port, &axErr, geteuid(), getegid());
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mach_port_t port = _lookupTargetPort(obs->pid, isSys);
        if (port == 0) return kAXErrorCannotComplete;
        migErr = _AXMIGRemoveNotification(port, (mach_msg_timeout_t)timeoutMs, (uint32_t)pid, uid, notification, obs->port, &axErr);
    }
    if (migErr != 0) return kAXErrorCannotComplete;
    return axErr;
}

/* =========================================================================
 * Server-Side Handlers (_AXXMIG* / _XXMIG* / Registration / Notifications)
 * ========================================================================= */

static Boolean _isAXEnabled(uid_t uid, gid_t gid) {
    (void)uid;
    if (sAccessibilityGid < 0) {
        struct group *gr = getgrnam("accessibility");
        if (gr != NULL) {
            sAccessibilityGid = (int)gr->gr_gid;
        }
    }
    if (gIsAPIOn) {
        return true;
    }
    return (sAccessibilityGid >= 0 && (gid_t)sAccessibilityGid == gid);
}

static void _axObserverDeadNameHandler(void *rawMsg, CFIndex size, void *info) {
    (void)size;
    (void)info;
    const mach_msg_header_t *hdr = (const mach_msg_header_t *)rawMsg;
    if (hdr != NULL && hdr->msgh_id == MACH_NOTIFY_DEAD_NAME) {
        mach_port_name_t name = ((const uint32_t *)rawMsg)[8];
        if (gCallbacks.observerDeadName != NULL) {
            AXObserverCookieRef cookie = _AXObserverCookieCreate(name, NULL);
            if (cookie != NULL) {
                gCallbacks.observerDeadName(cookie, gUserData);
                CFRelease(cookie);
            }
        }
        mach_port_mod_refs(mach_task_self_, name, MACH_PORT_RIGHT_DEAD_NAME, -2);
    }
}

kern_return_t _AXXMIGCopyAttributeNames(mach_port_t serverPort, pid_t pid, uint64_t uid, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    *outLen = 0;
    *outOOLAddr = 0;
    *outOOLSize = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.copyAttributeNames == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFArrayRef names = NULL;
        err = gCallbacks.copyAttributeNames(uid, &names, gUserData);
        if (names != NULL) {
            err = AXSerializeWrapper(names, true, outData, outLen, outOOLAddr, outOOLSize);
            CFRelease(names);
        }
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGCopyAttributeValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    *outLen = 0;
    *outOOLAddr = 0;
    *outOOLSize = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.copyAttributeValue == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFTypeRef val = NULL;
        err = gCallbacks.copyAttributeValue(uid, attr, &val, gUserData);
        if (err == kAXErrorSuccess) {
            if (val == NULL) {
                err = kAXErrorNoValue;
            } else {
                err = AXSerializeWrapper(val, false, outData, outLen, outOOLAddr, outOOLSize);
                CFRelease(val);
            }
        } else if (val != NULL) {
            CFRelease(val);
        }
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGGetAttributeValueCount(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, CFIndex *outCount, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    *outCount = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.getAttributeValueCount == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        err = gCallbacks.getAttributeValueCount(uid, attr, outCount, gUserData);
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGCopyAttributeValues(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, CFIndex start, CFIndex maxCount, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    *outLen = 0;
    *outOOLAddr = 0;
    *outOOLSize = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.copyAttributeValues == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFArrayRef vals = NULL;
        err = gCallbacks.copyAttributeValues(uid, attr, start, maxCount, &vals, gUserData);
        if (err == kAXErrorSuccess) {
            if (vals == NULL) {
                err = kAXErrorNoValue;
            } else {
                err = AXSerializeWrapper(vals, false, outData, outLen, outOOLAddr, outOOLSize);
                CFRelease(vals);
            }
        } else if (vals != NULL) {
            CFRelease(vals);
        }
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGIsAttributeSettable(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, uint32_t *outSettable, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.isAttributeSettable == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFBooleanRef b = NULL;
        err = gCallbacks.isAttributeSettable(uid, attr, &b, gUserData);
        if (err == kAXErrorSuccess && b != NULL) {
            *outSettable = CFBooleanGetValue(b) ? 1 : 0;
            CFRelease(b);
        } else if (b != NULL) {
            CFRelease(b);
        }
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGSetAttributeValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.setAttributeValue == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFTypeRef val = NULL;
        err = AXUnserializeWrapper(inData, inLen, inOOLAddr, inOOLSize, &val);
        if (err == kAXErrorSuccess) {
            err = gCallbacks.setAttributeValue(uid, attr, val, gUserData);
            if (val != NULL) CFRelease(val);
        }
    }
    *outErr = err;
    if (inOOLSize != 0 && inOOLAddr != 0) {
        munmap((void *)(uintptr_t)inOOLAddr, inOOLSize);
    }
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGCopyActionNames(mach_port_t serverPort, pid_t pid, uint64_t uid, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    *outLen = 0;
    *outOOLAddr = 0;
    *outOOLSize = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.copyActionNames == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFArrayRef names = NULL;
        err = gCallbacks.copyActionNames(uid, &names, gUserData);
        if (err == kAXErrorSuccess) {
            if (names != NULL) {
                err = AXSerializeWrapper(names, true, outData, outLen, outOOLAddr, outOOLSize);
                CFRelease(names);
            }
        } else if (names != NULL) {
            CFRelease(names);
        }
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGCopyActionDescription(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t action, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    *outLen = 0;
    *outOOLAddr = 0;
    *outOOLSize = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.copyActionDescription == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFStringRef desc = NULL;
        err = gCallbacks.copyActionDescription(uid, action, &desc, gUserData);
        if (desc != NULL) {
            err = AXSerializeWrapper(desc, true, outData, outLen, outOOLAddr, outOOLSize);
            CFRelease(desc);
        }
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGPerformAction(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t action, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.performAction == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        err = gCallbacks.performAction(uid, action, gUserData);
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGPerformActionWithValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t action, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.performActionWithValue == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFTypeRef val = NULL;
        err = AXUnserializeWrapper(inData, inLen, inOOLAddr, inOOLSize, &val);
        if (err == kAXErrorSuccess) {
            err = gCallbacks.performActionWithValue(uid, action, val, gUserData);
            if (val != NULL) CFRelease(val);
        }
    }
    *outErr = err;
    if (inOOLSize != 0 && inOOLAddr != 0) {
        munmap((void *)(uintptr_t)inOOLAddr, inOOLSize);
    }
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGCopyElementAtPosition(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t xBits, uint32_t yBits, pid_t *outPid, uint64_t *outUid, void *outUnusedBuf, uint32_t *outUnusedLen, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    (void)outUnusedBuf;
    *outUnusedLen = 0;
    *outPid = 0;
    *outUid = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.copyElementAtPosition == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        float x, y;
        memcpy(&x, &xBits, 4);
        memcpy(&y, &yBits, 4);
        AXUIElementRef elem = NULL;
        err = gCallbacks.copyElementAtPosition(uid, x, y, &elem, gUserData);
        if (err == kAXErrorSuccess) {
            if (elem == NULL) {
                err = kAXErrorNoValue;
            } else {
                Boolean isSys = false;
                int timeout = 0;
                *outPid = _AXUIElementValidate(elem, &isSys, outUid, &timeout);
                CFRelease(elem);
            }
        }
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGAddNotification(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t notification, mach_port_name_t obsPort, int registerDeadName, uint32_t refcon, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.addNotification == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        if (registerDeadName != 0) {
            mach_port_t prev = 0;
            kern_return_t kr = mach_port_request_notification(mach_task_self_, obsPort, MACH_NOTIFY_DEAD_NAME, 0,
                                                              sDeadNamePort, MACH_MSG_TYPE_MAKE_SEND_ONCE, &prev);
            if (prev != 0) {
                mach_port_deallocate(mach_task_self_, prev);
            }
            if (kr != KERN_SUCCESS) {
                *outErr = kAXErrorFailure;
                mach_port_mod_refs(mach_task_self_, obsPort, MACH_PORT_RIGHT_SEND, -1);
                return KERN_SUCCESS;
            }
        }
        AXObserverCookieRef cookie = _AXObserverCookieCreate(obsPort, (void *)(uintptr_t)refcon);
        err = gCallbacks.addNotification(uid, cookie, notification, gUserData);
        if (cookie != NULL) CFRelease(cookie);
        *outErr = err;
        if (registerDeadName != 0 && err == kAXErrorSuccess) {
            return KERN_SUCCESS;
        }
        mach_port_mod_refs(mach_task_self_, obsPort, MACH_PORT_RIGHT_SEND, -1);
        return KERN_SUCCESS;
    }
    *outErr = err;
    mach_port_mod_refs(mach_task_self_, obsPort, MACH_PORT_RIGHT_SEND, -1);
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGRemoveNotification(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t notification, mach_port_name_t obsPort, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.removeNotification == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        AXObserverCookieRef cookie = _AXObserverCookieCreate(obsPort, NULL);
        err = gCallbacks.removeNotification(uid, cookie, notification, gUserData);
        if (cookie != NULL) CFRelease(cookie);
    }
    *outErr = err;
    mach_port_mod_refs(mach_task_self_, obsPort, MACH_PORT_RIGHT_SEND, -1);
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGCopyParameterizedAttributeNames(mach_port_t serverPort, pid_t pid, uint64_t uid, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    *outLen = 0;
    *outOOLAddr = 0;
    *outOOLSize = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.copyParameterizedAttributeNames == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFArrayRef names = NULL;
        err = gCallbacks.copyParameterizedAttributeNames(uid, &names, gUserData);
        if (names != NULL) {
            err = AXSerializeWrapper(names, true, outData, outLen, outOOLAddr, outOOLSize);
            CFRelease(names);
        }
    }
    *outErr = err;
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGCopyParameterizedAttributeValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    *outLen = 0;
    *outOOLAddr = 0;
    *outOOLSize = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.copyParameterizedAttributeValue == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFTypeRef paramVal = NULL;
        err = AXUnserializeWrapper(inData, inLen, inOOLAddr, inOOLSize, &paramVal);
        if (err == kAXErrorSuccess) {
            CFTypeRef res = NULL;
            err = gCallbacks.copyParameterizedAttributeValue(uid, attr, paramVal, &res, gUserData);
            if (err == kAXErrorSuccess) {
                if (res == NULL) {
                    err = kAXErrorNoValue;
                } else {
                    err = AXSerializeWrapper(res, false, outData, outLen, outOOLAddr, outOOLSize);
                    CFRelease(res);
                }
            } else if (res != NULL) {
                CFRelease(res);
            }
            if (paramVal != NULL) CFRelease(paramVal);
        }
    }
    *outErr = err;
    if (inOOLSize != 0 && inOOLAddr != 0) {
        munmap((void *)(uintptr_t)inOOLAddr, inOOLSize);
    }
    return KERN_SUCCESS;
}

kern_return_t _AXXMIGCopyMultipleAttributeValues(mach_port_t serverPort, pid_t pid, uint64_t uid, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, uint32_t options, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid) {
    (void)serverPort;
    (void)pid;
    *outLen = 0;
    *outOOLAddr = 0;
    *outOOLSize = 0;
    AXError err;
    if (!_isAXEnabled(clientUid, clientGid)) {
        err = kAXErrorAPIDisabled;
    } else if (gCallbacks.copyMultipleAttributeValues == NULL) {
        err = kAXErrorNotImplemented;
    } else {
        CFTypeRef attrs = NULL;
        err = AXUnserializeWrapper(inData, inLen, inOOLAddr, inOOLSize, &attrs);
        if (err == kAXErrorSuccess) {
            CFArrayRef vals = NULL;
            err = gCallbacks.copyMultipleAttributeValues(uid, (CFArrayRef)attrs, options, &vals, gUserData);
            if (attrs != NULL) CFRelease(attrs);
            if (err == kAXErrorSuccess) {
                if (vals == NULL) {
                    err = kAXErrorFailure;
                } else {
                    err = AXSerializeWrapper(vals, false, outData, outLen, outOOLAddr, outOOLSize);
                    CFRelease(vals);
                }
            } else if (vals != NULL) {
                CFRelease(vals);
            }
        }
    }
    *outErr = err;
    if (inOOLSize != 0 && inOOLAddr != 0) {
        munmap((void *)(uintptr_t)inOOLAddr, inOOLSize);
    }
    return KERN_SUCCESS;
}

kern_return_t _XXMIGPostNotification(AXObserverRef observer, pid_t pid, uint64_t uid, uint32_t notification, const void *inlineData, uint32_t inlineLen, vm_address_t oolData, uint32_t oolLen, uint32_t refcon) {
    AXUIElementRef elem = _AXUIElementCreateInternal(pid, uid);
    CFTypeRef payload = NULL;
    AXError err = AXUnserializeWrapper(inlineData, inlineLen, oolData, oolLen, &payload);
    kern_return_t kr = 5; /* MIG_REMOTE / EIO on bad payload */
    if (err == kAXErrorSuccess || err == kAXErrorNoValue) {
        kr = KERN_SUCCESS;
        if (elem != NULL) {
            observer->callback(observer, elem, notification, payload, (void *)(uintptr_t)refcon);
            CFRelease(elem);
        }
    } else if (elem != NULL) {
        CFRelease(elem);
    }
    if (payload != NULL) {
        CFRelease(payload);
    }
    if (oolLen != 0 && oolData != 0) {
        munmap((void *)(uintptr_t)oolData, oolLen);
    }
    return kr;
}

kern_return_t _XXMIGBroadcastNotification(mach_port_t port, uint32_t notification, const void *inlineData, uint32_t inlineLen, vm_address_t oolData, uint32_t oolLen) {
    (void)port;
    CFTypeRef payload = NULL;
    AXError err = AXUnserializeWrapper(inlineData, inlineLen, oolData, oolLen, &payload);
    kern_return_t kr = 5;
    if (err == kAXErrorSuccess || err == kAXErrorNoValue) {
        kr = KERN_SUCCESS;
        if (gSystemWideServerBroadcastRelayerCallback != NULL) {
            gSystemWideServerBroadcastRelayerCallback(notification, payload, gSystemWideServerBroadcastRelayerCallbackInfo);
        }
    }
    if (payload != NULL) {
        CFRelease(payload);
    }
    if (oolLen != 0 && oolData != 0) {
        munmap((void *)(uintptr_t)oolData, oolLen);
    }
    return kr;
}

/* =========================================================================
 * Server Post / Broadcast / RunLoop Registration
 * ========================================================================= */

AXError _AXUIElementPostNotification(AXObserverCookieRef cookie, uint32_t notification, AXUIElementRef element, CFTypeRef data) {
    static mach_port_t sSysWidePort = 0;
    static mach_port_t sBootstrapPort = 0;
    if (sSysWidePort == 0) {
        task_get_special_port(mach_task_self_, TASK_BOOTSTRAP_PORT, &sBootstrapPort);
        bootstrap_look_up(sBootstrapPort, "com.apple.iphone.axserver-systemwide", &sSysWidePort);
    }
    if (cookie == NULL || element == NULL) {
        return kAXErrorIllegalArgument;
    }
    Boolean isSys = false;
    uint64_t uid = 0;
    int timeoutMs = 0;
    pid_t pid = _AXUIElementValidate(element, &isSys, &uid, &timeoutMs);
    if (pid < 0) {
        return kAXErrorIllegalArgument;
    }

    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolLen = 0;
    AXError err = kAXErrorSuccess;
    if (data != NULL) {
        err = AXSerializeWrapper(data, true, inlineBuf, &inlineLen, &oolAddr, &oolLen);
        if (err != kAXErrorSuccess) {
            return err;
        }
    }
    const struct __AXObserverCookie *c = (const struct __AXObserverCookie *)cookie;
    mach_msg_return_t mr = _XMIGPostNotification(
        c->port, 0, (uint32_t)pid, uid, notification,
        inlineBuf, inlineLen, oolAddr, oolLen, (uint32_t)(uintptr_t)c->refcon
    );
    if (mr != MACH_MSG_SUCCESS) {
        sSysWidePort = 0;
    }
    if (oolLen != 0 && oolAddr != 0) {
        munmap((void *)(uintptr_t)oolAddr, oolLen);
    }
    return (mr == MACH_MSG_SUCCESS) ? kAXErrorSuccess : kAXErrorCannotComplete;
}

AXError _AXUIElementPostNotificationForObservedElement(AXObserverCookieRef cookie, uint32_t notification, AXUIElementRef element, AXUIElementRef observedElement, CFTypeRef data) {
    (void)observedElement;
    return _AXUIElementPostNotification(cookie, notification, element, data);
}

AXError _AXUIElementBroadcastNotification(uint32_t notification, CFTypeRef data) {
    mach_port_t port = _AXGetPortFromCache(sSystemWideServerPID, "com.apple.iphone.axserver-systemwide-broadcast");
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolLen = 0;
    if (data != NULL) {
        AXError err = AXSerializeWrapper(data, true, inlineBuf, &inlineLen, &oolAddr, &oolLen);
        if (err != kAXErrorSuccess) {
            return err;
        }
    }
    kern_return_t mr;
    if (getpid() == sSystemWideServerPID) {
        __AXSpinLock(&gAXPortLock);
        mr = _XXMIGBroadcastNotification(0, notification, inlineBuf, inlineLen, oolAddr, oolLen);
        __AXSpinUnlock(&gAXPortLock);
    } else {
        mr = _XMIGBroadcastNotification(port, 6000, notification, inlineBuf, inlineLen, oolAddr, oolLen);
    }
    if (oolLen != 0 && oolAddr != 0) {
        munmap((void *)(uintptr_t)oolAddr, oolLen);
    }
    return (mr == 0) ? kAXErrorSuccess : kAXErrorCannotComplete;
}

static void _apiNotifyCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center;
    (void)observer;
    (void)name;
    (void)object;
    (void)userInfo;
    gIsAPIOn = AXAPIEnabled();
}

static AXError _registerServerWithRunLoopAndPortName(const AXUIElementServerCallbacks *callbacks, void *userData, CFRunLoopRef rl, CFStringRef portName) {
    char nameBuf[60];
    memset(nameBuf, 0, sizeof(nameBuf));
    if (!CFStringGetCString(portName, nameBuf, sizeof(nameBuf), kCFStringEncodingASCII)) {
        return kAXErrorIllegalArgument;
    }
    if (gRegistered) {
        return kAXErrorCannotComplete;
    }
    if (callbacks == NULL) {
        return kAXErrorIllegalArgument;
    }
    if (rl == NULL) {
        rl = CFRunLoopGetCurrent();
        if (rl == NULL) {
            return kAXErrorFailure;
        }
    }

    mach_port_t bp = 0;
    mach_port_name_t servicePort = 0;
    ipc_space_t task = mach_task_self_;
    if (task_get_special_port(task, TASK_BOOTSTRAP_PORT, &bp) != KERN_SUCCESS) {
        return kAXErrorFailure;
    }
    if (bootstrap_check_in(bp, nameBuf, &servicePort) != KERN_SUCCESS) {
        if (mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &servicePort) != KERN_SUCCESS ||
            mach_port_insert_right(task, servicePort, servicePort, MACH_MSG_TYPE_MAKE_SEND) != KERN_SUCCESS ||
            bootstrap_register2(bootstrap_port, nameBuf, servicePort, 0) != KERN_SUCCESS) {
            mach_port_deallocate(task, bp);
            return kAXErrorFailure;
        }
    }

    gRunLoopSource = MSHCreateMIGServerSource(NULL, 0, &_AXXMIGAccessibilityClientDefs_subsystem, 0, servicePort, NULL);
    if (gRunLoopSource == NULL) {
        mach_port_deallocate(task, bp);
        return kAXErrorFailure;
    }
    mach_port_deallocate(task, bp);
    CFRunLoopAddSource(rl, gRunLoopSource, kCFRunLoopCommonModes);

    sDeadNameSource = MSHCreateMachServerSource(NULL, 0, _axObserverDeadNameHandler, 0, 0, NULL);
    if (sDeadNameSource == NULL) {
        return kAXErrorFailure;
    }
    sDeadNamePort = MSHGetMachPortFromSource(sDeadNameSource);
    CFRunLoopAddSource(rl, sDeadNameSource, kCFRunLoopCommonModes);

    CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
    CFNotificationCenterAddObserver(darwin, (const void *)1, _apiNotifyCallback,
                                    CFSTR("com.apple.accessibility.api"), NULL, 2);

    gUserData = userData;
    memcpy(&gCallbacks, callbacks, sizeof(AXUIElementServerCallbacks));
    gRegistered = true;
    gIsAPIOn = AXAPIEnabled();
    return kAXErrorSuccess;
}

AXError _AXUIElementRegisterServerWithRunLoop(const AXUIElementServerCallbacks *callbacks, void *userData, CFRunLoopRef rl) {
    CFStringRef name = CFStringCreateWithFormat(NULL, NULL, CFSTR("com.apple.iphone.axserver-%d"), (int)getpid());
    AXError err = _registerServerWithRunLoopAndPortName(callbacks, userData, rl, name);
    CFRelease(name);
    return err;
}

AXError _AXUIElementRegisterSystemWideServerWithRunLoop(const AXUIElementServerCallbacks *callbacks, void *userData, CFRunLoopRef rl) {
    sSystemWideServerPID = getpid();
    return _registerServerWithRunLoopAndPortName(callbacks, userData, rl, CFSTR("com.apple.iphone.axserver-systemwide"));
}

AXError _AXUIElementRegisterSystemWideServerBroadcastRelayerCallback(AXBroadcastRelayerCallback callback, void *userInfo) {
    gSystemWideServerBroadcastRelayerCallback = callback;
    gSystemWideServerBroadcastRelayerCallbackInfo = userInfo;
    if (gBroadcasterRegistered) {
        return kAXErrorCannotComplete;
    }
    mach_port_t bp = 0;
    mach_port_t port = 0;
    if (task_get_special_port(mach_task_self_, TASK_BOOTSTRAP_PORT, &bp) == KERN_SUCCESS &&
        bootstrap_check_in(bp, "com.apple.iphone.axserver-systemwide-broadcast", &port) == KERN_SUCCESS) {
        gSystemWideServerBroadcastRelayerRunLoopSource = MSHCreateMIGServerSource(
            NULL, 0, &_XXMIGAccessibilityServerDefs_subsystem, 0, port, NULL);
        mach_port_deallocate(mach_task_self_, bp);
        if (gSystemWideServerBroadcastRelayerRunLoopSource != NULL) {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), gSystemWideServerBroadcastRelayerRunLoopSource, kCFRunLoopCommonModes);
            gBroadcasterRegistered = true;
            return kAXErrorSuccess;
        }
    }
    return kAXErrorFailure;
}

AXError _AXUIElementUnregisterServer(void) {
    if (!gRegistered) {
        return kAXErrorCannotComplete;
    }
    if (gRunLoopSource != NULL) {
        CFRunLoopSourceInvalidate(gRunLoopSource);
        CFRelease(gRunLoopSource);
        gRunLoopSource = NULL;
    }
    if (gSystemWideServerBroadcastRelayerRunLoopSource != NULL) {
        CFRunLoopSourceInvalidate(gSystemWideServerBroadcastRelayerRunLoopSource);
        CFRelease(gSystemWideServerBroadcastRelayerRunLoopSource);
        gSystemWideServerBroadcastRelayerRunLoopSource = NULL;
    }
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), (const void *)1,
                                       CFSTR("com.apple.accessibility.api"), NULL);
    gUserData = NULL;
    memset(&gCallbacks, 0, sizeof(AXUIElementServerCallbacks));
    gRegistered = false;
    gBroadcasterRegistered = false;
    if (sDeadNameSource != NULL) {
        CFRunLoopSourceInvalidate(sDeadNameSource);
        CFRelease(sDeadNameSource);
        sDeadNameSource = NULL;
        sDeadNamePort = 0;
    }
    gSystemWideServerBroadcastRelayerCallback = NULL;
    gSystemWideServerBroadcastRelayerCallbackInfo = NULL;
    return kAXErrorSuccess;
}

/* =========================================================================
 * Localized Role / Action Descriptions
 * ========================================================================= */

static CFBundleRef _getFrameworkBundle(void) {
    if (sFrameworkBundle == NULL) {
        sFrameworkBundle = CFBundleGetBundleWithIdentifier(CFSTR("com.apple.Accessibility"));
    }
    return sFrameworkBundle;
}

CFStringRef _AXCopyActionDescription(CFStringRef action) {
    CFBundleRef b = _getFrameworkBundle();
    if (b != NULL) {
        return CFBundleCopyLocalizedString(b, action, NULL, CFSTR("ActionDescriptions"));
    }
    return NULL;
}

CFStringRef _AXCopyRoleDescription(CFStringRef role) {
    CFBundleRef b = _getFrameworkBundle();
    if (b != NULL) {
        return CFBundleCopyLocalizedString(b, role, NULL, CFSTR("RoleDescriptions"));
    }
    return NULL;
}

CFStringRef _AXCopyRoleDescriptionWithSubrole(CFStringRef role, CFStringRef subrole) {
    CFBundleRef b = _getFrameworkBundle();
    if (b == NULL) {
        return NULL;
    }
    const void *parts[2] = { role, subrole };
    CFArrayRef arr = CFArrayCreate(NULL, parts, 2, &kCFTypeArrayCallBacks);
    CFStringRef combined = CFStringCreateByCombiningStrings(NULL, arr, CFSTR("."));
    if (combined != NULL) {
        CFStringRef res = CFBundleCopyLocalizedString(b, combined, NULL, CFSTR("RoleDescriptions"));
        CFRelease(combined);
        CFRelease(arr);
        if (res != NULL) {
            return res;
        }
    } else {
        CFRelease(arr);
    }
    return CFBundleCopyLocalizedString(b, role, NULL, CFSTR("RoleDescriptions"));
}
