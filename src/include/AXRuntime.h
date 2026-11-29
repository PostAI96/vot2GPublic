#ifndef AXRUNTIME_H
#define AXRUNTIME_H

#include "vo2g_cf.h"
#include "vo2g_cg.h"
#include "vo2g_system.h"

#ifdef __OBJC__
#include "vo2g_objc.h"
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* AXError codes */
typedef int32_t AXError;
enum {
    kAXErrorSuccess = 0,
    kAXErrorFailure = -25200,
    kAXErrorIllegalArgument = -25201,
    kAXErrorInvalidUIElement = -25202,
    kAXErrorInvalidUIElementObserver = -25203,
    kAXErrorCannotComplete = -25204,
    kAXErrorAttributeUnsupported = -25205,
    kAXErrorActionUnsupported = -25206,
    kAXErrorNotificationUnsupported = -25207,
    kAXErrorNotImplemented = -25208,
    kAXErrorNotificationAlreadyRegistered = -25209,
    kAXErrorNotificationNotRegistered = -25210,
    kAXErrorAPIDisabled = -25211,
    kAXErrorNoValue = -25212,
    kAXErrorParameterizedAttributeUnsupported = -25213,
    kAXErrorNotEnoughPrecision = -25214
};

/* AXValueType */
typedef uint32_t AXValueType;
enum {
    kAXValueCGPointType = 1,
    kAXValueCGSizeType = 2,
    kAXValueCGRectType = 3,
    kAXValueCFRangeType = 4,
    kAXValueAXErrorType = 5,
    kAXValueIllegalType = 0
};

typedef const struct __AXValue *AXValueRef;
typedef const struct __AXUIElement *AXUIElementRef;
typedef struct __AXObserver *AXObserverRef;
typedef struct __AXObserverCookie *AXObserverCookieRef;

typedef void (*AXObserverCallback)(AXObserverRef observer, AXUIElementRef element, uint32_t notification, CFTypeRef data, void *refcon);
typedef void (*AXBroadcastRelayerCallback)(uint32_t notification, CFTypeRef data, void *userInfo);
typedef void (*AXSystemWideServerDeathCallback)(void *userInfo);

/* Exact 19-slot (0x4c-byte) server callback table verified against 3GS AXRuntime & UIAccessibility */
typedef struct {
    AXError (*copyAttributeNames)(uint64_t uid, CFArrayRef *names, void *userData);
    AXError (*copyAttributeValue)(uint64_t uid, uint32_t attribute, CFTypeRef *value, void *userData);
    AXError (*isAttributeSettable)(uint64_t uid, uint32_t attribute, CFBooleanRef *settable, void *userData);
    AXError (*setAttributeValue)(uint64_t uid, uint32_t attribute, CFTypeRef value, void *userData);
    AXError (*copyActionNames)(uint64_t uid, CFArrayRef *names, void *userData);
    AXError (*copyActionDescription)(uint64_t uid, uint32_t action, CFStringRef *description, void *userData);
    AXError (*performAction)(uint64_t uid, uint32_t action, void *userData);
    AXError (*performActionWithValue)(uint64_t uid, uint32_t action, CFTypeRef value, void *userData);
    AXError (*copyElementAtPosition)(uint64_t uid, float x, float y, AXUIElementRef *element, void *userData);
    AXError (*addNotification)(uint64_t uid, AXObserverCookieRef cookie, uint32_t notification, void *userData);
    AXError (*removeNotification)(uint64_t uid, AXObserverCookieRef cookie, uint32_t notification, void *userData);
    void (*observerDeadName)(AXObserverCookieRef cookie, void *userData);
    AXError (*getAttributeValueCount)(uint64_t uid, uint32_t attribute, CFIndex *count, void *userData);
    AXError (*copyAttributeValues)(uint64_t uid, uint32_t attribute, CFIndex index, CFIndex maxValues, CFArrayRef *values, void *userData);
    AXError (*copyParameterizedAttributeNames)(uint64_t uid, CFArrayRef *names, void *userData);
    AXError (*copyParameterizedAttributeValue)(uint64_t uid, uint32_t attribute, CFTypeRef parameter, CFTypeRef *result, void *userData);
    AXError (*copyMultipleAttributeValues)(uint64_t uid, CFArrayRef attributes, uint32_t options, CFArrayRef *values, void *userData);
    void *reserved17;
    void *reserved18;
} AXUIElementServerCallbacks;

