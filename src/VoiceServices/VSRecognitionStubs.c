#include "VSInternal.h"

/*
 * Safe stubs for recognition-only symbols imported lazily by voiced.
 * Live TTS and startup never enter recognition RPCs (0xf54be..0xf54c4, 0xf54d0).
 */

void *VSKeywordIndexCreate(CFAllocatorRef allocator, CFTypeRef a2) {
    (void)allocator; (void)a2;
    return NULL;
}

void *VSKeywordIndexCreateWithURL(CFAllocatorRef allocator, CFURLRef url) {
    (void)allocator; (void)url;
    return NULL;
}

Boolean VSKeywordIndexSaveToURL(void *idx, CFURLRef url) {
    (void)idx; (void)url;
    return false;
}

void VSKeywordIndexSetKeywordsForClassIdentifier(void *idx, CFStringRef classID, CFArrayRef keywords) {
    (void)idx; (void)classID; (void)keywords;
}

void VSKeywordIndexSetKeywordsForModelIdentifier(void *idx, CFStringRef modelID, CFArrayRef keywords) {
    (void)idx; (void)modelID; (void)keywords;
}

void *VSRecognitionDisambiguationContextCreateFromDictionaryRepresentation(CFAllocatorRef allocator, CFDictionaryRef dict) {
    (void)allocator; (void)dict;
    return NULL;
}

CFStringRef VSRecognitionDisambiguationContextGetAmbiguousClassValueAtIndex(void *ctx, CFStringRef classID, CFIndex idx) {
    (void)ctx; (void)classID; (void)idx;
    return NULL;
}

CFArrayRef VSRecognitionDisambiguationContextGetAmbiguousClassValues(void *ctx, CFStringRef classID) {
    (void)ctx; (void)classID;
    return NULL;
}

CFStringRef VSRecognitionDisambiguationContextGetKnownClassValue(void *ctx, CFStringRef classID) {
    (void)ctx; (void)classID;
    return NULL;
}

CFDictionaryRef VSRecognitionDisambiguationContextGetKnownClassValues(void *ctx) {
    (void)ctx;
    return NULL;
}

CFStringRef VSRecognitionDisambiguationContextGetModelIdentifier(void *ctx) {
    (void)ctx;
    return NULL;
}

CFStringRef VSRecognitionDisambiguationContextGetSequenceTag(void *ctx) {
    (void)ctx;
    return NULL;
}

CFStringRef VSRecognitionPluginInfoCreateString(CFStringRef pluginPath, CFDictionaryRef infoDict) {
    (void)pluginPath; (void)infoDict;
    return NULL;
}

Boolean VSRecognitionResultCopyClassIDsAndPhrases(void *res, CFArrayRef *outClassIDs, CFArrayRef *outPhrases) {
    (void)res;
    if (outClassIDs != NULL) *outClassIDs = NULL;
    if (outPhrases != NULL) *outPhrases = NULL;
    return false;
}

void *VSRecognitionResultCreate(CFAllocatorRef allocator, CFStringRef modelID, CFArrayRef classIDs, CFArrayRef phrases) {
    (void)allocator; (void)modelID; (void)classIDs; (void)phrases;
    return NULL;
}

CFDictionaryRef VSRecognitionResultCreateDictionaryRepresentation(void *res) {
    (void)res;
    return NULL;
}

CFDictionaryRef VSRecognitionResultCreateDictionaryRepresentationWithResultHandlerInfo(void *res, CFStringRef handlerInfo) {
    (void)res; (void)handlerInfo;
    return NULL;
}

CFStringRef VSRecognitionResultGetModelIdentifier(void *res) {
    (void)res;
    return NULL;
}

CFStringRef VSRecognitionResultGetPhraseAtIndex(void *res, CFIndex idx, CFStringRef *outClassID) {
    (void)res; (void)idx;
    if (outClassID != NULL) *outClassID = NULL;
    return NULL;
}

CFIndex VSRecognitionResultGetPhraseCount(void *res) {
    (void)res;
    return 0;
}
