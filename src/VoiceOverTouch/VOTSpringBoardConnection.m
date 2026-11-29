/* VOT2G: VOTSpringBoardConnection, vot's link to SpringBoard (3GS vot 0xfa80-0x101e4).
 *
 * SpringBoard.axbundle (Milestone 5) registers the Mach service "com.apple.SpringBoard.VOT" and
 * receives two MIG messages from vot: RegisterSpringBoardVoiceOver (msgh_id 6738134, reply 6738234)
 * and PostSpringBoardVoiceOverData (6738135, one-way), which carries a message type and an
 * AXSerialize'd value (inline up to 4096 bytes, or out of line). Until that bundle exists the
 * look-up fails, every call below is dropped after one failed send, and SpringBoard behaves as if
 * VoiceOver were off (no event capture, no cursor, no confirmation panel). */
#include "VOTInternal.h"

/* Message types of PostSpringBoardVoiceOverData. */
enum {
    kVOTSBRepostEvent          = 0x5dd,
    kVOTSBEventLocationOffset  = 0x5de,
    kVOTSBCursorFrame          = 0x5df,
    kVOTSBCaptureMode          = 0x5e0,
    kVOTSBSimpleTap            = 0x5e1,
    kVOTSBDeviceOrientation    = 0x5e2,
    kVOTSBAXInspectorInfo      = 0x5e3,
    kVOTSBFingerTouch          = 0x5e4,
    kVOTSBFingerDrag           = 0x5e5,
    kVOTSBFingerLift           = 0x5e6,
    kVOTSBVOConfirmation       = 0x5e7,
    kVOTSBScreenCurtain        = 0x5e8,
    kVOTSBToggleCallState      = 0x5e9,
    kVOTSBUserEventOccurred    = 0x5ea,
};

#define kSBVOTMIGRegisterID      6738134   /* 0x66d0d6 */
#define kSBVOTMIGPostDataID      6738135   /* 0x66d0d7 */
#define kSBVOTMIGInlineMax       4096

/* ---- MIG client (generated-code shape; exported under these names by the 3GS vot) ---- */
kern_return_t _USER_SBVOTMIGPostSpringBoardVoiceOverData(mach_port_t port, mach_msg_timeout_t timeout, int type,
                                                         const void *inlineData, mach_msg_type_number_t inlineCount,
                                                         vm_address_t oolData, mach_msg_type_number_t oolCount);
kern_return_t _USER_SBVOTMIGRegisterSpringBoardVoiceOver(mach_port_t port, mach_msg_timeout_t timeout, mach_port_t *outPort);

typedef struct {
    mach_msg_header_t head;              /* 0x00 */
    mach_msg_body_t body;                /* 0x18 */
    mach_msg_ool_descriptor_t ool;       /* 0x1c address, 0x20 size, 0x24 flags */
    NDR_record_t ndr;                    /* 0x28 */
    int type;                            /* 0x30 */
    mach_msg_type_number_t inlineCount;  /* 0x34 */
    char inlineData[kSBVOTMIGInlineMax]; /* 0x38, followed by the 4-byte OOL count */
    mach_msg_type_number_t oolCount;
} SBVOTMIGPostDataRequest;

kern_return_t _USER_SBVOTMIGPostSpringBoardVoiceOverData(mach_port_t port, mach_msg_timeout_t timeout, int type,
                                                         const void *inlineData, mach_msg_type_number_t inlineCount,
                                                         vm_address_t oolData, mach_msg_type_number_t oolCount) {
    SBVOTMIGPostDataRequest msg;
    if (inlineCount > kSBVOTMIGInlineMax) {
        return MIG_ARRAY_TOO_LARGE;
    }
    msg.body.msgh_descriptor_count = 1;
    msg.ool.address = (void *)oolData;
    msg.ool.size = oolCount;
    msg.ool.deallocate = FALSE;
    msg.ool.copy = MACH_MSG_VIRTUAL_COPY;
    msg.ool.type = MACH_MSG_OOL_DESCRIPTOR;
    msg.ndr = NDR_record;
    msg.type = type;
    msg.inlineCount = inlineCount;
    memcpy(msg.inlineData, inlineData, inlineCount);
    mach_msg_size_t padded = (inlineCount + 3) & ~3U;
    *(mach_msg_type_number_t *)(msg.inlineData + padded) = oolCount;   /* variable-length tail */
    msg.head.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0);
    msg.head.msgh_remote_port = port;
    msg.head.msgh_local_port = MACH_PORT_NULL;
    msg.head.msgh_id = kSBVOTMIGPostDataID;
    kern_return_t kr = mach_msg(&msg.head, MACH_SEND_MSG | MACH_SEND_TIMEOUT, padded + 0x3c, 0, MACH_PORT_NULL,
                                timeout, MACH_PORT_NULL);
    if (kr == 0x10000004 /* MACH_SEND_TIMED_OUT */ && (vm_address_t)msg.ool.address != oolData) {
        mig_deallocate((vm_address_t)msg.ool.address, msg.ool.size);
    }
    return kr;
}

