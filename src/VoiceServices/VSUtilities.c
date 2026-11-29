#include "VSInternal.h"

CFPropertyListRef VSCFPropertyListCreateFromBinaryXMLData(CFAllocatorRef allocator, CFDataRef data) {
    if (data == NULL) {
        return NULL;
    }
    const uint8_t *bytes = CFDataGetBytePtr(data);
    CFIndex len = CFDataGetLength(data);
    if (bytes == NULL || len <= 0) {
        return NULL;
    }
    CFReadStreamRef stream = CFReadStreamCreateWithBytesNoCopy(allocator, bytes, len, kCFAllocatorNull);
    if (stream == NULL) {
        return NULL;
    }
    CFPropertyListRef plist = NULL;
    if (CFReadStreamOpen(stream)) {
        plist = CFPropertyListCreateFromStream(allocator, stream, 0, kCFPropertyListImmutable, NULL, NULL);
        CFReadStreamClose(stream);
    }
    CFRelease(stream);
    return plist;
}

CFDataRef VSCFPropertyListCreateBinaryXMLData(CFAllocatorRef allocator, CFPropertyListRef plist) {
    if (plist == NULL) {
        return NULL;
    }
    CFWriteStreamRef stream = CFWriteStreamCreateWithAllocatedBuffers(allocator, allocator);
    if (stream == NULL) {
        return NULL;
    }
    CFDataRef outData = NULL;
    if (CFWriteStreamOpen(stream)) {
        if (CFPropertyListWriteToStream(plist, stream, kCFPropertyListBinaryFormat_v1_0, NULL) > 0) {
            outData = (CFDataRef)CFWriteStreamCopyProperty(stream, kCFStreamPropertyDataWritten);
        }
        CFWriteStreamClose(stream);
    }
    CFRelease(stream);
    return outData;
}

const void *VSCFArrayGetValueAtIndexIfType(CFArrayRef array, CFIndex idx, CFTypeID typeID) {
    if (array == NULL || idx < 0 || idx >= CFArrayGetCount(array)) {
        return NULL;
    }
    const void *val = CFArrayGetValueAtIndex(array, idx);
    if (val != NULL && CFGetTypeID(val) == typeID) {
        return val;
    }
    return NULL;
}

const void *VSCFDictionaryGetValueIfType(CFDictionaryRef dict, const void *key, CFTypeID typeID) {
    if (dict == NULL || key == NULL) {
        return NULL;
    }
    const void *val = CFDictionaryGetValue(dict, key);
    if (val != NULL && CFGetTypeID(val) == typeID) {
        return val;
    }
    return NULL;
}

struct vs_set_diff_ctx {
    CFSetRef excludeSet;
    void (*callback)(const void *value, void *context);
    void *userContext;
};

static void vs_set_diff_applier(const void *value, void *ctx) {
    struct vs_set_diff_ctx *dc = (struct vs_set_diff_ctx *)ctx;
    if ((dc->excludeSet == NULL || !CFSetContainsValue(dc->excludeSet, value)) && dc->callback != NULL) {
        dc->callback(value, dc->userContext);
    }
}

void VSCFSetSendDifferences(CFSetRef set1, CFSetRef set2, void (*callback)(const void *value, void *context), void *context) {
    if (set1 == NULL || callback == NULL) {
        return;
    }
    struct vs_set_diff_ctx dc = { set2, callback, context };
    CFSetApplyFunction(set1, vs_set_diff_applier, &dc);
}

static void vs_add_set_elem_to_array(const void *value, void *ctx) {
    CFArrayAppendValue((CFMutableArrayRef)ctx, value);
}

CFMutableArrayRef VSCFSetCreateMutableArray(CFAllocatorRef allocator, CFSetRef set, CFIndex capacity, const CFArrayCallBacks *callBacks) {
    if (set == NULL || CFSetGetCount(set) <= 0) {
        return NULL;
    }
    CFMutableArrayRef arr = CFArrayCreateMutable(allocator, capacity, callBacks);
    if (arr != NULL) {
        CFSetApplyFunction(set, vs_add_set_elem_to_array, arr);
    }
    return arr;
}

