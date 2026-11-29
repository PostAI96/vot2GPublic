#include "ScreenReaderCore.h"

@implementation SCRCIndexMap

- (id)init {
    self = [super init];
    if (self) {
        _map = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, &kCFTypeDictionaryValueCallBacks);
        if (_map == NULL) {
            [self release];
            return nil;
        }
    }
    return self;
}

- (id)initWithObjects:(id *)objects andIndexes:(unsigned int *)indexes count:(unsigned long)count {
    self = [super init];
    if (self) {
        _map = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, &kCFTypeDictionaryValueCallBacks);
        if (_map == NULL) {
            [self release];
            return nil;
        }
        for (unsigned long i = 0; i < count; i++) {
            if (objects[i] != nil) {
                CFDictionarySetValue(_map, (const void *)(uintptr_t)indexes[i], objects[i]);
            }
        }
    }
    return self;
}

- (id)_initWithIndexMap:(SCRCIndexMap *)indexMap {
    self = [super init];
    if (self) {
        _map = CFDictionaryCreateMutableCopy(NULL, CFDictionaryGetCount(indexMap->_map), indexMap->_map);
        if (_map == NULL) {
            [self release];
            return nil;
        }
    }
    return self;
}

- (id)_initAndDeepCopyIndexMap:(SCRCIndexMap *)indexMap {
    self = [super init];
    if (self) {
        _map = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, NULL, &kCFTypeDictionaryValueCallBacks);
        if (_map == NULL) {
            [self release];
            return nil;
        }
        unsigned int size = 0;
        unsigned int *indexes = [indexMap _createIndexesWithSize:&size];
        if (indexes != NULL) {
            for (unsigned int i = 0; i < size; i++) {
                id copied = [[indexMap objectForIndex:indexes[i]] copyWithZone:NULL];
                CFDictionarySetValue(_map, (const void *)(uintptr_t)indexes[i], copied);
                [copied release];
            }
            free(indexes);
        }
    }
    return self;
}

- (void)dealloc {
    if (_map != NULL) {
        CFRelease(_map);
    }
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone {
    return [[SCRCIndexMap allocWithZone:zone] _initWithIndexMap:self];
}

- (id)deepCopyWithZone:(NSZone *)zone {
    return [[SCRCIndexMap allocWithZone:zone] _initAndDeepCopyIndexMap:self];
}

- (void)setObject:(id)object forIndex:(unsigned long)index {
    if (object != nil) {
        CFDictionarySetValue(_map, (const void *)(uintptr_t)index, object);
    }
}

- (void)removeObjectForIndex:(unsigned long)index {
    CFDictionaryRemoveValue(_map, (const void *)(uintptr_t)index);
}

- (void)removeAllObjects {
    CFDictionaryRemoveAllValues(_map);
}

- (id)objectForIndex:(unsigned long)index {
    return (id)CFDictionaryGetValue(_map, (const void *)(uintptr_t)index);
}

- (unsigned long)count {
    return (unsigned long)CFDictionaryGetCount(_map);
}

- (unsigned int *)_createIndexesWithSize:(unsigned int *)size {
    CFIndex count = CFDictionaryGetCount(_map);
    if (size != NULL) {
        *size = (unsigned int)count;
    }
    unsigned int *buf = (unsigned int *)malloc((size_t)count * sizeof(unsigned int));
    if (buf != NULL) {
        memset(buf, 0, (size_t)count * sizeof(unsigned int));
        CFDictionaryGetKeysAndValues(_map, (const void **)buf, NULL);
    }
    return buf;
}

- (void)addObjectsFromIndexMap:(SCRCIndexMap *)indexMap {
    unsigned int size = 0;
    unsigned int *indexes = [indexMap _createIndexesWithSize:&size];
    if (indexes != NULL) {
        for (unsigned int i = 0; i < size; i++) {
            [self setObject:[indexMap objectForIndex:indexes[i]] forIndex:indexes[i]];
        }
        free(indexes);
    }
}

- (NSString *)description {
    NSMutableString *str = [NSMutableString stringWithString:@"\n"];
    unsigned int size = 0;
    unsigned int *indexes = [self _createIndexesWithSize:&size];
    if (indexes != NULL) {
        for (unsigned int i = 0; i < size; i++) {
            unsigned int idx = indexes[i];
            [str appendString:[NSString stringWithFormat:@"\t%d (0x%lx) -> %@\n",
                               (int)idx, (unsigned long)idx, [self objectForIndex:idx]]];
        }
        free(indexes);
    }
    return str;
}

@end
