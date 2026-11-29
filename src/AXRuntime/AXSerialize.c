#include "AXRuntimeInternal.h"

#define AX_SERIALIZE_MAGIC 0x6f77656eU /* "newo" little-endian */

enum {
    kAXSerTagString = 0,
    kAXSerTagNumber = 1,
    kAXSerTagBoolean = 2,
    kAXSerTagArray = 3,
    kAXSerTagDictionary = 4,
    kAXSerTagData = 5,
    kAXSerTagDate = 6,
    kAXSerTagURL = 7,
    kAXSerTagNull = 8,
    kAXSerTagAttributedString = 9,
    kAXSerTagUIElement = 10,
    kAXSerTagValue = 11,
    kAXSerTagCGColor = 12
};

typedef struct AXSerializeState {
    uint8_t *buf;
    uint8_t *cur;
    uint32_t capacity;
    uint32_t chunkSize;
    CFMutableDictionaryRef visited;
} AXSerializeState;

typedef AXError (*AXSerializeFn)(CFTypeRef obj, AXSerializeState *state);
typedef AXError (*AXUnserializeFn)(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);

static inline uint16_t _swap16(uint16_t v) {
    return (uint16_t)((v << 8) | (v >> 8));
}

static inline uint32_t _swap32(uint32_t v) {
    return (v << 24) | ((v << 8) & 0x00ff0000U) | ((v >> 8) & 0x0000ff00U) | (v >> 24);
}

static uint64_t _readSwap64(const void *base, uintptr_t offset) {
    const uint8_t *p = (const uint8_t *)base + offset;
    uint32_t lo, hi;
    bcopy(p, &lo, 4);
    bcopy(p + 4, &hi, 4);
    return ((uint64_t)_swap32(lo) << 32) | (uint64_t)_swap32(hi);
}

static void _swapUint16Array(uint16_t *arr, CFIndex count) {
    for (CFIndex i = 0; i < count; i++) {
        arr[i] = _swap16(arr[i]);
    }
}

static void _swapUint32Array(uint32_t *arr, CFIndex count) {
    for (CFIndex i = 0; i < count; i++) {
        arr[i] = _swap32(arr[i]);
    }
}