static void vs_delete_url_applier(const void *val, void *ctx) {
    (void)ctx;
    CFURLRef url = (CFURLRef)val;
    if (!CFURLHasDirectoryPath(url)) {
        CFURLDestroyResource(url, NULL);
        return;
    }
    CFStringRef last = CFURLCopyLastPathComponent(url);
    if (last != NULL) {
        if (CFStringCompare(last, CFSTR("."), 0) != kCFCompareEqualTo &&
            CFStringCompare(last, CFSTR(".."), 0) != kCFCompareEqualTo) {
            VSCFURLDeleteDirectoryContents(url);
            CFURLDestroyResource(url, NULL);
        }
        CFRelease(last);
    }
}

void VSCFURLDeleteDirectoryContents(CFURLRef dirURL) {
    if (dirURL == NULL) {
        return;
    }
    CFTypeRef contents = CFURLCreatePropertyFromResource(kCFAllocatorDefault, dirURL, kCFURLFileDirectoryContents, NULL);
    if (contents != NULL) {
        if (CFGetTypeID(contents) == CFArrayGetTypeID()) {
            CFArrayRef arr = (CFArrayRef)contents;
            CFArrayApplyFunction(arr, CFRangeMake(0, CFArrayGetCount(arr)), vs_delete_url_applier, NULL);
        }
        CFRelease(contents);
    }
}

Boolean VSCreateTemporaryDirectory(CFURLRef parentURL, CFStringRef templateName, CFURLRef *outURL) {
    if (outURL != NULL) {
        *outURL = NULL;
    }
    if (parentURL == NULL || templateName == NULL) {
        return false;
    }
    CFAllocatorRef alloc = CFGetAllocator(parentURL);
    CFURLRef tmplURL = CFURLCreateCopyAppendingPathComponent(alloc, parentURL, templateName, true);
    if (tmplURL == NULL) {
        return false;
    }
    char pathBuf[1025];
    Boolean ok = false;
    if (CFURLGetFileSystemRepresentation(tmplURL, true, (uint8_t *)pathBuf, sizeof(pathBuf))) {
        if (mkdtemp(pathBuf) != NULL) {
            ok = true;
            if (outURL != NULL) {
                CFStringRef str = CFStringCreateWithCString(alloc, pathBuf, kCFStringEncodingUTF8);
                if (str != NULL) {
                    *outURL = CFURLCreateWithFileSystemPath(alloc, str, kCFURLPOSIXPathStyle, true);
                    CFRelease(str);
                }
                if (*outURL == NULL) {
                    ok = false;
                }
            }
        }
    }
    CFRelease(tmplURL);
    return ok;
}

Boolean VSDirectoryExistsAtURL(CFURLRef url, Boolean createIfMissing, Boolean *outDidCreate) {
    if (outDidCreate != NULL) {
        *outDidCreate = false;
    }
    if (url == NULL) {
        return false;
    }
    char pathBuf[1024];
    if (!CFURLGetFileSystemRepresentation(url, true, (uint8_t *)pathBuf, sizeof(pathBuf))) {
        return false;
    }
    struct vo2g_stat_buf st;
    if (stat(pathBuf, &st) == 0) {
        return true;
    }
    if (createIfMissing && mkdir(pathBuf, 0700) == 0) {
        if (outDidCreate != NULL) {
            *outDidCreate = true;
        }
        return true;
    }
    return false;
}

Boolean VSFileExistsAtURL(CFURLRef url) {
    return VSDirectoryExistsAtURL(url, false, NULL);
}

Boolean VSCreateDirectory(CFURLRef url) {
    if (url == NULL) {
        return false;
    }
    char pathBuf[1024];
    if (!CFURLGetFileSystemRepresentation(url, true, (uint8_t *)pathBuf, sizeof(pathBuf))) {
        return false;
    }
    (void)mkdir(pathBuf, 0700);
    struct vo2g_stat_buf st;
    return stat(pathBuf, &st) == 0;
}