typedef struct {
    mach_msg_header_t head;
    union {
        struct {   /* complex reply: the connection port */
            mach_msg_body_t body;
            mach_msg_port_descriptor_t port;
        } ok;
        struct {   /* simple reply: an error code */
            NDR_record_t ndr;
            kern_return_t retCode;
        } err;
    } u;
    mach_msg_security_trailer_t trailer;
} SBVOTMIGRegisterReply;

kern_return_t _USER_SBVOTMIGRegisterSpringBoardVoiceOver(mach_port_t port, mach_msg_timeout_t timeout, mach_port_t *outPort) {
    union {
        mach_msg_header_t head;
        SBVOTMIGRegisterReply reply;
    } msg;
    msg.head.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE);
    msg.head.msgh_remote_port = port;
    msg.head.msgh_local_port = mig_get_reply_port();
    msg.head.msgh_id = kSBVOTMIGRegisterID;
    kern_return_t kr = mach_msg(&msg.head, MACH_SEND_MSG | MACH_RCV_MSG | MACH_SEND_TIMEOUT | MACH_RCV_TIMEOUT,
                                sizeof(mach_msg_header_t), (mach_msg_size_t)sizeof(msg.reply), msg.head.msgh_local_port,
                                timeout, MACH_PORT_NULL);
    if (kr != MACH_MSG_SUCCESS) {
        /* MIG: the reply port is destroyed when the reply side failed, else recycled
         * (disassembly 0x10122-0x1014e: 0x10000009, 0x10004002, 0x10004003, 0x10004006, 0x10004009). */
        if (kr == 0x10000009 /* MACH_SEND_INVALID_REPLY */ || kr == 0x10004002 /* MACH_RCV_INVALID_NAME */ ||
            kr == 0x10004003 /* MACH_RCV_TIMED_OUT */ || kr == 0x10004006 /* MACH_RCV_PORT_CHANGED */ ||
            kr == 0x10004009 /* MACH_RCV_PORT_DIED */) {
            mig_dealloc_reply_port(msg.head.msgh_local_port);
        } else {
            mig_put_reply_port(msg.head.msgh_local_port);
        }
        return kr;
    }
    if (msg.head.msgh_id != kSBVOTMIGRegisterID + 100) {
        return (msg.head.msgh_id == MACH_NOTIFY_SEND_ONCE) ? MIG_SERVER_DIED : MIG_REPLY_MISMATCH;
    }
    if (msg.head.msgh_bits & MACH_MSGH_BITS_COMPLEX) {
        if (msg.reply.u.ok.body.msgh_descriptor_count != 1 || msg.head.msgh_size != 0x28 ||
            msg.reply.u.ok.port.type != MACH_MSG_PORT_DESCRIPTOR ||
            msg.reply.u.ok.port.disposition != MACH_MSG_TYPE_MOVE_RECEIVE) {
            return MIG_TYPE_ERROR;
        }
        *outPort = msg.reply.u.ok.port.name;
        return KERN_SUCCESS;
    }
    if (msg.head.msgh_size != 0x24 || msg.reply.u.err.retCode == KERN_SUCCESS) {
        return MIG_TYPE_ERROR;
    }
    kern_return_t code = msg.reply.u.err.retCode;
    if (msg.reply.u.err.ndr.int_rep != NDR_record.int_rep) {
        code = (kern_return_t)__builtin_bswap32((uint32_t)code);
        if (code == KERN_SUCCESS) {   /* as the generated code does: treat as the port reply */
            *outPort = msg.reply.u.ok.port.name;
        }
    }
    return code;
}

/* ---- the connection ---- */

static VOTSpringBoardConnection *sDefaultConnection = nil;

/* Serializes value and posts it to SpringBoard, reconnecting first if there is no live port. */
static void VOTSpringBoardPost(int type, CFTypeRef value) {
    if (![[[VOTSpringBoardConnection defaultConnection] _sbPort] isValid]) {
        [[VOTSpringBoardConnection defaultConnection] restartConnection];
    }
    char inlineData[kSBVOTMIGInlineMax];
    uint32_t inlineCount = 0;
    vm_address_t oolData = 0;
    uint32_t oolCount = 0;
    if (value != NULL && AXSerializeWrapper(value, true, inlineData, &inlineCount, &oolData, &oolCount) != kAXErrorSuccess) {
        return;
    }
    mach_port_t port = [[[VOTSpringBoardConnection defaultConnection] _sbPort] machPort];
    if (_USER_SBVOTMIGPostSpringBoardVoiceOverData(port, 0, type, inlineData, inlineCount, oolData, oolCount) != KERN_SUCCESS) {
        [sDefaultConnection informConnectionDied];
    }
    if (oolCount != 0) {
        munmap((void *)oolData, oolCount);
    }
}

