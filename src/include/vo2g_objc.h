#ifndef VO2G_OBJC_H
#define VO2G_OBJC_H

#include "vo2g_cf.h"
#include "vo2g_cg.h"
#include <stdarg.h>

typedef signed char BOOL;
#define YES ((BOOL)1)
#define NO  ((BOOL)0)
#ifndef nil
#define nil ((id)0)
#endif
#ifndef Nil
#define Nil ((Class)0)
#endif

typedef int NSInteger;
typedef unsigned int NSUInteger;
typedef unsigned short unichar;
typedef double NSTimeInterval;
typedef int NSComparisonResult;

enum {
    NSOrderedAscending = -1,
    NSOrderedSame = 0,
    NSOrderedDescending = 1
};

enum {
    NSCaseInsensitiveSearch = 1
};

enum {
    NSNotFound = 0x7fffffff
};

typedef struct _NSZone NSZone;

typedef struct _NSRange {
    NSUInteger location;
    NSUInteger length;
} NSRange;

static inline NSRange NSMakeRange(NSUInteger loc, NSUInteger len) {
    NSRange r;
    r.location = loc;
    r.length = len;
    return r;
}

#ifdef __OBJC__

typedef struct {
    unsigned long state;
    id *itemsPtr;
    unsigned long *mutationsPtr;
    unsigned long extra[5];
} NSFastEnumerationState;

@protocol NSObject
- (BOOL)isEqual:(id)object;
- (NSUInteger)hash;
- (Class)class;
- (id)self;
- (id)retain;
- (oneway void)release;
- (id)autorelease;
- (BOOL)respondsToSelector:(SEL)aSelector;
@end

@protocol NSCopying
- (id)copyWithZone:(NSZone *)zone;
@end

@protocol NSFastEnumeration
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id *)stackbuf count:(NSUInteger)len;
@end

@interface NSObject {
    Class isa;
}
+ (id)alloc;
+ (id)allocWithZone:(NSZone *)zone;
+ (Class)class;
- (id)init;
- (void)dealloc;
- (id)retain;
- (oneway void)release;
- (id)autorelease;
- (Class)class;
- (id)self;
- (BOOL)isEqual:(id)object;
- (NSUInteger)hash;
- (BOOL)isKindOfClass:(Class)aClass;
- (BOOL)respondsToSelector:(SEL)aSelector;
- (id)performSelector:(SEL)aSelector withObject:(id)object;
- (void)performSelector:(SEL)aSelector withObject:(id)anArgument afterDelay:(NSTimeInterval)delay;
- (void)performSelectorOnMainThread:(SEL)aSelector withObject:(id)arg waitUntilDone:(BOOL)wait;
- (id)valueForKeyPath:(id)keyPath;
- (id)copyWithZone:(NSZone *)zone;
- (id)mutableCopyWithZone:(NSZone *)zone;
@end

@interface NSString : NSObject
+ (id)stringWithUTF8String:(const char *)cString;
+ (id)stringWithFormat:(NSString *)format, ...;
+ (id)stringWithString:(NSString *)string;
- (id)initWithFormat:(NSString *)format, ...;
- (id)initWithString:(NSString *)aString;
- (id)initWithUTF8String:(const char *)bytes;
- (const char *)UTF8String;
- (NSUInteger)length;
- (unichar)characterAtIndex:(NSUInteger)index;
- (BOOL)hasPrefix:(NSString *)aString;
- (BOOL)hasSuffix:(NSString *)aString;
- (BOOL)isEqualToString:(NSString *)aString;
- (NSComparisonResult)compare:(NSString *)string options:(NSUInteger)mask;
- (NSString *)substringFromIndex:(NSUInteger)from;
- (void)getCharacters:(unichar *)buffer;
- (void)getCharacters:(unichar *)buffer range:(NSRange)aRange;
@end

