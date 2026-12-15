/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * vot2g-speechcmp: renders a fixed set of phrases to files with VSSpeechSynthesizer, through ONE given
 * VoiceServices build, and logs every delegate callback (start, each spoken range, pause, continue, finish
 * and its error). Run it on the phone once with VOT2G's speech-only VoiceServices and once with the 3GS's
 * translated one (Voice Control); scripts/vot2g/voicecontrol_device_check.sh speech does both and compares the
 * audio files and the logs byte for byte. The same voiced renders both (inferred: one voiced is installed).
 *
 *   vot2g-speechcmp <VoiceServices binary> <output folder> [language ...]
 *
 * Languages default to en-US. For each language, phrase and (rate, pitch, volume) it writes
 * <folder>/<language>-<case>.aiff, and <folder>/log.txt. Exit status 0 when every case finished.
 *
 * Plain C on the Objective-C runtime (no headers from Apple needed): the VoiceServices given is dlopen'ed
 * by its path, so either build can be tested without reinstalling anything.
 */
/* No SDK headers: the declarations it needs, as iPhone OS 3.1.3's libSystem, CoreFoundation and libobjc export them. */
#include <stdarg.h>
#include <stddef.h>

typedef const void *CFTypeRef;
typedef const struct __CFString *CFStringRef;
typedef const struct __CFURL *CFURLRef;
typedef const struct __CFAllocator *CFAllocatorRef;
typedef unsigned char Boolean;
typedef unsigned char UInt8;
typedef long CFIndex;
typedef double CFTimeInterval;
#define kCFStringEncodingUTF8 0x08000100
extern const CFStringRef kCFRunLoopDefaultMode;
extern CFStringRef CFStringCreateWithCString(CFAllocatorRef alloc, const char *cStr, unsigned int encoding);
extern CFURLRef CFURLCreateFromFileSystemRepresentation(CFAllocatorRef alloc, const UInt8 *buf, CFIndex len, Boolean isDir);
extern int CFRunLoopRunInMode(CFStringRef mode, CFTimeInterval seconds, Boolean returnAfterSourceHandled);
extern void CFRelease(CFTypeRef cf);

typedef struct FILE FILE;
extern FILE *fopen(const char *path, const char *mode);
extern int fclose(FILE *f);
extern int fflush(FILE *f);
extern int fputc(int c, FILE *f);
extern int vfprintf(FILE *f, const char *fmt, va_list ap);
extern int snprintf(char *str, size_t size, const char *fmt, ...);
extern int printf(const char *fmt, ...);
extern size_t strlen(const char *s);
extern void *dlopen(const char *path, int mode);
extern char *dlerror(void);
#define RTLD_NOW 0x2
#define RTLD_GLOBAL 0x8

typedef struct objc_class *Class;
typedef struct objc_object *id;
typedef struct objc_selector *SEL;
typedef id (*IMP)(id, SEL, ...);
typedef struct { unsigned int location, length; } VSRange;

extern Class objc_getClass(const char *name);
extern SEL sel_registerName(const char *name);
extern id objc_msgSend(id self, SEL op, ...);
extern Class objc_allocateClassPair(Class superclass, const char *name, size_t extra);
extern void objc_registerClassPair(Class cls);
extern signed char class_addMethod(Class cls, SEL name, IMP imp, const char *types);

static FILE *g_log;
static int g_done, g_ok;