Boolean VSCreateURLAndDirectory(CFURLRef parentURL, CFStringRef name, CFURLRef *outURL) {
    if (parentURL == NULL || name == NULL) {
        return false;
    }
    CFURLRef dirURL = CFURLCreateCopyAppendingPathComponent(kCFAllocatorDefault, parentURL, name, true);
    if (dirURL == NULL) {
        return false;
    }
    if (VSCreateDirectory(dirURL)) {
        if (outURL != NULL) {
            *outURL = dirURL;
        } else {
            CFRelease(dirURL);
        }
        return true;
    }
    CFRelease(dirURL);
    return false;
}

static pthread_once_t g_log_time_fmt_once = PTHREAD_ONCE_INIT;
static CFDateFormatterRef g_log_time_fmt = NULL;
static pthread_once_t g_log_main_dir_once = PTHREAD_ONCE_INIT;
static CFDateFormatterRef g_log_date_fmt = NULL;
static CFURLRef g_log_main_dir = NULL;

static void vs_init_time_formatter(void) {
    g_log_time_fmt = CFDateFormatterCreate(kCFAllocatorDefault, NULL, 0, 0);
    if (g_log_time_fmt != NULL) {
        CFDateFormatterSetFormat(g_log_time_fmt, CFSTR("HH-mm-ss-"));
    }
}

static void vs_init_main_log_dir(void) {
    g_log_date_fmt = CFDateFormatterCreate(kCFAllocatorDefault, NULL, 0, 0);
    if (g_log_date_fmt != NULL) {
        CFDateFormatterSetFormat(g_log_date_fmt, CFSTR("yyyy-MM-dd-HH-mm-ss'.vslog'"));
    }
    CFURLRef homeURL = CFCopyHomeDirectoryURLForUser(NULL);
    if (homeURL != NULL) {
        CFURLRef relURL = CFURLCreateCopyAppendingPathComponent(kCFAllocatorDefault, homeURL, CFSTR("Library/Logs/CrashReporter/VoiceServices"), true);
        if (relURL != NULL) {
            g_log_main_dir = relURL;
        }
        CFRelease(homeURL);
    }
}

static void vs_delete_log_url(CFURLRef url) {
    VSCFURLDeleteDirectoryContents(url);
    CFURLDestroyResource(url, NULL);
}

static CFComparisonResult vs_compare_urls_by_mod_date(const void *u1, const void *u2, void *ctx) {
    (void)ctx;
    CFDateRef d1 = (CFDateRef)CFURLCreatePropertyFromResource(kCFAllocatorDefault, (CFURLRef)u1, kCFURLFileLastModificationTime, NULL);
    CFDateRef d2 = (CFDateRef)CFURLCreatePropertyFromResource(kCFAllocatorDefault, (CFURLRef)u2, kCFURLFileLastModificationTime, NULL);
    CFComparisonResult res = kCFCompareEqualTo;
    if (d1 != NULL && d2 != NULL) {
        res = CFDateCompare(d1, d2, NULL);
    } else if (d1 == NULL && d2 != NULL) {
        res = kCFCompareLessThan;
    } else if (d1 != NULL && d2 == NULL) {
        res = kCFCompareGreaterThan;
    }
    if (d1 != NULL) CFRelease(d1);
    if (d2 != NULL) CFRelease(d2);
    return res;
}

