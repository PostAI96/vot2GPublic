#include "VSInternal.h"

_Static_assert(sizeof(mach_msg_header_t) == 24, "mach_msg_header_t size");
_Static_assert(sizeof(mach_msg_body_t) == 4, "mach_msg_body_t size");
_Static_assert(sizeof(mach_msg_port_descriptor_t) == 12, "mach_msg_port_descriptor_t size");
_Static_assert(sizeof(mach_msg_ool_descriptor_t) == 12, "mach_msg_ool_descriptor_t size");
_Static_assert(sizeof(NDR_record_t) == 8, "NDR_record_t size");
_Static_assert(sizeof(mig_reply_error_t) == 36, "mig_reply_error_t size");
_Static_assert(sizeof(__VSServerConnection) == 80, "__VSServerConnection size");
_Static_assert(sizeof(__VSKeepAlive) == 20, "__VSKeepAlive size");

static kern_return_t vs_mig_transact(
    mach_msg_header_t *msg,
    mach_msg_size_t send_size,
    mach_msg_size_t rcv_buf_size,
    mach_port_t server_port,
    mach_msg_id_t req_id)
{
    mach_port_t reply_port = mig_get_reply_port();
    msg->msgh_size = send_size;
    msg->msgh_remote_port = server_port;
    msg->msgh_local_port = reply_port;
    msg->msgh_reserved = 0;
    msg->msgh_id = req_id;

    mach_msg_return_t mr = mach_msg(
        msg,
        MACH_SEND_MSG | MACH_RCV_MSG,
        send_size,
        rcv_buf_size,
        reply_port,
        0,
        MACH_PORT_NULL);

    if (mr != KERN_SUCCESS) {
        if (mr == MACH_RCV_INVALID_NAME ||
            mr == MACH_SEND_INVALID_REPLY ||
            mr == MACH_RCV_PORT_CHANGED ||
            mr == MACH_RCV_PORT_DIED) {
            mig_dealloc_reply_port(reply_port);
        } else {
            mig_put_reply_port(reply_port);
        }
        return mr;
    }

    if (msg->msgh_id != req_id + 100) {
        if (msg->msgh_id == MACH_NOTIFY_SEND_ONCE) {
            return MIG_SERVER_DIED;
        }
        return MIG_REPLY_MISMATCH;
    }
    return KERN_SUCCESS;
}

static kern_return_t vs_parse_simple_bool_reply(const uint8_t *buf, uint8_t *out_flag) {
    const mig_reply_error_t *errRep = (const mig_reply_error_t *)buf;
    if (MACH_MSGH_BITS_IS_COMPLEX(errRep->Head.msgh_bits)) {
        return MIG_TYPE_ERROR;
    }
    kern_return_t ret = errRep->RetCode;
    if (errRep->NDR.int_rep != NDR_record.int_rep) {
        ret = (kern_return_t)vs_bswap32((uint32_t)ret);
    }
    if (errRep->Head.msgh_size == 0x24) {
        return ret != KERN_SUCCESS ? ret : MIG_TYPE_ERROR;
    }
    if (errRep->Head.msgh_size != 0x28) {
        return MIG_TYPE_ERROR;
    }
    if (ret != KERN_SUCCESS) {
        return ret;
    }
    if (out_flag != NULL) {
        *out_flag = buf[0x24];
    }
    return KERN_SUCCESS;
}

/* ============================================================================
 * MIG Client RPCs (voiced server subsystem 0xf54be..0xf54d0)
 * ============================================================================ */

kern_return_t remote_VSKeepAliveCancel(mach_port_t server_port, mach_port_t client_port) {
    struct {
        mach_msg_header_t Head;
        mach_msg_body_t msgh_body;
        mach_msg_port_descriptor_t client_port;
    } msg;
    memset(&msg, 0, sizeof(msg));
    msg.Head.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
    msg.Head.msgh_size = sizeof(msg); /* 0x28 */
    msg.Head.msgh_remote_port = server_port;
    msg.Head.msgh_local_port = MACH_PORT_NULL;
    msg.Head.msgh_id = 0xf54cf;
    msg.msgh_body.msgh_descriptor_count = 1;
    msg.client_port.name = client_port;
    msg.client_port.disposition = MACH_MSG_TYPE_COPY_SEND;
    msg.client_port.type = MACH_MSG_PORT_DESCRIPTOR;
    return mach_msg(&msg.Head, MACH_SEND_MSG, sizeof(msg), 0, MACH_PORT_NULL, 0, MACH_PORT_NULL);
}