static AXError _reserveSpace(AXSerializeState *state, uint32_t addBytes) {
    uint32_t used = (uint32_t)(state->cur - state->buf);
    uint32_t needed = used + addBytes;
    if (state->capacity < needed) {
        uint32_t chunk = state->chunkSize;
        uint32_t rem = needed % chunk;
        if (rem != 0) {
            needed = (needed + chunk) - rem;
        }
        uint8_t *newBuf = (uint8_t *)mmap(NULL, needed, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
        if (newBuf == MAP_FAILED) {
            return kAXErrorFailure;
        }
        if (vm_copy(mach_task_self_, (vm_address_t)state->buf, used, (vm_address_t)newBuf) != KERN_SUCCESS) {
            bcopy(state->buf, newBuf, used);
        }
        munmap(state->buf, state->capacity);
        state->buf = newBuf;
        state->capacity = needed;
        state->cur = newBuf + used;
    }
    return kAXErrorSuccess;
}

static AXSerializeFn _getSerializeMethodForType(CFTypeRef obj);

static AXError _cfStringSerialize(CFTypeRef obj, AXSerializeState *state) {
    CFStringRef str = (CFStringRef)obj;
    uint32_t len = (uint32_t)CFStringGetLength(str);
    uint32_t hdr[2] = { kAXSerTagString, len };
    AXError err = _reserveSpace(state, 8 + len * 2);
    if (err != kAXErrorSuccess) {
        return err;
    }
    bcopy(hdr, state->cur, 8);
    state->cur += 8;
    CFStringGetCharacters(str, CFRangeMake(0, (CFIndex)len), (UniChar *)state->cur);
    state->cur += len * 2;
    return kAXErrorSuccess;
}

static AXError _cfNumberSerialize(CFTypeRef obj, AXSerializeState *state) {
    CFNumberRef num = (CFNumberRef)obj;
    CFNumberType numType = CFNumberGetType(num);
    uint32_t byteSize = (uint32_t)CFNumberGetByteSize(num);
    uint32_t hdr[3] = { kAXSerTagNumber, (uint32_t)numType, byteSize };
    AXError err = _reserveSpace(state, 12 + byteSize);
    if (err != kAXErrorSuccess) {
        return err;
    }
    bcopy(hdr, state->cur, 12);
    state->cur += 12;
    if (!CFNumberGetValue(num, numType, state->cur)) {
        return kAXErrorFailure;
    }
    state->cur += byteSize;
    return kAXErrorSuccess;
}

static AXError _cfBooleanSerialize(CFTypeRef obj, AXSerializeState *state) {
    uint8_t rec[8];
    uint32_t tag = kAXSerTagBoolean;
    bcopy(&tag, rec, 4);
    rec[4] = CFBooleanGetValue((CFBooleanRef)obj) ? 1 : 0;
    rec[5] = rec[6] = rec[7] = 0;
    AXError err = _reserveSpace(state, 8);
    if (err == kAXErrorSuccess) {
        bcopy(rec, state->cur, 8);
        state->cur += 8;
    }
    return err;
}

static AXError _cfDataSerialize(CFTypeRef obj, AXSerializeState *state) {
    CFDataRef data = (CFDataRef)obj;
    uint32_t len = (uint32_t)CFDataGetLength(data);
    uint32_t hdr[2] = { kAXSerTagData, len };
    AXError err = _reserveSpace(state, 8 + len);
    if (err == kAXErrorSuccess) {
        bcopy(hdr, state->cur, 8);
        state->cur += 8;
        CFDataGetBytes(data, CFRangeMake(0, (CFIndex)len), state->cur);
        state->cur += len;
    }
    return err;
}

static AXError _cfDateSerialize(CFTypeRef obj, AXSerializeState *state) {
    uint32_t tag = kAXSerTagDate;
    CFAbsoluteTime at = CFDateGetAbsoluteTime((CFDateRef)obj);
    AXError err = _reserveSpace(state, 12);
    if (err == kAXErrorSuccess) {
        bcopy(&tag, state->cur, 4);
        bcopy(&at, state->cur + 4, 8);
        state->cur += 12;
    }
    return err;
}

static AXError _cfNullSerialize(CFTypeRef obj, AXSerializeState *state) {
    (void)obj;
    uint32_t tag = kAXSerTagNull;
    AXError err = _reserveSpace(state, 4);
    if (err == kAXErrorSuccess) {
        bcopy(&tag, state->cur, 4);
        state->cur += 4;
    }
    return err;
}

static AXError _cfURLSerialize(CFTypeRef obj, AXSerializeState *state) {
    CFURLRef url = (CFURLRef)obj;
    CFURLRef baseURL = CFURLGetBaseURL(url);
    CFStringRef baseStr = (baseURL != NULL) ? CFURLGetString(baseURL) : NULL;
    uint8_t rec[8];
    uint32_t tag = kAXSerTagURL;
    bcopy(&tag, rec, 4);
    rec[4] = (baseStr != NULL) ? 2 : 1;
    rec[5] = rec[6] = rec[7] = 0;

    AXError err = _reserveSpace(state, 8);
    if (err == kAXErrorSuccess) {
        bcopy(rec, state->cur, 8);
        state->cur += 8;
        err = _cfStringSerialize(CFURLGetString(url), state);
        if (err == kAXErrorSuccess && baseStr != NULL) {
            err = _cfStringSerialize(baseStr, state);
        }
    }
    return err;
}

static AXError _axUIElementSerialize(CFTypeRef obj, AXSerializeState *state) {
    const struct __AXUIElement *elem = (const struct __AXUIElement *)obj;
    uint32_t rec[4];
    rec[0] = kAXSerTagUIElement;
    rec[1] = (uint32_t)elem->pid;
    bcopy(&elem->uid, &rec[2], 8);
    AXError err = _reserveSpace(state, 16);
    if (err == kAXErrorSuccess) {
        bcopy(rec, state->cur, 16);
        state->cur += 16;
    }
    return err;
}

static AXError _axValueSerialize(CFTypeRef obj, AXSerializeState *state) {
    const struct __AXValue *val = (const struct __AXValue *)obj;
    uint32_t sz = (uint32_t)val->size;
    uint32_t hdr[3] = { kAXSerTagValue, (uint32_t)val->type, sz };
    AXError err = _reserveSpace(state, 12 + sz);
    if (err == kAXErrorSuccess) {
        bcopy(hdr, state->cur, 12);
        state->cur += 12;
        bcopy(val->data, state->cur, sz);
        state->cur += sz;
    }
    return err;
}

static AXError _cgColorSerialize(CFTypeRef obj, AXSerializeState *state) {
    CGColorRef color = (CGColorRef)obj;
    CGColorSpaceRef space = CGColorGetColorSpace(color);
    if (space == NULL) {
        return kAXErrorFailure;
    }
    uint32_t model = (uint32_t)CGColorSpaceGetColorSpaceModel(space);
    if (model > (uint32_t)kCGColorSpaceModelCMYK) {
        return kAXErrorIllegalArgument;
    }
    uint32_t nComp = (uint32_t)CGColorGetNumberOfComponents(color);
    uint32_t hdr[3] = { kAXSerTagCGColor, model, nComp };
    AXError err = _reserveSpace(state, 12 + nComp * 4);
    if (err == kAXErrorSuccess) {
        bcopy(hdr, state->cur, 12);
        state->cur += 12;
        const CGFloat *comps = CGColorGetComponents(color);
        bcopy(comps, state->cur, nComp * 4);
        state->cur += nComp * 4;
    }
    return err;
}

struct AXContainerApplyCtx {
    AXError err;
    AXSerializeState *state;
};

static void _serializeDictApplier(const void *key, const void *value, void *context) {
    struct AXContainerApplyCtx *ctx = (struct AXContainerApplyCtx *)context;
    if (ctx->err != kAXErrorSuccess) {
        return;
    }
    AXSerializeFn keyFn = _getSerializeMethodForType(key);
    if (keyFn == NULL) {
        ctx->err = kAXErrorIllegalArgument;
        return;
    }
    ctx->err = keyFn(key, ctx->state);
    if (ctx->err != kAXErrorSuccess) {
        return;
    }
    AXSerializeFn valFn = _getSerializeMethodForType(value);
    if (valFn == NULL) {
        ctx->err = kAXErrorIllegalArgument;
        return;
    }
    ctx->err = valFn(value, ctx->state);
}

static void _serializeArrayApplier(const void *value, void *context) {
    struct AXContainerApplyCtx *ctx = (struct AXContainerApplyCtx *)context;
    if (ctx->err != kAXErrorSuccess) {
        return;
    }
    AXSerializeFn fn = _getSerializeMethodForType(value);
    if (fn == NULL) {
        ctx->err = kAXErrorIllegalArgument;
        return;
    }
    ctx->err = fn(value, ctx->state);
}

static AXError _cfDictionarySerialize(CFTypeRef obj, AXSerializeState *state) {
    CFDictionaryRef dict = (CFDictionaryRef)obj;
    CFIndex count = CFDictionaryGetCount(dict);
    if (state->visited == NULL) {
        state->visited = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    } else if (CFDictionaryGetValue(state->visited, dict) != NULL) {
        return kAXErrorIllegalArgument;
    }
    CFDictionarySetValue(state->visited, dict, (const void *)1);

    uint32_t hdr[2] = { kAXSerTagDictionary, (uint32_t)count };
    AXError err = _reserveSpace(state, 8);
    if (err == kAXErrorSuccess) {
        bcopy(hdr, state->cur, 8);
        state->cur += 8;
        if (count > 0) {
            struct AXContainerApplyCtx ctx = { kAXErrorSuccess, state };
            CFDictionaryApplyFunction(dict, _serializeDictApplier, &ctx);
            err = ctx.err;
        }
        CFDictionaryRemoveValue(state->visited, dict);
    }
    return err;
}

static AXError _cfArraySerialize(CFTypeRef obj, AXSerializeState *state) {
    CFArrayRef arr = (CFArrayRef)obj;
    CFIndex count = CFArrayGetCount(arr);
    if (state->visited == NULL) {
        state->visited = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    } else if (CFDictionaryGetValue(state->visited, arr) != NULL) {
        return kAXErrorIllegalArgument;
    }
    CFDictionarySetValue(state->visited, arr, (const void *)1);

    uint32_t hdr[2] = { kAXSerTagArray, (uint32_t)count };
    AXError err = _reserveSpace(state, 8);
    if (err == kAXErrorSuccess) {
        bcopy(hdr, state->cur, 8);
        state->cur += 8;
        if (count > 0) {
            struct AXContainerApplyCtx ctx = { kAXErrorSuccess, state };
            CFArrayApplyFunction(arr, CFRangeMake(0, count), _serializeArrayApplier, &ctx);
            err = ctx.err;
        }
        CFDictionaryRemoveValue(state->visited, arr);
    }
    return err;
}

static AXError _cfAttributedStringSerialize(CFTypeRef obj, AXSerializeState *state) {
    CFAttributedStringRef aStr = AXIsAXAttributedString(obj)
        ? AXGetCFAttributedStringFromAXAttributedString(obj)
        : (CFAttributedStringRef)obj;
    CFIndex nRuns = _CFAttributedStringGetNumberOfRuns(aStr, 0);
    if (nRuns < 0) {
        return kAXErrorFailure;
    }
    uint32_t hdr[2] = { kAXSerTagAttributedString, (uint32_t)nRuns };
    AXError err = _reserveSpace(state, (uint32_t)((nRuns + 1) * 8));
    if (err != kAXErrorSuccess) {
        return err;
    }
    bcopy(hdr, state->cur, 8);
    state->cur += 8;

    CFDictionaryRef *runDicts = NULL;
    if (nRuns > 0) {
        runDicts = (CFDictionaryRef *)malloc((size_t)nRuns * sizeof(CFDictionaryRef));
        if (runDicts == NULL) {
            return kAXErrorFailure;
        }
        _CFAttributedStringGetRuns(aStr, 0, runDicts, (CFRange *)state->cur);
        state->cur += nRuns * 8;
    }

    err = _cfStringSerialize(CFAttributedStringGetString(aStr), state);
    for (CFIndex i = 0; i < nRuns && err == kAXErrorSuccess; i++) {
        err = _cfDictionarySerialize(runDicts[i], state);
    }

    if (nRuns > 0 && runDicts != NULL) {
        free(runDicts);
    }
    return err;
}

static AXSerializeFn _getSerializeMethodForType(CFTypeRef obj) {
    CFTypeID typeID = CFGetTypeID(obj);
    if (AXIsAXAttributedString(obj)) {
        return _cfAttributedStringSerialize;
    }
    if (typeID == CFStringGetTypeID()) return _cfStringSerialize;
    if (typeID == CFNumberGetTypeID()) return _cfNumberSerialize;
    if (typeID == CFBooleanGetTypeID()) return _cfBooleanSerialize;
    if (typeID == AXUIElementGetTypeID()) return _axUIElementSerialize;
    if (typeID == AXValueGetTypeID()) return _axValueSerialize;
    if (typeID == CFArrayGetTypeID()) return _cfArraySerialize;
    if (typeID == CFDictionaryGetTypeID()) return _cfDictionarySerialize;
    if (typeID == CFDataGetTypeID()) return _cfDataSerialize;
    if (typeID == CFDateGetTypeID()) return _cfDateSerialize;
    if (typeID == CFURLGetTypeID()) return _cfURLSerialize;
    if (typeID == CFNullGetTypeID()) return _cfNullSerialize;
    if (typeID == CFAttributedStringGetTypeID()) return _cfAttributedStringSerialize;
    if (typeID == CGColorGetTypeID()) return _cgColorSerialize;
    return NULL;
}

AXError AXSerializeCFType(CFTypeRef value, CFAllocatorRef unusedAlloc, int chunkPages, void **outBuffer, uint32_t *outSize, uint32_t *outCapacity) {
    (void)unusedAlloc;
    if (outBuffer == NULL || outSize == NULL || outCapacity == NULL) {
        return kAXErrorIllegalArgument;
    }
    *outSize = 0;
    if (value == NULL) {
        return kAXErrorIllegalArgument;
    }
    AXSerializeFn fn = _getSerializeMethodForType(value);
    if (fn == NULL) {
        return kAXErrorIllegalArgument;
    }
    uint32_t chunkSize = (chunkPages == 0) ? 0x14000U : ((uint32_t)chunkPages << 12);
    uint8_t *buf = (uint8_t *)*outBuffer;
    uint32_t cap = *outCapacity;
    if (buf == NULL) {
        buf = (uint8_t *)mmap(NULL, chunkSize, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
        if (buf == MAP_FAILED) {
            return kAXErrorFailure;
        }
        cap = chunkSize;
    }

    AXSerializeState state;
    state.buf = buf;
    state.cur = buf + 4;
    state.capacity = cap;
    state.chunkSize = chunkSize;
    state.visited = NULL;

    uint32_t magic = AX_SERIALIZE_MAGIC;
    bcopy(&magic, buf, 4);

    AXError err = fn(value, &state);
    if (err == kAXErrorSuccess || *outBuffer != NULL) {
        *outBuffer = state.buf;
        *outCapacity = state.capacity;
        *outSize = (uint32_t)(state.cur - state.buf);
    } else {
        munmap(state.buf, state.capacity);
        *outBuffer = NULL;
        *outCapacity = 0;
    }
    if (state.visited != NULL) {
        CFRelease(state.visited);
    }
    return err;
}

void SerializeCFType(CFTypeRef value, void **outBuffer, uint32_t *outCapacity) {
    uint32_t unusedSize = 0;
    *outCapacity = 0;
    *outBuffer = NULL;
    AXSerializeCFType(value, NULL, 0, outBuffer, &unusedSize, outCapacity);
}

/* --- Unserialization --- */

static AXError _cfStringUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cfNumberUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cfBooleanUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cfArrayUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cfDictionaryUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cfDataUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cfDateUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cfURLUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cfNullUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cfAttributedStringUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _axElementUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _axValueUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);
static AXError _cgColorUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap);

