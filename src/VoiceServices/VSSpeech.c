#include "VSInternal.h"

_Static_assert(sizeof(__VSSpeech) == 112, "__VSSpeech size");

static pthread_once_t g_speech_once = PTHREAD_ONCE_INIT;
static CFTypeID g_speech_type_id = 0;

static Boolean vs_speech_equal(CFTypeRef a, CFTypeRef b) {
    return a == b;
}

static void vs_speech_destroy(CFTypeRef cf) {
    struct __VSSpeech *s = (struct __VSSpeech *)cf;
    pthread_mutex_lock(&s->_lock);
    if (s->_connection != NULL) {
        _VSServerConnectionInvalidate(s->_connection);
        CFRelease(s->_connection);
        s->_connection = NULL;
    }
    if (s->_text != NULL) {
        CFRelease(s->_text);
        s->_text = NULL;
    }
    if (s->_voiceName != NULL) {
        CFRelease(s->_voiceName);
        s->_voiceName = NULL;
    }
    if (s->_languageCode != NULL) {
        CFRelease(s->_languageCode);
        s->_languageCode = NULL;
    }
    pthread_mutex_unlock(&s->_lock);
    pthread_mutex_destroy(&s->_lock);
}

static const CFRuntimeClass vs_speech_class = {
    0,
    "VSSpeech",
    NULL,
    NULL,
    vs_speech_destroy,
    vs_speech_equal,
    NULL,
    NULL,
    NULL
};

static void vs_speech_register(void) {
    g_speech_type_id = _CFRuntimeRegisterClass(&vs_speech_class);
}

CFTypeID VSSpeechGetTypeID(void) {
    pthread_once(&g_speech_once, vs_speech_register);
    return g_speech_type_id;
}

VSSpeechRef VSSpeechCreate(CFAllocatorRef allocator, CFStringRef text, const VSSpeechCallbacks *callbacks, void *info) {
    if (text == NULL || CFStringGetLength(text) <= 0) {
        return NULL;
    }
    struct __VSSpeech *s = (struct __VSSpeech *)_CFRuntimeCreateInstance(
        allocator, VSSpeechGetTypeID(), sizeof(__VSSpeech) - sizeof(CFRuntimeBase), NULL);
    if (s == NULL) {
        return NULL;
    }
    memset((uint8_t *)s + sizeof(CFRuntimeBase), 0, sizeof(__VSSpeech) - sizeof(CFRuntimeBase));
    s->_lock = (pthread_mutex_t)PTHREAD_MUTEX_INITIALIZER;
    s->_state = kVSSpeechStateIdle;
    s->_text = (CFStringRef)CFRetain(text);
    s->_rate = 1.0f;
    s->_pitch = 0.5f;
    s->_volume = 0.8f;
    if (callbacks != NULL) {
        s->_callbacks = *callbacks;
    }
    s->_callbackInfo = info;
    return (VSSpeechRef)s;
}

static void vs_speech_flush_out_of_state(struct __VSSpeech *s, int32_t targetState) {
    CFRetain(s);
    pthread_mutex_lock(&s->_lock);
    if (s->_connection != NULL) {
        _VSServerConnectionDeliverInRunLoop(s->_connection);
    }
    while (s->_state == targetState) {
        pthread_mutex_unlock(&s->_lock);
        CFRunLoopRunInMode(CFSTR("com.apple.voiceservices"), 1.0e300, true);
        pthread_mutex_lock(&s->_lock);
    }
    pthread_mutex_unlock(&s->_lock);
    CFRelease(s);
}

