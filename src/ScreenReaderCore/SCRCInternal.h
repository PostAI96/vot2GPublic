#ifndef SCRC_INTERNAL_H
#define SCRC_INTERNAL_H

#include "ScreenReaderCore.h"

__attribute__((visibility("hidden")))
extern NSString *_SCRCStackBacktraceForReturnAddresses(NSArray *returnAddresses);

__attribute__((visibility("hidden")))
extern void _SCRCArgumentParserShowHelp(void);

#endif /* SCRC_INTERNAL_H */
