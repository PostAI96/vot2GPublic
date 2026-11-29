#include "AXRuntimeInternal.h"

#define AX_CLIENT_BASE_ID 860002 /* 0xd1f62 */
#define AX_CLIENT_END_ID  860018 /* 0xd1f72 */
#define AX_SERVER_BASE_ID 870002 /* 0xd4672 */
#define AX_SERVER_END_ID  870004 /* 0xd4674 */

static inline uint32_t _bswap32(uint32_t v) {
    return (v << 24) | ((v << 8) & 0x00ff0000U) | ((v >> 8) & 0x0000ff00U) | (v >> 24);
}

static inline uint64_t _bswap64(uint64_t v) {
    return ((uint64_t)_bswap32((uint32_t)v) << 32) | (uint64_t)_bswap32((uint32_t)(v >> 32));
}

static uint32_t _migMachRpc(mach_msg_header_t *msg, mach_msg_size_t sendSize, mach_msg_size_t rcvMax, mach_msg_timeout_t timeout) {
    msg->msgh_local_port = mig_get_reply_port();
    mach_msg_return_t mr = mach_msg(
        msg,
        MACH_SEND_MSG | MACH_RCV_MSG | MACH_SEND_TIMEOUT | MACH_RCV_TIMEOUT,
        sendSize,
        rcvMax,
        msg->msgh_local_port,
        timeout,
        0
    );
    if (mr != MACH_MSG_SUCCESS) {
        if (mr == MACH_RCV_TIMED_OUT || mr == MACH_RCV_INTERRUPTED || mr == MACH_RCV_PORT_CHANGED ||
            mr == MACH_SEND_INVALID_NOTIFY || mr == MACH_RCV_INVALID_NOTIFY || mr == 0x10004002 || mr == 0x10004003) {
            mig_dealloc_reply_port(msg->msgh_local_port);
        } else {
            mig_put_reply_port(msg->msgh_local_port);
        }
    }
    return (uint32_t)mr;
}

static int _validateSecurityTrailer(mach_msg_header_t *req, uid_t *outUid, gid_t *outGid) {
    uint32_t aligned = (req->msgh_size + 3U) & ~3U;
    const mach_msg_security_trailer_t *tr = (const mach_msg_security_trailer_t *)((const uint8_t *)req + aligned);
    if (tr->msgh_trailer_type != 0) {
        return 0;
    }
    if (tr->msgh_trailer_size < 8) {
        return 0;
    }
    *outUid = tr->msgh_sender.val[0];
    *outGid = tr->msgh_sender.val[1];
    return 1;
}

static void _setErrorReply(mach_msg_header_t *outHead, kern_return_t code) {
    mig_reply_error_t *rep = (mig_reply_error_t *)outHead;
    rep->NDR = NDR_record;
    rep->RetCode = code;
    rep->Head.msgh_size = 0x24;
}

/* =========================================================================
 * Common wire structures (explicitly packed at 4-byte MIG offsets)
 * ========================================================================= */

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    uint32_t pid;
    uint32_t uidLo;
    uint32_t uidHi;
} AXReqNoArg; /* 0x2c */

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    uint32_t pid;
    uint32_t uidLo;
    uint32_t uidHi;
    uint32_t arg1;
} AXReqOneArg; /* 0x30 */

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    uint32_t pid;
    uint32_t uidLo;
    uint32_t uidHi;
    uint32_t arg1;
    uint32_t arg2;
} AXReqTwoArg; /* 0x34 */

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    uint32_t pid;
    uint32_t uidLo;
    uint32_t uidHi;
    uint32_t arg1;
    uint32_t arg2;
    uint32_t arg3;
} AXReqThreeArg; /* 0x38 */

typedef struct {
    mach_msg_header_t Head;
    mach_msg_body_t Body;
    mach_msg_ool_descriptor_t ool;
    NDR_record_t NDR;
    uint32_t pid;
    uint32_t uidLo;
    uint32_t uidHi;
    uint32_t arg1;
    uint32_t inlineLen;
    uint8_t inlineData[4104]; /* inline + aligned trailing oolLen (+4B) */
} AXReqAttrOOL; /* header up to inlineData = 0x44; total = alignedLen + 0x48 */

typedef struct {
    mach_msg_header_t Head;
    mach_msg_body_t Body;
    mach_msg_ool_descriptor_t ool;
    NDR_record_t NDR;
    uint32_t pid;
    uint32_t uidLo;
    uint32_t uidHi;
    uint32_t inlineLen;
    uint8_t inlineData[4108]; /* inline + aligned trailing oolLen + options */
} AXReqMultiAttrOOL; /* header up to inlineData = 0x40; total = alignedLen + 0x48 */

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    kern_return_t RetCode;
    uint32_t out1;
} AXRepOneOut; /* 0x28 */

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    kern_return_t RetCode;
    uint32_t out1;
    uint32_t out2;
} AXRepTwoOut; /* 0x2c */

typedef struct {
    mach_msg_header_t Head;
    mach_msg_body_t Body;
    mach_msg_ool_descriptor_t ool;
    NDR_record_t NDR;
    uint32_t inlineLen;
    uint8_t inlineData[4104]; /* inline + trailing oolLen + outErr */
} AXRepDataOOL; /* max recv size 0x1044; max actual msg size 0x103c */

typedef struct {
    mach_msg_header_t Head;
    mach_msg_body_t Body;
    mach_msg_port_descriptor_t port;
    NDR_record_t NDR;
    uint32_t pid;
    uint32_t uidLo;
    uint32_t uidHi;
    uint32_t notification;
    uint32_t registerDeadName;
    uint32_t refcon;
} AXReqNotifPort; /* Remove = 0x40, Add = 0x48 */

typedef struct {
    mach_msg_header_t Head;
    NDR_record_t NDR;
    kern_return_t RetCode;
    uint32_t outPid;
    uint32_t outUidLo;
    uint32_t outUidHi;
    uint32_t outLen;
    uint8_t buf[1028]; /* unused buf + outErr */
} AXRepElementAtPos;

typedef struct {
    mach_msg_header_t Head;
    mach_msg_body_t Body;
    mach_msg_ool_descriptor_t ool;
    NDR_record_t NDR;
    uint32_t pid;
    uint32_t uidLo;
    uint32_t uidHi;
    uint32_t notification;
    uint32_t inlineLen;
    uint8_t inlineData[4108]; /* inline + oolLen + refcon */
} AXReqPostNotif; /* total = alignedLen + 0x4c */

typedef struct {
    mach_msg_header_t Head;
    mach_msg_body_t Body;
    mach_msg_ool_descriptor_t ool;
    NDR_record_t NDR;
    uint32_t notification;
    uint32_t inlineLen;
    uint8_t inlineData[4104]; /* inline + oolLen */
} AXReqBroadcastNotif; /* total = alignedLen + 0x3c */

