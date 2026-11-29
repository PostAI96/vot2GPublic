/* VOT2G: Foundation declarations that VOTOutputSpeechComponent.m needs beyond VOTInternal.h,
 * VOTFoundation.h and src/include (all public iPhone OS 3.1.3 Foundation API). Include it after
 * "VOTInternal.h". Extra methods on known classes are categories named (VOTSpeechExtras). */
#ifndef VOT_SPEECH_EXTRAS_H
#define VOT_SPEECH_EXTRAS_H

#ifdef __cplusplus
extern "C" {
#endif

/* Foundation (NSRange.h) */
extern NSRange NSUnionRange(NSRange range1, NSRange range2);

#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

@interface NSString (VOTSpeechExtras)
- (NSString *)lowercaseString;
- (NSRange)rangeOfString:(NSString *)aString options:(NSUInteger)mask;
- (NSRange)rangeOfString:(NSString *)aString options:(NSUInteger)mask range:(NSRange)searchRange;
- (NSInteger)integerValue;
@end

@interface NSMutableString (VOTSpeechExtras)
- (void)setString:(NSString *)aString;
- (NSUInteger)replaceOccurrencesOfString:(NSString *)target withString:(NSString *)replacement
                                 options:(NSUInteger)options range:(NSRange)searchRange;
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)aString;
@end

@interface NSArray (VOTSpeechExtras)
- (NSArray *)arrayByAddingObjectsFromArray:(NSArray *)otherArray;
@end

@interface NSMutableArray (VOTSpeechExtras)
- (void)sortUsingSelector:(SEL)comparator;
@end

@interface NSCharacterSet (VOTSpeechExtras)
+ (id)decimalDigitCharacterSet;
@end

/* for (key in dictionary), as the 3GS -init enumerates VOTLanguageExceptions.plist. */
@interface NSDictionary (VOTSpeechExtras) <NSFastEnumeration>
@end

#endif /* __OBJC__ */
#endif /* VOT_SPEECH_EXTRAS_H */
