#ifndef AXRUNTIME_INTERNAL_H
#define AXRUNTIME_INTERNAL_H

#include "AXRuntime.h"

/* CFRuntimeBase is 8 bytes on 32-bit iPhoneOS 3.1.3 */
struct __AXValue {
    CFRuntimeBase _base;
    AXValueType type;    /* +8 */
    size_t size;         /* +12 */
    uint8_t data[1];     /* +16 */
};

struct __AXUIElement {
    CFRuntimeBase _base;
    pid_t pid;           /* +8 (0 if system-wide) */
    uint64_t uid;        /* +12 (4-byte aligned on armv6-apple-ios3.1.3) */
    int timeoutMs;       /* +20 (0 => use _sGlobalTimeout) */
};

struct __AXObserver {
    CFRuntimeBase _base;
    pid_t pid;                    /* +8 */
    CFRunLoopSourceRef source;    /* +12 */
    mach_port_t port;             /* +16 */
    AXObserverCallback callback;  /* +20 */
    Boolean registered;           /* +24 */
};

struct __AXObserverCookie {
    CFRuntimeBase _base;
    mach_port_t port;    /* +8 */
    void *refcon;        /* +12 */
};

_Static_assert(sizeof(CFRuntimeBase) == 8, "CFRuntimeBase must be 8 bytes");
_Static_assert(offsetof(struct __AXValue, type) == 8, "AXValue.type offset mismatch");
_Static_assert(offsetof(struct __AXValue, size) == 12, "AXValue.size offset mismatch");
_Static_assert(offsetof(struct __AXValue, data) == 16, "AXValue.data offset mismatch");
_Static_assert(offsetof(struct __AXUIElement, pid) == 8, "AXUIElement.pid offset mismatch");
_Static_assert(offsetof(struct __AXUIElement, uid) == 12, "AXUIElement.uid offset mismatch");
_Static_assert(offsetof(struct __AXUIElement, timeoutMs) == 20, "AXUIElement.timeoutMs offset mismatch");
_Static_assert(sizeof(struct __AXUIElement) == 24, "AXUIElement size mismatch");
_Static_assert(offsetof(struct __AXObserver, pid) == 8, "AXObserver.pid offset mismatch");
_Static_assert(offsetof(struct __AXObserver, source) == 12, "AXObserver.source offset mismatch");
_Static_assert(offsetof(struct __AXObserver, port) == 16, "AXObserver.port offset mismatch");
_Static_assert(offsetof(struct __AXObserver, callback) == 20, "AXObserver.callback offset mismatch");
_Static_assert(offsetof(struct __AXObserver, registered) == 24, "AXObserver.registered offset mismatch");
_Static_assert(offsetof(struct __AXObserverCookie, port) == 8, "AXObserverCookie.port offset mismatch");
_Static_assert(offsetof(struct __AXObserverCookie, refcon) == 12, "AXObserverCookie.refcon offset mismatch");
_Static_assert(sizeof(pthread_mutex_t) == 44, "pthread_mutex_t must be 44 bytes");
_Static_assert(sizeof(AXUIElementServerCallbacks) == 0x4c, "AXUIElementServerCallbacks must be 0x4c bytes");
_Static_assert(sizeof(mach_msg_header_t) == 24, "mach_msg_header_t must be 24 bytes");
_Static_assert(sizeof(mach_msg_port_descriptor_t) == 12, "mach_msg_port_descriptor_t must be 12 bytes");
_Static_assert(sizeof(mach_msg_ool_descriptor_t) == 12, "mach_msg_ool_descriptor_t must be 12 bytes");
_Static_assert(sizeof(mach_msg_security_trailer_t) == 20, "mach_msg_security_trailer_t must be 20 bytes");
_Static_assert(sizeof(struct routine_descriptor) == 24, "routine_descriptor must be 24 bytes");

/* Internal spinlock and release helpers (hidden so export count stays exact 170/170) */
__attribute__((visibility("hidden"))) extern void __AXSpinLock(volatile int *lock);
__attribute__((visibility("hidden"))) extern void _AXObserverRelease(AXObserverRef observer);
__attribute__((visibility("hidden"))) extern AXObserverCookieRef _AXObserverCookieCreate(mach_port_t port, void *refcon);
__attribute__((visibility("hidden"))) extern void _serializeBufferDestructor(void *ptr);