_Static_assert(sizeof(AXReqNoArg) == 0x2c, "AXReqNoArg size mismatch");
_Static_assert(sizeof(AXReqOneArg) == 0x30, "AXReqOneArg size mismatch");
_Static_assert(sizeof(AXReqTwoArg) == 0x34, "AXReqTwoArg size mismatch");
_Static_assert(sizeof(AXReqThreeArg) == 0x38, "AXReqThreeArg size mismatch");
_Static_assert(offsetof(AXReqAttrOOL, inlineData) == 0x44, "AXReqAttrOOL inlineData mismatch");
_Static_assert(offsetof(AXReqMultiAttrOOL, inlineData) == 0x40, "AXReqMultiAttrOOL inlineData mismatch");
_Static_assert(sizeof(AXRepOneOut) == 0x28, "AXRepOneOut size mismatch");
_Static_assert(sizeof(AXRepTwoOut) == 0x2c, "AXRepTwoOut size mismatch");
_Static_assert(offsetof(AXRepDataOOL, inlineData) == 0x34, "AXRepDataOOL inlineData mismatch");
_Static_assert(offsetof(AXReqNotifPort, registerDeadName) == 0x40, "AXReqNotifPort offset mismatch");
_Static_assert(sizeof(AXReqNotifPort) == 0x48, "AXReqNotifPort size mismatch");
_Static_assert(offsetof(AXRepElementAtPos, buf) == 0x34, "AXRepElementAtPos buf offset mismatch");
_Static_assert(offsetof(AXReqPostNotif, inlineData) == 0x44, "AXReqPostNotif inlineData mismatch");
_Static_assert(offsetof(AXReqBroadcastNotif, inlineData) == 0x38, "AXReqBroadcastNotif inlineData mismatch");

static uint32_t _parseOOLReply(AXRepDataOOL *rep, mach_msg_id_t expectedReplyId, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr) {
    if (rep->Head.msgh_id != expectedReplyId) {
        return (rep->Head.msgh_id == MACH_NOTIFY_SEND_ONCE) ? (uint32_t)MIG_SERVER_DIED : (uint32_t)MIG_REPLY_MISMATCH;
    }
    if ((int32_t)rep->Head.msgh_bits < 0) {
        if (rep->Body.msgh_descriptor_count != 1 || rep->Head.msgh_size < 0x3c || rep->Head.msgh_size > 0x103c ||
            rep->ool.type != MACH_MSG_OOL_DESCRIPTOR) {
            return (uint32_t)MIG_TYPE_ERROR;
        }
        Boolean swap = (rep->NDR.int_rep != NDR_record.int_rep);
        if (swap) {
            rep->inlineLen = _bswap32(rep->inlineLen);
        }
        uint32_t aligned = (rep->inlineLen + 3U) & ~3U;
        if (aligned + 0x3c != rep->Head.msgh_size) {
            return (uint32_t)MIG_TYPE_ERROR;
        }
        uint32_t trailOOLSize;
        AXError trailErr;
        bcopy(rep->inlineData + aligned, &trailOOLSize, 4);
        bcopy(rep->inlineData + aligned + 4, &trailErr, 4);
        if (swap) {
            trailOOLSize = _bswap32(trailOOLSize);
            trailErr = (AXError)_bswap32((uint32_t)trailErr);
        }
        if (rep->inlineLen > 0x1000) {
            bcopy(rep->inlineData, outData, 0x1000);
            *outLen = rep->inlineLen;
            return (uint32_t)MIG_ARRAY_TOO_LARGE;
        }
        bcopy(rep->inlineData, outData, rep->inlineLen);
        *outLen = rep->inlineLen;
        *outOOLAddr = (vm_address_t)(uintptr_t)rep->ool.address;
        *outOOLSize = trailOOLSize;
        *outErr = trailErr;
        return 0;
    }

    mig_reply_error_t *errRep = (mig_reply_error_t *)rep;
    if (rep->Head.msgh_size != 0x24 || errRep->RetCode == 0) {
        return (uint32_t)MIG_TYPE_ERROR;
    }
    if (errRep->NDR.int_rep != NDR_record.int_rep) {
        return _bswap32((uint32_t)errRep->RetCode);
    }
    return (uint32_t)errRep->RetCode;
}

static void _buildOOLReply(AXRepDataOOL *rep, uint32_t aligned, vm_address_t oolAddr, uint32_t oolSize, AXError axErr) {
    rep->Body.msgh_descriptor_count = 1;
    rep->ool.address = (void *)(uintptr_t)oolAddr;
    rep->ool.size = oolSize;
    rep->ool.deallocate = 1;
    rep->ool.copy = MACH_MSG_VIRTUAL_COPY;
    rep->ool.pad1 = 0;
    rep->ool.type = MACH_MSG_OOL_DESCRIPTOR;
    rep->NDR = NDR_record;
    rep->Head.msgh_size = aligned + 0x3c;
    rep->Head.msgh_bits |= MACH_MSGH_BITS_COMPLEX;
    bcopy(&oolSize, rep->inlineData + aligned, 4);
    bcopy(&axErr, rep->inlineData + aligned + 4, 4);
}

/* =========================================================================
 * Client MIG stubs (16 client routines + 2 notification routines)
 * ========================================================================= */

uint32_t _AXMIGCopyAttributeNames(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr) {
    union { AXReqNoArg req; AXRepDataOOL rep; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 0;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqNoArg), 0x1044, timeout);
    if (mr != 0) return mr;
    return _parseOOLReply(&msg.rep, AX_CLIENT_BASE_ID + 100, outData, outLen, outOOLAddr, outOOLSize, outErr);
}

uint32_t _AXMIGCopyAttributeValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr) {
    union { AXReqOneArg req; AXRepDataOOL rep; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 1;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.arg1 = attr;
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqOneArg), 0x1044, timeout);
    if (mr != 0) return mr;
    return _parseOOLReply(&msg.rep, AX_CLIENT_BASE_ID + 101, outData, outLen, outOOLAddr, outOOLSize, outErr);
}

uint32_t _AXMIGGetAttributeValueCount(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, CFIndex *outCount, AXError *outErr) {
    union { AXReqOneArg req; AXRepTwoOut rep; uint8_t pad[0x34]; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 2;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.arg1 = attr;
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqOneArg), 0x34, timeout);
    if (mr != 0) return mr;
    if (msg.rep.Head.msgh_id != AX_CLIENT_BASE_ID + 102) {
        return (msg.rep.Head.msgh_id == MACH_NOTIFY_SEND_ONCE) ? (uint32_t)MIG_SERVER_DIED : (uint32_t)MIG_REPLY_MISMATCH;
    }
    if ((int32_t)msg.rep.Head.msgh_bits < 0) return (uint32_t)MIG_TYPE_ERROR;
    Boolean swap = (msg.rep.NDR.int_rep != NDR_record.int_rep);
    if (msg.rep.Head.msgh_size == 0x2c && msg.rep.RetCode == 0) {
        uint32_t c = msg.rep.out1, e = msg.rep.out2;
        if (swap) { c = _bswap32(c); e = _bswap32(e); }
        *outCount = (CFIndex)c;
        *outErr = (AXError)e;
        return 0;
    }
    if (msg.rep.Head.msgh_size == 0x24 && msg.rep.RetCode != 0) {
        return swap ? _bswap32((uint32_t)msg.rep.RetCode) : (uint32_t)msg.rep.RetCode;
    }
    return (uint32_t)MIG_TYPE_ERROR;
}

uint32_t _AXMIGCopyAttributeValues(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, uint32_t start, uint32_t maxCount, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr) {
    union { AXReqThreeArg req; AXRepDataOOL rep; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 3;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.arg1 = attr;
    msg.req.arg2 = start;
    msg.req.arg3 = maxCount;
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqThreeArg), 0x1044, timeout);
    if (mr != 0) return mr;
    return _parseOOLReply(&msg.rep, AX_CLIENT_BASE_ID + 103, outData, outLen, outOOLAddr, outOOLSize, outErr);
}

