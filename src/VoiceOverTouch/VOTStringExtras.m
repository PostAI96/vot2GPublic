/* VOT2G: NSString (VOTStringExtras) (3GS vot 0x97d0), used to find the word under the text cursor. */
#include "VOTInternal.h"

@implementation NSString (VOTStringExtras)

/* From position (clamped into the string) skips word-break characters in direction (1 forward,
 * anything else backward), then returns the run up to the next break character in that direction.
 * Quirk kept: going backward the range starts at the break character before the word, so it
 * includes it. {NSNotFound, 0} when there is no word. */
- (NSRange)wordFromPosition:(int)position inDirection:(int)direction {
    int length = (int)[self length];
    if (position < 0) {
        position = 0;
    } else if (position >= length) {
        position = length - 1;
    }
    NSCharacterSet *breaks = [NSCharacterSet wordBreakCharacterSet];
    do {
        if (![breaks characterIsMember:[self characterAtIndex:position]]) {
            NSRange search;
            NSUInteger options;
            if (direction == 1) {
                search = NSMakeRange(position, length - position);
                options = NSLiteralSearch;
            } else {
                search = NSMakeRange(0, position + 1);
                options = NSLiteralSearch | NSBackwardsSearch;
            }
            NSRange found = [self rangeOfCharacterFromSet:[NSCharacterSet wordBreakCharacterSet] options:options range:search];
            NSRange word;
            if (found.location == NSNotFound) {
                found.location = (direction == 1) ? (NSUInteger)length : 0;
            }
            if (direction == 1) {
                word = NSMakeRange(position, found.location - position);
            } else {
                word = NSMakeRange(found.location, search.length - found.location);
            }
            if (word.location + word.length <= (NSUInteger)length) {
                return word;
            }
            break;
        }
        position += (direction == 1) ? 1 : -1;
    } while (position < length && position >= 0);
    return NSMakeRange(NSNotFound, 0);
}

@end