typedef void (*MSHNoSendersCallback)(mach_port_mscount_t mscount, mach_msg_header_t *msg, void *info);
typedef void (*MSHSendOnceCallback)(mach_msg_header_t *msg, void *info);
typedef void (*MSHMachPerformCallback)(void *msg, CFIndex size, void *info);

/* Trait constants (36) */
extern const uint64_t kAXButtonTrait;
extern const uint64_t kAXLinkTrait;
extern const uint64_t kAXImageTrait;
extern const uint64_t kAXSelectedTrait;
extern const uint64_t kAXPlaysSoundTrait;
extern const uint64_t kAXKeyboardKeyTrait;
extern const uint64_t kAXStaticTextTrait;
extern const uint64_t kAXSummaryElementTrait;
extern const uint64_t kAXNotEnabledTrait;
extern const uint64_t kAXUpdatesFrequentlyTrait;
extern const uint64_t kAXSearchFieldTrait;
extern const uint64_t kAXHeaderTrait;
extern const uint64_t kAXWebContentTrait;
extern const uint64_t kAXTextEntryTrait;
extern const uint64_t kAXPickerElementTrait;
extern const uint64_t kAXIncrementalTrait;
extern const uint64_t kAXHasTextCursorTrait;
extern const uint64_t kAXLaunchIconTrait;
extern const uint64_t kAXStatusBarElementTrait;
extern const uint64_t kAXSecureTextFieldTrait;
extern const uint64_t kAXUsesAutoCorrectionTrait;
extern const uint64_t kAXUsesAutoCapitalizationTrait;
extern const uint64_t kAXPageControlTrait;
extern const uint64_t kAXHighlightedTrait;
extern const uint64_t kAXOnTrait;
extern const uint64_t kAXOffTrait;
extern const uint64_t kAXSelectionDismissesItemTrait;
extern const uint64_t kAXVisitedTrait;
extern const uint64_t kAXScrollableTrait;
extern const uint64_t kAXSpacerTrait;
extern const uint64_t kAXTableIndexTrait;
extern const uint64_t kAXMapTrait;
extern const uint64_t kAXTextOperationsAvailableTrait;
extern const uint64_t kAXDraggableTrait;
extern const uint64_t kAXGesturePracticeRegionTrait;
extern const uint64_t kAXPopupButtonTrait;

/* CFString constants (22) */
extern CFStringRef kAXPreferenceDomain;
extern CFStringRef kAXPreferenceEnabledStatus;
extern CFStringRef kAXValueChangeTypeDelete;
extern CFStringRef kAXValueChangeTypeInsert;
extern CFStringRef kAXValueChangeTypeAutofill;
extern CFStringRef kAXAnnouncementTypeReorderSound;
extern CFStringRef kAXAnnouncementTypeScrollSound;
extern CFStringRef kAXAnnouncementTypeStopSpeech;
extern CFStringRef kAXTextOperationActionCopy;
extern CFStringRef kAXTextOperationActionPaste;
extern CFStringRef kAXTextOperationActionCut;
extern CFStringRef kAXTextOperationActionSelectAll;
extern CFStringRef kAXTextOperationActionSelect;
extern CFStringRef UIAccessibilityTokenNumber;
extern CFStringRef UIAccessibilityTokenPhoneNumber;
extern CFStringRef UIAccessibilityTokenLanguage;
extern CFStringRef UIAccessibilityTokenDate;
extern CFStringRef UIAccessibilityTokenDurationTimeHHMM;
extern CFStringRef UIAccessibilityTokenDurationTimeMMSS;
extern CFStringRef UIAccessibilityTokenClockTime;
extern CFStringRef UIAccessibilityTokenAngularMeasurement;
extern CFStringRef UIAccessibilityTokenPhoneContext;

/* Exported globals */
extern uint64_t kAXApplicationUID;
extern int gAXPortLock;
extern pid_t sSystemWideServerPID;
extern AXBroadcastRelayerCallback gSystemWideServerBroadcastRelayerCallback;
extern void *gSystemWideServerBroadcastRelayerCallbackInfo;
extern pthread_key_t gSerializeBufferKey;

