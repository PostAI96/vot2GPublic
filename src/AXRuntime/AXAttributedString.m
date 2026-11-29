#include "AXRuntime.h"

@implementation NSObject (AXAttributedStringAdditions)

- (BOOL)isAXAttributedString {
    return NO;
}

@end

@implementation AXAttributedString

+ (id)axAttributedStringWithString:(NSString *)string {
    return [[[AXAttributedString allocWithZone:NULL] initWithString:string] autorelease];
}

- (id)initWithString:(NSString *)string {
    self = [super init];
    if (self != nil && string != nil) {
        CFAttributedStringRef immutable = CFAttributedStringCreate(kCFAllocatorDefault, (CFStringRef)string, NULL);
        _string = CFAttributedStringCreateMutableCopy(kCFAllocatorDefault, 0, immutable);
        if (immutable != NULL) {
            CFRelease(immutable);
        }
        return self;
    }
    [self release];
    return nil;
}

- (id)initWithCFAttributedString:(CFAttributedStringRef)cfAttributedString {
    if (cfAttributedString == NULL) {
        [self release];
        return nil;
    }
    self = [super init];
    if (self == nil) {
        [self release];
        return nil;
    }
    _string = CFAttributedStringCreateMutableCopy(kCFAllocatorDefault, 0, cfAttributedString);
    return self;
}

- (void)dealloc {
    if (_string != NULL) {
        CFRelease(_string);
        _string = NULL;
    }
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone {
    return [[AXAttributedString allocWithZone:zone] initWithCFAttributedString:[self cfAttributedString]];
}

- (NSUInteger)length {
    return (NSUInteger)CFAttributedStringGetLength(_string);
}

- (unichar)characterAtIndex:(NSUInteger)index {
    NSString *backing = (NSString *)CFAttributedStringGetString(_string);
    return [backing characterAtIndex:index];
}

- (CFAttributedStringRef)cfAttributedString {
    return _string;
}

- (BOOL)isAXAttributedString {
    return YES;
}

- (void)setAttribute:(id)value forKey:(NSString *)key {
    [self setAttribute:value forKey:key withRange:NSMakeRange(0, [self length])];
}

- (void)setAttribute:(id)value forKey:(NSString *)key withRange:(NSRange)range {
    if (key == nil) {
        return;
    }
    CFRange cfRange = CFRangeMake((CFIndex)range.location, (CFIndex)range.length);
    if (value == nil) {
        CFAttributedStringRemoveAttribute((CFMutableAttributedStringRef)_string, cfRange, (CFStringRef)key);
    } else {
        NSDictionary *dict = [[NSDictionary allocWithZone:NULL] initWithObjectsAndKeys:value, key, nil];
        CFAttributedStringSetAttributes((CFMutableAttributedStringRef)_string, cfRange, (CFDictionaryRef)dict, false);
        [dict release];
    }
}

- (NSDictionary *)attributesAtIndex:(NSInteger)index effectiveRange:(NSRange *)aRange {
    if (CFAttributedStringGetLength(_string) == 0) {
        return nil;
    }
    CFRange effRange = CFRangeMake(0, 0);
    CFDictionaryRef attrs = CFAttributedStringGetAttributes(_string, (CFIndex)index, &effRange);
    if (attrs != NULL && aRange != NULL) {
        aRange->location = (NSUInteger)effRange.location;
        aRange->length = (NSUInteger)effRange.length;
    }
    return (NSDictionary *)attrs;
}

- (void)replaceString:(NSString *)newString {
    CFAttributedStringReplaceString(
        (CFMutableAttributedStringRef)_string,
        CFRangeMake(0, (CFIndex)[self length]),
        (CFStringRef)newString
    );
}

@end

Boolean AXIsAXAttributedString(CFTypeRef obj) {
    if (obj == NULL) {
        return false;
    }
    return [(id)obj isKindOfClass:[AXAttributedString class]] ? true : false;
}

CFTypeRef AXCreateAXAttributedStringFromCFAttributedString(CFAttributedStringRef aStr) {
    return (CFTypeRef)[[AXAttributedString allocWithZone:NULL] initWithCFAttributedString:aStr];
}

CFAttributedStringRef AXGetCFAttributedStringFromAXAttributedString(CFTypeRef axStr) {
    if (AXIsAXAttributedString(axStr)) {
        return [(AXAttributedString *)axStr cfAttributedString];
    }
    return NULL;
}