CFURLRef VSLogBundleCreate(CFAllocatorRef allocator) {
    (void)allocator;
    pthread_once(&g_log_main_dir_once, vs_init_main_log_dir);
    if (g_log_main_dir == NULL || g_log_date_fmt == NULL) {
        return NULL;
    }
    CFStringRef name = CFDateFormatterCreateStringWithAbsoluteTime(kCFAllocatorDefault, g_log_date_fmt, CFAbsoluteTimeGetCurrent());
    if (name == NULL) {
        return NULL;
    }
    CFURLRef bundleURL = CFURLCreateCopyAppendingPathComponent(kCFAllocatorDefault, g_log_main_dir, name, true);
    Boolean didCreate = false;
    if (bundleURL != NULL && !VSDirectoryExistsAtURL(bundleURL, true, &didCreate)) {
        if (VSCreateDirectory(g_log_main_dir)) {
            (void)VSDirectoryExistsAtURL(bundleURL, true, &didCreate);
        }
    }
    if (didCreate && bundleURL != NULL) {
        CFArrayRef items = (CFArrayRef)CFURLCreatePropertyFromResource(kCFAllocatorDefault, g_log_main_dir, kCFURLFileDirectoryContents, NULL);
        if (items != NULL && CFGetTypeID(items) == CFArrayGetTypeID()) {
            CFIndex count = CFArrayGetCount(items);
            if (count > 25) {
                CFMutableArrayRef sorted = CFArrayCreateMutableCopy(kCFAllocatorDefault, count, items);
                if (sorted != NULL) {
                    CFArraySortValues(sorted, CFRangeMake(0, count), vs_compare_urls_by_mod_date, NULL);
                    for (CFIndex i = 0; i < count - 25; i++) {
                        vs_delete_log_url((CFURLRef)CFArrayGetValueAtIndex(sorted, i));
                    }
                    CFRelease(sorted);
                }
            }
            CFRelease(items);
        } else if (items != NULL) {
            CFRelease(items);
        }

        CFURLRef latestURL = CFURLCreateCopyAppendingPathComponent(kCFAllocatorDefault, g_log_main_dir, CFSTR("Latest.vslog"), true);
        if (latestURL != NULL) {
            char latestPath[1024];
            char targetName[512];
            if (CFURLGetFileSystemRepresentation(latestURL, true, (uint8_t *)latestPath, sizeof(latestPath)) &&
                CFStringGetFileSystemRepresentation(name, targetName, sizeof(targetName))) {
                (void)unlink(latestPath);
                (void)symlink(targetName, latestPath);
            }
            CFRelease(latestURL);
        }
    }
    CFRelease(name);
    return bundleURL;
}

CFURLRef VSLogBundleCreateFromPath(CFAllocatorRef allocator, CFStringRef path) {
    if (path == NULL) {
        return NULL;
    }
    CFURLRef url = CFURLCreateWithFileSystemPath(allocator, path, kCFURLPOSIXPathStyle, true);
    if (url != NULL && !VSDirectoryExistsAtURL(url, true, NULL)) {
        CFRelease(url);
        return NULL;
    }
    return url;
}

CFURLRef VSLogBundleCopyURL(CFURLRef bundleURL) {
    if (bundleURL == NULL) {
        return NULL;
    }
    return (CFURLRef)CFRetain(bundleURL);
}

CFStringRef VSLogBundleCopyPath(CFURLRef bundleURL) {
    if (bundleURL == NULL) {
        return NULL;
    }
    return CFURLCopyFileSystemPath(bundleURL, kCFURLPOSIXPathStyle);
}

CFURLRef VSLogBundleCopyURLForFile(CFURLRef bundleURL, CFStringRef fileName, Boolean includeTimestamp) {
    if (bundleURL == NULL || fileName == NULL) {
        return NULL;
    }
    CFAllocatorRef alloc = CFGetAllocator(bundleURL);
    CFStringRef component = NULL;
    if (includeTimestamp) {
        pthread_once(&g_log_time_fmt_once, vs_init_time_formatter);
        if (g_log_time_fmt != NULL) {
            CFStringRef prefix = CFDateFormatterCreateStringWithAbsoluteTime(alloc, g_log_time_fmt, CFAbsoluteTimeGetCurrent());
            if (prefix != NULL) {
                CFMutableStringRef mstr = CFStringCreateMutableCopy(alloc, 0, prefix);
                if (mstr != NULL) {
                    CFStringAppend(mstr, fileName);
                    component = mstr;
                }
                CFRelease(prefix);
            }
        }
    }
    if (component == NULL) {
        component = (CFStringRef)CFRetain(fileName);
    }
    CFURLRef res = CFURLCreateCopyAppendingPathComponent(alloc, bundleURL, component, false);
    CFRelease(component);
    return res;
}

CFStringRef VSLogBundleCopyPathForFile(CFURLRef bundleURL, CFStringRef fileName, Boolean includeTimestamp) {
    CFURLRef fileURL = VSLogBundleCopyURLForFile(bundleURL, fileName, includeTimestamp);
    if (fileURL == NULL) {
        return NULL;
    }
    CFStringRef path = CFURLCopyFileSystemPath(fileURL, kCFURLPOSIXPathStyle);
    CFRelease(fileURL);
    return path;
}