/* Global status */
extern Boolean AXAPIEnabled(void);
extern Boolean AXIsProcessTrusted(void);

/* AXValue */
extern CFTypeID AXValueGetTypeID(void);
extern AXValueRef AXValueCreate(AXValueType theType, const void *valuePtr);
extern AXValueType AXValueGetType(AXValueRef value);
extern Boolean AXValueGetValue(AXValueRef value, AXValueType theType, void *valuePtr);

/* AXUIElement */
extern CFTypeID AXUIElementGetTypeID(void);
extern AXUIElementRef AXUIElementCreateSystemWide(void);
extern AXError AXUIElementGetPid(AXUIElementRef element, pid_t *pid);
extern AXError AXUIElementSetMessagingTimeout(AXUIElementRef element, float timeoutInSeconds);
extern void AXUIElementRegisterSystemWideServerDeathCallback(AXSystemWideServerDeathCallback callback, void *userInfo);

extern AXError AXUIElementCopyAttributeNames(AXUIElementRef element, CFArrayRef *names);
extern AXError AXUIElementCopyAttributeValue(AXUIElementRef element, uint32_t attribute, CFTypeRef *value);
extern AXError AXUIElementCopyAttributeValues(AXUIElementRef element, uint32_t attribute, CFIndex index, CFIndex maxValues, CFArrayRef *values);
extern AXError AXUIElementGetAttributeValueCount(AXUIElementRef element, uint32_t attribute, CFIndex *count);
extern AXError AXUIElementIsAttributeSettable(AXUIElementRef element, uint32_t attribute, Boolean *settable);
extern AXError AXUIElementSetAttributeValue(AXUIElementRef element, uint32_t attribute, CFTypeRef value);
extern AXError AXUIElementCopyMultipleAttributeValues(AXUIElementRef element, CFArrayRef attributes, uint32_t options, CFArrayRef *values);
extern AXError AXUIElementCopyParameterizedAttributeNames(AXUIElementRef element, CFArrayRef *names);
extern AXError AXUIElementCopyParameterizedAttributeValue(AXUIElementRef element, uint32_t parameterizedAttribute, CFTypeRef parameter, CFTypeRef *result);
extern AXError AXUIElementCopyActionNames(AXUIElementRef element, CFArrayRef *names);
extern AXError AXUIElementCopyActionDescription(AXUIElementRef element, uint32_t action, CFStringRef *description);
extern AXError AXUIElementPerformAction(AXUIElementRef element, uint32_t action);
extern AXError AXUIElementPerformActionWithValue(AXUIElementRef element, uint32_t action, CFTypeRef value);
extern AXError AXUIElementCopyElementAtPosition(AXUIElementRef application, float x, float y, AXUIElementRef *element);
extern AXError AXUIElementCopyApplicationAtPosition(AXUIElementRef systemWideElement, float x, float y, AXUIElementRef *application);

/* AXObserver */
extern CFTypeID AXObserverGetTypeID(void);
extern AXError AXObserverCreate(pid_t application, AXObserverCallback callback, AXObserverRef *outObserver);
extern CFRunLoopSourceRef AXObserverGetRunLoopSource(AXObserverRef observer);
extern AXError AXObserverAddNotification(AXObserverRef observer, AXUIElementRef element, uint32_t notification, void *refcon);
extern AXError AXObserverRemoveNotification(AXObserverRef observer, AXUIElementRef element, uint32_t notification);

/* Serialization */
extern AXError AXSerializeCFType(CFTypeRef value, CFAllocatorRef unusedAlloc, int chunkPages, void **outBuffer, uint32_t *outSize, uint32_t *outCapacity);
extern void SerializeCFType(CFTypeRef value, void **outBuffer, uint32_t *outCapacity);
extern AXError AXUnserializeCFType(CFAllocatorRef allocator, CFTypeRef unused, const void *buffer, uint32_t size, CFTypeRef *outValue);
extern void UnserializeCFType(const void *buffer, uint32_t size, CFTypeRef *outValue);
extern AXError AXSerializeWrapper(CFTypeRef value, Boolean includeAttributes, void *inlineBuf, uint32_t *outInlineSize, vm_address_t *outOOLAddr, uint32_t *outOOLSize);
extern AXError AXUnserializeWrapper(const void *inlineBuf, uint32_t inlineSize, vm_address_t oolAddr, uint32_t oolSize, CFTypeRef *outValue);