kern_return_t remote_VSKeepAliveMaintain(mach_port_t server_port, mach_port_t client_port, uint32_t activity_mask) {
    struct {
        mach_msg_header_t Head;
        mach_msg_body_t msgh_body;
        mach_msg_port_descriptor_t client_port;
        NDR_record_t NDR;
        uint32_t activity_mask;
    } msg;
    memset(&msg, 0, sizeof(msg));
    msg.Head.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
    msg.Head.msgh_size = sizeof(msg); /* 0x34 */
    msg.Head.msgh_remote_port = server_port;
    msg.Head.msgh_local_port = MACH_PORT_NULL;
    msg.Head.msgh_id = 0xf54ce;
    msg.msgh_body.msgh_descriptor_count = 1;
    msg.client_port.name = client_port;
    msg.client_port.disposition = MACH_MSG_TYPE_COPY_SEND;
    msg.client_port.type = MACH_MSG_PORT_DESCRIPTOR;
    msg.NDR = NDR_record;
    msg.activity_mask = activity_mask;
    return mach_msg(&msg.Head, MACH_SEND_MSG, sizeof(msg), 0, MACH_PORT_NULL, 0, MACH_PORT_NULL);
}

kern_return_t remote_VSSpeechIsActive(mach_port_t server_port, uint8_t *out_is_active) {
    union {
        mach_msg_header_t req;
        uint8_t raw[0x30];
    } msg;
    memset(&msg, 0, sizeof(msg));
    msg.req.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE); /* 0x1513 */
    kern_return_t kr = vs_mig_transact(&msg.req, 0x18, 0x30, server_port, 0xf54cd);
    if (kr != KERN_SUCCESS) {
        return kr;
    }
    return vs_parse_simple_bool_reply(msg.raw, out_is_active);
}

kern_return_t remote_VSSpeechCopyAvailableVoiceNames(
    mach_port_t server_port,
    const char *language_code,
    vm_address_t *out_data,
    vm_size_t *out_size)
{
    union {
        struct {
            mach_msg_header_t Head;
            NDR_record_t NDR;
            mach_msg_type_number_t language_offset;
            mach_msg_type_number_t language_cnt;
            char language[32];
        } req;
        struct {
            mach_msg_header_t Head;
            mach_msg_body_t msgh_body;
            mach_msg_ool_descriptor_t data_desc;
            NDR_record_t NDR;
            mach_msg_type_number_t data_cnt;
            uint8_t trailer[8];
        } rep;
        mig_reply_error_t err;
        uint8_t raw[0x48];
    } msg;
    memset(&msg, 0, sizeof(msg));
    msg.req.Head.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE); /* 0x1513 */
    msg.req.NDR = NDR_record;
    int cnt = mig_strncpy(msg.req.language, language_code != NULL ? language_code : "", 0x20);
    msg.req.language_cnt = (mach_msg_type_number_t)cnt;
    mach_msg_size_t send_size = 0x28U + vs_align4((uint32_t)cnt);

    kern_return_t kr = vs_mig_transact(&msg.req.Head, send_size, 0x3c, server_port, 0xf54cc);
    if (kr != KERN_SUCCESS) {
        return kr;
    }
    if (!MACH_MSGH_BITS_IS_COMPLEX(msg.rep.Head.msgh_bits)) {
        if (msg.err.Head.msgh_size == 0x24) {
            kern_return_t rc = msg.err.RetCode;
            if (msg.err.NDR.int_rep != NDR_record.int_rep) {
                rc = (kern_return_t)vs_bswap32((uint32_t)rc);
            }
            return rc != KERN_SUCCESS ? rc : MIG_TYPE_ERROR;
        }
        return MIG_TYPE_ERROR;
    }
    if (msg.rep.msgh_body.msgh_descriptor_count != 1 ||
        msg.rep.Head.msgh_size != 0x34 ||
        msg.rep.data_desc.type != MACH_MSG_OOL_DESCRIPTOR) {
        return MIG_TYPE_ERROR;
    }
    mach_msg_type_number_t data_cnt = msg.rep.data_cnt;
    if (msg.rep.NDR.int_rep != NDR_record.int_rep) {
        data_cnt = vs_bswap32(data_cnt);
    }
    *out_data = (vm_address_t)msg.rep.data_desc.address;
    *out_size = (vm_size_t)data_cnt;
    return KERN_SUCCESS;
}

static kern_return_t vs_remote_speech_set_u32_or_float(
    mach_port_t server_port,
    mach_port_t client_port,
    mach_msg_id_t msg_id,
    uint32_t scalar_bits,
    uint8_t *out_succeeded)
{
    union {
        struct {
            mach_msg_header_t Head;
            mach_msg_body_t msgh_body;
            mach_msg_port_descriptor_t client_port;
            NDR_record_t NDR;
            uint32_t scalar;
        } req;
        uint8_t raw[0x34];
    } msg;
    memset(&msg, 0, sizeof(msg));
    msg.req.Head.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE); /* 0x80001513 */
    msg.req.msgh_body.msgh_descriptor_count = 1;
    msg.req.client_port.name = client_port;
    msg.req.client_port.disposition = MACH_MSG_TYPE_COPY_SEND;
    msg.req.client_port.type = MACH_MSG_PORT_DESCRIPTOR;
    msg.req.NDR = NDR_record;
    msg.req.scalar = scalar_bits;
    kern_return_t kr = vs_mig_transact(&msg.req.Head, 0x34, 0x30, server_port, msg_id);
    if (kr != KERN_SUCCESS) {
        return kr;
    }
    return vs_parse_simple_bool_reply(msg.raw, out_succeeded);
}