/* MIG subsystems & dispatchers */
extern struct mig_subsystem _AXXMIGAccessibilityClientDefs_subsystem;
extern struct mig_subsystem _XXMIGAccessibilityServerDefs_subsystem;

extern int AccessibilityClientDefs_server(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP);
extern mig_routine_t AccessibilityClientDefs_server_routine(mach_msg_header_t *InHeadP);
extern int AccessibilityServerDefs_server(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP);
extern mig_routine_t AccessibilityServerDefs_server_routine(mach_msg_header_t *InHeadP);

/* MIG client stubs (exported) */
extern uint32_t _AXMIGCopyAttributeNames(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGCopyAttributeValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGGetAttributeValueCount(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, CFIndex *outCount, AXError *outErr);
extern uint32_t _AXMIGCopyAttributeValues(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, uint32_t start, uint32_t maxCount, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGIsAttributeSettable(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, uint32_t *outSettable, AXError *outErr);
extern uint32_t _AXMIGSetAttributeValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr);
extern uint32_t _AXMIGCopyActionNames(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGCopyActionDescription(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t action, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGPerformAction(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t action, AXError *outErr);
extern uint32_t _AXMIGPerformActionWithValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t action, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr);
extern uint32_t _AXMIGCopyElementAtPosition(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t xBits, uint32_t yBits, uint32_t *outPid, uint64_t *outUid, void *outUnusedBuf, uint32_t *outUnusedLen, AXError *outErr);
extern uint32_t _AXMIGAddNotification(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t notification, mach_port_t obsPort, uint32_t requestDeadName, uint32_t refcon, AXError *outErr);
extern uint32_t _AXMIGRemoveNotification(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t notification, mach_port_t obsPort, AXError *outErr);
extern uint32_t _AXMIGCopyParameterizedAttributeNames(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGCopyParameterizedAttributeValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGCopyMultipleAttributeValues(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, uint32_t options, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);

extern mach_msg_return_t _XMIGPostNotification(mach_port_t port, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t notification, const void *inlineData, uint32_t inlineLen, vm_address_t oolData, uint32_t oolLen, uint32_t refcon);
extern mach_msg_return_t _XMIGBroadcastNotification(mach_port_t port, mach_msg_timeout_t timeout, uint32_t notification, const void *inlineData, uint32_t inlineLen, vm_address_t oolData, uint32_t oolLen);

/* MIG server implementation handlers (exported) */
extern kern_return_t _AXXMIGCopyAttributeNames(mach_port_t serverPort, pid_t pid, uint64_t uid, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyAttributeValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGGetAttributeValueCount(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, CFIndex *outCount, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyAttributeValues(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, CFIndex start, CFIndex maxCount, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGIsAttributeSettable(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, uint32_t *outSettable, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGSetAttributeValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyActionNames(mach_port_t serverPort, pid_t pid, uint64_t uid, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyActionDescription(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t action, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGPerformAction(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t action, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGPerformActionWithValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t action, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyElementAtPosition(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t xBits, uint32_t yBits, pid_t *outPid, uint64_t *outUid, void *outUnusedBuf, uint32_t *outUnusedLen, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGAddNotification(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t notification, mach_port_name_t obsPort, int registerDeadName, uint32_t refcon, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGRemoveNotification(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t notification, mach_port_name_t obsPort, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyParameterizedAttributeNames(mach_port_t serverPort, pid_t pid, uint64_t uid, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyParameterizedAttributeValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyMultipleAttributeValues(mach_port_t serverPort, pid_t pid, uint64_t uid, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, uint32_t options, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);

extern kern_return_t _XXMIGPostNotification(AXObserverRef observer, pid_t pid, uint64_t uid, uint32_t notification, const void *inlineData, uint32_t inlineLen, vm_address_t oolData, uint32_t oolLen, uint32_t refcon);
extern kern_return_t _XXMIGBroadcastNotification(mach_port_t port, uint32_t notification, const void *inlineData, uint32_t inlineLen, vm_address_t oolData, uint32_t oolLen);

#endif /* AXRUNTIME_INTERNAL_H */