static void vs_speech_notification_cb(VSServerConnectionRef conn, CFStringRef notification, CFDictionaryRef userInfo, void *info) {
    struct __VSSpeech *s = (struct __VSSpeech *)info;
    if (s == NULL || notification == NULL) {
        return;
    }
    CFRetain(s);
    pthread_mutex_lock(&s->_lock);
    if (s->_connection != conn) {
        pthread_mutex_unlock(&s->_lock);
        CFRelease(s);
        return;
    }

    if (CFStringCompare(notification, kVSServerSpeechStartedNotification, 0) == kCFCompareEqualTo) {
        s->_state = kVSSpeechStateSpeaking;
        void (*cb)(VSSpeechRef, void *) = s->_callbacks.didStart;
        void *cbInfo = s->_callbackInfo;
        pthread_mutex_unlock(&s->_lock);
        if (cb != NULL) {
            cb(s, cbInfo);
        }
    } else if (CFStringCompare(notification, kVSServerSpeechPausedNotification, 0) == kCFCompareEqualTo) {
        s->_state = kVSSpeechStatePaused;
        void (*cb)(VSSpeechRef, void *) = s->_callbacks.didPause;
        void *cbInfo = s->_callbackInfo;
        pthread_mutex_unlock(&s->_lock);
        if (cb != NULL) {
            cb(s, cbInfo);
        }
    } else if (CFStringCompare(notification, kVSServerSpeechContinuedNotification, 0) == kCFCompareEqualTo) {
        s->_state = kVSSpeechStateSpeaking;
        void (*cb)(VSSpeechRef, void *) = s->_callbacks.didContinue;
        void *cbInfo = s->_callbackInfo;
        pthread_mutex_unlock(&s->_lock);
        if (cb != NULL) {
            cb(s, cbInfo);
        }
    } else if (CFStringCompare(notification, kVSServerSpeechMarkStartedNotification, 0) == kCFCompareEqualTo) {
        void (*cb)(VSSpeechRef, int32_t, CFIndex, CFIndex, void *) = s->_callbacks.willSpeakMark;
        void *cbInfo = s->_callbackInfo;
        CFIndex textLen = s->_text != NULL ? CFStringGetLength(s->_text) : 0;
        pthread_mutex_unlock(&s->_lock);
        if (cb != NULL && userInfo != NULL) {
            int32_t markType = 0;
            int32_t offset = 0;
            int32_t len = 0;
            CFNumberRef nType = (CFNumberRef)VSCFDictionaryGetValueIfType(userInfo, kVSServerSpeechMarkTypeKey, CFNumberGetTypeID());
            CFNumberRef nPos = (CFNumberRef)VSCFDictionaryGetValueIfType(userInfo, kVSServerSpeechMarkCharOffsetKey, CFNumberGetTypeID());
            CFNumberRef nLen = (CFNumberRef)VSCFDictionaryGetValueIfType(userInfo, kVSServerSpeechMarkCharLengthKey, CFNumberGetTypeID());
            Boolean ok = (nPos != NULL && nLen != NULL &&
                CFNumberGetValue(nPos, kCFNumberSInt32Type, &offset) &&
                CFNumberGetValue(nLen, kCFNumberSInt32Type, &len));
            if (nType != NULL) {
                CFNumberGetValue(nType, kCFNumberSInt32Type, &markType);
            }
            if (ok && offset >= 0 && len >= 0 && offset < textLen && (offset + len) <= textLen) {
                cb(s, markType, (CFIndex)offset, (CFIndex)len, cbInfo);
            }
        }
    } else if (CFStringCompare(notification, kVSServerSpeechStoppedNotification, 0) == kCFCompareEqualTo) {
        s->_state = kVSSpeechStateFinished;
        void (*cb)(VSSpeechRef, Boolean, CFErrorRef, void *) = s->_callbacks.didFinish;
        void *cbInfo = s->_callbackInfo;
        if (s->_connection != NULL) {
            _VSServerConnectionInvalidate(s->_connection);
            CFRelease(s->_connection);
            s->_connection = NULL;
        }
        pthread_mutex_unlock(&s->_lock);

        Boolean finished = false;
        CFErrorRef err = NULL;
        if (userInfo != NULL) {
            CFTypeRef finVal = CFDictionaryGetValue(userInfo, kVSServerSpeechFinishedKey);
            if (finVal != NULL && CFEqual(finVal, kCFBooleanTrue)) {
                finished = true;
            }
            CFNumberRef codeNum = (CFNumberRef)VSCFDictionaryGetValueIfType(userInfo, kVSServerSpeechErrorCodeKey, CFNumberGetTypeID());
            if (codeNum != NULL) {
                CFIndex code = 0;
                if (CFNumberGetValue(codeNum, kCFNumberCFIndexType, &code)) {
                    CFStringRef desc = (CFStringRef)VSCFDictionaryGetValueIfType(userInfo, kVSServerSpeechErrorDescriptionKey, CFStringGetTypeID());
                    err = VSErrorCreate(CFGetAllocator(s), kVSErrorDomain, code, desc);
                }
            }
        }
        if (cb != NULL) {
            cb(s, finished, err, cbInfo);
        }
        if (err != NULL) {
            CFRelease(err);
        }
    } else if (CFStringCompare(notification, kVSServerDiedNotification, 0) == kCFCompareEqualTo) {
        s->_state = kVSSpeechStateFinished;
        void (*cb)(VSSpeechRef, Boolean, CFErrorRef, void *) = s->_callbacks.didFinish;
        void *cbInfo = s->_callbackInfo;
        if (s->_connection != NULL) {
            _VSServerConnectionInvalidate(s->_connection);
            CFRelease(s->_connection);
            s->_connection = NULL;
        }
        pthread_mutex_unlock(&s->_lock);

        CFErrorRef err = VSErrorCreate(CFGetAllocator(s), kVSErrorDomain, VSErrorConnectionFailed, NULL);
        if (cb != NULL) {
            cb(s, false, err, cbInfo);
        }
        if (err != NULL) {
            CFRelease(err);
        }
    } else {
        pthread_mutex_unlock(&s->_lock);
    }

    CFRelease(s);
}

