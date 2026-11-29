#include "AXRuntimeInternal.h"

struct __sFILE;
extern struct __sFILE *__stderrp;
extern int _ax_fprintf(struct __sFILE *, const char *, ...) __asm__("_fprintf");
#define MSH_STDERR __stderrp

typedef union {
    CFRunLoopSourceContext v0;
    CFRunLoopSourceContext1 v1;
} MSHRunLoopSourceContext;
_Static_assert(sizeof(MSHRunLoopSourceContext) == 40, "CFRunLoopSourceContext must be 40 bytes");

typedef struct {
    mach_port_name_t port;              /* +0x00 */
    uint32_t flags;                     /* +0x04 */
    void *context;                      /* +0x08 */
    void *callback;                     /* +0x0c (MSHMachPerformCallback or MSHNoSendersCallback) */
    MSHSendOnceCallback sendOnceCb;     /* +0x10 */
    mig_subsystem_t subsystem;          /* +0x14 */
} MSHMIGSourceInfo;

typedef struct {
    mach_port_name_t port;              /* +0x00 */
    uint32_t flags;                     /* +0x04 */
    void *context;                      /* +0x08 */
    MSHMachPerformCallback callback;    /* +0x0c */
} MSHMachSourceInfo;

typedef mach_port_mscount_t (*MSHNoSendersInternalCb)(mach_port_mscount_t count, mach_msg_header_t *msg, void *ctx);

static Boolean _mshEqual(const void *info1, const void *info2) {
    return *(const mach_port_name_t *)info1 == *(const mach_port_name_t *)info2;
}

static CFHashCode _mshHash(const void *info) {
    return (CFHashCode)(*(const mach_port_name_t *)info);
}

static unsigned int _mshGetPort(void *info) {
    return *(const mach_port_name_t *)info;
}

static CFStringRef _mshCopyDescription(const void *info) {
    const MSHMachSourceInfo *s = (const MSHMachSourceInfo *)info;
    return CFStringCreateWithFormat(NULL, NULL,
        CFSTR("<MSHRunLoopSource %p> {port = %x, callback = %p}"),
        s, (unsigned int)s->port, s->callback);
}

static void _mshRelease(const void *info) {
    MSHMachSourceInfo *s = (MSHMachSourceInfo *)info;
    if ((s->flags & 1U) == 0) {
        ipc_space_t task = mach_task_self_;
        mach_port_name_t port = s->port;
        if ((s->flags & 4U) == 0) {
            mach_port_mod_refs(task, port, MACH_PORT_RIGHT_SEND, -1);
        }
        mach_port_mod_refs(task, port, MACH_PORT_RIGHT_RECEIVE, -1);
    }
    free(s);
}

static void *_mshPerform(void *msg, CFIndex size, CFAllocatorRef allocator, void *info) {
    (void)allocator;
    MSHMachSourceInfo *s = (MSHMachSourceInfo *)info;
    s->callback(msg, size, s->context);
    return NULL;
}