static uint32_t vs_float_to_bits(float v) {
    uint32_t u = 0;
    memcpy(&u, &v, sizeof(u));
    return u;
}

kern_return_t remote_VSSpeechSetVolume(mach_port_t server_port, mach_port_t client_port, float value, uint8_t *out_succeeded) {
    return vs_remote_speech_set_u32_or_float(server_port, client_port, 0xf54cb, vs_float_to_bits(value), out_succeeded);
}

kern_return_t remote_VSSpeechSetPitch(mach_port_t server_port, mach_port_t client_port, float value, uint8_t *out_succeeded) {
    return vs_remote_speech_set_u32_or_float(server_port, client_port, 0xf54ca, vs_float_to_bits(value), out_succeeded);
}

kern_return_t remote_VSSpeechSetRate(mach_port_t server_port, mach_port_t client_port, float value, uint8_t *out_succeeded) {
    return vs_remote_speech_set_u32_or_float(server_port, client_port, 0xf54c9, vs_float_to_bits(value), out_succeeded);
}

kern_return_t remote_VSSpeechContinue(mach_port_t server_port, mach_port_t client_port, uint8_t *out_succeeded) {
    union {
        struct {
            mach_msg_header_t Head;
            mach_msg_body_t msgh_body;
            mach_msg_port_descriptor_t client_port;
        } req;
        uint8_t raw[0x30];
    } msg;
    memset(&msg, 0, sizeof(msg));
    msg.req.Head.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE); /* 0x80001513 */
    msg.req.msgh_body.msgh_descriptor_count = 1;
    msg.req.client_port.name = client_port;
    msg.req.client_port.disposition = MACH_MSG_TYPE_COPY_SEND;
    msg.req.client_port.type = MACH_MSG_PORT_DESCRIPTOR;
    kern_return_t kr = vs_mig_transact(&msg.req.Head, 0x28, 0x30, server_port, 0xf54c8);
    if (kr != KERN_SUCCESS) {
        return kr;
    }
    return vs_parse_simple_bool_reply(msg.raw, out_succeeded);
}

kern_return_t remote_VSSpeechPause(mach_port_t server_port, mach_port_t client_port, uint32_t at_next_mark, uint8_t *out_succeeded) {
    return vs_remote_speech_set_u32_or_float(server_port, client_port, 0xf54c7, at_next_mark, out_succeeded);
}

kern_return_t remote_VSSpeechStop(mach_port_t server_port, mach_port_t client_port, uint32_t at_next_mark, uint8_t *out_succeeded) {
    return vs_remote_speech_set_u32_or_float(server_port, client_port, 0xf54c6, at_next_mark, out_succeeded);
}