Boolean VSSpeechIsAnyActive(void) {
    VSServerConnectionRef conn = _VSServerConnectionCreate(kCFAllocatorDefault, NULL, NULL);
    if (conn == NULL) {
        return false;
    }
    uint8_t active = 0;
    CFMachPortRef srv = _VSServerConnectionCopyServerPort(conn);
    if (srv != NULL) {
        if (remote_VSSpeechIsActive((mach_port_t)CFMachPortGetPort(srv), &active) != KERN_SUCCESS) {
            active = 0;
        }
        CFRelease(srv);
    }
    _VSServerConnectionInvalidate(conn);
    CFRelease(conn);
    return active != 0;
}

CFArrayRef VSSpeechCopyAvailableVoiceNames(CFAllocatorRef allocator, CFStringRef languageCode) {
    VSServerConnectionRef conn = _VSServerConnectionCreate(allocator, NULL, NULL);
    if (conn == NULL) {
        return NULL;
    }
    char langBuf[32];
    langBuf[0] = '\0';
    if (languageCode != NULL) {
        if (!CFStringGetCString(languageCode, langBuf, sizeof(langBuf), kCFStringEncodingUTF8)) {
            langBuf[0] = '\0';
        }
    }
    CFArrayRef result = NULL;
    CFMachPortRef srv = _VSServerConnectionCopyServerPort(conn);
    if (srv != NULL) {
        vm_address_t outData = 0;
        vm_size_t outSize = 0;
        if (remote_VSSpeechCopyAvailableVoiceNames((mach_port_t)CFMachPortGetPort(srv), langBuf, &outData, &outSize) == KERN_SUCCESS &&
            outData != 0 && outSize > 0) {
            CFDataRef data = CFDataCreateWithBytesNoCopy(allocator, (const uint8_t *)outData, (CFIndex)outSize, kCFAllocatorNull);
            if (data != NULL) {
                CFPropertyListRef plist = VSCFPropertyListCreateFromBinaryXMLData(allocator, data);
                if (plist != NULL) {
                    if (CFGetTypeID(plist) == CFArrayGetTypeID()) {
                        result = (CFArrayRef)plist;
                    } else {
                        CFRelease(plist);
                    }
                }
                CFRelease(data);
            }
            mig_deallocate(outData, outSize);
        }
        CFRelease(srv);
    }
    _VSServerConnectionInvalidate(conn);
    CFRelease(conn);
    return result;
}

CFStringRef VSSpeechCopyText(VSSpeechRef speech) {
    if (speech == NULL || speech->_text == NULL) {
        return NULL;
    }
    return (CFStringRef)CFRetain(speech->_text);
}