@interface NSMutableString : NSString
+ (id)string;
- (void)appendString:(NSString *)aString;
- (void)appendFormat:(NSString *)format, ...;
@end

@interface NSEnumerator : NSObject
- (id)nextObject;
@end

@interface NSArray : NSObject <NSFastEnumeration>
+ (id)array;
+ (id)arrayWithArray:(NSArray *)array;
- (NSUInteger)count;
- (id)objectAtIndex:(NSUInteger)index;
- (NSUInteger)indexOfObject:(id)anObject;
- (BOOL)containsObject:(id)anObject;
- (NSArray *)sortedArrayUsingSelector:(SEL)comparator;
- (NSEnumerator *)objectEnumerator;
@end

@interface NSMutableArray : NSArray
- (id)initWithCapacity:(NSUInteger)numItems;
- (void)addObject:(id)anObject;
- (void)addObjectsFromArray:(NSArray *)otherArray;
- (void)removeObjectAtIndex:(NSUInteger)index;
@end

@interface NSDictionary : NSObject
- (id)initWithObjectsAndKeys:(id)firstObject, ...;
- (id)objectForKey:(id)aKey;
@end

@interface NSMutableDictionary : NSDictionary
- (id)initWithCapacity:(NSUInteger)numItems;
- (void)setObject:(id)anObject forKey:(id)aKey;
@end

@interface NSNumber : NSObject
+ (NSNumber *)numberWithBool:(BOOL)value;
+ (NSNumber *)numberWithChar:(char)value;
- (BOOL)boolValue;
- (char)charValue;
- (NSString *)stringValue;
- (NSUInteger)unsignedIntegerValue;
@end

@interface NSValue : NSObject
+ (NSValue *)valueWithRange:(NSRange)range;
@end

@interface NSDate : NSObject
+ (id)distantFuture;
+ (id)dateWithTimeIntervalSinceNow:(NSTimeInterval)secs;
- (id)initWithTimeIntervalSinceNow:(NSTimeInterval)secs;
- (NSTimeInterval)timeIntervalSinceReferenceDate;
@end

@interface NSError : NSObject
- (NSInteger)code;
- (NSString *)domain;
- (NSDictionary *)userInfo;
- (NSString *)localizedDescription;
@end

@interface NSURL : NSObject
+ (id)fileURLWithPath:(NSString *)path;
- (id)initFileURLWithPath:(NSString *)path;
- (NSString *)path;
- (NSString *)absoluteString;
@end

@interface NSSet : NSObject <NSFastEnumeration>
- (NSUInteger)count;
- (BOOL)containsObject:(id)anObject;
- (NSArray *)allObjects;
@end

@interface NSNotificationCenter : NSObject
+ (id)defaultCenter;
- (void)addObserver:(id)observer selector:(SEL)aSelector name:(NSString *)aName object:(id)anObject;
- (void)removeObserver:(id)observer;
@end

@interface NSRunLoop : NSObject
+ (NSRunLoop *)currentRunLoop;
+ (NSRunLoop *)mainRunLoop;
- (void)runUntilDate:(NSDate *)limitDate;
@end

@interface NSLock : NSObject
- (void)lock;
- (void)unlock;
@end

@interface NSConditionLock : NSObject
- (id)initWithCondition:(NSInteger)condition;
- (void)lock;
- (void)lockWhenCondition:(NSInteger)condition;
- (BOOL)lockWhenCondition:(NSInteger)condition beforeDate:(NSDate *)limit;
- (void)unlock;
- (void)unlockWithCondition:(NSInteger)condition;
@end

@interface NSThread : NSObject
+ (void)detachNewThreadSelector:(SEL)selector toTarget:(id)target withObject:(id)argument;
+ (NSThread *)currentThread;
+ (NSArray *)callStackReturnAddresses;
- (NSMutableDictionary *)threadDictionary;
- (NSString *)name;
- (void)setName:(NSString *)n;
@end

@interface NSAutoreleasePool : NSObject
- (void)drain;
@end