kern_return_t remote_VSSpeechBegin(
    mach_port_t server_port,
    mach_port_t client_port,
    uint8_t fail_if_busy,
    const char *voice_name,
    float rate,
    float pitch,
    float volume,
    const void *text_utf16,
    mach_msg_size_t text_byte_count,
    const char *output_path,
    uint8_t notify_marks,
    const char *language_code,
    uint8_t maintains_input,
    uint8_t *out_succeeded)
{
    uint8_t buf[0x898];
    memset(buf, 0, sizeof(buf));

    mach_msg_header_t *hdr = (mach_msg_header_t *)(buf + 0x00);
    mach_msg_body_t *body = (mach_msg_body_t *)(buf + 0x18);
    mach_msg_port_descriptor_t *pdesc = (mach_msg_port_descriptor_t *)(buf + 0x1c);
    mach_msg_ool_descriptor_t *ool = (mach_msg_ool_descriptor_t *)(buf + 0x28);
    NDR_record_t *ndr = (NDR_record_t *)(buf + 0x34);

    hdr->msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE);
    body->msgh_descriptor_count = 2;
    pdesc->name = client_port;
    pdesc->disposition = MACH_MSG_TYPE_COPY_SEND;
    pdesc->type = MACH_MSG_PORT_DESCRIPTOR;
    ool->address = (void *)text_utf16;
    ool->size = text_byte_count;
    ool->deallocate = 0;
    ool->copy = MACH_MSG_VIRTUAL_COPY;
    ool->type = MACH_MSG_OOL_DESCRIPTOR;
    *ndr = NDR_record;

    buf[0x3c] = fail_if_busy ? 1 : 0;

    uint32_t voice_cnt = (uint32_t)mig_strncpy((char *)(buf + 0x48), voice_name != NULL ? voice_name : "", 0x400);
    uint32_t voice_aligned = vs_align4(voice_cnt);
    *(uint32_t *)(buf + 0x40) = 0;
    *(uint32_t *)(buf + 0x44) = voice_cnt;

    uint32_t p1 = 0x48U + voice_aligned;
    memcpy(buf + p1 + 0x00, &rate, sizeof(float));
    memcpy(buf + p1 + 0x04, &pitch, sizeof(float));
    memcpy(buf + p1 + 0x08, &volume, sizeof(float));
    *(uint32_t *)(buf + p1 + 0x0c) = text_byte_count;
    uint32_t out_cnt = (uint32_t)mig_strncpy((char *)(buf + p1 + 0x18), output_path != NULL ? output_path : "", 0x400);
    uint32_t out_aligned = vs_align4(out_cnt);
    *(uint32_t *)(buf + p1 + 0x10) = 0;
    *(uint32_t *)(buf + p1 + 0x14) = out_cnt;

    uint32_t p2 = p1 + 0x18U + out_aligned;
    buf[p2 + 0x00] = notify_marks ? 1 : 0;
    uint32_t lang_cnt = (uint32_t)mig_strncpy((char *)(buf + p2 + 0x0c), language_code != NULL ? language_code : "", 0x20);
    uint32_t lang_aligned = vs_align4(lang_cnt);
    *(uint32_t *)(buf + p2 + 0x04) = 0;
    *(uint32_t *)(buf + p2 + 0x08) = lang_cnt;

    uint32_t p3 = p2 + 0x0cU + lang_aligned;
    buf[p3] = maintains_input ? 1 : 0;
    mach_msg_size_t send_size = p3 + 4U;

    kern_return_t kr = vs_mig_transact(hdr, send_size, 0x30, server_port, 0xf54c5);
    if (kr != KERN_SUCCESS) {
        return kr;
    }
    return vs_parse_simple_bool_reply(buf, out_succeeded);
}

/* ============================================================================
 * Client MIG Notification Server (_client_VSVoiceServicesClient_subsystem)
 * ============================================================================ */

mig_routine_t VoiceServicesClient_server_routine(mach_msg_header_t *msg) {
    if (msg != NULL && msg->msgh_id == 0xf54be) {
        return _XPostNotification;
    }
    return NULL;
}

void _XPostNotification(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    uint8_t *reqBytes = (uint8_t *)InHeadP;
    mig_reply_error_t *rep = (mig_reply_error_t *)OutHeadP;
    const mach_msg_body_t *body = (const mach_msg_body_t *)(reqBytes + 0x18);
    mach_msg_ool_descriptor_t *ool = (mach_msg_ool_descriptor_t *)(reqBytes + 0x1c);
    const NDR_record_t *ndr = (const NDR_record_t *)(reqBytes + 0x28);

    kern_return_t err = MIG_BAD_ARGUMENTS;
    if (MACH_MSGH_BITS_IS_COMPLEX(InHeadP->msgh_bits) &&
        body->msgh_descriptor_count == 1 &&
        InHeadP->msgh_size >= 0x3c &&
        InHeadP->msgh_size <= 0x43c) {
        if (ool->type != MACH_MSG_OOL_DESCRIPTOR) {
            err = MIG_TYPE_ERROR;
            goto fail;
        }
        uint32_t name_cnt = *(uint32_t *)(reqBytes + 0x34);
        if (ndr->int_rep != NDR_record.int_rep) {
            name_cnt = vs_bswap32(name_cnt);
            *(uint32_t *)(reqBytes + 0x34) = name_cnt;
        }
        uint32_t aligned = vs_align4(name_cnt);
        if (aligned + 0x3cU == InHeadP->msgh_size) {
            uint32_t plist_size = *(uint32_t *)(reqBytes + 0x38 + aligned);
            if (ndr->int_rep != NDR_record.int_rep) {
                plist_size = vs_bswap32(plist_size);
                *(uint32_t *)(reqBytes + 0x38 + aligned) = plist_size;
            }
            const char *name = (const char *)(reqBytes + 0x38);
            void *addr = ool->address;
            kern_return_t ret = client_VSPostNotification(InHeadP->msgh_local_port, name, addr, plist_size);
            rep->RetCode = ret;
            if (addr != NULL && plist_size > 0) {
                mig_deallocate((vm_address_t)addr, plist_size);
            }
            ool->address = NULL;
            ool->size = 0;
            return;
        }
    }

fail:
    rep->NDR = NDR_record;
    rep->RetCode = err;
}

