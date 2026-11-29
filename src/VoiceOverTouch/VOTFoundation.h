/* VOT2G: declarations vot needs beyond the shared headers in src/include (iPhone OS 3.1.3 Foundation, CoreFoundation,
 * Celestial, AudioToolbox, GraphicsServices, SpringBoardServices, launchd, MIG, ICU).
 * Whole classes are wrapped in VOT_DECL_<Class> guards so another vot header can declare the same
 * class without a duplicate-interface error; extra methods on known classes live in categories. */
#ifndef VOT_FOUNDATION_H
#define VOT_FOUNDATION_H

#include "vo2g_objc.h"
#include "vo2g_cf.h"
#include "vo2g_cg.h"
#include "vo2g_system.h"

#ifndef VOT_DECL_MacTypes
#define VOT_DECL_MacTypes 1
typedef unsigned int UInt32;
typedef signed int SInt32;
typedef SInt32 OSStatus;
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* C library */
extern int rand(void);
extern FILE *fopen(const char *path, const char *mode);
extern int fclose(FILE *stream);
extern int kill(pid_t pid, int sig);
#ifndef SIGTERM
#define SIGTERM 15
#endif
#ifndef FLT_MAX
#define FLT_MAX 3.40282347e+38F
#endif
#ifndef FALSE
#define FALSE 0
#endif

/* Mach */
typedef natural_t mach_msg_type_number_t;

/* CoreFoundation, public, missing from vo2g_cf.h */
extern void CFArrayRemoveAllValues(CFMutableArrayRef theArray);
extern CFComparisonResult CFStringCompareWithOptions(CFStringRef theString1, CFStringRef theString2, CFRange rangeToCompare,
                                                     CFStringCompareFlags compareOptions);

/* CoreFoundation (private but exported on 3.1.3) */
extern SInt32 CFRunLoopRunSpecific(CFRunLoopRef rl, CFStringRef modeName, CFTimeInterval seconds, Boolean returnAfterSourceHandled);
extern void CFStringLowercase(CFMutableStringRef theString, CFLocaleRef locale);
extern CFLocaleRef CFLocaleGetSystem(void);

/* AudioToolbox */
typedef UInt32 SystemSoundID;
typedef UInt32 AudioServicesPropertyID;
extern OSStatus AudioServicesCreateSystemSoundID(CFURLRef inFileURL, SystemSoundID *outSystemSoundID);
extern OSStatus AudioServicesDisposeSystemSoundID(SystemSoundID inSystemSoundID);
extern void AudioServicesPlaySystemSound(SystemSoundID inSystemSoundID);
extern void AudioServicesRemoveSystemSoundCompletion(SystemSoundID inSystemSoundID);
extern OSStatus AudioServicesSetProperty(AudioServicesPropertyID inPropertyID, UInt32 inSpecifierSize, const void *inSpecifier,
                                         UInt32 inPropertyDataSize, const void *inPropertyData);

/* Foundation */
#ifdef __OBJC__
@class NSString;
extern NSString *NSStringFromRect(CGRect rect);
#endif

/* GraphicsServices */
extern CGSize GSMainScreenSize(void);

/* SpringBoardServices */
extern mach_port_t SBSSpringBoardServerPort(void);
extern kern_return_t SBGetRingerSwitchState(mach_port_t port, int *state);

/* ICU */
typedef int32_t UChar32;
extern int32_t u_charName(UChar32 code, int nameChoice, char *buffer, int32_t bufferLength, int *pErrorCode);

/* launchd: the rest of the API is in vo2g_system.h */
extern launch_data_t launch_data_dict_lookup(const launch_data_t dict, const char *key);
extern long long launch_data_get_integer(const launch_data_t data);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

#ifndef VOT_DECL_NSMachPort
#define VOT_DECL_NSMachPort 1
@interface NSMachPort : NSObject
+ (id)portWithMachPort:(uint32_t)machPort;
- (uint32_t)machPort;
- (BOOL)isValid;
@end
#endif

#ifndef VOT_DECL_NSNull
#define VOT_DECL_NSNull 1
@interface NSNull : NSObject
+ (NSNull *)null;
@end
#endif

#ifndef VOT_DECL_AVSystemController
#define VOT_DECL_AVSystemController 1
extern NSString *AVController_ActiveAudioRouteAttribute;
extern NSString *AVSystemController_ActiveAudioRouteDidChangeNotification;
@interface AVSystemController : NSObject
+ (id)sharedAVSystemController;
- (id)attributeForKey:(id)key;
- (BOOL)getActiveCategoryVolume:(float *)volume andName:(NSString **)name;
@end
#endif

@interface NSObject (VOTFoundation)
+ (void)cancelPreviousPerformRequestsWithTarget:(id)aTarget selector:(SEL)aSelector object:(id)anArgument;
- (id)retain;
- (oneway void)release;
- (id)autorelease;
@end

@interface NSString (VOTFoundation)
- (id)initWithFormat:(NSString *)format arguments:(va_list)argList;
- (NSArray *)componentsSeparatedByString:(NSString *)separator;
- (NSString *)substringToIndex:(NSUInteger)to;
@end