/* objc_exception, as in Foundation's own header: a typed @catch then imports _OBJC_EHTYPE_$_NSException
 * (from CoreFoundation on 3.1.3) instead of emitting a weak private copy. */
__attribute__((objc_exception))
@interface NSException : NSObject
- (NSString *)name;
- (NSString *)reason;
- (NSArray *)callStackReturnAddresses;
@end

@interface NSCharacterSet : NSObject
+ (id)whitespaceAndNewlineCharacterSet;
+ (id)punctuationCharacterSet;
@end

@interface NSMutableCharacterSet : NSCharacterSet
- (void)addCharactersInString:(NSString *)aString;
- (void)formUnionWithCharacterSet:(NSCharacterSet *)otherSet;
@end

@interface NSScanner : NSObject
+ (id)scannerWithString:(NSString *)string;
- (BOOL)scanHexLongLong:(unsigned long long *)result;
- (BOOL)scanLongLong:(long long *)result;
@end

@interface VMUSourceInfo : NSObject
- (NSString *)fileName;
- (int)lineNumber;
@end

@interface VMUSymbol : NSObject
- (NSString *)name;
- (VMUSourceInfo *)sourceInfoForAddress:(unsigned long long)address;
@end

@interface VMUSymbolOwner : NSObject
- (NSString *)name;
@end

@interface VMUSymbolicator : NSObject
+ (id)symbolicatorForTask:(unsigned int)task;
- (VMUSymbolOwner *)symbolOwnerForAddress:(unsigned long long)address;
- (VMUSymbol *)symbolForAddress:(unsigned long long)address;
@end

/* Foundation additions used from Milestone 3 (UIAccessibility, AccessibilitySettingsLoader,
 * AccessibilitySettings). Declared as categories so earlier declarations stay untouched. */
@interface NSObject (VO2GFoundationExtras)
+ (void)cancelPreviousPerformRequestsWithTarget:(id)aTarget;
+ (BOOL)resolveClassMethod:(SEL)sel;
+ (BOOL)instancesRespondToSelector:(SEL)aSelector;
- (id)performSelector:(SEL)aSelector;
- (id)performSelector:(SEL)aSelector withObject:(id)object1 withObject:(id)object2;
- (id)forwardingTargetForSelector:(SEL)aSelector;
- (id)valueForKey:(NSString *)key;
- (void)setValue:(id)value forKey:(NSString *)key;
- (NSString *)description;
- (BOOL)isMemberOfClass:(Class)aClass;
- (Class)superclass;
@end

@interface NSString (VO2GFoundationExtras)
- (NSString *)lastPathComponent;
- (NSString *)pathExtension;
- (NSString *)stringByDeletingPathExtension;
- (NSString *)stringByAppendingPathComponent:(NSString *)str;
- (NSString *)stringByAppendingPathExtension:(NSString *)str;
- (NSString *)stringByAppendingString:(NSString *)aString;
- (NSString *)stringByReplacingOccurrencesOfString:(NSString *)target withString:(NSString *)replacement;
- (NSString *)substringWithRange:(NSRange)range;
- (NSRange)rangeOfString:(NSString *)aString;
- (int)intValue;
- (float)floatValue;
- (BOOL)boolValue;
@end

@interface NSArray (VO2GFoundationExtras)
+ (id)arrayWithObject:(id)anObject;
+ (id)arrayWithObjects:(id)firstObj, ...;
+ (id)arrayWithContentsOfFile:(NSString *)path;
- (id)initWithObjects:(id)firstObj, ...;
- (id)initWithArray:(NSArray *)array;
- (id)lastObject;
@end

@interface NSMutableArray (VO2GFoundationExtras)
- (void)removeObject:(id)anObject;
- (void)removeAllObjects;
- (void)insertObject:(id)anObject atIndex:(NSUInteger)index;
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)anObject;
@end