uint32_t _AXMIGIsAttributeSettable(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, uint32_t *outSettable, AXError *outErr) {
    union { AXReqOneArg req; AXRepTwoOut rep; uint8_t pad[0x34]; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 4;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.arg1 = attr;
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqOneArg), 0x34, timeout);
    if (mr != 0) return mr;
    if (msg.rep.Head.msgh_id != AX_CLIENT_BASE_ID + 104) {
        return (msg.rep.Head.msgh_id == MACH_NOTIFY_SEND_ONCE) ? (uint32_t)MIG_SERVER_DIED : (uint32_t)MIG_REPLY_MISMATCH;
    }
    if ((int32_t)msg.rep.Head.msgh_bits < 0) return (uint32_t)MIG_TYPE_ERROR;
    Boolean swap = (msg.rep.NDR.int_rep != NDR_record.int_rep);
    if (msg.rep.Head.msgh_size == 0x2c && msg.rep.RetCode == 0) {
        uint32_t s = msg.rep.out1, e = msg.rep.out2;
        if (swap) { s = _bswap32(s); e = _bswap32(e); }
        *outSettable = s;
        *outErr = (AXError)e;
        return 0;
    }
    if (msg.rep.Head.msgh_size == 0x24 && msg.rep.RetCode != 0) {
        return swap ? _bswap32((uint32_t)msg.rep.RetCode) : (uint32_t)msg.rep.RetCode;
    }
    return (uint32_t)MIG_TYPE_ERROR;
}

static uint32_t _migClientAttrWithValue(mach_msg_id_t reqId, mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attrOrAction, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr) {
    if (inLen > 0x1000) return (uint32_t)MIG_ARRAY_TOO_LARGE;
    union { AXReqAttrOOL req; AXRepOneOut rep; uint8_t pad[0x30]; } msg;
    msg.req.Head.msgh_bits = 0x80001513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = reqId;
    msg.req.Body.msgh_descriptor_count = 1;
    msg.req.ool.address = (void *)(uintptr_t)inOOLAddr;
    msg.req.ool.size = inOOLSize;
    msg.req.ool.deallocate = 0;
    msg.req.ool.copy = MACH_MSG_VIRTUAL_COPY;
    msg.req.ool.pad1 = 0;
    msg.req.ool.type = MACH_MSG_OOL_DESCRIPTOR;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.arg1 = attrOrAction;
    msg.req.inlineLen = inLen;
    if (inLen > 0) bcopy(inData, msg.req.inlineData, inLen);
    uint32_t aligned = (inLen + 3U) & ~3U;
    bcopy(&inOOLSize, msg.req.inlineData + aligned, 4);

    msg.req.Head.msgh_local_port = mig_get_reply_port();
    mach_msg_return_t mr = mach_msg(
        &msg.req.Head,
        MACH_SEND_MSG | MACH_RCV_MSG | MACH_SEND_TIMEOUT | MACH_RCV_TIMEOUT,
        aligned + 0x48,
        0x30,
        msg.req.Head.msgh_local_port,
        timeout,
        0
    );
    if (mr == MACH_SEND_TIMED_OUT) {
        if ((vm_address_t)(uintptr_t)msg.req.ool.address != inOOLAddr) {
            mig_deallocate((vm_address_t)(uintptr_t)msg.req.ool.address, inOOLSize);
        }
        mig_put_reply_port(msg.req.Head.msgh_local_port);
        return (uint32_t)mr;
    }
    if (mr != MACH_MSG_SUCCESS) {
        if (mr == MACH_RCV_TIMED_OUT || mr == MACH_RCV_INTERRUPTED || mr == MACH_RCV_PORT_CHANGED ||
            mr == MACH_SEND_INVALID_NOTIFY || mr == MACH_RCV_INVALID_NOTIFY || mr == 0x10004002 || mr == 0x10004003) {
            mig_dealloc_reply_port(msg.req.Head.msgh_local_port);
        } else {
            mig_put_reply_port(msg.req.Head.msgh_local_port);
        }
        return (uint32_t)mr;
    }
    if (msg.rep.Head.msgh_id != reqId + 100) {
        return (msg.rep.Head.msgh_id == MACH_NOTIFY_SEND_ONCE) ? (uint32_t)MIG_SERVER_DIED : (uint32_t)MIG_REPLY_MISMATCH;
    }
    if ((int32_t)msg.rep.Head.msgh_bits < 0) return (uint32_t)MIG_TYPE_ERROR;
    Boolean swap = (msg.rep.NDR.int_rep != NDR_record.int_rep);
    if (msg.rep.Head.msgh_size == 0x28 && msg.rep.RetCode == 0) {
        uint32_t e = msg.rep.out1;
        if (swap) e = _bswap32(e);
        *outErr = (AXError)e;
        return 0;
    }
    if (msg.rep.Head.msgh_size == 0x24 && msg.rep.RetCode != 0) {
        return swap ? _bswap32((uint32_t)msg.rep.RetCode) : (uint32_t)msg.rep.RetCode;
    }
    return (uint32_t)MIG_TYPE_ERROR;
}

uint32_t _AXMIGSetAttributeValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr) {
    return _migClientAttrWithValue(AX_CLIENT_BASE_ID + 5, serverPort, timeout, pid, uid, attr, inData, inLen, inOOLAddr, inOOLSize, outErr);
}

uint32_t _AXMIGCopyActionNames(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr) {
    union { AXReqNoArg req; AXRepDataOOL rep; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 6;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqNoArg), 0x1044, timeout);
    if (mr != 0) return mr;
    return _parseOOLReply(&msg.rep, AX_CLIENT_BASE_ID + 106, outData, outLen, outOOLAddr, outOOLSize, outErr);
}

uint32_t _AXMIGCopyActionDescription(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t action, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr) {
    union { AXReqOneArg req; AXRepDataOOL rep; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 7;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.arg1 = action;
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqOneArg), 0x1044, timeout);
    if (mr != 0) return mr;
    return _parseOOLReply(&msg.rep, AX_CLIENT_BASE_ID + 107, outData, outLen, outOOLAddr, outOOLSize, outErr);
}

uint32_t _AXMIGPerformAction(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t action, AXError *outErr) {
    union { AXReqOneArg req; AXRepOneOut rep; uint8_t pad[0x30]; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 8;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.arg1 = action;
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqOneArg), 0x30, timeout);
    if (mr != 0) return mr;
    if (msg.rep.Head.msgh_id != AX_CLIENT_BASE_ID + 108) {
        return (msg.rep.Head.msgh_id == MACH_NOTIFY_SEND_ONCE) ? (uint32_t)MIG_SERVER_DIED : (uint32_t)MIG_REPLY_MISMATCH;
    }
    if ((int32_t)msg.rep.Head.msgh_bits < 0) return (uint32_t)MIG_TYPE_ERROR;
    Boolean swap = (msg.rep.NDR.int_rep != NDR_record.int_rep);
    if (msg.rep.Head.msgh_size == 0x28 && msg.rep.RetCode == 0) {
        uint32_t e = msg.rep.out1;
        if (swap) e = _bswap32(e);
        *outErr = (AXError)e;
        return 0;
    }
    if (msg.rep.Head.msgh_size == 0x24 && msg.rep.RetCode != 0) {
        return swap ? _bswap32((uint32_t)msg.rep.RetCode) : (uint32_t)msg.rep.RetCode;
    }
    return (uint32_t)MIG_TYPE_ERROR;
}

uint32_t _AXMIGPerformActionWithValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t action, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr) {
    return _migClientAttrWithValue(AX_CLIENT_BASE_ID + 9, serverPort, timeout, pid, uid, action, inData, inLen, inOOLAddr, inOOLSize, outErr);
}