static const AXUnserializeFn sUnserializeFunctions[13] = {
    _cfStringUnserialize,
    _cfNumberUnserialize,
    _cfBooleanUnserialize,
    _cfArrayUnserialize,
    _cfDictionaryUnserialize,
    _cfDataUnserialize,
    _cfDateUnserialize,
    _cfURLUnserialize,
    _cfNullUnserialize,
    _cfAttributedStringUnserialize,
    _axElementUnserialize,
    _axValueUnserialize,
    _cgColorUnserialize
};

static uint32_t _readU32(const uint8_t *p, Boolean needSwap) {
    uint32_t v;
    bcopy(p, &v, 4);
    return needSwap ? _swap32(v) : v;
}

static AXError _cfNullUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    (void)alloc;
    (void)needSwap;
    *cursor += 4;
    *outObj = CFRetain(kCFNull);
    return kAXErrorSuccess;
}

static AXError _cfBooleanUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    (void)alloc;
    (void)needSwap;
    Boolean b = ((*cursor)[4] != 0);
    *outObj = CFRetain(b ? kCFBooleanTrue : kCFBooleanFalse);
    *cursor += 8;
    return kAXErrorSuccess;
}

static AXError _cfDateUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    CFAbsoluteTime at;
    if (needSwap) {
        uint64_t swapped = _readSwap64(*cursor + 4, 0);
        bcopy(&swapped, &at, 8);
    } else {
        bcopy(*cursor + 4, &at, 8);
    }
    *outObj = CFDateCreate(alloc, at);
    *cursor += 12;
    return kAXErrorSuccess;
}