@interface NSDictionary (VO2GFoundationExtras)
+ (id)dictionaryWithContentsOfFile:(NSString *)path;
+ (id)dictionaryWithObjectsAndKeys:(id)firstObject, ...;
- (id)initWithContentsOfFile:(NSString *)path;
- (NSUInteger)count;
- (NSArray *)allKeys;
@end

@interface NSMutableDictionary (VO2GFoundationExtras)
+ (id)dictionary;
- (void)removeObjectForKey:(id)aKey;
@end

@interface NSSet (VO2GFoundationExtras)
+ (id)setWithArray:(NSArray *)array;
@end

@interface NSNumber (VO2GFoundationExtras)
+ (NSNumber *)numberWithInt:(int)value;
+ (NSNumber *)numberWithUnsignedInt:(unsigned int)value;
+ (NSNumber *)numberWithFloat:(float)value;
+ (NSNumber *)numberWithUnsignedLongLong:(unsigned long long)value;
- (id)initWithBool:(BOOL)value;
- (id)initWithUnsignedLongLong:(unsigned long long)value;
- (int)intValue;
- (unsigned int)unsignedIntValue;
- (float)floatValue;
- (unsigned long long)unsignedLongLongValue;
@end

@interface NSValue (VO2GFoundationExtras)
+ (NSValue *)valueWithPoint:(CGPoint)point;
+ (NSValue *)valueWithSize:(CGSize)size;
+ (NSValue *)valueWithRect:(CGRect)rect;
- (CGPoint)pointValue;
- (CGSize)sizeValue;
- (CGRect)rectValue;
- (NSRange)rangeValue;
@end

@interface NSException (VO2GFoundationExtras)
+ (void)raise:(NSString *)name format:(NSString *)format, ...;
@end

@interface NSThread (VO2GFoundationExtras)
+ (BOOL)isMainThread;
@end

@interface NSData : NSObject
+ (id)dataWithBytesNoCopy:(void *)bytes length:(NSUInteger)length freeWhenDone:(BOOL)b;
- (const void *)bytes;
- (NSUInteger)length;
@end

@interface NSBundle : NSObject
+ (NSBundle *)mainBundle;
+ (NSBundle *)bundleWithPath:(NSString *)path;
+ (NSBundle *)bundleWithIdentifier:(NSString *)identifier;
+ (NSBundle *)bundleForClass:(Class)aClass;
+ (NSArray *)allBundles;
+ (NSArray *)allFrameworks;
- (BOOL)load;
- (BOOL)isLoaded;
- (BOOL)loadAndReturnError:(NSError **)error;
- (Class)principalClass;
- (Class)classNamed:(NSString *)className;
- (NSString *)bundlePath;
- (NSString *)bundleIdentifier;
- (NSDictionary *)infoDictionary;
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext;
- (NSString *)localizedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)tableName;
@end

@interface NSNotification : NSObject
- (NSString *)name;
- (id)object;
- (NSDictionary *)userInfo;
@end

@interface NSTimer : NSObject
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)ti target:(id)aTarget selector:(SEL)aSelector userInfo:(id)userInfo repeats:(BOOL)yesOrNo;
- (void)invalidate;
- (BOOL)isValid;
@end

#endif /* __OBJC__ */