static void VOTSpringBoardPostPoint(int type, CGPoint point) {
    AXValueRef value = AXValueCreate(kAXValueCGPointType, &point);
    VOTSpringBoardPost(type, value);
    if (value != NULL) {
        CFRelease(value);
    }
}

static void VOTSpringBoardPostNumber(int type, NSNumber *number) {
    VOTSpringBoardPost(type, (CFTypeRef)number);
}

@implementation VOTSpringBoardConnection

+ (VOTSpringBoardConnection *)defaultConnection {
    return sDefaultConnection;
}

- (NSMachPort *)_sbPort {
    return _sbPort;
}

+ (void)initialize {
    if ([VOTSpringBoardConnection class] == self && sDefaultConnection == nil) {
        sDefaultConnection = [[VOTSpringBoardConnection allocWithZone:NULL] init];
    }
}

- (void)dealloc {
    [self informConnectionDied];
    [super dealloc];
}

- (void)restartConnection {
    /* VOT2G: initialised; the 3GS passes an uninitialised port on when the look-up fails. */
    mach_port_t service = MACH_PORT_NULL;
    mach_port_t connection = MACH_PORT_NULL;
    bootstrap_look_up(bootstrap_port, "com.apple.SpringBoard.VOT", &service);
    kern_return_t kr = _USER_SBVOTMIGRegisterSpringBoardVoiceOver(service, 15000, &connection);
    [self informConnectionDied];
    if (kr == KERN_SUCCESS && connection != MACH_PORT_NULL) {
        _sbPort = [[NSMachPort portWithMachPort:service] retain];
    }
}

- (void)informConnectionDied {
    mach_port_deallocate(mach_task_self(), [_sbPort machPort]);
    [_sbPort release];
    _sbPort = nil;
}

- (void)setScreenCurtainEnabled:(BOOL)enabled {
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithInt:enabled];
    VOTSpringBoardPostNumber(kVOTSBScreenCurtain, number);
    [number release];
}

- (void)setAXInspectorInfo:(id)info {
    VOTSpringBoardPost(kVOTSBAXInspectorInfo, (CFTypeRef)info);
}

- (void)postFingerLiftAtPoint:(CGPoint)point {
    VOTSpringBoardPostPoint(kVOTSBFingerLift, point);
}

- (void)postFingerDragAtPoint:(CGPoint)point {
    VOTSpringBoardPostPoint(kVOTSBFingerDrag, point);
}

- (void)postFingerTouchAtPoint:(CGPoint)point {
    VOTSpringBoardPostPoint(kVOTSBFingerTouch, point);
}

- (void)performSimpleTapAtPoint:(CGPoint)point {
    VOTSpringBoardPostPoint(kVOTSBSimpleTap, point);
}

- (void)sendUserEventOccurred {
    VOTSpringBoardPost(kVOTSBUserEventOccurred, NULL);
}

- (void)toggleCallState {
    VOTSpringBoardPost(kVOTSBToggleCallState, NULL);
}

- (void)setSpringBoardCursorFrame:(CGRect)frame {
    AXValueRef value = AXValueCreate(kAXValueCGRectType, &frame);
    VOTSpringBoardPost(kVOTSBCursorFrame, value);
    if (value != NULL) {
        CFRelease(value);
    }
}

- (void)springBoardRepostEvent:(VOTGSEventRecord *)eventRecord length:(unsigned long)length {
    NSData *data = [[NSData allocWithZone:NULL] initWithBytes:eventRecord length:length];
    VOTSpringBoardPost(kVOTSBRepostEvent, (CFTypeRef)data);
    [data release];
}

- (void)setSpringBoardCaptureMode:(int)mode {
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithInt:mode];
    VOTSpringBoardPostNumber(kVOTSBCaptureMode, number);
    [number release];
}

- (void)setDeviceOrientation:(int)orientation {
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithInt:orientation];
    VOTSpringBoardPostNumber(kVOTSBDeviceOrientation, number);
    [number release];
}

- (void)showSpringBoardVOConfirmation:(BOOL)show {
    NSNumber *number = [[NSNumber allocWithZone:NULL] initWithBool:show];
    VOTSpringBoardPostNumber(kVOTSBVOConfirmation, number);
    [number release];
}

- (void)setSpringBoardEventLocationOffset:(CGPoint)offset {
    VOTSpringBoardPostPoint(kVOTSBEventLocationOffset, offset);
}

@end