static AXError _cfDataUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    uint32_t len = _readU32(*cursor + 4, needSwap);
    *outObj = CFDataCreate(alloc, *cursor + 8, (CFIndex)len);
    *cursor += 8 + len;
    return kAXErrorSuccess;
}

static AXError _cfStringUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    uint32_t len = _readU32(*cursor + 4, needSwap);
    uint8_t *p = (uint8_t *)(*cursor + 8);
    if (needSwap) {
        _swapUint16Array((uint16_t *)p, (CFIndex)len);
    }
    *outObj = CFStringCreateWithCharacters(alloc, (const UniChar *)p, (CFIndex)len);
    *cursor += 8 + len * 2;
    return kAXErrorSuccess;
}

static AXError _cfNumberUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    (void)alloc;
    uint8_t *base = (uint8_t *)*cursor;
    uint32_t numType = _readU32(base + 4, needSwap);
    uint32_t byteSize = _readU32(base + 8, needSwap);
    if (needSwap && (int32_t)byteSize > 1) {
        uint8_t *payload = base + 12;
        if ((byteSize & 3U) == 0) {
            _swapUint32Array((uint32_t *)payload, (CFIndex)(byteSize >> 2));
        } else {
            _swapUint16Array((uint16_t *)payload, (CFIndex)(byteSize >> 1));
        }
    }
    uint8_t alignedVal[16] __attribute__((aligned(8)));
    if (byteSize <= sizeof(alignedVal)) {
        bcopy(base + 12, alignedVal, byteSize);
        *outObj = CFNumberCreate(kCFAllocatorMalloc, (CFNumberType)numType, alignedVal);
    } else {
        *outObj = CFNumberCreate(kCFAllocatorMalloc, (CFNumberType)numType, base + 12);
    }
    *cursor = base + 12 + byteSize;
    return kAXErrorSuccess;
}

