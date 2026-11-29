#include "SCRCInternal.h"

BOOL SCRCLogMaskThread = NO;
BOOL SCRCLogMaskUIElement = NO;

static __attribute__((used)) const char *__crashreporter_info__ = NULL;
static NSArray *__SCRCLogKeyArray = nil;

static NSString *__addressToSymbol(VMUSymbolicator *symbolicator, NSString *addressString) {
    NSScanner *scanner = [NSScanner scannerWithString:addressString];
    unsigned long long addr = 0;
    BOOL ok = NO;
    if ([addressString hasPrefix:@"0x"] || [addressString hasPrefix:@"0X"]) {
        ok = [scanner scanHexLongLong:&addr];
    } else {
        ok = [scanner scanLongLong:(long long *)&addr];
    }
    if (!ok || addr == 0 || addr == 0xffffffffffffffffULL) {
        return nil;
    }

    NSString *ownerName = [[symbolicator symbolOwnerForAddress:addr] name];
    if (ownerName == nil) {
        return nil;
    }

    VMUSymbol *sym = [symbolicator symbolForAddress:addr];
    NSString *symName = [sym name];
    if (symName == nil) {
        if ((addr >> 32) == 0) {
            symName = [NSString stringWithFormat:@"0x%08x", (unsigned int)addr];
        } else {
            symName = [NSString stringWithFormat:@"0x%016llx", addr];
        }
    }

    NSString *result = [NSString stringWithFormat:@"%@ (in %@)", symName, ownerName];
    VMUSourceInfo *src = [sym sourceInfoForAddress:addr];
    if (src != nil) {
        result = [NSString stringWithFormat:@"%@ (%@:%d)", result, [src fileName], [src lineNumber]];
    }
    return result;
}

__attribute__((visibility("hidden")))
NSString *_SCRCStackBacktraceForReturnAddresses(NSArray *returnAddresses) {
    NSMutableString *out = [NSMutableString string];
    VMUSymbolicator *symbolicator = [VMUSymbolicator symbolicatorForTask:mach_task_self_];
    int index = 0;
    for (NSNumber *addrNum in returnAddresses) {
        NSString *symStr = __addressToSymbol(symbolicator, [addrNum stringValue]);
        NSString *hexStr = [[NSString alloc] initWithFormat:@"0x%lx", (unsigned long)[addrNum unsignedIntegerValue]];
        [out appendFormat:@"%d %@ %@\n", index, hexStr, symStr];
        [hexStr release];
        index++;
    }
    [out appendString:@"\n"];
    return out;
}

static void _SCRCUncaughtExceptionHandler(NSException *exception) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    __crashreporter_info__ = strdup([[exception _crashReporterString] UTF8String]);
    [pool release];
    abort();
}

@implementation SCRCException

+ (void)initialize {
    if (self == [SCRCException class]) {
        NSSetUncaughtExceptionHandler(_SCRCUncaughtExceptionHandler);
    }
}

@end

@implementation NSException (SCRCExceptionPrivate)

- (NSString *)_crashReporterString {
    NSString *threadName = [[NSThread currentThread] name];
    NSMutableString *s = [[NSMutableString alloc] initWithString:@"** INTERNAL ERROR: Uncaught Exception **\n"];
    [s appendString:@"Exception: "];
    if (threadName != nil) {
        [s appendString:@"<"];
        [s appendString:threadName];
        [s appendString:@"> "];
    }
    [s appendString:[self name]];
    [s appendString:@": "];
    [s appendString:[self reason]];
    [s appendString:@"\nStack:\n"];
    [s appendString:_SCRCStackBacktraceForReturnAddresses([self callStackReturnAddresses])];
    return [s autorelease];
}

@end

static BOOL _SCRCLogMaskForKey(NSString *key) {
    if ([__SCRCLogKeyArray containsObject:key]) {
        return YES;
    }
    if ([key hasPrefix:@"SCRCLogMask"]) {
        return [__SCRCLogKeyArray containsObject:[key substringFromIndex:11]];
    }
    return NO;
}

static void __SCRCLogInitializeCommonMasks(void) {
    if ([__SCRCLogKeyArray count] != 0) {
        SCRCLogMaskThread = _SCRCLogMaskForKey(@"SCRCLogMaskThread");
        SCRCLogMaskUIElement = _SCRCLogMaskForKey(@"SCRCLogMaskUIElement");
    }
}

static void __SCRCSetLogKeyArray(NSArray *keys) {
    NSArray *copy = [keys copyWithZone:NULL];
    [__SCRCLogKeyArray release];
    __SCRCLogKeyArray = copy;
}

void SCRCLogInitializeWithKeys(NSArray *keys) {
    __SCRCSetLogKeyArray(keys);
    __SCRCLogInitializeCommonMasks();
}

@implementation SCRCRegularExpression

+ (URegularExpression *)createRegularExpressionFromString:(NSString *)string {
    UErrorCode status = U_ZERO_ERROR;
    UParseError parseError;
    NSUInteger len = [string length];
    UChar *buf = (UChar *)malloc((size_t)len * sizeof(UChar));
    [string getCharacters:buf range:NSMakeRange(0, len)];
    URegularExpression *regex = uregex_open(buf, (int32_t)len, 0, &parseError, &status);
    free(buf);
    uregex_useAnchoringBounds(regex, 1, &status);
    return regex;
}

+ (NSArray *)matchedRangesForString:(NSString *)string withRegularExpression:(URegularExpression *)expression {
    UErrorCode status = U_ZERO_ERROR;
    NSUInteger len = [string length];
    UChar *buf = (UChar *)malloc((size_t)len * sizeof(UChar));
    [string getCharacters:buf];
    uregex_setText(expression, buf, (int32_t)len, &status);

    NSMutableArray *matches = [NSMutableArray array];
    UBool found = uregex_find(expression, -1, &status);
    while (found && status == U_ZERO_ERROR) {
        int32_t start = uregex_start(expression, 0, &status);
        int32_t end = uregex_end(expression, 0, &status);
        [matches addObject:[NSValue valueWithRange:NSMakeRange((NSUInteger)start, (NSUInteger)(end - start))]];
        found = uregex_find(expression, end, &status);
    }

    free(buf);
    return matches;
}

@end

@implementation NSCharacterSet (SCRCCharacterSetExtras)

+ (id)whitespaceNewlineAndSpecialCharacterSet {
    static NSCharacterSet *CharacterSet = nil;
    if (CharacterSet == nil) {
        NSMutableString *special = [[NSMutableString alloc] init];
        for (unichar c = 0xfff0; c < 0xffff; c++) {
            [special appendFormat:@"%C", c];
        }
        NSMutableCharacterSet *set = [[NSCharacterSet whitespaceAndNewlineCharacterSet] mutableCopyWithZone:NULL];
        [set addCharactersInString:special];
        [special release];
        CharacterSet = [set copyWithZone:NULL];
        [set release];
    }
    return CharacterSet;
}

+ (id)wordBreakCharacterSet {
    static NSCharacterSet *CharacterSetIncludesPunctuation = nil;
    if (CharacterSetIncludesPunctuation == nil) {
        NSMutableCharacterSet *set = [[NSCharacterSet whitespaceNewlineAndSpecialCharacterSet] mutableCopyWithZone:NULL];
        [set addCharactersInString:@"\x05"];
        [set formUnionWithCharacterSet:[NSCharacterSet punctuationCharacterSet]];
        CharacterSetIncludesPunctuation = [set copyWithZone:NULL];
        [set release];
    }
    return CharacterSetIncludesPunctuation;
}

@end