Boolean VSSpeechIsActive(VSSpeechRef speech) {
    if (speech == NULL) {
        return false;
    }
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    pthread_mutex_lock(&s->_lock);
    int32_t st = s->_state;
    pthread_mutex_unlock(&s->_lock);
    return (st == kVSSpeechStateStarting ||
            st == kVSSpeechStateSpeaking ||
            st == kVSSpeechStatePausing ||
            st == kVSSpeechStateStopping);
}

Boolean VSSpeechSetLanguageCode(VSSpeechRef speech, CFStringRef languageCode) {
    if (speech == NULL) {
        return false;
    }
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    pthread_mutex_lock(&s->_lock);
    Boolean ok = false;
    if (s->_state == kVSSpeechStateIdle) {
        if (s->_languageCode != NULL) {
            CFRelease(s->_languageCode);
        }
        s->_languageCode = languageCode != NULL ? (CFStringRef)CFRetain(languageCode) : NULL;
        ok = true;
    }
    pthread_mutex_unlock(&s->_lock);
    return ok;
}

Boolean VSSpeechSetVoiceName(VSSpeechRef speech, CFStringRef voiceName) {
    if (speech == NULL) {
        return false;
    }
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    pthread_mutex_lock(&s->_lock);
    Boolean ok = false;
    if (s->_state == kVSSpeechStateIdle) {
        if (s->_voiceName != NULL) {
            CFRelease(s->_voiceName);
        }
        s->_voiceName = voiceName != NULL ? (CFStringRef)CFRetain(voiceName) : NULL;
        ok = true;
    }
    pthread_mutex_unlock(&s->_lock);
    return ok;
}

Boolean VSSpeechSetMaintainsInput(VSSpeechRef speech, Boolean maintainsInput) {
    if (speech == NULL) {
        return false;
    }
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    pthread_mutex_lock(&s->_lock);
    Boolean ok = false;
    if (s->_state == kVSSpeechStateIdle) {
        s->_maintainsInput = maintainsInput ? true : false;
        ok = true;
    }
    pthread_mutex_unlock(&s->_lock);
    return ok;
}

Boolean _VSSpeechSetFloatParameterValue(
    VSSpeechRef speech,
    kern_return_t (*rpc)(mach_port_t, mach_port_t, float, uint8_t *),
    float val,
    CFErrorRef *err)
{
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    if (s->_state == kVSSpeechStateIdle) {
        return true;
    }
    if (s->_state == kVSSpeechStateFinished || s->_connection == NULL) {
        if (err != NULL) {
            *err = VSErrorCreate(CFGetAllocator(s), kVSErrorDomain, VSErrorInvalidState, CFSTR("can't change parameter value on completed job"));
        }
        return false;
    }
    CFMachPortRef srv = _VSServerConnectionCopyServerPort(s->_connection);
    CFMachPortRef cli = _VSServerConnectionCopyClientPort(s->_connection);
    Boolean ok = false;
    if (srv == NULL || cli == NULL) {
        _VSServerConnectionInvalidate(s->_connection);
        CFRelease(s->_connection);
        s->_connection = NULL;
        if (err != NULL) {
            *err = VSErrorCreate(CFGetAllocator(s), kVSErrorDomain, VSErrorConnectionFailed, CFSTR("connection lost"));
        }
    } else {
        uint8_t accepted = 0;
        kern_return_t kr = rpc((mach_port_t)CFMachPortGetPort(srv), (mach_port_t)CFMachPortGetPort(cli), val, &accepted);
        if (kr == KERN_SUCCESS && accepted != 0) {
            ok = true;
        } else if (err != NULL) {
            *err = VSErrorCreate(CFGetAllocator(s), kVSErrorDomain, VSErrorBadParameter, CFSTR("couldn't set parameter value"));
        }
    }
    if (srv != NULL) CFRelease(srv);
    if (cli != NULL) CFRelease(cli);
    return ok;
}