static AXError _cfURLUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    uint8_t numParts = (*cursor)[4];
    *cursor += 8;
    CFTypeRef str1 = NULL;
    AXError err = _cfStringUnserialize(alloc, cursor, &str1, needSwap);
    if (err != kAXErrorSuccess) {
        return err;
    }
    if (numParts < 2) {
        *outObj = CFURLCreateWithString(alloc, (CFStringRef)str1, NULL);
        CFRelease(str1);
        return kAXErrorSuccess;
    }
    CFTypeRef str2 = NULL;
    err = _cfStringUnserialize(alloc, cursor, &str2, needSwap);
    if (err == kAXErrorSuccess) {
        CFURLRef baseURL = CFURLCreateWithString(alloc, (CFStringRef)str2, NULL);
        CFRelease(str2);
        *outObj = CFURLCreateWithString(alloc, (CFStringRef)str1, baseURL);
        CFRelease(str1);
        if (baseURL != NULL) {
            CFRelease(baseURL);
        }
        return kAXErrorSuccess;
    }
    CFRelease(str1);
    return err;
}

static AXError _cfArrayUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    uint32_t count = _readU32(*cursor + 4, needSwap);
    *cursor += 8;
    if (count == 0) {
        *outObj = CFArrayCreate(alloc, NULL, 0, &kCFTypeArrayCallBacks);
        return kAXErrorSuccess;
    }
    CFMutableArrayRef arr = CFArrayCreateMutable(alloc, (CFIndex)count, &kCFTypeArrayCallBacks);
    for (uint32_t i = 0; i < count; i++) {
        uint32_t tag = _readU32(*cursor, needSwap);
        if (tag >= 13) {
            CFRelease(arr);
            return kAXErrorIllegalArgument;
        }
        CFTypeRef elem = NULL;
        AXError err = sUnserializeFunctions[tag](alloc, cursor, &elem, needSwap);
        if (err != kAXErrorSuccess) {
            CFRelease(arr);
            return err;
        }
        CFArrayInsertValueAtIndex(arr, (CFIndex)i, elem);
        CFRelease(elem);
    }
    *outObj = arr;
    return kAXErrorSuccess;
}