kern_return_t client_VSPostNotification(mach_port_t local_port, const char *name, const void *plist_bytes, uint32_t plist_size) {
    (void)local_port;
    VSServerConnectionRef conn = (VSServerConnectionRef)CPGetContextForCalloutCurrentMIGServerSource();
    if (conn == NULL || conn->_callback == NULL) {
        return KERN_SUCCESS;
    }
    CFAllocatorRef alloc = CFGetAllocator(conn);
    CFStringRef nameStr = CFStringCreateWithCString(alloc, name != NULL ? name : "", kCFStringEncodingUTF8);
    if (nameStr == NULL) {
        return KERN_SUCCESS;
    }
    CFDictionaryRef dict = NULL;
    if (CFStringGetLength(nameStr) > 0 && plist_bytes != NULL && plist_size > 0) {
        CFDataRef data = CFDataCreateWithBytesNoCopy(alloc, (const uint8_t *)plist_bytes, (CFIndex)plist_size, kCFAllocatorNull);
        if (data != NULL) {
            CFPropertyListRef plist = VSCFPropertyListCreateFromBinaryXMLData(alloc, data);
            CFRelease(data);
            if (plist != NULL) {
                if (CFGetTypeID(plist) == CFDictionaryGetTypeID()) {
                    dict = (CFDictionaryRef)plist;
                } else {
                    CFRelease(plist);
                }
            }
        }
    }
    conn->_callback(conn, nameStr, dict, conn->_callbackInfo);
    CFRelease(nameStr);
    if (dict != NULL) {
        CFRelease(dict);
    }
    return KERN_SUCCESS;
}

struct mig_subsystem client_VSVoiceServicesClient_subsystem = {
    VoiceServicesClient_server_routine,
    0x000f54be,
    0x000f54bf,
    0x00000024,
    0,
    {
        { NULL, _XPostNotification, 4, 0, NULL, 0x00000024 }
    }
};

/* ============================================================================
 * _VSServerConnection CFType
 * ============================================================================ */

#define VS_CLIENT_RUNLOOP_MODE CFSTR("com.apple.voiceservices")

static pthread_once_t g_srv_conn_once = PTHREAD_ONCE_INIT;
static CFTypeID g_srv_conn_type_id = 0;

static pthread_mutex_t g_server_port_lock = PTHREAD_MUTEX_INITIALIZER;
static CFMachPortRef g_server_port = NULL;
static CFMutableSetRef g_server_invalidation_set = NULL;

static void vs_srv_conn_port_empty_cb(CFMachPortRef port, void *msg, CFIndex size, void *info) {
    (void)port;
    (void)msg;
    (void)size;
    (void)info;
}

static Boolean vs_srv_conn_equal(CFTypeRef a, CFTypeRef b) {
    return a == b;
}

static void vs_srv_conn_process_invalidation(void *info) {
    VSServerConnectionRef conn = (VSServerConnectionRef)info;
    if (conn != NULL && conn->_callback != NULL) {
        conn->_callback(conn, kVSServerDiedNotification, NULL, conn->_callbackInfo);
    }
}

static void vs_invalidate_single_connection_applier(const void *val, void *ctx) {
    (void)ctx;
    VSServerConnectionRef conn = (VSServerConnectionRef)val;
    if (conn == NULL) {
        return;
    }
    pthread_mutex_lock(&conn->_lock);
    if (conn->_serverPort != NULL) {
        CFRelease(conn->_serverPort);
        conn->_serverPort = NULL;
    }
    if (conn->_invalidationSource != NULL) {
        CFRunLoopSourceSignal(conn->_invalidationSource);
    }
    if (conn->_runLoop != NULL) {
        CFRunLoopWakeUp(conn->_runLoop);
    }
    pthread_mutex_unlock(&conn->_lock);
}

static void vs_server_port_invalidated(CFMachPortRef port, void *info) {
    (void)info;
    CFMutableSetRef savedSet = NULL;
    Boolean matched = false;
    pthread_mutex_lock(&g_server_port_lock);
    if (port != NULL && port == g_server_port) {
        matched = true;
        g_server_port = NULL;
        savedSet = g_server_invalidation_set;
        g_server_invalidation_set = NULL;
    }
    pthread_mutex_unlock(&g_server_port_lock);

    if (matched) {
        CFMachPortInvalidate(port);
        mach_port_t mp = (mach_port_t)CFMachPortGetPort(port);
        if (mp != MACH_PORT_NULL && mp != MACH_PORT_DEAD) {
            mach_port_deallocate(mach_task_self(), mp);
        }
        CFRelease(port);
        if (savedSet != NULL) {
            CFSetApplyFunction(savedSet, vs_invalidate_single_connection_applier, NULL);
            CFRelease(savedSet);
        }
    }
}