static void *_mshMIGPerform(void *rawMsg, CFIndex size, CFAllocatorRef allocator, void *info) {
    (void)size;
    (void)allocator;
    mach_msg_header_t *msg = (mach_msg_header_t *)rawMsg;
    MSHMIGSourceInfo *s = (MSHMIGSourceInfo *)info;
    mig_subsystem_t sub = s->subsystem;
    mach_msg_id_t msghId = msg->msgh_id;

    uint32_t replySize = 0x24;
    mig_routine_t routine = NULL;
    if (msghId >= sub->start && msghId < sub->end) {
        int idx = msghId - sub->start;
        replySize = sub->routine[idx].max_reply_msg;
        routine = sub->routine[idx].stub_routine;
        if (replySize < 0x24) {
            replySize = 0x24;
        }
    }

    uint8_t stackReply[4200];
    uint8_t *heapReply = NULL;
    mach_msg_header_t *reply = NULL;
    if (replySize <= sizeof(stackReply)) {
        reply = (mach_msg_header_t *)stackReply;
    } else {
        heapReply = (uint8_t *)malloc(replySize);
        reply = (mach_msg_header_t *)heapReply;
    }
    memset(reply, 0, replySize);

    reply->msgh_bits = (uint8_t)msg->msgh_bits;
    reply->msgh_remote_port = msg->msgh_remote_port;
    reply->msgh_size = 0x24;
    reply->msgh_local_port = 0;
    reply->msgh_id = msghId + 100;

    if (routine == NULL) {
        if (msghId == MACH_NOTIFY_NO_SENDERS) {
            if (s->callback != NULL) {
                uint32_t *words = (uint32_t *)msg;
                uint32_t count = words[8];
                if (((const uint8_t *)msg)[28] != NDR_record.int_rep) {
                    count = (count << 24) | ((count << 8) & 0xff0000U) | ((count >> 8) & 0xff00U) | (count >> 24);
                }
                mach_port_mscount_t sync = ((MSHNoSendersInternalCb)s->callback)(count, msg, s->context);
                if (sync == 0) {
                    s->callback = NULL;
                } else {
                    mach_port_t prev = 0;
                    mach_port_request_notification(mach_task_self_, s->port, MACH_NOTIFY_NO_SENDERS, sync,
                                                   s->port, MACH_MSG_TYPE_MAKE_SEND_ONCE, &prev);
                    if (prev != 0) {
                        mach_port_mod_refs(mach_task_self_, prev, MACH_PORT_RIGHT_SEND_ONCE, -1);
                    }
                }
            }
            if (heapReply != NULL) free(heapReply);
            return NULL;
        }
        if (msghId == MACH_NOTIFY_SEND_ONCE) {
            if (s->sendOnceCb != NULL) {
                s->sendOnceCb(msg, s->context);
            }
            if (heapReply != NULL) free(heapReply);
            return NULL;
        }
        mig_reply_error_t *errReply = (mig_reply_error_t *)reply;
        errReply->NDR = NDR_record;
        errReply->RetCode = MIG_BAD_ID;
    } else {
        if ((s->flags & 2U) != 0) {
            msg->msgh_local_port = (mach_port_t)(uintptr_t)s->context;
        }
        routine(msg, reply);
    }

    if ((int32_t)reply->msgh_bits >= 0) {
        mig_reply_error_t *errReply = (mig_reply_error_t *)reply;
        if (errReply->RetCode == MIG_NO_REPLY) {
            reply->msgh_remote_port = 0;
            if (heapReply != NULL) free(heapReply);
            return NULL;
        }
        if (errReply->RetCode != 0 && (int32_t)msg->msgh_bits < 0) {
            msg->msgh_remote_port = 0;
            mach_msg_destroy(msg);
        }
    }

    if (reply->msgh_remote_port != 0) {
        mach_msg_option_t option = ((uint8_t)reply->msgh_bits == MACH_MSG_TYPE_MOVE_SEND_ONCE)
            ? MACH_SEND_MSG
            : (MACH_SEND_MSG | MACH_SEND_TIMEOUT);
        mach_msg_return_t mr = mach_msg(reply, option, reply->msgh_size, 0, 0, 0, 0);
        if (mr != MACH_MSG_SUCCESS) {
            if (mr == MACH_SEND_INVALID_DEST || mr == MACH_SEND_TIMED_OUT) {
                mach_msg_destroy(reply);
            } else {
                _ax_fprintf(MSH_STDERR, "%d: badly generated MIG reply for port %x\n", (int)getpid(), (unsigned int)s->port);
            }
        }
    }

    if (heapReply != NULL) {
        free(heapReply);
    }
    return NULL;
}

CFRunLoopSourceRef MSHCreateMIGServerSource(CFAllocatorRef allocator, CFIndex order, mig_subsystem_t subsystem, uint32_t flags, mach_port_name_t port, void *context) {
    MSHMIGSourceInfo *info = (MSHMIGSourceInfo *)malloc(sizeof(MSHMIGSourceInfo));
    if (info == NULL) {
        return NULL;
    }
    ipc_space_t task = mach_task_self_;
    if (port == 0) {
        if (mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &port) != KERN_SUCCESS) {
            free(info);
            return NULL;
        }
        if ((flags & 4U) == 0) {
            if (mach_port_insert_right(task, port, port, MACH_MSG_TYPE_MAKE_SEND) != KERN_SUCCESS) {
                mach_port_mod_refs(task, port, MACH_PORT_RIGHT_RECEIVE, -1);
                free(info);
                return NULL;
            }
        }
        flags &= ~1U;
    }

    info->port = port;
    info->flags = flags;
    info->context = context;
    info->callback = NULL;
    info->sendOnceCb = NULL;
    info->subsystem = subsystem;

    MSHRunLoopSourceContext ctx;
    memset(&ctx, 0, sizeof(ctx));
    ctx.v1.version = 1;
    ctx.v1.info = info;
    ctx.v1.retain = NULL;
    ctx.v1.release = _mshRelease;
    ctx.v1.copyDescription = _mshCopyDescription;
    ctx.v1.equal = _mshEqual;
    ctx.v1.hash = _mshHash;
    ctx.v1.getPort = _mshGetPort;
    ctx.v1.perform = _mshMIGPerform;
    CFRunLoopSourceRef src = CFRunLoopSourceCreate(allocator, order, &ctx.v0);
    if (src != NULL) {
        return src;
    }
    if ((flags & 1U) == 0) {
        if ((flags & 4U) == 0) {
            mach_port_mod_refs(task, port, MACH_PORT_RIGHT_SEND, -1);
        }
        mach_port_mod_refs(task, port, MACH_PORT_RIGHT_RECEIVE, -1);
    }
    free(info);
    return NULL;
}