/* Mach/MIG runloop source helpers */
extern CFRunLoopSourceRef MSHCreateMIGServerSource(CFAllocatorRef allocator, CFIndex order, mig_subsystem_t subsystem, uint32_t flags, mach_port_name_t port, void *context);
extern CFRunLoopSourceRef MSHCreateMachServerSource(CFAllocatorRef allocator, CFIndex order, MSHMachPerformCallback callback, uint32_t flags, mach_port_name_t port, void *context);
extern mach_port_t MSHGetMachPortFromSource(CFRunLoopSourceRef source);
extern Boolean MSHMIGSourceSetNoSendersCallback(CFRunLoopSourceRef source, MSHNoSendersCallback callback, mach_port_mscount_t threshold);
extern void MSHMIGSourceSetSendOnceCallback(CFRunLoopSourceRef source, MSHSendOnceCallback callback);

/* Private SPI (_AX* / _MSH*) */
extern CFStringRef _AXCopyActionDescription(CFStringRef action);
extern CFStringRef _AXCopyRoleDescription(CFStringRef role);
extern CFStringRef _AXCopyRoleDescriptionWithSubrole(CFStringRef role, CFStringRef subrole);
extern mach_port_t _AXGetPortFromCache(pid_t pid, const char *serviceName);
extern AXObserverRef _AXObserverCreateInternal(pid_t pid, AXObserverCallback callback);
extern AXError _AXUIElementBroadcastNotification(uint32_t notification, CFTypeRef data);
extern AXUIElementRef _AXUIElementCreateInternal(pid_t pid, uint64_t uid);
extern AXUIElementRef _AXUIElementCreateWithID(uint64_t uid);
extern AXError _AXUIElementPostNotification(AXObserverCookieRef cookie, uint32_t notification, AXUIElementRef element, CFTypeRef data);
extern AXError _AXUIElementPostNotificationForObservedElement(AXObserverCookieRef cookie, uint32_t notification, AXUIElementRef element, AXUIElementRef observedElement, CFTypeRef data);
extern AXError _AXUIElementRegisterServerWithRunLoop(const AXUIElementServerCallbacks *callbacks, void *userData, CFRunLoopRef rl);
extern AXError _AXUIElementRegisterSystemWideServerWithRunLoop(const AXUIElementServerCallbacks *callbacks, void *userData, CFRunLoopRef rl);
extern AXError _AXUIElementRegisterSystemWideServerBroadcastRelayerCallback(AXBroadcastRelayerCallback callback, void *userInfo);
extern void _AXUIElementSetGlobalTimeout(int timeoutMs);
extern AXError _AXUIElementUnregisterServer(void);
extern pid_t _AXUIElementValidate(AXUIElementRef element, Boolean *isSystemWide, uint64_t *uid, int *timeoutMs);

/* AXAttributedString C helpers */
extern Boolean AXIsAXAttributedString(CFTypeRef obj);
extern CFTypeRef AXCreateAXAttributedStringFromCFAttributedString(CFAttributedStringRef aStr);
extern CFAttributedStringRef AXGetCFAttributedStringFromAXAttributedString(CFTypeRef axStr);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__
@interface AXAttributedString : NSString <NSCopying> {
@public
    CFAttributedStringRef _string;
}
+ (id)axAttributedStringWithString:(NSString *)string;
- (id)initWithString:(NSString *)string;
- (id)initWithCFAttributedString:(CFAttributedStringRef)cfAttributedString;
- (void)dealloc;
- (id)copyWithZone:(NSZone *)zone;
- (NSUInteger)length;
- (unichar)characterAtIndex:(NSUInteger)index;
- (CFAttributedStringRef)cfAttributedString;
- (BOOL)isAXAttributedString;
- (void)setAttribute:(id)value forKey:(NSString *)key;
- (void)setAttribute:(id)value forKey:(NSString *)key withRange:(NSRange)range;
- (NSDictionary *)attributesAtIndex:(NSInteger)index effectiveRange:(NSRange *)aRange;
- (void)replaceString:(NSString *)newString;
@end

@interface NSObject (AXAttributedStringAdditions)
- (BOOL)isAXAttributedString;
@end
#endif

#endif /* AXRUNTIME_H */