void _VSServerConnectionInvalidate(VSServerConnectionRef conn) {
    if (conn == NULL) {
        return;
    }
    pthread_mutex_lock(&conn->_lock);
    if (conn->_clientPort != NULL) {
        CFMachPortSetInvalidationCallBack(conn->_clientPort, NULL);
        mach_port_t mp = (mach_port_t)CFMachPortGetPort(conn->_clientPort);
        CFMachPortInvalidate(conn->_clientPort);
        if (mp != MACH_PORT_NULL && mp != MACH_PORT_DEAD) {
            mach_port_destroy(mach_task_self(), mp);
        }
        CFRelease(conn->_clientPort);
        conn->_clientPort = NULL;
    }
    if (conn->_serverPort != NULL) {
        pthread_mutex_lock(&g_server_port_lock);
        if (conn->_serverPort == g_server_port && g_server_invalidation_set != NULL) {
            CFSetRemoveValue(g_server_invalidation_set, conn);
        }
        pthread_mutex_unlock(&g_server_port_lock);
        CFRelease(conn->_serverPort);
        conn->_serverPort = NULL;
    }
    if (conn->_clientSource != NULL) {
        CFRunLoopSourceInvalidate(conn->_clientSource);
        CFRelease(conn->_clientSource);
        conn->_clientSource = NULL;
    }
    if (conn->_invalidationSource != NULL) {
        CFRunLoopSourceInvalidate(conn->_invalidationSource);
        CFRelease(conn->_invalidationSource);
        conn->_invalidationSource = NULL;
    }
    if (conn->_runLoop != NULL) {
        CFRelease(conn->_runLoop);
        conn->_runLoop = NULL;
    }
    conn->_callback = NULL;
    conn->_callbackInfo = NULL;
    pthread_mutex_unlock(&conn->_lock);
}

static void vs_srv_conn_destroy(CFTypeRef cf) {
    VSServerConnectionRef conn = (VSServerConnectionRef)cf;
    _VSServerConnectionInvalidate(conn);
    pthread_mutex_destroy(&conn->_lock);
}

static const CFRuntimeClass vs_srv_conn_class = {
    0,
    "_VSServerConnection",
    NULL,
    NULL,
    vs_srv_conn_destroy,
    vs_srv_conn_equal,
    NULL,
    NULL,
    NULL
};

static void vs_srv_conn_register(void) {
    g_srv_conn_type_id = _CFRuntimeRegisterClass(&vs_srv_conn_class);
}

CFTypeID _VSServerConnectionGetTypeID(void) {
    pthread_once(&g_srv_conn_once, vs_srv_conn_register);
    return g_srv_conn_type_id;
}