#ifdef __cplusplus
extern "C" {
#endif

#ifdef __OBJC__
extern void NSLog(NSString *format, ...);
extern Class NSClassFromString(NSString *aClassName);
extern NSString *NSStringFromClass(Class aClass);
extern NSString *NSStringFromSelector(SEL aSelector);
extern void *NSPushAutoreleasePool(NSZone *zone);
extern void NSPopAutoreleasePool(void *pool);
extern void NSSetUncaughtExceptionHandler(void (*handler)(NSException *exception));

extern id objc_msgSend(id self, SEL op, ...);
extern SEL NSSelectorFromString(NSString *aSelectorName);
extern NSRange NSIntersectionRange(NSRange range1, NSRange range2);

/* Objective-C 2.0 runtime (libobjc.A.dylib, 3.1.3) */
typedef struct objc_method *Method;
typedef id (*IMP)(id self, SEL _cmd, ...);
extern Class objc_getClass(const char *name);
extern Class object_getClass(id obj);
extern Class class_getSuperclass(Class cls);
extern const char *class_getName(Class cls);
extern size_t class_getInstanceSize(Class cls);
extern Method *class_copyMethodList(Class cls, unsigned int *outCount);
extern Method class_getInstanceMethod(Class cls, SEL name);
extern Method class_getClassMethod(Class cls, SEL name);
extern BOOL class_addMethod(Class cls, SEL name, IMP imp, const char *types);
extern BOOL class_respondsToSelector(Class cls, SEL sel);
extern SEL method_getName(Method m);
extern IMP method_getImplementation(Method m);
extern IMP method_setImplementation(Method m, IMP imp);
extern const char *method_getTypeEncoding(Method m);
extern const char *sel_getName(SEL sel);
extern void objc_enumerationMutation(id obj);
#endif

/* ICU regular expression API (libicucore.A.dylib) */
typedef uint16_t UChar;
typedef int8_t UBool;
typedef int32_t UErrorCode;
enum { U_ZERO_ERROR = 0 };
typedef struct URegularExpression URegularExpression;
typedef struct UParseError {
    int32_t line;
    int32_t offset;
    UChar preContext[16];
    UChar postContext[16];
} UParseError;

extern URegularExpression *uregex_open(const UChar *pattern, int32_t patternLength, uint32_t flags, UParseError *pe, UErrorCode *status);
extern void uregex_useAnchoringBounds(URegularExpression *regexp, UBool b, UErrorCode *status);
extern void uregex_setText(URegularExpression *regexp, const UChar *text, int32_t textLength, UErrorCode *status);
extern UBool uregex_find(URegularExpression *regexp, int32_t startIndex, UErrorCode *status);
extern int32_t uregex_start(URegularExpression *regexp, int32_t groupNum, UErrorCode *status);
extern int32_t uregex_end(URegularExpression *regexp, int32_t groupNum, UErrorCode *status);

/* launchd keep-alive vproc API (libSystem.B.dylib) */
typedef void *vproc_t;
typedef void *vproc_err_t;
enum { VPROC_GSK_BASIC_KEEPALIVE = 7 };
extern vproc_err_t vproc_swap_integer(vproc_t vp, int key, int64_t *inval, int64_t *outval);

/* Darwin libc / math / Mach */
extern unsigned int mach_task_self_;
typedef struct __sFILE FILE;
extern FILE *__stderrp;
extern FILE *__stdoutp;
#define stderr __stderrp
#define stdout __stdoutp

extern int fprintf(FILE *stream, const char *format, ...);
extern size_t fwrite(const void *ptr, size_t size, size_t nmemb, FILE *stream);
extern int fputc(int c, FILE *stream);
extern void *malloc(size_t size);
extern void free(void *ptr);
extern void *memcpy(void *dst, const void *src, size_t n);
extern void *memmove(void *dst, const void *src, size_t n);
extern void *memset(void *b, int c, size_t len);
extern char *strdup(const char *s1);
extern size_t strlcpy(char *dst, const char *src, size_t size);
extern size_t strlen(const char *s);
extern char *strrchr(const char *s, int c);
extern int usleep(uint32_t useconds);
extern void exit(int status) __attribute__((noreturn));
extern void abort(void) __attribute__((noreturn));
extern int getopt(int argc, char * const argv[], const char *optstring);
extern char *optarg;
extern int optind;
extern int optopt;

extern float hypotf(float x, float y);
extern float atanf(float x);
extern float floorf(float x);
#define fabsf(x) __builtin_fabsf(x)

#ifdef __cplusplus
}
#endif

#endif /* VO2G_OBJC_H */
