#ifndef VS_INTERNAL_H
#define VS_INTERNAL_H

#include "VoiceServices.h"
#include "vo2g_system.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct __VSServerConnection *VSServerConnectionRef;

typedef void (*VSServerConnectionCallback)(
    VSServerConnectionRef conn,
    CFStringRef notificationName,
    CFDictionaryRef userInfo,
    void *info);

typedef struct __VSServerConnection {
    CFRuntimeBase _base;                    /* +0x00 (8B) */
    pthread_mutex_t _lock;                  /* +0x08 (44B = 0x2c) */
    CFMachPortRef _serverPort;              /* +0x34 */
    CFMachPortRef _clientPort;              /* +0x38 */
    CFRunLoopSourceRef _clientSource;       /* +0x3c */
    CFRunLoopSourceRef _invalidationSource; /* +0x40 */
    CFRunLoopRef _runLoop;                  /* +0x44 */
    VSServerConnectionCallback _callback;   /* +0x48 */
    void *_callbackInfo;                    /* +0x4c */
} __VSServerConnection;

enum {
    kVSSpeechStateIdle = 0,
    kVSSpeechStateStarting = 1,
    kVSSpeechStateSpeaking = 2,
    kVSSpeechStatePausing = 3,
    kVSSpeechStatePaused = 4,
    kVSSpeechStateStopping = 5,
    kVSSpeechStateFinished = 6
};

typedef struct __VSSpeech {
    CFRuntimeBase _base;                    /* +0x00 (8B) */
    pthread_mutex_t _lock;                  /* +0x08 (44B = 0x2c) */
    int32_t _state;                         /* +0x34 */
    CFStringRef _text;                      /* +0x38 */
    CFStringRef _voiceName;                 /* +0x3c */
    CFStringRef _languageCode;              /* +0x40 */
    Boolean _maintainsInput;                /* +0x44 (+3 pad) */
    float _rate;                            /* +0x48 */
    float _pitch;                           /* +0x4c */
    float _volume;                          /* +0x50 */
    VSServerConnectionRef _connection;      /* +0x54 */
    VSSpeechCallbacks _callbacks;           /* +0x58 (20B) */
    void *_callbackInfo;                    /* +0x6c */
} __VSSpeech;

typedef struct __VSKeepAlive {
    CFRuntimeBase _base;                    /* +0x00 (8B) */
    VSServerConnectionRef _connection;      /* +0x08 */
    Boolean _isMaintaining;                 /* +0x0c (+3 pad) */
    uint32_t _activityType;                 /* +0x10 */
} __VSKeepAlive;

typedef natural_t mach_msg_type_number_t;

static inline uint32_t vs_align4(uint32_t n) {
    return (n + 3U) & ~3U;
}

static inline uint32_t vs_bswap32(uint32_t v) {
    return __builtin_bswap32(v);
}

/* Client MIG subsystem & server routine */
extern struct mig_subsystem client_VSVoiceServicesClient_subsystem;
extern mig_routine_t VoiceServicesClient_server_routine(mach_msg_header_t *msg);
extern void _XPostNotification(mach_msg_header_t *InHeadP, mach_msg_header_t *OutHeadP);
extern kern_return_t client_VSPostNotification(mach_port_t local_port, const char *name, const void *plist_bytes, uint32_t plist_size);

/* Connection lifecycle */
extern CFTypeID _VSServerConnectionGetTypeID(void);
extern VSServerConnectionRef _VSServerConnectionCreate(CFAllocatorRef alloc, VSServerConnectionCallback cb, void *info);
extern void _VSServerConnectionInvalidate(VSServerConnectionRef conn);
extern CFMachPortRef _VSServerConnectionCopyServerPort(VSServerConnectionRef conn);
extern CFMachPortRef _VSServerConnectionCopyClientPort(VSServerConnectionRef conn);
extern void _VSServerConnectionDeliverInRunLoop(VSServerConnectionRef conn);

/* Client MIG RPCs talking to com.apple.voiced */
extern kern_return_t remote_VSKeepAliveCancel(mach_port_t server_port, mach_port_t client_port);
extern kern_return_t remote_VSKeepAliveMaintain(mach_port_t server_port, mach_port_t client_port, uint32_t activity_mask);
extern kern_return_t remote_VSSpeechIsActive(mach_port_t server_port, uint8_t *out_is_active);
extern kern_return_t remote_VSSpeechCopyAvailableVoiceNames(mach_port_t server_port, const char *language_code, vm_address_t *out_data, vm_size_t *out_size);
extern kern_return_t remote_VSSpeechSetVolume(mach_port_t server_port, mach_port_t client_port, float value, uint8_t *out_succeeded);
extern kern_return_t remote_VSSpeechSetPitch(mach_port_t server_port, mach_port_t client_port, float value, uint8_t *out_succeeded);
extern kern_return_t remote_VSSpeechSetRate(mach_port_t server_port, mach_port_t client_port, float value, uint8_t *out_succeeded);
extern kern_return_t remote_VSSpeechContinue(mach_port_t server_port, mach_port_t client_port, uint8_t *out_succeeded);
extern kern_return_t remote_VSSpeechPause(mach_port_t server_port, mach_port_t client_port, uint32_t at_next_mark, uint8_t *out_succeeded);
extern kern_return_t remote_VSSpeechStop(mach_port_t server_port, mach_port_t client_port, uint32_t at_next_mark, uint8_t *out_succeeded);
extern kern_return_t remote_VSSpeechBegin(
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
    uint8_t *out_succeeded);

/* Exported internal speech parameter setter */
extern Boolean _VSSpeechSetFloatParameterValue(
    VSSpeechRef speech,
    kern_return_t (*rpc)(mach_port_t, mach_port_t, float, uint8_t *),
    float val,
    CFErrorRef *err);

#ifdef __cplusplus
}
#endif

#endif /* VS_INTERNAL_H */