@interface NSMutableString (VOTFoundation)
+ (id)stringWithString:(NSString *)string;
@end

@interface NSCharacterSet (VOTFoundation)
- (BOOL)characterIsMember:(unichar)aCharacter;
@end

@interface NSNumber (VOTFoundation)
- (id)initWithUnsignedInt:(unsigned int)value;
- (id)initWithInt:(int)value;
- (NSInteger)integerValue;
@end

@interface NSURL (VOTFoundation)
- (id)initFileURLWithPath:(NSString *)path isDirectory:(BOOL)isDir;
@end

@interface NSBundle (VOTFoundation)
- (NSString *)resourcePath;
@end

@interface NSThread (VOTFoundation)
+ (void)sleepForTimeInterval:(NSTimeInterval)ti;
@end

@interface NSData (VOTFoundation)
- (id)initWithBytes:(const void *)bytes length:(NSUInteger)length;
@end

@interface NSDictionary (VOTFoundation)
- (NSUInteger)count;
@end

/* NSAttributedString as VOTOutputRequest -addAttributedString: uses it. */
@interface NSObject (VOTAttributedStringAccess)
- (NSDictionary *)attributesAtIndex:(NSUInteger)location effectiveRange:(NSRange *)range;
@end

/* ---- Milestone 5 (navigation) ---- */
enum {   /* NSCaseInsensitiveSearch (1) is in vo2g_objc.h */
    NSLiteralSearch = 2,
    NSBackwardsSearch = 4,
};

@interface NSString (VOTFoundationM5)
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)aSet options:(NSUInteger)mask range:(NSRange)aRange;
- (NSRange)rangeOfString:(NSString *)aString options:(NSUInteger)mask range:(NSRange)aRange;
- (NSRange)rangeOfString:(NSString *)aString options:(NSUInteger)mask;
- (NSString *)substringWithRange:(NSRange)range;
- (NSString *)stringByTrimmingCharactersInSet:(NSCharacterSet *)set;
- (NSString *)lowercaseString;
- (NSComparisonResult)compare:(NSString *)string;
@end

@interface NSMutableString (VOTFoundationM5)
- (void)setString:(NSString *)aString;
- (void)deleteCharactersInRange:(NSRange)range;
- (void)insertString:(NSString *)aString atIndex:(NSUInteger)loc;
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)aString;
@end

@interface NSNumber (VOTFoundationM5)
+ (NSNumber *)numberWithInteger:(NSInteger)value;
+ (NSNumber *)numberWithLong:(long)value;
+ (NSNumber *)numberWithDouble:(double)value;
- (long)longValue;
- (double)doubleValue;
@end

@interface NSArray (VOTFoundationM5)
- (NSArray *)subarrayWithRange:(NSRange)range;
- (NSArray *)arrayByAddingObjectsFromArray:(NSArray *)otherArray;
@end

@interface NSMutableArray (VOTFoundationM5)
+ (id)array;
+ (id)arrayWithCapacity:(NSUInteger)numItems;
@end

@interface NSDictionary (VOTFoundationM5)
+ (id)dictionaryWithObject:(id)object forKey:(id)key;
@end

@interface NSPropertyListSerialization : NSObject
+ (id)propertyListFromData:(NSData *)data mutabilityOption:(NSUInteger)opt format:(NSUInteger *)format
          errorDescription:(NSString **)errorString;
@end

@interface NSData (VOTFoundationM5)
+ (id)dataWithContentsOfFile:(NSString *)path;
@end

@interface NSObject (VOTFoundationM5)
- (void)performSelector:(SEL)aSelector withObject:(id)anArgument afterDelay:(NSTimeInterval)delay inModes:(NSArray *)modes;
@end

#endif /* __OBJC__ */

#ifdef __cplusplus
extern "C" {
#endif
extern void *calloc(size_t count, size_t size);
extern int snprintf(char *str, size_t size, const char *format, ...);
extern size_t strlcat(char *dst, const char *src, size_t size);
extern CGFloat CGRectGetMaxX(CGRect rect);
/* CoreFoundation used by the scrubber */
extern CFIndex CFArrayGetFirstIndexOfValue(CFArrayRef theArray, CFRange range, const void *value);
extern void CFArrayReplaceValues(CFMutableArrayRef theArray, CFRange range, const void **newValues, CFIndex newCount);
typedef const struct __CFCharacterSet *CFCharacterSetRef;
extern CFCharacterSetRef CFCharacterSetGetPredefined(CFIndex theSetIdentifier);
extern Boolean CFCharacterSetIsCharacterMember(CFCharacterSetRef theSet, UniChar theChar);
extern UniChar CFStringGetCharacterAtIndex(CFStringRef theString, CFIndex idx);
extern CFTypeRef CFAttributedStringGetAttribute(CFAttributedStringRef aStr, CFIndex loc, CFStringRef attrName, CFRange *effectiveRange);
extern CGFloat CGRectGetMaxY(CGRect rect);
extern double log2(double x);
extern float ceilf(float x);
extern float sqrtf(float x);
extern double fabs(double x);
extern double floor(double x);
#ifdef __cplusplus
}
#endif
#endif /* VOT_FOUNDATION_H */