uint32_t _AXMIGCopyElementAtPosition(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t xBits, uint32_t yBits, uint32_t *outPid, uint64_t *outUid, void *outUnusedBuf, uint32_t *outUnusedLen, AXError *outErr) {
    union { AXReqTwoArg req; AXRepElementAtPos rep; uint8_t pad[0x440]; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 10;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.arg1 = xBits;
    msg.req.arg2 = yBits;
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqTwoArg), 0x440, timeout);
    if (mr != 0) return mr;
    if (msg.rep.Head.msgh_id != AX_CLIENT_BASE_ID + 110) {
        return (msg.rep.Head.msgh_id == MACH_NOTIFY_SEND_ONCE) ? (uint32_t)MIG_SERVER_DIED : (uint32_t)MIG_REPLY_MISMATCH;
    }
    if ((int32_t)msg.rep.Head.msgh_bits < 0) return (uint32_t)MIG_TYPE_ERROR;
    Boolean swap = (msg.rep.NDR.int_rep != NDR_record.int_rep);
    if (msg.rep.Head.msgh_size - 0x38 < 0x401U && msg.rep.RetCode == 0) {
        uint32_t len = swap ? _bswap32(msg.rep.outLen) : msg.rep.outLen;
        uint32_t aligned = (len + 3U) & ~3U;
        if (aligned + 0x38 != msg.rep.Head.msgh_size) return (uint32_t)MIG_TYPE_ERROR;
        uint32_t opid = msg.rep.outPid;
        uint32_t uLo = msg.rep.outUidLo;
        uint32_t uHi = msg.rep.outUidHi;
        AXError err;
        bcopy(msg.rep.buf + aligned, &err, 4);
        if (swap) {
            opid = _bswap32(opid);
            uLo = _bswap32(uLo);
            uHi = _bswap32(uHi);
            err = (AXError)_bswap32((uint32_t)err);
        }
        *outPid = opid;
        *outUid = ((uint64_t)uHi << 32) | (uint64_t)uLo;
        if (len > 0x400) {
            bcopy(msg.rep.buf, outUnusedBuf, 0x400);
            *outUnusedLen = len;
            return (uint32_t)MIG_ARRAY_TOO_LARGE;
        }
        if (len > 0) bcopy(msg.rep.buf, outUnusedBuf, len);
        *outUnusedLen = len;
        *outErr = err;
        return 0;
    }
    if (msg.rep.Head.msgh_size == 0x24 && msg.rep.RetCode != 0) {
        return swap ? _bswap32((uint32_t)msg.rep.RetCode) : (uint32_t)msg.rep.RetCode;
    }
    return (uint32_t)MIG_TYPE_ERROR;
}

uint32_t _AXMIGAddNotification(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t notification, mach_port_t obsPort, uint32_t registerDeadName, uint32_t refcon, AXError *outErr) {
    union { AXReqNotifPort req; AXRepOneOut rep; uint8_t pad[0x30]; } msg;
    memset(&msg.req, 0, sizeof(msg.req));
    msg.req.Head.msgh_bits = 0x80001513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 11;
    msg.req.Body.msgh_descriptor_count = 1;
    msg.req.port.name = obsPort;
    msg.req.port.disposition = MACH_MSG_TYPE_COPY_SEND;
    msg.req.port.type = MACH_MSG_PORT_DESCRIPTOR;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.notification = notification;
    msg.req.registerDeadName = registerDeadName;
    msg.req.refcon = refcon;
    uint32_t mr = _migMachRpc(&msg.req.Head, 0x48, 0x30, timeout);
    if (mr != 0) return mr;
    if (msg.rep.Head.msgh_id != AX_CLIENT_BASE_ID + 111) {
        return (msg.rep.Head.msgh_id == MACH_NOTIFY_SEND_ONCE) ? (uint32_t)MIG_SERVER_DIED : (uint32_t)MIG_REPLY_MISMATCH;
    }
    if ((int32_t)msg.rep.Head.msgh_bits < 0) return (uint32_t)MIG_TYPE_ERROR;
    Boolean swap = (msg.rep.NDR.int_rep != NDR_record.int_rep);
    if (msg.rep.Head.msgh_size == 0x28 && msg.rep.RetCode == 0) {
        uint32_t e = msg.rep.out1;
        if (swap) e = _bswap32(e);
        *outErr = (AXError)e;
        return 0;
    }
    if (msg.rep.Head.msgh_size == 0x24 && msg.rep.RetCode != 0) {
        return swap ? _bswap32((uint32_t)msg.rep.RetCode) : (uint32_t)msg.rep.RetCode;
    }
    return (uint32_t)MIG_TYPE_ERROR;
}

uint32_t _AXMIGRemoveNotification(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t notification, mach_port_t obsPort, AXError *outErr) {
    union { AXReqNotifPort req; AXRepOneOut rep; uint8_t pad[0x30]; } msg;
    memset(&msg.req, 0, sizeof(msg.req));
    msg.req.Head.msgh_bits = 0x80001513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 12;
    msg.req.Body.msgh_descriptor_count = 1;
    msg.req.port.name = obsPort;
    msg.req.port.disposition = MACH_MSG_TYPE_COPY_SEND;
    msg.req.port.type = MACH_MSG_PORT_DESCRIPTOR;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.notification = notification;
    uint32_t mr = _migMachRpc(&msg.req.Head, 0x40, 0x30, timeout);
    if (mr != 0) return mr;
    if (msg.rep.Head.msgh_id != AX_CLIENT_BASE_ID + 112) {
        return (msg.rep.Head.msgh_id == MACH_NOTIFY_SEND_ONCE) ? (uint32_t)MIG_SERVER_DIED : (uint32_t)MIG_REPLY_MISMATCH;
    }
    if ((int32_t)msg.rep.Head.msgh_bits < 0) return (uint32_t)MIG_TYPE_ERROR;
    Boolean swap = (msg.rep.NDR.int_rep != NDR_record.int_rep);
    if (msg.rep.Head.msgh_size == 0x28 && msg.rep.RetCode == 0) {
        uint32_t e = msg.rep.out1;
        if (swap) e = _bswap32(e);
        *outErr = (AXError)e;
        return 0;
    }
    if (msg.rep.Head.msgh_size == 0x24 && msg.rep.RetCode != 0) {
        return swap ? _bswap32((uint32_t)msg.rep.RetCode) : (uint32_t)msg.rep.RetCode;
    }
    return (uint32_t)MIG_TYPE_ERROR;
}

uint32_t _AXMIGCopyParameterizedAttributeNames(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr) {
    union { AXReqNoArg req; AXRepDataOOL rep; } msg;
    msg.req.Head.msgh_bits = 0x1513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 13;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    uint32_t mr = _migMachRpc(&msg.req.Head, sizeof(AXReqNoArg), 0x1044, timeout);
    if (mr != 0) return mr;
    return _parseOOLReply(&msg.rep, AX_CLIENT_BASE_ID + 113, outData, outLen, outOOLAddr, outOOLSize, outErr);
}

uint32_t _AXMIGCopyParameterizedAttributeValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr) {
    if (inLen > 0x1000) return (uint32_t)MIG_ARRAY_TOO_LARGE;
    union { AXReqAttrOOL req; AXRepDataOOL rep; } msg;
    msg.req.Head.msgh_bits = 0x80001513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 14;
    msg.req.Body.msgh_descriptor_count = 1;
    msg.req.ool.address = (void *)(uintptr_t)inOOLAddr;
    msg.req.ool.size = inOOLSize;
    msg.req.ool.deallocate = 0;
    msg.req.ool.copy = MACH_MSG_VIRTUAL_COPY;
    msg.req.ool.pad1 = 0;
    msg.req.ool.type = MACH_MSG_OOL_DESCRIPTOR;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.arg1 = attr;
    msg.req.inlineLen = inLen;
    if (inLen > 0) bcopy(inData, msg.req.inlineData, inLen);
    uint32_t aligned = (inLen + 3U) & ~3U;
    bcopy(&inOOLSize, msg.req.inlineData + aligned, 4);

    uint32_t mr = _migMachRpc(&msg.req.Head, aligned + 0x48, 0x1044, timeout);
    if (mr == MACH_SEND_TIMED_OUT && (vm_address_t)(uintptr_t)msg.req.ool.address != inOOLAddr) {
        mig_deallocate((vm_address_t)(uintptr_t)msg.req.ool.address, inOOLSize);
    }
    if (mr != 0) return mr;
    return _parseOOLReply(&msg.rep, AX_CLIENT_BASE_ID + 114, outData, outLen, outOOLAddr, outOOLSize, outErr);
}