Boolean VSSpeechSetVolume(VSSpeechRef speech, float volume, CFErrorRef *error) {
    if (speech == NULL) return false;
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    pthread_mutex_lock(&s->_lock);
    Boolean ok = true;
    if (s->_volume != volume) {
        ok = _VSSpeechSetFloatParameterValue(speech, remote_VSSpeechSetVolume, volume, error);
        if (ok) {
            s->_volume = volume;
        }
    }
    pthread_mutex_unlock(&s->_lock);
    return ok;
}

Boolean VSSpeechSetPitch(VSSpeechRef speech, float pitch, CFErrorRef *error) {
    if (speech == NULL) return false;
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    pthread_mutex_lock(&s->_lock);
    Boolean ok = true;
    if (s->_pitch != pitch) {
        ok = _VSSpeechSetFloatParameterValue(speech, remote_VSSpeechSetPitch, pitch, error);
        if (ok) {
            s->_pitch = pitch;
        }
    }
    pthread_mutex_unlock(&s->_lock);
    return ok;
}

Boolean VSSpeechSetRate(VSSpeechRef speech, float rate, CFErrorRef *error) {
    if (speech == NULL) return false;
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    pthread_mutex_lock(&s->_lock);
    Boolean ok = true;
    if (s->_rate != rate) {
        ok = _VSSpeechSetFloatParameterValue(speech, remote_VSSpeechSetRate, rate, error);
        if (ok) {
            s->_rate = rate;
        }
    }
    pthread_mutex_unlock(&s->_lock);
    return ok;
}

static Boolean vs_speech_start_internal(VSSpeechRef speech, Boolean failIfBusy, CFStringRef outputPath, CFErrorRef *error) {
    if (speech == NULL) {
        return false;
    }
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    CFAllocatorRef alloc = CFGetAllocator(s);
    pthread_mutex_lock(&s->_lock);
    if (s->_connection != NULL || s->_state != kVSSpeechStateIdle) {
        if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorInvalidState, CFSTR("speech is already active or finished"));
        }
        pthread_mutex_unlock(&s->_lock);
        return false;
    }

    s->_connection = _VSServerConnectionCreate(alloc, vs_speech_notification_cb, s);
    if (s->_connection == NULL) {
        if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorConnectionFailed, CFSTR("couldn't establish connection"));
        }
        pthread_mutex_unlock(&s->_lock);
        return false;
    }

    CFMachPortRef srv = _VSServerConnectionCopyServerPort(s->_connection);
    CFMachPortRef cli = _VSServerConnectionCopyClientPort(s->_connection);
    Boolean ok = false;
    if (srv == NULL || cli == NULL) {
        _VSServerConnectionInvalidate(s->_connection);
        CFRelease(s->_connection);
        s->_connection = NULL;
        if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorConnectionFailed, CFSTR("connection invalid"));
        }
    } else {
        CFIndex charLen = CFStringGetLength(s->_text);
        CFIndex maxBytes = CFStringGetMaximumSizeForEncoding(charLen, kCFStringEncodingUnicode);
        uint8_t stackBuf[1024];
        uint8_t *textBuf = stackBuf;
        CFIndex textCap = 1024;
        if (maxBytes > 1024) {
            textBuf = (uint8_t *)malloc((size_t)maxBytes);
            textCap = maxBytes;
        }

        char langBuf[32];
        langBuf[0] = '\0';
        if (s->_languageCode != NULL && !CFStringGetCString(s->_languageCode, langBuf, sizeof(langBuf), kCFStringEncodingUTF8)) {
            langBuf[0] = '\0';
        }

        char voiceBuf[1024];
        voiceBuf[0] = '\0';
        if (s->_voiceName != NULL && !CFStringGetCString(s->_voiceName, voiceBuf, sizeof(voiceBuf), kCFStringEncodingUTF8)) {
            voiceBuf[0] = '\0';
        }

        char outPathBuf[1024];
        outPathBuf[0] = '\0';
        Boolean pathOK = true;
        if (outputPath != NULL) {
            if (!CFStringGetFileSystemRepresentation(outputPath, outPathBuf, sizeof(outPathBuf))) {
                pathOK = false;
                if (error != NULL) {
                    *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorPathConversion, CFSTR("couldn't convert output path"));
                }
            }
        }

        if (pathOK) {
            CFIndex usedBytes = 0;
            CFIndex conv = (textBuf != NULL) ? CFStringGetBytes(
                s->_text, CFRangeMake(0, charLen), kCFStringEncodingUnicode, 0, false, textBuf, textCap, &usedBytes) : 0;
            if (textBuf != NULL && conv == charLen) {
                uint8_t accepted = 0;
                kern_return_t kr = remote_VSSpeechBegin(
                    (mach_port_t)CFMachPortGetPort(srv),
                    (mach_port_t)CFMachPortGetPort(cli),
                    failIfBusy ? 1 : 0,
                    voiceBuf,
                    s->_rate,
                    s->_pitch,
                    s->_volume,
                    textBuf,
                    (mach_msg_size_t)usedBytes,
                    outPathBuf,
                    s->_callbacks.willSpeakMark != NULL ? 1 : 0,
                    langBuf,
                    s->_maintainsInput ? 1 : 0,
                    &accepted);
                if (kr == KERN_SUCCESS && accepted != 0) {
                    s->_state = kVSSpeechStateStarting;
                    ok = true;
                } else if (error != NULL) {
                    *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorRequestFailed, CFSTR("speech request denied"));
                }
            } else if (error != NULL) {
                *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorBadParameter, CFSTR("text conversion error"));
            }
        }

        if (textBuf != NULL && textBuf != stackBuf) {
            free(textBuf);
        }
        if (!ok && s->_connection != NULL) {
            _VSServerConnectionInvalidate(s->_connection);
            CFRelease(s->_connection);
            s->_connection = NULL;
        }
    }
    if (srv != NULL) CFRelease(srv);
    if (cli != NULL) CFRelease(cli);
    pthread_mutex_unlock(&s->_lock);
    return ok;
}