static AXError _cfDictionaryUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    uint32_t count = _readU32(*cursor + 4, needSwap);
    *cursor += 8;
    if (count == 0) {
        *outObj = CFDictionaryCreate(alloc, NULL, NULL, 0,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        return kAXErrorSuccess;
    }
    CFMutableDictionaryRef dict = CFDictionaryCreateMutable(alloc, (CFIndex)count,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    for (uint32_t i = 0; i < count; i++) {
        uint32_t ktag = _readU32(*cursor, needSwap);
        if (ktag >= 13) {
            CFRelease(dict);
            return kAXErrorIllegalArgument;
        }
        CFTypeRef k = NULL;
        AXError err = sUnserializeFunctions[ktag](alloc, cursor, &k, needSwap);
        if (err != kAXErrorSuccess) {
            CFRelease(dict);
            return err;
        }
        uint32_t vtag = _readU32(*cursor, needSwap);
        if (vtag >= 13) {
            CFRelease(k);
            CFRelease(dict);
            return kAXErrorIllegalArgument;
        }
        CFTypeRef v = NULL;
        err = sUnserializeFunctions[vtag](alloc, cursor, &v, needSwap);
        if (err != kAXErrorSuccess) {
            CFRelease(k);
            CFRelease(dict);
            return err;
        }
        CFDictionarySetValue(dict, k, v);
        CFRelease(k);
        CFRelease(v);
    }
    *outObj = dict;
    return kAXErrorSuccess;
}

static AXError _axElementUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    (void)alloc;
    const uint8_t *base = *cursor;
    pid_t pid = (pid_t)_readU32(base + 4, needSwap);
    uint64_t uid;
    if (needSwap) {
        uid = _readSwap64(base + 8, 0);
    } else {
        bcopy(base + 8, &uid, 8);
    }
    *outObj = _AXUIElementCreateInternal(pid, uid);
    *cursor = base + 16;
    return kAXErrorSuccess;
}