CFRunLoopSourceRef MSHCreateMachServerSource(CFAllocatorRef allocator, CFIndex order, MSHMachPerformCallback callback, uint32_t flags, mach_port_name_t port, void *context) {
    MSHMachSourceInfo *info = (MSHMachSourceInfo *)malloc(sizeof(MSHMachSourceInfo));
    if (info == NULL) {
        return NULL;
    }
    ipc_space_t task = mach_task_self_;
    if (port == 0) {
        if (mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &port) != KERN_SUCCESS) {
            free(info);
            return NULL;
        }
        if ((flags & 4U) == 0) {
            if (mach_port_insert_right(task, port, port, MACH_MSG_TYPE_MAKE_SEND) != KERN_SUCCESS) {
                mach_port_mod_refs(task, port, MACH_PORT_RIGHT_RECEIVE, -1);
                free(info);
                return NULL;
            }
        }
        flags &= ~1U;
    }

    info->port = port;
    info->flags = flags;
    info->context = context;
    info->callback = callback;

    MSHRunLoopSourceContext ctx;
    memset(&ctx, 0, sizeof(ctx));
    ctx.v1.version = 1;
    ctx.v1.info = info;
    ctx.v1.retain = NULL;
    ctx.v1.release = _mshRelease;
    ctx.v1.copyDescription = _mshCopyDescription;
    ctx.v1.equal = _mshEqual;
    ctx.v1.hash = _mshHash;
    ctx.v1.getPort = _mshGetPort;
    ctx.v1.perform = _mshPerform;
    CFRunLoopSourceRef src = CFRunLoopSourceCreate(allocator, order, &ctx.v0);
    if (src != NULL) {
        return src;
    }
    if ((flags & 1U) == 0) {
        if ((flags & 4U) == 0) {
            mach_port_mod_refs(task, port, MACH_PORT_RIGHT_SEND, -1);
        }
        mach_port_mod_refs(task, port, MACH_PORT_RIGHT_RECEIVE, -1);
    }
    free(info);
    return NULL;
}

mach_port_t MSHGetMachPortFromSource(CFRunLoopSourceRef source) {
    MSHRunLoopSourceContext ctx;
    memset(&ctx, 0, sizeof(ctx));
    CFRunLoopSourceGetContext(source, &ctx.v0);
    if (ctx.v1.version == 1 && ctx.v1.getPort != NULL) {
        return ctx.v1.getPort(ctx.v1.info);
    }
    return 0;
}

void MSHMIGSourceSetSendOnceCallback(CFRunLoopSourceRef source, MSHSendOnceCallback callback) {
    MSHRunLoopSourceContext ctx;
    memset(&ctx, 0, sizeof(ctx));
    CFRunLoopSourceGetContext(source, &ctx.v0);
    if (ctx.v1.info != NULL && ctx.v1.version == 1) {
        ((MSHMIGSourceInfo *)ctx.v1.info)->sendOnceCb = callback;
    }
}

Boolean MSHMIGSourceSetNoSendersCallback(CFRunLoopSourceRef source, MSHNoSendersCallback callback, mach_port_mscount_t threshold) {
    MSHRunLoopSourceContext ctx;
    memset(&ctx, 0, sizeof(ctx));
    CFRunLoopSourceGetContext(source, &ctx.v0);
    MSHMIGSourceInfo *info = (MSHMIGSourceInfo *)ctx.v1.info;
    if (info == NULL || ctx.v1.version != 1) {
        return false;
    }
    mach_port_name_t port = MSHGetMachPortFromSource(source);
    mach_port_t prev = 0;
    ipc_space_t task = mach_task_self_;
    kern_return_t kr;

    if (callback == NULL) {
        if (info->callback == NULL) {
            return false;
        }
        info->callback = NULL;
        kr = mach_port_request_notification(task, port, MACH_NOTIFY_NO_SENDERS, 0, 0,
                                            MACH_MSG_TYPE_MOVE_SEND_ONCE, &prev);
    } else {
        mach_port_t notifyPort = port;
        mach_msg_type_name_t notifyPoly = MACH_MSG_TYPE_MAKE_SEND_ONCE;
        if (info->callback != NULL) {
            kr = mach_port_request_notification(task, port, MACH_NOTIFY_NO_SENDERS, 0, 0,
                                                MACH_MSG_TYPE_MOVE_SEND_ONCE, &prev);
            if (kr != KERN_SUCCESS) {
                if (prev != 0) {
                    mach_port_mod_refs(task, prev, MACH_PORT_RIGHT_SEND_ONCE, -1);
                }
                return false;
            }
            if (prev != 0) {
                notifyPort = prev;
                notifyPoly = MACH_MSG_TYPE_MOVE_SEND_ONCE;
            }
        }
        prev = 0;
        kr = mach_port_request_notification(task, port, MACH_NOTIFY_NO_SENDERS, threshold,
                                            notifyPort, notifyPoly, &prev);
        info->callback = (void *)callback;
    }

    if (prev != 0) {
        mach_port_mod_refs(task, prev, MACH_PORT_RIGHT_SEND_ONCE, -1);
    }
    return (kr == KERN_SUCCESS);
}