Boolean VSSpeechStart(VSSpeechRef speech, Boolean failIfBusy, CFErrorRef *error) {
    return vs_speech_start_internal(speech, failIfBusy, NULL, error);
}

Boolean VSSpeechGenerateToFile(VSSpeechRef speech, CFStringRef path, CFErrorRef *error) {
    if (path == NULL) {
        if (error != NULL) {
            *error = VSErrorCreate(kCFAllocatorDefault, kVSErrorDomain, VSErrorBadParameter, CFSTR("NULL path provided"));
        }
        return false;
    }
    return vs_speech_start_internal(speech, false, path, error);
}

Boolean VSSpeechPauseAtNextMark(VSSpeechRef speech, uint32_t atNextMark, Boolean synchronously, CFErrorRef *error) {
    if (speech == NULL) return false;
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    CFAllocatorRef alloc = CFGetAllocator(s);
    pthread_mutex_lock(&s->_lock);
    Boolean ok = false;
    if (s->_state != kVSSpeechStateStarting && s->_state != kVSSpeechStateSpeaking) {
        if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorInvalidState, CFSTR("cannot pause when not active"));
        }
        pthread_mutex_unlock(&s->_lock);
        return false;
    }
    if (s->_connection == NULL) {
        if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorConnectionFailed, CFSTR("connection lost"));
        }
        pthread_mutex_unlock(&s->_lock);
        return false;
    }
    CFMachPortRef srv = _VSServerConnectionCopyServerPort(s->_connection);
    CFMachPortRef cli = _VSServerConnectionCopyClientPort(s->_connection);
    if (srv != NULL && cli != NULL) {
        uint8_t accepted = 0;
        kern_return_t kr = remote_VSSpeechPause((mach_port_t)CFMachPortGetPort(srv), (mach_port_t)CFMachPortGetPort(cli), atNextMark, &accepted);
        if (kr == KERN_SUCCESS && accepted != 0) {
            s->_state = kVSSpeechStatePausing;
            ok = true;
        } else if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorRequestFailed, CFSTR("speech request could not be paused"));
        }
    } else if (error != NULL) {
        *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorConnectionFailed, CFSTR("connection invalid"));
    }
    if (srv != NULL) CFRelease(srv);
    if (cli != NULL) CFRelease(cli);
    pthread_mutex_unlock(&s->_lock);
    if (ok && synchronously) {
        vs_speech_flush_out_of_state(s, kVSSpeechStatePausing);
    }
    return ok;
}

