/* VOT2G: VOTScrubberMarker (3GS vot 0x9c78-0x9e38): one chunk of the scrubber's text (an element,
 * a word, a book end), linked to its neighbours and to the element it belongs to. Markers do not
 * retain their string or their neighbours; the context (a VOTElement) is retained. */
#include "VOTInternal.h"

@implementation VOTScrubberMarker

- (int)type                         { return _type; }
- (CFMutableAttributedStringRef)string { return _string; }

- (void)setRange:(VOTScrubberRange)range {
    _range.location = range.location;
    _range.length = range.length;
}

- (VOTScrubberRange)range {
    VOTScrubberRange range;
    range.location = _range.location;
    range.length = _range.length;
    return range;
}

- (void)setLocation:(long)location  { _range.location = (int)location; }
- (long)location                    { return _range.location; }
- (void)setLength:(long)length      { _range.length = (int)length; }
- (long)length                      { return _range.length; }
- (id)context                       { return _context; }
- (void)setPreviousMarker:(VOTScrubberMarker *)marker { _previousMarker = marker; }
- (VOTScrubberMarker *)previousMarker { return _previousMarker; }
- (void)setNextMarker:(VOTScrubberMarker *)marker { _nextMarker = marker; }
- (VOTScrubberMarker *)nextMarker   { return _nextMarker; }
- (void)setElementMarker:(VOTScrubberMarker *)marker { _elementMarker = marker; }
- (VOTScrubberMarker *)elementMarker { return _elementMarker; }

- (void)setContext:(id)context {
    [context retain];
    [_context release];
    _context = context;
}

/* A new marker is its own element marker. */
- (id)initWithString:(CFMutableAttributedStringRef)string type:(int)type {
    self = [self init];
    if (self != nil) {
        _string = string;
        _type = type;
        _elementMarker = self;
    }
    return self;
}

- (void)dealloc {
    [_context release];
    [super dealloc];
}

@end