uint32_t _AXMIGCopyMultipleAttributeValues(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, uint32_t options, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr) {
    if (inLen > 0x1000) return (uint32_t)MIG_ARRAY_TOO_LARGE;
    union { AXReqMultiAttrOOL req; AXRepDataOOL rep; } msg;
    msg.req.Head.msgh_bits = 0x80001513U;
    msg.req.Head.msgh_remote_port = serverPort;
    msg.req.Head.msgh_id = AX_CLIENT_BASE_ID + 15;
    msg.req.Body.msgh_descriptor_count = 1;
    msg.req.ool.address = (void *)(uintptr_t)inOOLAddr;
    msg.req.ool.size = inOOLSize;
    msg.req.ool.deallocate = 0;
    msg.req.ool.copy = MACH_MSG_VIRTUAL_COPY;
    msg.req.ool.pad1 = 0;
    msg.req.ool.type = MACH_MSG_OOL_DESCRIPTOR;
    msg.req.NDR = NDR_record;
    msg.req.pid = pid;
    msg.req.uidLo = (uint32_t)uid;
    msg.req.uidHi = (uint32_t)(uid >> 32);
    msg.req.inlineLen = inLen;
    if (inLen > 0) bcopy(inData, msg.req.inlineData, inLen);
    uint32_t aligned = (inLen + 3U) & ~3U;
    bcopy(&inOOLSize, msg.req.inlineData + aligned, 4);
    bcopy(&options, msg.req.inlineData + aligned + 4, 4);

    uint32_t mr = _migMachRpc(&msg.req.Head, aligned + 0x48, 0x1044, timeout);
    if (mr == MACH_SEND_TIMED_OUT && (vm_address_t)(uintptr_t)msg.req.ool.address != inOOLAddr) {
        mig_deallocate((vm_address_t)(uintptr_t)msg.req.ool.address, inOOLSize);
    }
    if (mr != 0) return mr;
    return _parseOOLReply(&msg.rep, AX_CLIENT_BASE_ID + 115, outData, outLen, outOOLAddr, outOOLSize, outErr);
}

mach_msg_return_t _XMIGPostNotification(mach_port_t port, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t notification, const void *inlineData, uint32_t inlineLen, vm_address_t oolData, uint32_t oolLen, uint32_t refcon) {
    if (inlineLen > 0x1000) return MIG_ARRAY_TOO_LARGE;
    AXReqPostNotif msg;
    msg.Head.msgh_bits = 0x80000013U;
    msg.Head.msgh_remote_port = port;
    msg.Head.msgh_local_port = 0;
    msg.Head.msgh_reserved = 0;
    msg.Head.msgh_id = AX_SERVER_BASE_ID + 0;
    msg.Body.msgh_descriptor_count = 1;
    msg.ool.address = (void *)(uintptr_t)oolData;
    msg.ool.size = oolLen;
    msg.ool.deallocate = 0;
    msg.ool.copy = MACH_MSG_VIRTUAL_COPY;
    msg.ool.pad1 = 0;
    msg.ool.type = MACH_MSG_OOL_DESCRIPTOR;
    msg.NDR = NDR_record;
    msg.pid = pid;
    msg.uidLo = (uint32_t)uid;
    msg.uidHi = (uint32_t)(uid >> 32);
    msg.notification = notification;
    msg.inlineLen = inlineLen;
    if (inlineLen > 0) bcopy(inlineData, msg.inlineData, inlineLen);
    uint32_t aligned = (inlineLen + 3U) & ~3U;
    bcopy(&oolLen, msg.inlineData + aligned, 4);
    bcopy(&refcon, msg.inlineData + aligned + 4, 4);

    mach_msg_return_t mr = mach_msg(&msg.Head, MACH_SEND_MSG | MACH_SEND_TIMEOUT, aligned + 0x4c, 0, 0, timeout, 0);
    if (mr == MACH_SEND_TIMED_OUT && (vm_address_t)(uintptr_t)msg.ool.address != oolData) {
        mig_deallocate((vm_address_t)(uintptr_t)msg.ool.address, oolLen);
    }
    return mr;
}

mach_msg_return_t _XMIGBroadcastNotification(mach_port_t port, mach_msg_timeout_t timeout, uint32_t notification, const void *inlineData, uint32_t inlineLen, vm_address_t oolData, uint32_t oolLen) {
    if (inlineLen > 0x1000) return MIG_ARRAY_TOO_LARGE;
    AXReqBroadcastNotif msg;
    msg.Head.msgh_bits = 0x80000013U;
    msg.Head.msgh_remote_port = port;
    msg.Head.msgh_local_port = 0;
    msg.Head.msgh_reserved = 0;
    msg.Head.msgh_id = AX_SERVER_BASE_ID + 1;
    msg.Body.msgh_descriptor_count = 1;
    msg.ool.address = (void *)(uintptr_t)oolData;
    msg.ool.size = oolLen;
    msg.ool.deallocate = 0;
    msg.ool.copy = MACH_MSG_VIRTUAL_COPY;
    msg.ool.pad1 = 0;
    msg.ool.type = MACH_MSG_OOL_DESCRIPTOR;
    msg.NDR = NDR_record;
    msg.notification = notification;
    msg.inlineLen = inlineLen;
    if (inlineLen > 0) bcopy(inlineData, msg.inlineData, inlineLen);
    uint32_t aligned = (inlineLen + 3U) & ~3U;
    bcopy(&oolLen, msg.inlineData + aligned, 4);

    mach_msg_return_t mr = mach_msg(&msg.Head, MACH_SEND_MSG | MACH_SEND_TIMEOUT, aligned + 0x3c, 0, 0, timeout, 0);
    if (mr == MACH_SEND_TIMED_OUT && (vm_address_t)(uintptr_t)msg.ool.address != oolData) {
        mig_deallocate((vm_address_t)(uintptr_t)msg.ool.address, oolLen);
    }
    return mr;
}

/* =========================================================================
 * Server MIG demux stubs (16 client handlers + 2 server notification handlers)
 * ========================================================================= */