Boolean VSSpeechStopAtNextMark(VSSpeechRef speech, uint32_t atNextMark, Boolean synchronously, CFErrorRef *error) {
    if (speech == NULL) return false;
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    CFAllocatorRef alloc = CFGetAllocator(s);
    pthread_mutex_lock(&s->_lock);
    Boolean ok = false;
    if (s->_state == kVSSpeechStateIdle || s->_state == kVSSpeechStateStopping || s->_state == kVSSpeechStateFinished) {
        if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorInvalidState, CFSTR("cannot stop inactive job"));
        }
        pthread_mutex_unlock(&s->_lock);
        return false;
    }
    if (s->_connection == NULL) {
        if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorConnectionFailed, CFSTR("connection lost"));
        }
        pthread_mutex_unlock(&s->_lock);
        return false;
    }
    CFMachPortRef srv = _VSServerConnectionCopyServerPort(s->_connection);
    CFMachPortRef cli = _VSServerConnectionCopyClientPort(s->_connection);
    if (srv != NULL && cli != NULL) {
        uint8_t accepted = 0;
        kern_return_t kr = remote_VSSpeechStop((mach_port_t)CFMachPortGetPort(srv), (mach_port_t)CFMachPortGetPort(cli), atNextMark, &accepted);
        if (kr == KERN_SUCCESS && accepted != 0) {
            s->_state = kVSSpeechStateStopping;
            ok = true;
        } else if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorRequestFailed, CFSTR("speech request could not be cancelled"));
        }
    } else if (error != NULL) {
        *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorConnectionFailed, CFSTR("connection invalid"));
    }
    if (srv != NULL) CFRelease(srv);
    if (cli != NULL) CFRelease(cli);
    pthread_mutex_unlock(&s->_lock);
    if (ok && synchronously) {
        vs_speech_flush_out_of_state(s, kVSSpeechStateStopping);
    }
    return ok;
}

Boolean VSSpeechStop(VSSpeechRef speech, CFErrorRef *error) {
    return VSSpeechStopAtNextMark(speech, 0, false, error);
}

Boolean VSSpeechContinue(VSSpeechRef speech, CFErrorRef *error) {
    if (speech == NULL) return false;
    struct __VSSpeech *s = (struct __VSSpeech *)speech;
    CFAllocatorRef alloc = CFGetAllocator(s);
    pthread_mutex_lock(&s->_lock);
    Boolean ok = false;
    if (s->_state != kVSSpeechStatePausing && s->_state != kVSSpeechStatePaused) {
        if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorInvalidState, CFSTR("cannot continue when not paused"));
        }
        pthread_mutex_unlock(&s->_lock);
        return false;
    }
    if (s->_connection == NULL) {
        if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorConnectionFailed, CFSTR("connection to server lost"));
        }
        pthread_mutex_unlock(&s->_lock);
        return false;
    }
    CFMachPortRef srv = _VSServerConnectionCopyServerPort(s->_connection);
    CFMachPortRef cli = _VSServerConnectionCopyClientPort(s->_connection);
    if (srv != NULL && cli != NULL) {
        uint8_t accepted = 0;
        kern_return_t kr = remote_VSSpeechContinue((mach_port_t)CFMachPortGetPort(srv), (mach_port_t)CFMachPortGetPort(cli), &accepted);
        if (kr == KERN_SUCCESS && accepted != 0) {
            s->_state = kVSSpeechStateStarting;
            ok = true;
        } else if (error != NULL) {
            *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorRequestFailed, CFSTR("speech request could not be continued"));
        }
    } else if (error != NULL) {
        *error = VSErrorCreate(alloc, kVSErrorDomain, VSErrorConnectionFailed, CFSTR("connection invalid"));
    }
    if (srv != NULL) CFRelease(srv);
    if (cli != NULL) CFRelease(cli);
    pthread_mutex_unlock(&s->_lock);
    return ok;
}