static void say(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void say(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vfprintf(g_log, fmt, ap);
    va_end(ap);
    fputc('\n', g_log);
    fflush(g_log);
}

static void d_start(id self, SEL cmd, id synth) { (void)self; (void)cmd; (void)synth; say("  start"); }
static void d_pause(id self, SEL cmd, id synth) { (void)self; (void)cmd; (void)synth; say("  pause"); }
static void d_cont(id self, SEL cmd, id synth) { (void)self; (void)cmd; (void)synth; say("  continue"); }
static void d_range(id self, SEL cmd, id synth, VSRange r)
{
    (void)self; (void)cmd; (void)synth;
    say("  range %u %u", r.location, r.length);
}
static void d_finish(id self, SEL cmd, id synth, signed char finished, id error)
{
    long code = 0;
    (void)self; (void)cmd; (void)synth;
    if (error)
        code = (long)objc_msgSend(error, sel_registerName("code"));
    say("  finish %d error %s %ld", (int)finished, error ? "yes" : "no", code);
    g_ok = finished && !error;
    g_done = 1;
}

static const char *PHRASES[] = {
    "Hello, world.",
    "VoiceOver on. Settings, General, Accessibility.",
    "Call 408-555-0192 at 3:45 PM for 1,234 items costing $56.78.",
    "Wait \xe2\x80\x94 really?! Yes; however: \"first\" (a) & [b], 100% done!",
    "Play songs by Simon & Garfunkel.",
    "\xc3\x89t\xc3\xa9 \xc3\xa0 Montr\xc3\xa9" "al, M\xc3\xbcnchen, Espa\xc3\xb1" "a.",
};
static const float PARAMS[][3] = {   /* rate, pitch, volume */
    {1.0f, 0.5f, 0.8f}, {0.5f, 0.0f, 1.0f}, {1.6f, 0.85f, 0.8f}, {4.0f, 1.0f, 0.3f},
};

int main(int argc, char **argv)
{
    if (argc < 3) {
        printf("usage: %s <VoiceServices binary> <output folder> [language ...]\n", argv[0]);
        return 2;
    }
    if (!dlopen(argv[1], RTLD_NOW | RTLD_GLOBAL)) {
        printf("dlopen %s: %s\n", argv[1], dlerror());
        return 2;
    }
    char path[1024];
    snprintf(path, sizeof path, "%s/log.txt", argv[2]);
    g_log = fopen(path, "w");
    if (!g_log) {
        printf("cannot write %s\n", path);
        return 2;
    }
    Class synthClass = objc_getClass("VSSpeechSynthesizer");
    Class nsobject = objc_getClass("NSObject");
    Class poolClass = objc_getClass("NSAutoreleasePool");
    if (!synthClass || !nsobject || !poolClass) {
        printf("VSSpeechSynthesizer, NSObject or NSAutoreleasePool not found\n");
        return 2;
    }
    Class dc = objc_allocateClassPair(nsobject, "VOT2GSpeechCmpDelegate", 0);
    class_addMethod(dc, sel_registerName("speechSynthesizerDidStartSpeaking:"), (IMP)d_start, "v12@0:4@8");
    class_addMethod(dc, sel_registerName("speechSynthesizerDidPauseSpeaking:"), (IMP)d_pause, "v12@0:4@8");
    class_addMethod(dc, sel_registerName("speechSynthesizerDidContinueSpeaking:"), (IMP)d_cont, "v12@0:4@8");
    class_addMethod(dc, sel_registerName("speechSynthesizer:willSpeakRangeOfSpeechString:"), (IMP)d_range,
                    "v20@0:4@8{_NSRange=II}12");
    class_addMethod(dc, sel_registerName("speechSynthesizer:didFinishSpeaking:withError:"), (IMP)d_finish,
                    "v20@0:4@8c12@16");
    objc_registerClassPair(dc);
    id delegate = objc_msgSend(objc_msgSend((id)dc, sel_registerName("alloc")), sel_registerName("init"));

    int nlang = argc > 3 ? argc - 3 : 1;
    int failures = 0, n = 0;
    say("vot2g-speechcmp %s", argv[1]);
    for (int l = 0; l < nlang; l++) {
        const char *lang = argc > 3 ? argv[3 + l] : "en-US";
        for (unsigned p = 0; p < sizeof PHRASES / sizeof *PHRASES; p++) {
            for (unsigned q = 0; q < sizeof PARAMS / sizeof *PARAMS; q++, n++) {
                id pool = objc_msgSend(objc_msgSend((id)poolClass, sel_registerName("alloc")), sel_registerName("init"));
                id synth = objc_msgSend(objc_msgSend((id)synthClass, sel_registerName("alloc")), sel_registerName("init"));
                objc_msgSend(synth, sel_registerName("setDelegate:"), delegate);
                ((id (*)(id, SEL, float))objc_msgSend)(synth, sel_registerName("setRate:"), PARAMS[q][0]);
                ((id (*)(id, SEL, float))objc_msgSend)(synth, sel_registerName("setPitch:"), PARAMS[q][1]);
                ((id (*)(id, SEL, float))objc_msgSend)(synth, sel_registerName("setVolume:"), PARAMS[q][2]);
                snprintf(path, sizeof path, "%s/%s-%03u-%u.aiff", argv[2], lang, p, q);
                CFStringRef text = CFStringCreateWithCString(NULL, PHRASES[p], kCFStringEncodingUTF8);
                CFStringRef lc = CFStringCreateWithCString(NULL, lang, kCFStringEncodingUTF8);
                CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)path, strlen(path), 0);
                say("case %s-%03u-%u rate %.2f pitch %.2f volume %.2f", lang, p, q, PARAMS[q][0], PARAMS[q][1], PARAMS[q][2]);
                g_done = g_ok = 0;
                id err = objc_msgSend(synth, sel_registerName("startSpeakingString:toURL:withLanguageCode:"), text, url, lc);
                if (err) {
                    say("  refused, error %ld", (long)objc_msgSend(err, sel_registerName("code")));
                    failures++;
                } else {
                    for (int t = 0; t < 600 && !g_done; t++)      /* at most 150 s */
                        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.25, 1);
                    if (!g_done)
                        say("  timeout");
                    failures += !g_ok;
                }
                CFRelease(url);
                CFRelease(lc);
                CFRelease(text);
                objc_msgSend(synth, sel_registerName("setDelegate:"), (id)0);
                objc_msgSend(synth, sel_registerName("release"));
                objc_msgSend(pool, sel_registerName("release"));
            }
        }
    }
    say("done %d cases, %d failed", n, failures);
    fclose(g_log);
    return failures ? 1 : 0;
}