static void _XCopyAttributeNames(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqNoArg *req = (AXReqNoArg *)InHeadP;
    AXRepDataOOL *rep = (AXRepDataOOL *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqNoArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;
    rep->inlineLen = 0x1000;
    kern_return_t kr = _AXXMIGCopyAttributeNames(req->Head.msgh_local_port, (pid_t)req->pid, uid,
                                                 rep->inlineData, &rep->inlineLen, &oolAddr, &oolSize, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    _buildOOLReply(rep, (rep->inlineLen + 3U) & ~3U, oolAddr, oolSize, axErr);
}

static void _XCopyAttributeValue(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqOneArg *req = (AXReqOneArg *)InHeadP;
    AXRepDataOOL *rep = (AXRepDataOOL *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqOneArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->arg1 = _bswap32(req->arg1);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;
    rep->inlineLen = 0x1000;
    kern_return_t kr = _AXXMIGCopyAttributeValue(req->Head.msgh_local_port, (pid_t)req->pid, uid, req->arg1,
                                                 rep->inlineData, &rep->inlineLen, &oolAddr, &oolSize, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    _buildOOLReply(rep, (rep->inlineLen + 3U) & ~3U, oolAddr, oolSize, axErr);
}

static void _XGetAttributeValueCount(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqOneArg *req = (AXReqOneArg *)InHeadP;
    AXRepTwoOut *rep = (AXRepTwoOut *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqOneArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->arg1 = _bswap32(req->arg1);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    CFIndex cnt = 0;
    AXError axErr = 0;
    kern_return_t kr = _AXXMIGGetAttributeValueCount(req->Head.msgh_local_port, (pid_t)req->pid, uid, req->arg1, &cnt, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    rep->NDR = NDR_record;
    rep->RetCode = 0;
    rep->out1 = (uint32_t)cnt;
    rep->out2 = (uint32_t)axErr;
    rep->Head.msgh_size = sizeof(AXRepTwoOut);
}

static void _XCopyAttributeValues(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqThreeArg *req = (AXReqThreeArg *)InHeadP;
    AXRepDataOOL *rep = (AXRepDataOOL *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqThreeArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->arg1 = _bswap32(req->arg1);
        req->arg2 = _bswap32(req->arg2);
        req->arg3 = _bswap32(req->arg3);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;
    rep->inlineLen = 0x1000;
    kern_return_t kr = _AXXMIGCopyAttributeValues(req->Head.msgh_local_port, (pid_t)req->pid, uid,
                                                  req->arg1, (CFIndex)req->arg2, (CFIndex)req->arg3,
                                                  rep->inlineData, &rep->inlineLen, &oolAddr, &oolSize, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    _buildOOLReply(rep, (rep->inlineLen + 3U) & ~3U, oolAddr, oolSize, axErr);
}

static void _XIsAttributeSettable(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqOneArg *req = (AXReqOneArg *)InHeadP;
    AXRepTwoOut *rep = (AXRepTwoOut *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqOneArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->arg1 = _bswap32(req->arg1);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    uint32_t settable = 0;
    AXError axErr = 0;
    kern_return_t kr = _AXXMIGIsAttributeSettable(req->Head.msgh_local_port, (pid_t)req->pid, uid, req->arg1, &settable, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    rep->NDR = NDR_record;
    rep->RetCode = 0;
    rep->out1 = settable;
    rep->out2 = (uint32_t)axErr;
    rep->Head.msgh_size = sizeof(AXRepTwoOut);
}

static void _demuxAttrWithValue(int isAction, mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqAttrOOL *req = (AXReqAttrOOL *)InHeadP;
    AXRepOneOut *rep = (AXRepOneOut *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits >= 0 || req->Body.msgh_descriptor_count != 1 ||
        req->Head.msgh_size < 0x48 || req->Head.msgh_size > 0x1048) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->ool.type != MACH_MSG_OOL_DESCRIPTOR) {
        _setErrorReply(OutHeadP, MIG_TYPE_ERROR);
        return;
    }
    Boolean swap = (req->NDR.int_rep != NDR_record.int_rep);
    if (swap) {
        req->inlineLen = _bswap32(req->inlineLen);
    }
    uint32_t aligned = (req->inlineLen + 3U) & ~3U;
    if (aligned + 0x48 != req->Head.msgh_size) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    uint32_t inOOLSize;
    bcopy(req->inlineData + aligned, &inOOLSize, 4);
    if (swap) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->arg1 = _bswap32(req->arg1);
        inOOLSize = _bswap32(inOOLSize);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    AXError axErr = 0;
    kern_return_t kr = isAction
        ? _AXXMIGPerformActionWithValue(req->Head.msgh_local_port, (pid_t)req->pid, uid, req->arg1,
                                        req->inlineData, req->inlineLen, (vm_address_t)(uintptr_t)req->ool.address, inOOLSize,
                                        &axErr, cuid, cgid)
        : _AXXMIGSetAttributeValue(req->Head.msgh_local_port, (pid_t)req->pid, uid, req->arg1,
                                   req->inlineData, req->inlineLen, (vm_address_t)(uintptr_t)req->ool.address, inOOLSize,
                                   &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    rep->NDR = NDR_record;
    rep->RetCode = 0;
    rep->out1 = (uint32_t)axErr;
    rep->Head.msgh_size = sizeof(AXRepOneOut);
}

static void _XSetAttributeValue(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    _demuxAttrWithValue(0, InHeadP, OutHeadP);
}

static void _XCopyActionNames(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqNoArg *req = (AXReqNoArg *)InHeadP;
    AXRepDataOOL *rep = (AXRepDataOOL *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqNoArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;
    rep->inlineLen = 0x1000;
    kern_return_t kr = _AXXMIGCopyActionNames(req->Head.msgh_local_port, (pid_t)req->pid, uid,
                                              rep->inlineData, &rep->inlineLen, &oolAddr, &oolSize, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    _buildOOLReply(rep, (rep->inlineLen + 3U) & ~3U, oolAddr, oolSize, axErr);
}

static void _XCopyActionDescription(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqOneArg *req = (AXReqOneArg *)InHeadP;
    AXRepDataOOL *rep = (AXRepDataOOL *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqOneArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->arg1 = _bswap32(req->arg1);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;
    rep->inlineLen = 0x1000;
    kern_return_t kr = _AXXMIGCopyActionDescription(req->Head.msgh_local_port, (pid_t)req->pid, uid, req->arg1,
                                                    rep->inlineData, &rep->inlineLen, &oolAddr, &oolSize, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    _buildOOLReply(rep, (rep->inlineLen + 3U) & ~3U, oolAddr, oolSize, axErr);
}

static void _XPerformAction(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqOneArg *req = (AXReqOneArg *)InHeadP;
    AXRepOneOut *rep = (AXRepOneOut *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqOneArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->arg1 = _bswap32(req->arg1);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    AXError axErr = 0;
    kern_return_t kr = _AXXMIGPerformAction(req->Head.msgh_local_port, (pid_t)req->pid, uid, req->arg1, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    rep->NDR = NDR_record;
    rep->RetCode = 0;
    rep->out1 = (uint32_t)axErr;
    rep->Head.msgh_size = sizeof(AXRepOneOut);
}

static void _XPerformActionWithValue(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    _demuxAttrWithValue(1, InHeadP, OutHeadP);
}

static void _XCopyElementAtPosition(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqTwoArg *req = (AXReqTwoArg *)InHeadP;
    AXRepElementAtPos *rep = (AXRepElementAtPos *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqTwoArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->arg1 = _bswap32(req->arg1);
        req->arg2 = _bswap32(req->arg2);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    pid_t outPid = 0;
    uint64_t outUid = 0;
    AXError axErr = 0;
    rep->outLen = 0x400;
    kern_return_t kr = _AXXMIGCopyElementAtPosition(req->Head.msgh_local_port, (pid_t)req->pid, uid,
                                                    req->arg1, req->arg2, &outPid, &outUid,
                                                    rep->buf, &rep->outLen, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    rep->NDR = NDR_record;
    rep->RetCode = 0;
    rep->outPid = (uint32_t)outPid;
    rep->outUidLo = (uint32_t)outUid;
    rep->outUidHi = (uint32_t)(outUid >> 32);
    uint32_t aligned = (rep->outLen + 3U) & ~3U;
    bcopy(&axErr, rep->buf + aligned, 4);
    rep->Head.msgh_size = aligned + 0x38;
}

static void _XAddNotification(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqNotifPort *req = (AXReqNotifPort *)InHeadP;
    AXRepOneOut *rep = (AXRepOneOut *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits >= 0 || req->Body.msgh_descriptor_count != 1 || req->Head.msgh_size != 0x48) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->port.disposition != MACH_MSG_TYPE_MOVE_SEND || req->port.type != MACH_MSG_PORT_DESCRIPTOR) {
        _setErrorReply(OutHeadP, MIG_TYPE_ERROR);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->notification = _bswap32(req->notification);
        req->registerDeadName = _bswap32(req->registerDeadName);
        req->refcon = _bswap32(req->refcon);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    AXError axErr = 0;
    kern_return_t kr = _AXXMIGAddNotification(req->Head.msgh_local_port, (pid_t)req->pid, uid,
                                              req->notification, req->port.name, (int)req->registerDeadName,
                                              req->refcon, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    rep->NDR = NDR_record;
    rep->RetCode = 0;
    rep->out1 = (uint32_t)axErr;
    rep->Head.msgh_size = sizeof(AXRepOneOut);
}

static void _XRemoveNotification(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqNotifPort *req = (AXReqNotifPort *)InHeadP;
    AXRepOneOut *rep = (AXRepOneOut *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits >= 0 || req->Body.msgh_descriptor_count != 1 || req->Head.msgh_size != 0x40) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->port.disposition != MACH_MSG_TYPE_MOVE_SEND || req->port.type != MACH_MSG_PORT_DESCRIPTOR) {
        _setErrorReply(OutHeadP, MIG_TYPE_ERROR);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->notification = _bswap32(req->notification);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    AXError axErr = 0;
    kern_return_t kr = _AXXMIGRemoveNotification(req->Head.msgh_local_port, (pid_t)req->pid, uid,
                                                 req->notification, req->port.name, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    rep->NDR = NDR_record;
    rep->RetCode = 0;
    rep->out1 = (uint32_t)axErr;
    rep->Head.msgh_size = sizeof(AXRepOneOut);
}

static void _XCopyParameterizedAttributeNames(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqNoArg *req = (AXReqNoArg *)InHeadP;
    AXRepDataOOL *rep = (AXRepDataOOL *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits < 0 || req->Head.msgh_size != sizeof(AXReqNoArg)) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->NDR.int_rep != NDR_record.int_rep) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;
    rep->inlineLen = 0x1000;
    kern_return_t kr = _AXXMIGCopyParameterizedAttributeNames(req->Head.msgh_local_port, (pid_t)req->pid, uid,
                                                              rep->inlineData, &rep->inlineLen, &oolAddr, &oolSize, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    _buildOOLReply(rep, (rep->inlineLen + 3U) & ~3U, oolAddr, oolSize, axErr);
}

static void _XCopyParameterizedAttributeValue(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqAttrOOL *req = (AXReqAttrOOL *)InHeadP;
    AXRepDataOOL *rep = (AXRepDataOOL *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits >= 0 || req->Body.msgh_descriptor_count != 1 ||
        req->Head.msgh_size < 0x48 || req->Head.msgh_size > 0x1048) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->ool.type != MACH_MSG_OOL_DESCRIPTOR) {
        _setErrorReply(OutHeadP, MIG_TYPE_ERROR);
        return;
    }
    Boolean swap = (req->NDR.int_rep != NDR_record.int_rep);
    if (swap) {
        req->inlineLen = _bswap32(req->inlineLen);
    }
    uint32_t aligned = (req->inlineLen + 3U) & ~3U;
    if (aligned + 0x48 != req->Head.msgh_size) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    uint32_t inOOLSize;
    bcopy(req->inlineData + aligned, &inOOLSize, 4);
    if (swap) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->arg1 = _bswap32(req->arg1);
        inOOLSize = _bswap32(inOOLSize);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    vm_address_t outOOLAddr = 0;
    uint32_t outOOLSize = 0;
    AXError axErr = 0;
    rep->inlineLen = 0x1000;
    kern_return_t kr = _AXXMIGCopyParameterizedAttributeValue(
        req->Head.msgh_local_port, (pid_t)req->pid, uid, req->arg1,
        req->inlineData, req->inlineLen, (vm_address_t)(uintptr_t)req->ool.address, inOOLSize,
        rep->inlineData, &rep->inlineLen, &outOOLAddr, &outOOLSize, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    _buildOOLReply(rep, (rep->inlineLen + 3U) & ~3U, outOOLAddr, outOOLSize, axErr);
}

static void _XCopyMultipleAttributeValues(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqMultiAttrOOL *req = (AXReqMultiAttrOOL *)InHeadP;
    AXRepDataOOL *rep = (AXRepDataOOL *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits >= 0 || req->Body.msgh_descriptor_count != 1 ||
        req->Head.msgh_size < 0x48 || req->Head.msgh_size > 0x1048) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    if (req->ool.type != MACH_MSG_OOL_DESCRIPTOR) {
        _setErrorReply(OutHeadP, MIG_TYPE_ERROR);
        return;
    }
    Boolean swap = (req->NDR.int_rep != NDR_record.int_rep);
    if (swap) {
        req->inlineLen = _bswap32(req->inlineLen);
    }
    uint32_t aligned = (req->inlineLen + 3U) & ~3U;
    if (aligned + 0x48 != req->Head.msgh_size) {
        _setErrorReply(OutHeadP, MIG_BAD_ARGUMENTS);
        return;
    }
    uint32_t inOOLSize, options;
    bcopy(req->inlineData + aligned, &inOOLSize, 4);
    bcopy(req->inlineData + aligned + 4, &options, 4);
    if (swap) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        inOOLSize = _bswap32(inOOLSize);
        options = _bswap32(options);
    }
    uid_t cuid = 0;
    gid_t cgid = 0;
    if (!_validateSecurityTrailer(InHeadP, &cuid, &cgid)) {
        _setErrorReply(OutHeadP, MIG_TRAILER_ERROR);
        return;
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    vm_address_t outOOLAddr = 0;
    uint32_t outOOLSize = 0;
    AXError axErr = 0;
    rep->inlineLen = 0x1000;
    kern_return_t kr = _AXXMIGCopyMultipleAttributeValues(
        req->Head.msgh_local_port, (pid_t)req->pid, uid,
        req->inlineData, req->inlineLen, (vm_address_t)(uintptr_t)req->ool.address, inOOLSize, options,
        rep->inlineData, &rep->inlineLen, &outOOLAddr, &outOOLSize, &axErr, cuid, cgid);
    if (kr != 0) {
        _setErrorReply(OutHeadP, kr);
        return;
    }
    _buildOOLReply(rep, (rep->inlineLen + 3U) & ~3U, outOOLAddr, outOOLSize, axErr);
}

static void _XPostNotification(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqPostNotif *req = (AXReqPostNotif *)InHeadP;
    mig_reply_error_t *rep = (mig_reply_error_t *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits >= 0 || req->Body.msgh_descriptor_count != 1 ||
        req->Head.msgh_size < 0x4c || req->Head.msgh_size > 0x104c) {
        rep->NDR = NDR_record;
        rep->RetCode = MIG_BAD_ARGUMENTS;
        return;
    }
    if (req->ool.type != MACH_MSG_OOL_DESCRIPTOR) {
        rep->NDR = NDR_record;
        rep->RetCode = MIG_TYPE_ERROR;
        return;
    }
    Boolean swap = (req->NDR.int_rep != NDR_record.int_rep);
    if (swap) {
        req->inlineLen = _bswap32(req->inlineLen);
    }
    uint32_t aligned = (req->inlineLen + 3U) & ~3U;
    if (aligned + 0x4c != req->Head.msgh_size) {
        rep->NDR = NDR_record;
        rep->RetCode = MIG_BAD_ARGUMENTS;
        return;
    }
    uint32_t oolLen, refcon;
    bcopy(req->inlineData + aligned, &oolLen, 4);
    bcopy(req->inlineData + aligned + 4, &refcon, 4);
    if (swap) {
        req->pid = _bswap32(req->pid);
        uint64_t u = _bswap64(((uint64_t)req->uidHi << 32) | req->uidLo);
        req->uidLo = (uint32_t)u;
        req->uidHi = (uint32_t)(u >> 32);
        req->notification = _bswap32(req->notification);
        oolLen = _bswap32(oolLen);
        refcon = _bswap32(refcon);
    }
    uint64_t uid = ((uint64_t)req->uidHi << 32) | req->uidLo;
    rep->RetCode = _XXMIGPostNotification(
        (AXObserverRef)(uintptr_t)req->Head.msgh_local_port,
        (pid_t)req->pid, uid, req->notification,
        req->inlineData, req->inlineLen, (vm_address_t)(uintptr_t)req->ool.address, oolLen, refcon);
}

static void _XBroadcastNotification(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    AXReqBroadcastNotif *req = (AXReqBroadcastNotif *)InHeadP;
    mig_reply_error_t *rep = (mig_reply_error_t *)OutHeadP;
    if ((int32_t)req->Head.msgh_bits >= 0 || req->Body.msgh_descriptor_count != 1 ||
        req->Head.msgh_size < 0x3c || req->Head.msgh_size > 0x103c) {
        rep->NDR = NDR_record;
        rep->RetCode = MIG_BAD_ARGUMENTS;
        return;
    }
    if (req->ool.type != MACH_MSG_OOL_DESCRIPTOR) {
        rep->NDR = NDR_record;
        rep->RetCode = MIG_TYPE_ERROR;
        return;
    }
    Boolean swap = (req->NDR.int_rep != NDR_record.int_rep);
    if (swap) {
        req->inlineLen = _bswap32(req->inlineLen);
    }
    uint32_t aligned = (req->inlineLen + 3U) & ~3U;
    if (aligned + 0x3c != req->Head.msgh_size) {
        rep->NDR = NDR_record;
        rep->RetCode = MIG_BAD_ARGUMENTS;
        return;
    }
    uint32_t oolLen;
    bcopy(req->inlineData + aligned, &oolLen, 4);
    if (swap) {
        req->notification = _bswap32(req->notification);
        oolLen = _bswap32(oolLen);
    }
    rep->RetCode = _XXMIGBroadcastNotification(
        req->Head.msgh_local_port, req->notification,
        req->inlineData, req->inlineLen, (vm_address_t)(uintptr_t)req->ool.address, oolLen);
}

/* =========================================================================
 * Subsystems & server dispatchers
 * ========================================================================= */

struct AXXMIGClientSubsystemLayout {
    mig_routine_t (*server)(mach_msg_header_t *);
    mach_msg_id_t start;
    mach_msg_id_t end;
    mach_msg_size_t maxsize;
    vm_address_t reserved;
    struct routine_descriptor routine[16];
};

struct XXMIGServerSubsystemLayout {
    mig_routine_t (*server)(mach_msg_header_t *);
    mach_msg_id_t start;
    mach_msg_id_t end;
    mach_msg_size_t maxsize;
    vm_address_t reserved;
    struct routine_descriptor routine[2];
};

static struct AXXMIGClientSubsystemLayout _AXXMIGAccessibilityClientDefs_subsystem_storage = {
    AccessibilityClientDefs_server_routine,
    AX_CLIENT_BASE_ID,
    AX_CLIENT_END_ID,
    0x103c,
    0,
    {
        { NULL, _XCopyAttributeNames,               11, 0, NULL, 0x103c },
        { NULL, _XCopyAttributeValue,               12, 0, NULL, 0x103c },
        { NULL, _XGetAttributeValueCount,            9, 0, NULL, 0x2c },
        { NULL, _XCopyAttributeValues,              14, 0, NULL, 0x103c },
        { NULL, _XIsAttributeSettable,               9, 0, NULL, 0x2c },
        { NULL, _XSetAttributeValue,                12, 0, NULL, 0x28 },
        { NULL, _XCopyActionNames,                  11, 0, NULL, 0x103c },
        { NULL, _XCopyActionDescription,            12, 0, NULL, 0x103c },
        { NULL, _XPerformAction,                     8, 0, NULL, 0x28 },
        { NULL, _XPerformActionWithValue,           12, 0, NULL, 0x28 },
        { NULL, _XCopyElementAtPosition,            13, 0, NULL, 0x438 },
        { NULL, _XAddNotification,                  11, 0, NULL, 0x28 },
        { NULL, _XRemoveNotification,                9, 0, NULL, 0x28 },
        { NULL, _XCopyParameterizedAttributeNames,  11, 0, NULL, 0x103c },
        { NULL, _XCopyParameterizedAttributeValue,  16, 0, NULL, 0x103c },
        { NULL, _XCopyMultipleAttributeValues,      16, 0, NULL, 0x103c }
    }
};

__asm__(".globl __AXXMIGAccessibilityClientDefs_subsystem\n"
        "__AXXMIGAccessibilityClientDefs_subsystem = __AXXMIGAccessibilityClientDefs_subsystem_storage\n");

static struct XXMIGServerSubsystemLayout _XXMIGAccessibilityServerDefs_subsystem_storage = {
    AccessibilityServerDefs_server_routine,
    AX_SERVER_BASE_ID,
    AX_SERVER_END_ID,
    0x24,
    0,
    {
        { NULL, _XPostNotification,      10, 0, NULL, 0x24 },
        { NULL, _XBroadcastNotification,  6, 0, NULL, 0x24 }
    }
};

__asm__(".globl __XXMIGAccessibilityServerDefs_subsystem\n"
        "__XXMIGAccessibilityServerDefs_subsystem = __XXMIGAccessibilityServerDefs_subsystem_storage\n");

mig_routine_t AccessibilityClientDefs_server_routine(mach_msg_header_t *InHeadP) {
    int idx = InHeadP->msgh_id - AX_CLIENT_BASE_ID;
    if (idx >= 0 && idx < 16) {
        return _AXXMIGAccessibilityClientDefs_subsystem_storage.routine[idx].stub_routine;
    }
    return NULL;
}

int AccessibilityClientDefs_server(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    OutHeadP->msgh_bits = (uint8_t)InHeadP->msgh_bits;
    OutHeadP->msgh_size = 0x24;
    OutHeadP->msgh_remote_port = InHeadP->msgh_remote_port;
    OutHeadP->msgh_local_port = 0;
    OutHeadP->msgh_id = InHeadP->msgh_id + 100;
    mig_routine_t routine = AccessibilityClientDefs_server_routine(InHeadP);
    if (routine != NULL) {
        routine(InHeadP, OutHeadP);
        return 1;
    }
    _setErrorReply(OutHeadP, MIG_BAD_ID);
    return 0;
}

mig_routine_t AccessibilityServerDefs_server_routine(mach_msg_header_t *InHeadP) {
    int idx = InHeadP->msgh_id - AX_SERVER_BASE_ID;
    if (idx >= 0 && idx < 2) {
        return _XXMIGAccessibilityServerDefs_subsystem_storage.routine[idx].stub_routine;
    }
    return NULL;
}

int AccessibilityServerDefs_server(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP) {
    OutHeadP->msgh_bits = (uint8_t)InHeadP->msgh_bits;
    OutHeadP->msgh_size = 0x24;
    OutHeadP->msgh_remote_port = InHeadP->msgh_remote_port;
    OutHeadP->msgh_local_port = 0;
    OutHeadP->msgh_id = InHeadP->msgh_id + 100;
    mig_routine_t routine = AccessibilityServerDefs_server_routine(InHeadP);
    if (routine != NULL) {
        routine(InHeadP, OutHeadP);
        return 1;
    }
    _setErrorReply(OutHeadP, MIG_BAD_ID);
    return 0;
}