VSServerConnectionRef _VSServerConnectionCreate(CFAllocatorRef alloc, VSServerConnectionCallback cb, void *info) {
    VSServerConnectionRef conn = (VSServerConnectionRef)_CFRuntimeCreateInstance(
        alloc, _VSServerConnectionGetTypeID(), sizeof(__VSServerConnection) - sizeof(CFRuntimeBase), NULL);
    if (conn == NULL) {
        return NULL;
    }
    memset((uint8_t *)conn + sizeof(CFRuntimeBase), 0, sizeof(__VSServerConnection) - sizeof(CFRuntimeBase));
    conn->_lock = (pthread_mutex_t)PTHREAD_MUTEX_INITIALIZER;
    conn->_callback = cb;
    conn->_callbackInfo = info;

    CFRunLoopSourceContext srcCtx;
    memset(&srcCtx, 0, sizeof(srcCtx));
    srcCtx.version = 0;
    srcCtx.info = conn;
    srcCtx.perform = vs_srv_conn_process_invalidation;
    conn->_invalidationSource = CFRunLoopSourceCreate(alloc, 0, &srcCtx);

    conn->_runLoop = CFRunLoopGetCurrent();
    if (conn->_runLoop != NULL) {
        CFRetain(conn->_runLoop);
        if (conn->_invalidationSource != NULL) {
            CFRunLoopAddSource(conn->_runLoop, conn->_invalidationSource, kCFRunLoopCommonModes);
            CFRunLoopAddSource(conn->_runLoop, conn->_invalidationSource, VS_CLIENT_RUNLOOP_MODE);
        }
    }

    Boolean newServerPort = false;
    CFMachPortRef srvPort = NULL;
    pthread_mutex_lock(&g_server_port_lock);
    if (g_server_port != NULL) {
        mach_port_t mp = (mach_port_t)CFMachPortGetPort(g_server_port);
        mach_port_type_t mpt = 0;
        if (mp == MACH_PORT_NULL || mp == MACH_PORT_DEAD ||
            mach_port_type(mach_task_self(), mp, &mpt) != KERN_SUCCESS ||
            (mpt & MACH_PORT_TYPE_DEAD_NAME) != 0) {
            CFMachPortRef stale = g_server_port;
            pthread_mutex_unlock(&g_server_port_lock);
            vs_server_port_invalidated(stale, NULL);
            pthread_mutex_lock(&g_server_port_lock);
        }
    }
    if (g_server_port == NULL) {
        mach_port_t bp = MACH_PORT_NULL;
        mach_port_t looked = MACH_PORT_NULL;
        if (task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &bp) == KERN_SUCCESS &&
            bootstrap_look_up(bp, "com.apple.voiced", &looked) == KERN_SUCCESS &&
            looked != MACH_PORT_NULL) {
            CFMachPortContext mpCtx = { 0, NULL, NULL, NULL, NULL };
            Boolean shouldFree = false;
            g_server_port = CFMachPortCreateWithPort(kCFAllocatorDefault, looked, vs_srv_conn_port_empty_cb, &mpCtx, &shouldFree);
            if (g_server_port != NULL) {
                newServerPort = true;
            } else {
                mach_port_deallocate(mach_task_self(), looked);
            }
        }
    }
    if (g_server_port != NULL) {
        srvPort = (CFMachPortRef)CFRetain(g_server_port);
        if (g_server_invalidation_set == NULL) {
            g_server_invalidation_set = CFSetCreateMutable(kCFAllocatorDefault, 0, &kCFTypeSetCallBacks);
        }
        if (g_server_invalidation_set != NULL) {
            CFSetAddValue(g_server_invalidation_set, conn);
        }
    }
    pthread_mutex_unlock(&g_server_port_lock);

    if (newServerPort && srvPort != NULL) {
        CFMachPortSetInvalidationCallBack(srvPort, vs_server_port_invalidated);
    }

    CFMachPortRef cliPort = NULL;
    mach_port_t cport = MACH_PORT_NULL;
    if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &cport) == KERN_SUCCESS) {
        if (mach_port_insert_right(mach_task_self(), cport, cport, MACH_MSG_TYPE_MAKE_SEND) == KERN_SUCCESS) {
            CFMachPortContext cliCtx = { 0, conn, NULL, NULL, NULL };
            Boolean shouldFree = false;
            cliPort = CFMachPortCreateWithPort(alloc, cport, vs_srv_conn_port_empty_cb, &cliCtx, &shouldFree);
            integer_t qlimit = 0x10;
            mach_port_set_attributes(mach_task_self(), cport, MACH_PORT_LIMITS_INFO, &qlimit, 1);
            if (cliPort == NULL) {
                mach_port_destroy(mach_task_self(), cport);
            }
        } else {
            mach_port_destroy(mach_task_self(), cport);
        }
    }

    conn->_serverPort = srvPort;
    conn->_clientPort = cliPort;
    if (srvPort == NULL || cliPort == NULL) {
        _VSServerConnectionInvalidate(conn);
        CFRelease(conn);
        return NULL;
    }

    conn->_clientSource = CPCreateMIGServerSourceWithContext(
        &client_VSVoiceServicesClient_subsystem,
        (mach_port_t)CFMachPortGetPort(cliPort),
        0,
        conn);
    if (conn->_clientSource != NULL && conn->_runLoop != NULL) {
        CFRunLoopAddSource(conn->_runLoop, conn->_clientSource, kCFRunLoopCommonModes);
        CFRunLoopAddSource(conn->_runLoop, conn->_clientSource, VS_CLIENT_RUNLOOP_MODE);
    }
    return conn;
}

CFMachPortRef _VSServerConnectionCopyServerPort(VSServerConnectionRef conn) {
    if (conn == NULL) {
        return NULL;
    }
    pthread_mutex_lock(&conn->_lock);
    CFMachPortRef p = conn->_serverPort != NULL ? (CFMachPortRef)CFRetain(conn->_serverPort) : NULL;
    pthread_mutex_unlock(&conn->_lock);
    return p;
}

CFMachPortRef _VSServerConnectionCopyClientPort(VSServerConnectionRef conn) {
    if (conn == NULL) {
        return NULL;
    }
    pthread_mutex_lock(&conn->_lock);
    CFMachPortRef p = conn->_clientPort != NULL ? (CFMachPortRef)CFRetain(conn->_clientPort) : NULL;
    pthread_mutex_unlock(&conn->_lock);
    return p;
}

void _VSServerConnectionDeliverInRunLoop(VSServerConnectionRef conn) {
    if (conn == NULL) {
        return;
    }
    CFRunLoopRef cur = CFRunLoopGetCurrent();
    pthread_mutex_lock(&conn->_lock);
    if (cur != NULL && conn->_runLoop != cur) {
        if (conn->_clientSource != NULL) {
            CFRunLoopAddSource(cur, conn->_clientSource, VS_CLIENT_RUNLOOP_MODE);
        }
        if (conn->_invalidationSource != NULL) {
            CFRunLoopAddSource(cur, conn->_invalidationSource, VS_CLIENT_RUNLOOP_MODE);
        }
    }
    pthread_mutex_unlock(&conn->_lock);
}