static AXError _axValueUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    (void)alloc;
    uint8_t *base = (uint8_t *)*cursor;
    AXValueType type = (AXValueType)_readU32(base + 4, needSwap);
    uint32_t sz = _readU32(base + 8, needSwap);
    if (needSwap && (sz & 3U) == 0) {
        _swapUint32Array((uint32_t *)(base + 12), (CFIndex)(sz >> 2));
    }
    *outObj = AXValueCreate(type, base + 12);
    *cursor = base + 12 + sz;
    return kAXErrorSuccess;
}

static AXError _cgColorUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    (void)alloc;
    uint8_t *base = (uint8_t *)*cursor;
    int32_t model = (int32_t)_readU32(base + 4, needSwap);
    uint32_t nComp = _readU32(base + 8, needSwap);
    if (needSwap) {
        _swapUint32Array((uint32_t *)(base + 12), (CFIndex)nComp);
    }
    CGColorSpaceRef space = NULL;
    if (model == kCGColorSpaceModelRGB) {
        space = CGColorSpaceCreateDeviceRGB();
    } else if (model == kCGColorSpaceModelCMYK) {
        space = CGColorSpaceCreateDeviceCMYK();
    } else if (model == kCGColorSpaceModelMonochrome) {
        space = CGColorSpaceCreateDeviceGray();
    } else {
        return kAXErrorIllegalArgument;
    }
    if (space == NULL) {
        return kAXErrorFailure;
    }
    CGFloat comps[8];
    if (nComp <= 8) {
        bcopy(base + 12, comps, nComp * 4);
        *outObj = CGColorCreate(space, comps);
    } else {
        *outObj = CGColorCreate(space, (const CGFloat *)(base + 12));
    }
    CFRelease(space);
    *cursor = base + 12 + nComp * 4;
    return kAXErrorSuccess;
}

