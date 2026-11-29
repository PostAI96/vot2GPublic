#include "vo2g_objc.h"
#include "AXRuntime.h"

/* Forward declarations for internal / MIG RPC loopback tests */
extern uint32_t _AXMIGCopyAttributeNames(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGCopyAttributeValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, void *outData, uint32_t *outLen, uint32_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGGetAttributeValueCount(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, CFIndex *outCount, AXError *outErr);
extern uint32_t _AXMIGIsAttributeSettable(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, uint32_t *outSettable, AXError *outErr);
extern uint32_t _AXMIGSetAttributeValue(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, AXError *outErr);
extern uint32_t _AXMIGCopyMultipleAttributeValues(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, uint32_t options, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr);
extern uint32_t _AXMIGCopyElementAtPosition(mach_port_t serverPort, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t xBits, uint32_t yBits, uint32_t *outPid, uint64_t *outUid, void *outUnusedBuf, uint32_t *outUnusedLen, AXError *outErr);
extern mach_msg_return_t _XMIGPostNotification(mach_port_t port, mach_msg_timeout_t timeout, uint32_t pid, uint64_t uid, uint32_t notification, const void *inlineData, uint32_t inlineLen, vm_address_t oolData, uint32_t oolLen, uint32_t refcon);
extern struct mig_subsystem _AXXMIGAccessibilityClientDefs_subsystem;
extern int fflush(void *stream);

static int g_fails = 0;

static void check_cond(int ok, const char *name) {
    if (!ok) {
        printf("FAIL: %s\n", name);
        g_fails++;
    } else {
        printf("PASS: %s\n", name);
    }
    fflush(NULL);
}

/* Mock server state for IPC / MIG loopback */
static int g_mockCalls = 0;
static CFTypeRef g_mockSetValue = NULL;
static uint64_t g_mockSetUid = 0;

static AXError mock_copyAttrNames(uint64_t uid, CFArrayRef *names, void *userData) {
    (void)userData;
    g_mockCalls++;
    if (uid != 123456789012ULL) return kAXErrorInvalidUIElement;
    const void *arr[2] = { CFSTR("AXLabel"), CFSTR("AXValue") };
    *names = CFArrayCreate(NULL, arr, 2, &kCFTypeArrayCallBacks);
    return kAXErrorSuccess;
}

static AXError mock_copyAttrValue(uint64_t uid, uint32_t attr, CFTypeRef *value, void *userData) {
    (void)uid;
    (void)userData;
    g_mockCalls++;
    if (attr == 1) {
        *value = CFRetain(CFSTR("Hello-AX"));
        return kAXErrorSuccess;
    }
    if (attr == 2) {
        /* Large string (>4096 serialized bytes) to test OOL reply */
        NSMutableString *big = [NSMutableString string];
        for (int i = 0; i < 300; i++) {
            [big appendString:@"0123456789"];
        }
        *value = [big copyWithZone:NULL];
        return kAXErrorSuccess;
    }
    return kAXErrorAttributeUnsupported;
}

static AXError mock_isSettable(uint64_t uid, uint32_t attr, CFBooleanRef *settable, void *userData) {
    (void)uid;
    (void)attr;
    (void)userData;
    g_mockCalls++;
    *settable = (CFBooleanRef)CFRetain(kCFBooleanTrue);
    return kAXErrorSuccess;
}

static AXError mock_setAttrValue(uint64_t uid, uint32_t attr, CFTypeRef value, void *userData) {
    (void)attr;
    (void)userData;
    g_mockCalls++;
    g_mockSetUid = uid;
    if (g_mockSetValue != NULL) CFRelease(g_mockSetValue);
    g_mockSetValue = CFRetain(value);
    return kAXErrorSuccess;
}

static AXError mock_getAttrCount(uint64_t uid, uint32_t attr, CFIndex *count, void *userData) {
    (void)uid;
    (void)attr;
    (void)userData;
    *count = 42;
    return kAXErrorSuccess;
}

static AXError mock_copyElemAtPos(uint64_t uid, float x, float y, AXUIElementRef *element, void *userData) {
    (void)uid;
    (void)userData;
    if ((int)x == 100 && (int)y == 200) {
        *element = _AXUIElementCreateInternal(getpid(), 0x1122334455667788ULL);
        return kAXErrorSuccess;
    }
    return kAXErrorFailure;
}

static AXError mock_copyMulti(uint64_t uid, CFArrayRef attrs, uint32_t options, CFArrayRef *values, void *userData) {
    (void)uid;
    (void)options;
    (void)userData;
    CFIndex n = CFArrayGetCount(attrs);
    CFMutableArrayRef out = CFArrayCreateMutable(NULL, n, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < n; i++) {
        CFArrayAppendValue(out, CFSTR("multi_ok"));
    }
    *values = out;
    return kAXErrorSuccess;
}

/* Observer test state */
static int g_obsFired = 0;
static uint32_t g_obsNotif = 0;
static pid_t g_obsPid = -1;
static void *g_obsRefcon = NULL;
static int g_obsPayloadMatch = 0;
static int g_obsOOLMatch = 0;
static CFRunLoopRef g_obsRL = NULL;

static void test_send_once_cb(mach_msg_header_t *msg, void *info) {
    (void)msg;
    (void)info;
}

static void test_no_senders_cb(mach_port_mscount_t mscount, mach_msg_header_t *msg, void *info) {
    (void)mscount;
    (void)msg;
    (void)info;
}

static void test_obs_cb(AXObserverRef obs, AXUIElementRef elem, uint32_t notification, CFTypeRef data, void *refcon) {
    (void)obs;
    g_obsFired++;
    g_obsNotif = notification;
    g_obsRefcon = refcon;
    AXUIElementGetPid(elem, &g_obsPid);
    if (notification == 1001 && data != NULL && CFEqual(data, CFSTR("obs_payload_ok"))) {
        g_obsPayloadMatch = 1;
    } else if (notification == 1002 && data != NULL && CFGetTypeID(data) == CFStringGetTypeID() &&
               CFStringGetLength((CFStringRef)data) == 3000 && refcon == (void *)0x12345678U) {
        g_obsOOLMatch = 1;
    }
    if (g_obsRL != NULL) {
        CFRunLoopStop(g_obsRL);
    }
}

/* Background MIG client thread context */
struct MigClientThreadArgs {
    mach_port_t serverPort;
    CFRunLoopRef serverRL;
    int allOk;
    volatile int done;
};

extern int pthread_create(void **thread, const void *attr, void *(*start_routine)(void *), void *arg);
extern int pthread_join(void *thread, void **retval);

static void *mig_client_thread(void *arg) {
    void *pool = NSPushAutoreleasePool(NULL);
    struct MigClientThreadArgs *ta = (struct MigClientThreadArgs *)arg;
    int ok = 1;
    uint8_t inlineBuf[4096];
    uint32_t inlineLen = 0;
    vm_address_t oolAddr = 0;
    uint32_t oolSize = 0;
    AXError axErr = 0;
    uint64_t testUid = 123456789012ULL;

    /* 1. CopyAttributeNames over Mach port */
    uint32_t mr = _AXMIGCopyAttributeNames(ta->serverPort, 3000, (uint32_t)getpid(), testUid, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr);
    if (mr != 0 || (axErr != kAXErrorSuccess && axErr != kAXErrorAPIDisabled)) {
        printf("  MIG CopyAttributeNames mr=0x%x axErr=%ld\n", mr, (long)axErr);
        ok = 0;
    } else if (axErr == kAXErrorSuccess) {
        CFTypeRef names = NULL;
        AXError uerr = AXUnserializeWrapper(inlineBuf, inlineLen, oolAddr, oolSize, &names);
        if (uerr != 0 || names == NULL || CFArrayGetCount((CFArrayRef)names) != 2) ok = 0;
        if (names != NULL) CFRelease(names);
        if (oolSize != 0 && oolAddr != 0) munmap((void *)(uintptr_t)oolAddr, oolSize);
    }

    /* 2. Large OOL CopyAttributeValue (attr=2 -> >4096 bytes) */
    inlineLen = 0; oolAddr = 0; oolSize = 0; axErr = 0;
    mr = _AXMIGCopyAttributeValue(ta->serverPort, 3000, (uint32_t)getpid(), testUid, 2, inlineBuf, &inlineLen, &oolAddr, &oolSize, &axErr);
    if (mr != 0) {
        printf("  MIG OOL CopyAttributeValue mr=0x%x\n", mr);
        ok = 0;
    } else if (axErr == kAXErrorSuccess) {
        CFTypeRef big = NULL;
        AXError uerr = AXUnserializeWrapper(inlineBuf, inlineLen, oolAddr, oolSize, &big);
        if (uerr != 0 || big == NULL || CFStringGetLength((CFStringRef)big) != 3000) {
            printf("  MIG OOL unserialize failed uerr=%ld big=%p\n", (long)uerr, big);
            ok = 0;
        }
        if (big != NULL) CFRelease(big);
        if (oolSize != 0 && oolAddr != 0) munmap((void *)(uintptr_t)oolAddr, oolSize);
    }

    /* 3. SetAttributeValue (inline) + OOL (>4096 bytes) */
    uint8_t sBuf[4096];
    uint32_t sLen = 0;
    vm_address_t sOOL = 0;
    uint32_t sOOLSz = 0;
    AXSerializeWrapper(CFSTR("set_inline_val"), false, sBuf, &sLen, &sOOL, &sOOLSz);
    mr = _AXMIGSetAttributeValue(ta->serverPort, 3000, (uint32_t)getpid(), testUid, 5, sBuf, sLen, sOOL, sOOLSz, &axErr);
    if (mr != 0) ok = 0;

    NSMutableString *bigSet = [NSMutableString string];
    for (int i = 0; i < 300; i++) [bigSet appendString:@"ABCDEFGHIJ"];
    sLen = 0; sOOL = 0; sOOLSz = 0;
    AXSerializeWrapper((CFTypeRef)bigSet, false, sBuf, &sLen, &sOOL, &sOOLSz);
    if (sOOLSz == 0 || sOOL == 0) {
        printf("  Expected OOL buffer for 3000-char string\n");
        ok = 0;
    } else {
        mr = _AXMIGSetAttributeValue(ta->serverPort, 3000, (uint32_t)getpid(), testUid, 5, sBuf, sLen, sOOL, sOOLSz, &axErr);
        if (mr != 0) ok = 0;
        munmap((void *)(uintptr_t)sOOL, sOOLSz);
    }

    /* 4. IsAttributeSettable + GetAttributeValueCount */
    uint32_t settable = 0;
    mr = _AXMIGIsAttributeSettable(ta->serverPort, 3000, (uint32_t)getpid(), testUid, 1, &settable, &axErr);
    if (mr != 0 || (axErr == kAXErrorSuccess && settable != 1)) ok = 0;

    CFIndex cnt = 0;
    mr = _AXMIGGetAttributeValueCount(ta->serverPort, 3000, (uint32_t)getpid(), testUid, 1, &cnt, &axErr);
    if (mr != 0 || (axErr == kAXErrorSuccess && cnt != 42)) ok = 0;

    /* 5. CopyElementAtPosition */
    uint32_t outPid = 0;
    uint64_t outUid = 0;
    uint8_t ubuf[1024];
    uint32_t ulen = 0;
    float px = 100.0f, py = 200.0f;
    uint32_t pxb, pyb;
    memcpy(&pxb, &px, 4);
    memcpy(&pyb, &py, 4);
    mr = _AXMIGCopyElementAtPosition(ta->serverPort, 3000, (uint32_t)getpid(), testUid, pxb, pyb, &outPid, &outUid, ubuf, &ulen, &axErr);
    if (mr != 0 || (axErr == kAXErrorSuccess && outUid != 0x1122334455667788ULL)) ok = 0;

    ta->allOk = ok;
    ta->done = 1;
    CFRunLoopStop(ta->serverRL);
    NSPopAutoreleasePool(pool);
    return NULL;
}

int main(void) {
    void *pool = NSPushAutoreleasePool(NULL);

    /* Test 1: Constants & Traits */
    int c_ok = (kAXButtonTrait == 0x1ULL)
        && (kAXSearchFieldTrait == 0x400ULL)
        && (kAXHeaderTrait == 0x10000ULL)
        && (kAXPopupButtonTrait == 0x10000000000ULL)
        && (kAXApplicationUID == 1ULL)
        && CFEqual(kAXPreferenceDomain, CFSTR("com.apple.Accessibility"))
        && CFEqual(UIAccessibilityTokenPhoneContext, CFSTR("UIAccessibilityTokenPhoneContext"));
    check_cond(c_ok, "constants_and_traits");

    /* Test 2: AXValue (all 5 types) */
    CGPoint pt = CGPointMake(12.5f, 34.25f), pt2 = CGPointZero;
    CGSize sz = CGSizeMake(100.0f, 200.0f), sz2 = CGSizeMake(0, 0);
    CGRect rc = CGRectMake(1.0f, 2.0f, 320.0f, 480.0f), rc2 = CGRectZero;
    CFRange rng = CFRangeMake(5, 17), rng2 = CFRangeMake(0, 0);
    AXError errIn = kAXErrorCannotComplete, errOut = 0;

    AXValueRef vp = AXValueCreate(kAXValueCGPointType, &pt);
    AXValueRef vp2 = AXValueCreate(kAXValueCGPointType, &pt);
    AXValueRef vs = AXValueCreate(kAXValueCGSizeType, &sz);
    AXValueRef vr = AXValueCreate(kAXValueCGRectType, &rc);
    AXValueRef vrg = AXValueCreate(kAXValueCFRangeType, &rng);
    AXValueRef ve = AXValueCreate(kAXValueAXErrorType, &errIn);
    CFStringRef vrDesc = CFCopyDescription(vr);

    int val_ok = (AXValueGetType(vp) == kAXValueCGPointType && AXValueGetValue(vp, kAXValueCGPointType, &pt2) && pt2.x == 12.5f && pt2.y == 34.25f)
        && CFEqual(vp, vp2)
        && (AXValueGetType(vs) == kAXValueCGSizeType && AXValueGetValue(vs, kAXValueCGSizeType, &sz2) && sz2.width == 100.0f && sz2.height == 200.0f)
        && (AXValueGetType(vr) == kAXValueCGRectType && AXValueGetValue(vr, kAXValueCGRectType, &rc2) && rc2.size.width == 320.0f && rc2.size.height == 480.0f)
        && (AXValueGetType(vrg) == kAXValueCFRangeType && AXValueGetValue(vrg, kAXValueCFRangeType, &rng2) && rng2.location == 5 && rng2.length == 17)
        && (AXValueGetType(ve) == kAXValueAXErrorType && AXValueGetValue(ve, kAXValueAXErrorType, &errOut) && errOut == kAXErrorCannotComplete)
        && (vrDesc != NULL && CFStringGetLength(vrDesc) > 10);
    if (vrDesc) CFRelease(vrDesc);
    CFRelease(vp); CFRelease(vp2); CFRelease(vs); CFRelease(vr); CFRelease(vrg); CFRelease(ve);
    check_cond(val_ok, "AXValue_all_5_types");

    /* Test 3: AXAttributedString */
    AXAttributedString *astr = [AXAttributedString axAttributedStringWithString:@"Hello VoiceOver"];
    [astr setAttribute:@"fr" forKey:(NSString *)UIAccessibilityTokenLanguage withRange:NSMakeRange(0, 5)];
    NSRange eff = NSMakeRange(0, 0);
    NSDictionary *attrs = [astr attributesAtIndex:1 effectiveRange:&eff];
    AXAttributedString *copied = [astr copyWithZone:NULL];
    int astr_ok = ([astr length] == 15)
        && ([astr characterAtIndex:6] == 'V')
        && ([astr isAXAttributedString] == YES)
        && AXIsAXAttributedString((CFTypeRef)astr)
        && ![@"plain" isAXAttributedString]
        && (eff.location == 0 && eff.length == 5)
        && [[attrs objectForKey:(NSString *)UIAccessibilityTokenLanguage] isEqualToString:@"fr"]
        && (AXGetCFAttributedStringFromAXAttributedString((CFTypeRef)astr) != NULL)
        && ([copied length] == 15);
    [copied replaceString:@"Updated"];
    astr_ok = astr_ok && ([copied length] == 7);
    [copied release];
    check_cond(astr_ok, "AXAttributedString");

    /* Test 4: Serialization & Unserialization across ALL 13 types + OOL */
    CFMutableDictionaryRef dict = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    int iVal = -42;
    double dVal = 3.14159265358979;
    float fVal = 2.5f;
    CFNumberRef nInt = CFNumberCreate(NULL, kCFNumberSInt32Type, &iVal);
    CFNumberRef nDbl = CFNumberCreate(NULL, kCFNumberFloat64Type, &dVal);
    CFNumberRef nFlt = CFNumberCreate(NULL, kCFNumberFloat32Type, &fVal);
    const void *arrItems[3] = { CFSTR("item1"), nInt, kCFBooleanFalse };
    CFArrayRef arrVal = CFArrayCreate(NULL, arrItems, 3, &kCFTypeArrayCallBacks);
    const uint8_t rawBytes[5] = { 0xde, 0xad, 0xbe, 0xef, 0x01 };
    CFDataRef dataVal = CFDataCreate(NULL, rawBytes, 5);
    CFDateRef dateVal = CFDateCreate(NULL, 123456.75);
    CFURLRef baseURL = CFURLCreateWithString(NULL, CFSTR("http://apple.com/"), NULL);
    CFURLRef urlVal = CFURLCreateWithString(NULL, CFSTR("accessibility"), baseURL);
    AXUIElementRef sysElem = AXUIElementCreateSystemWide();
    AXValueRef rectVal = AXValueCreate(kAXValueCGRectType, &rc);
    CGColorSpaceRef rgbSpace = CGColorSpaceCreateDeviceRGB();
    CGFloat rgbComps[4] = { 0.25f, 0.5f, 0.75f, 1.0f };
    CGColorRef rgbColor = CGColorCreate(rgbSpace, rgbComps);
    CGColorSpaceRef graySpace = CGColorSpaceCreateDeviceGray();
    CGFloat grayComps[2] = { 0.4f, 0.9f };
    CGColorRef grayColor = CGColorCreate(graySpace, grayComps);

    CFDictionarySetValue(dict, CFSTR("str"), CFSTR("Hello-Unicode-\u00e9"));
    CFDictionarySetValue(dict, CFSTR("int"), nInt);
    CFDictionarySetValue(dict, CFSTR("dbl"), nDbl);
    CFDictionarySetValue(dict, CFSTR("flt"), nFlt);
    CFDictionarySetValue(dict, CFSTR("bool"), kCFBooleanTrue);
    CFDictionarySetValue(dict, CFSTR("arr"), arrVal);
    CFDictionarySetValue(dict, CFSTR("data"), dataVal);
    CFDictionarySetValue(dict, CFSTR("date"), dateVal);
    CFDictionarySetValue(dict, CFSTR("url"), urlVal);
    CFDictionarySetValue(dict, CFSTR("null"), kCFNull);
    CFDictionarySetValue(dict, CFSTR("attrstr"), (CFTypeRef)astr);
    CFDictionarySetValue(dict, CFSTR("elem"), sysElem);
    CFDictionarySetValue(dict, CFSTR("axval"), rectVal);
    CFDictionarySetValue(dict, CFSTR("rgb"), rgbColor);
    CFDictionarySetValue(dict, CFSTR("gray"), grayColor);

    void *serBuf = NULL;
    uint32_t serSz = 0, serCap = 0;
    AXError serr = AXSerializeCFType(dict, NULL, 0, &serBuf, &serSz, &serCap);
    CFTypeRef outDict = NULL;
    AXError uerr = (serr == 0) ? AXUnserializeCFType(NULL, NULL, serBuf, serSz, &outDict) : serr;

    int ser_ok = (serr == 0 && uerr == 0 && outDict != NULL && CFDictionaryGetTypeID() == CFGetTypeID(outDict));
    if (ser_ok) {
        CFDictionaryRef od = (CFDictionaryRef)outDict;
        int outI = 0;
        double outD = 0.0;
        CGRect outRc = CGRectZero;
        CFTypeRef outAS = CFDictionaryGetValue(od, CFSTR("attrstr"));
        CFTypeRef outCol = CFDictionaryGetValue(od, CFSTR("rgb"));
        ser_ok = CFEqual(CFDictionaryGetValue(od, CFSTR("str")), CFSTR("Hello-Unicode-\u00e9"))
            && CFNumberGetValue((CFNumberRef)CFDictionaryGetValue(od, CFSTR("int")), kCFNumberSInt32Type, &outI) && outI == -42
            && CFNumberGetValue((CFNumberRef)CFDictionaryGetValue(od, CFSTR("dbl")), kCFNumberFloat64Type, &outD) && outD > 3.1415 && outD < 3.1417
            && CFEqual(CFDictionaryGetValue(od, CFSTR("bool")), kCFBooleanTrue)
            && CFEqual(CFDictionaryGetValue(od, CFSTR("arr")), arrVal)
            && CFEqual(CFDictionaryGetValue(od, CFSTR("data")), dataVal)
            && CFEqual(CFDictionaryGetValue(od, CFSTR("date")), dateVal)
            && CFEqual(CFDictionaryGetValue(od, CFSTR("url")), urlVal)
            && CFDictionaryGetValue(od, CFSTR("null")) == kCFNull
            && AXIsAXAttributedString(outAS) && [(AXAttributedString *)outAS length] == 15
            && CFEqual(CFDictionaryGetValue(od, CFSTR("elem")), sysElem)
            && AXValueGetValue((AXValueRef)CFDictionaryGetValue(od, CFSTR("axval")), kAXValueCGRectType, &outRc) && outRc.size.height == 480.0f
            && (outCol != NULL && CGColorGetNumberOfComponents((CGColorRef)outCol) == 4);
    }
    if (serBuf != NULL) munmap(serBuf, serCap);
    if (outDict != NULL) CFRelease(outDict);

    /* Large OOL wrapper round-trip (>4096 bytes) */
    uint8_t bigInline[4096];
    uint32_t bigInlineLen = 0, bigOOLSz = 0;
    vm_address_t bigOOL = 0;
    uint8_t *rawBig = (uint8_t *)malloc(6000);
    for (int i = 0; i < 6000; i++) rawBig[i] = (uint8_t)(i & 0xff);
    CFDataRef bigData = CFDataCreate(NULL, rawBig, 6000);
    AXError bser = AXSerializeWrapper(bigData, false, bigInline, &bigInlineLen, &bigOOL, &bigOOLSz);
    CFTypeRef bigOut = NULL;
    AXError buer = AXUnserializeWrapper(bigInline, bigInlineLen, bigOOL, bigOOLSz, &bigOut);
    ser_ok = ser_ok && (bser == 0 && bigInlineLen == 0 && bigOOLSz >= 6000 && bigOOL != 0 && buer == 0 && bigOut != NULL && CFEqual(bigOut, bigData));
    if (bigOOL != 0 && bigOOLSz != 0) munmap((void *)(uintptr_t)bigOOL, bigOOLSz);
    if (bigOut != NULL) CFRelease(bigOut);
    free(rawBig);
    CFRelease(bigData);
    CFRelease(dict); CFRelease(nInt); CFRelease(nDbl); CFRelease(nFlt);
    CFRelease(arrVal); CFRelease(dataVal); CFRelease(dateVal); CFRelease(baseURL); CFRelease(urlVal);
    CFRelease(rectVal); CFRelease(rgbColor); CFRelease(rgbSpace); CFRelease(grayColor); CFRelease(graySpace);
    check_cond(ser_ok, "AXSerialize_all_13_types_and_OOL");

    /* Test 5: AXAPIEnabled, AXIsProcessTrusted, Server Registration, MIG Loopback & AXObserver */
    Boolean apiOn = AXAPIEnabled();
    Boolean trusted = AXIsProcessTrusted();
    printf("INFO: AXAPIEnabled=%d AXIsProcessTrusted=%d\n", (int)apiOn, (int)trusted);
    fflush(NULL);

    AXUIElementServerCallbacks cbs;
    memset(&cbs, 0, sizeof(cbs));
    cbs.copyAttributeNames = mock_copyAttrNames;
    cbs.copyAttributeValue = mock_copyAttrValue;
    cbs.isAttributeSettable = mock_isSettable;
    cbs.setAttributeValue = mock_setAttrValue;
    cbs.getAttributeValueCount = mock_getAttrCount;
    cbs.copyElementAtPosition = mock_copyElemAtPos;
    cbs.copyMultipleAttributeValues = mock_copyMulti;

    AXUIElementRef localElem = _AXUIElementCreateWithID(123456789012ULL);
    pid_t elemPid = -1;
    AXError pidErr = AXUIElementGetPid(localElem, &elemPid);
    AXError regErr = _AXUIElementRegisterServerWithRunLoop(&cbs, NULL, CFRunLoopGetCurrent());

    /* Same-PID dispatch (returns either kAXErrorSuccess if API enabled, or kAXErrorAPIDisabled cleanly) */
    CFTypeRef localVal = NULL;
    AXError copyErr = AXUIElementCopyAttributeValue(localElem, 1, &localVal);
    int same_pid_ok = (pidErr == 0 && elemPid == getpid() && regErr == 0);
    if (apiOn) {
        same_pid_ok = same_pid_ok && (copyErr == 0 && localVal != NULL && CFEqual(localVal, CFSTR("Hello-AX")));
    } else {
        same_pid_ok = same_pid_ok && (copyErr == kAXErrorAPIDisabled || copyErr == kAXErrorSuccess);
    }
    if (localVal != NULL) CFRelease(localVal);
    _AXUIElementUnregisterServer();

    /* True Mach-port MIG RPC loopback via MSHCreateMIGServerSource + background thread */
    mach_port_name_t testPort = 0;
    mach_port_allocate(mach_task_self_, MACH_PORT_RIGHT_RECEIVE, &testPort);
    mach_port_insert_right(mach_task_self_, testPort, testPort, MACH_MSG_TYPE_MAKE_SEND);
    CFRunLoopSourceRef migSrc = MSHCreateMIGServerSource(NULL, 0, &_AXXMIGAccessibilityClientDefs_subsystem, 0, testPort, NULL);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), migSrc, kCFRunLoopDefaultMode);

    /* Re-register callbacks cleanly on a custom port? Note: _AXXMIG* reads static gCallbacks, so keep gCallbacks populated via RegisterServerWithRunLoop or set for loopback */
    AXError regErr2 = _AXUIElementRegisterServerWithRunLoop(&cbs, NULL, CFRunLoopGetCurrent());
    struct MigClientThreadArgs ta = { testPort, CFRunLoopGetCurrent(), 0, 0 };
    void *thr = NULL;
    pthread_create(&thr, NULL, mig_client_thread, &ta);
    for (int iter = 0; iter < 20 && !ta.done; iter++) {
        CFRunLoopRunSpecific(CFRunLoopGetCurrent(), kCFRunLoopDefaultMode, 0.5, false);
    }
    pthread_join(thr, NULL);
    _AXUIElementUnregisterServer();
    CFRunLoopSourceInvalidate(migSrc);
    CFRelease(migSrc);

    /* AXObserver + _XMIGPostNotification loopback over real Mach port */
    AXObserverRef obs = NULL;
    AXError obsErr = AXObserverCreate(getpid(), test_obs_cb, &obs);
    int obs_ok = (obsErr == 0 && obs != NULL);
    if (obs_ok) {
        g_obsRL = CFRunLoopGetCurrent();
        CFRunLoopSourceRef obsSrc = AXObserverGetRunLoopSource(obs);
        CFRunLoopSourceRef obsSrcSaved = obsSrc;
        mach_port_t obsPort = MSHGetMachPortFromSource(obsSrc);
        MSHMIGSourceSetSendOnceCallback(obsSrc, test_send_once_cb);
        Boolean nsOk1 = MSHMIGSourceSetNoSendersCallback(obsSrc, test_no_senders_cb, 1);
        Boolean nsOk2 = MSHMIGSourceSetNoSendersCallback(obsSrc, NULL, 0);
        obs_ok = (obsSrc == obsSrcSaved && obsSrc != NULL && obsPort != 0 && nsOk1 && nsOk2);
        CFRunLoopAddSource(g_obsRL, obsSrc, kCFRunLoopDefaultMode);

        /* Inline Mach notification */
        uint8_t pInline[4096];
        uint32_t pInlineLen = 0, pOOLSz = 0;
        vm_address_t pOOL = 0;
        AXSerializeWrapper(CFSTR("obs_payload_ok"), true, pInline, &pInlineLen, &pOOL, &pOOLSz);
        mach_msg_return_t pmr = _XMIGPostNotification(obsPort, 1000, (uint32_t)getpid(), 999999ULL, 1001, pInline, pInlineLen, pOOL, pOOLSz, (uint32_t)0xCAFEBABEU);
        if (pmr == 0) {
            CFRunLoopRunSpecific(g_obsRL, kCFRunLoopDefaultMode, 2.0, false);
        }
        int inline_obs_ok = (pmr == 0 && g_obsFired == 1 && g_obsNotif == 1001 && g_obsPid == getpid() &&
                             g_obsRefcon == (void *)0xCAFEBABEU && g_obsPayloadMatch == 1);

        /* OOL Mach notification (>4096 serialized bytes) */
        NSMutableString *bigObsStr = [NSMutableString string];
        for (int i = 0; i < 3000; i++) [bigObsStr appendString:@"X"];
        pInlineLen = 0; pOOLSz = 0; pOOL = 0;
        AXSerializeWrapper((CFTypeRef)bigObsStr, true, pInline, &pInlineLen, &pOOL, &pOOLSz);
        int hadOOL = (pInlineLen == 0 && pOOL != 0 && pOOLSz > 4096);
        mach_msg_return_t pmr2 = hadOOL ? _XMIGPostNotification(obsPort, 1000, (uint32_t)getpid(), 888888ULL, 1002, pInline, pInlineLen, pOOL, pOOLSz, (uint32_t)0x12345678U) : -1;
        if (pOOLSz != 0 && pOOL != 0) {
            munmap((void *)(uintptr_t)pOOL, pOOLSz);
        }
        if (pmr2 == 0) {
            CFRunLoopRunSpecific(g_obsRL, kCFRunLoopDefaultMode, 2.0, false);
        }
        obs_ok = obs_ok && inline_obs_ok && hadOOL && (pmr2 == 0 && g_obsFired == 2 && g_obsNotif == 1002 &&
                                                      g_obsPid == getpid() && g_obsRefcon == (void *)0x12345678U &&
                                                      g_obsOOLMatch == 1);
        CFRelease(obs);
    }

    CFRelease(localElem);
    CFRelease(sysElem);
    if (g_mockSetValue != NULL) CFRelease(g_mockSetValue);

    check_cond(same_pid_ok && regErr2 == 0 && ta.allOk && obs_ok, "IPC_MIG_and_AXObserver_loopback");

    NSPopAutoreleasePool(pool);
    printf("test_axruntime done: fails=%d\n", g_fails);
    fflush(NULL);
    return (g_fails == 0) ? 0 : 1;
}