/* ============================================================================
 * VSKeepAlive CFType
 * ============================================================================ */

static pthread_once_t g_keepalive_once = PTHREAD_ONCE_INIT;
static CFTypeID g_keepalive_type_id = 0;

static Boolean vs_keepalive_equal(CFTypeRef a, CFTypeRef b) {
    return a == b;
}

static void vs_keepalive_destroy(CFTypeRef cf) {
    VSKeepAliveRef ka = (VSKeepAliveRef)cf;
    if (ka->_connection != NULL) {
        VSKeepAliveCancel(ka);
        if (ka->_connection != NULL) {
            _VSServerConnectionInvalidate(ka->_connection);
            CFRelease(ka->_connection);
            ka->_connection = NULL;
        }
    }
}

static const CFRuntimeClass vs_keepalive_class = {
    0,
    "VSKeepAlive",
    NULL,
    NULL,
    vs_keepalive_destroy,
    vs_keepalive_equal,
    NULL,
    NULL,
    NULL
};

static void vs_keepalive_register(void) {
    g_keepalive_type_id = _CFRuntimeRegisterClass(&vs_keepalive_class);
}

static void vs_keepalive_server_cb(VSServerConnectionRef conn, CFStringRef notification, CFDictionaryRef userInfo, void *info) {
    (void)userInfo;
    VSKeepAliveRef ka = (VSKeepAliveRef)info;
    if (ka == NULL || notification == NULL) {
        return;
    }
    if (CFStringCompare(notification, kVSServerDiedNotification, 0) == kCFCompareEqualTo &&
        ka->_connection == conn) {
        CFRelease(ka->_connection);
        ka->_connection = NULL;
        if (ka->_isMaintaining) {
            ka->_isMaintaining = false;
            VSKeepAliveMaintain(ka);
        }
    }
}

VSKeepAliveRef VSKeepAliveCreate(CFAllocatorRef allocator, uint32_t activityType) {
    pthread_once(&g_keepalive_once, vs_keepalive_register);
    VSKeepAliveRef ka = (VSKeepAliveRef)_CFRuntimeCreateInstance(
        allocator, g_keepalive_type_id, sizeof(__VSKeepAlive) - sizeof(CFRuntimeBase), NULL);
    if (ka != NULL) {
        ka->_connection = NULL;
        ka->_isMaintaining = false;
        ka->_activityType = activityType;
    }
    return ka;
}

void VSKeepAliveMaintain(VSKeepAliveRef keepAlive) {
    if (keepAlive == NULL || keepAlive->_isMaintaining) {
        return;
    }
    if (keepAlive->_connection == NULL) {
        keepAlive->_connection = _VSServerConnectionCreate(CFGetAllocator(keepAlive), vs_keepalive_server_cb, keepAlive);
    }
    if (keepAlive->_connection == NULL) {
        return;
    }
    CFMachPortRef srv = _VSServerConnectionCopyServerPort(keepAlive->_connection);
    CFMachPortRef cli = _VSServerConnectionCopyClientPort(keepAlive->_connection);
    if (srv != NULL && cli != NULL) {
        kern_return_t kr = remote_VSKeepAliveMaintain((mach_port_t)CFMachPortGetPort(srv), (mach_port_t)CFMachPortGetPort(cli), keepAlive->_activityType);
        if (kr == KERN_SUCCESS) {
            keepAlive->_isMaintaining = true;
        } else {
            _VSServerConnectionInvalidate(keepAlive->_connection);
            CFRelease(keepAlive->_connection);
            keepAlive->_connection = NULL;
        }
    }
    if (srv != NULL) CFRelease(srv);
    if (cli != NULL) CFRelease(cli);
}

void VSKeepAliveCancel(VSKeepAliveRef keepAlive) {
    if (keepAlive == NULL || !keepAlive->_isMaintaining) {
        return;
    }
    if (keepAlive->_connection != NULL) {
        CFMachPortRef srv = _VSServerConnectionCopyServerPort(keepAlive->_connection);
        CFMachPortRef cli = _VSServerConnectionCopyClientPort(keepAlive->_connection);
        if (srv != NULL && cli != NULL) {
            (void)remote_VSKeepAliveCancel((mach_port_t)CFMachPortGetPort(srv), (mach_port_t)CFMachPortGetPort(cli));
        }
        if (srv != NULL) CFRelease(srv);
        if (cli != NULL) CFRelease(cli);
        _VSServerConnectionInvalidate(keepAlive->_connection);
        CFRelease(keepAlive->_connection);
        keepAlive->_connection = NULL;
    }
    keepAlive->_isMaintaining = false;
}