static AXError _cfAttributedStringUnserialize(CFAllocatorRef alloc, const uint8_t **cursor, CFTypeRef *outObj, Boolean needSwap) {
    uint32_t nRuns = _readU32(*cursor + 4, needSwap);
    uint8_t *rangesBase = (uint8_t *)(*cursor + 8);
    *cursor = rangesBase;
    if (needSwap) {
        _swapUint32Array((uint32_t *)rangesBase, (CFIndex)(nRuns * 2));
    }

    AXError err = kAXErrorSuccess;
    CFTypeRef strObj = NULL;
    CFTypeRef cfAttrResult = NULL;

    if (nRuns == 0) {
        err = _cfStringUnserialize(alloc, cursor, &strObj, needSwap);
        if (err == kAXErrorSuccess) {
            cfAttrResult = CFAttributedStringCreate(alloc, (CFStringRef)strObj, NULL);
            CFRelease(strObj);
        }
    } else {
        *cursor += nRuns * 8;
        err = _cfStringUnserialize(alloc, cursor, &strObj, needSwap);
        if (err == kAXErrorSuccess) {
            CFTypeRef *dicts = (CFTypeRef *)malloc(nRuns * sizeof(CFTypeRef));
            memset(dicts, 0, nRuns * sizeof(CFTypeRef));
            for (uint32_t i = 0; i < nRuns && err == kAXErrorSuccess; i++) {
                err = _cfDictionaryUnserialize(alloc, cursor, &dicts[i], needSwap);
            }
            if (err == kAXErrorSuccess) {
                CFAttributedStringRef baseAttr = CFAttributedStringCreate(alloc, (CFStringRef)strObj, NULL);
                CFMutableAttributedStringRef mutAttr = CFAttributedStringCreateMutableCopy(kCFAllocatorMalloc, 0, baseAttr);
                CFRelease(baseAttr);
                for (uint32_t i = 0; i < nRuns; i++) {
                    CFRange r;
                    bcopy(rangesBase + i * 8, &r, 8);
                    CFAttributedStringSetAttributes(mutAttr, r, (CFDictionaryRef)dicts[i], false);
                }
                cfAttrResult = mutAttr;
            }
            for (uint32_t i = 0; i < nRuns; i++) {
                if (dicts[i] != NULL) {
                    CFRelease(dicts[i]);
                }
            }
            free(dicts);
            CFRelease(strObj);
        }
    }

    if (cfAttrResult != NULL) {
        *outObj = AXCreateAXAttributedStringFromCFAttributedString((CFAttributedStringRef)cfAttrResult);
        CFRelease(cfAttrResult);
    }
    return err;
}

AXError AXUnserializeCFType(CFAllocatorRef allocator, CFTypeRef unused, const void *buffer, uint32_t size, CFTypeRef *outValue) {
    (void)unused;
    if (outValue == NULL || size < 8 || buffer == NULL) {
        return kAXErrorIllegalArgument;
    }
    *outValue = NULL;
    const uint8_t *bytes = (const uint8_t *)buffer;
    uint32_t magic;
    bcopy(bytes, &magic, 4);
    Boolean needSwap = (magic != AX_SERIALIZE_MAGIC);
    const uint8_t *cursor = bytes + 4;
    uint32_t tag = _readU32(cursor, needSwap);
    if (tag >= 13) {
        return kAXErrorIllegalArgument;
    }
    return sUnserializeFunctions[tag](allocator, &cursor, outValue, needSwap);
}

void UnserializeCFType(const void *buffer, uint32_t size, CFTypeRef *outValue) {
    AXUnserializeCFType(NULL, NULL, buffer, size, outValue);
}
