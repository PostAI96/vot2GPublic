/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G first-boot job: applies the build-time choices "--triple-click yes" (Triple-click Home set to
 * toggle VoiceOver) and "--voiceover-on yes" (VoiceOver running at first boot) once, after a restore or
 * an install on top, on iPhone OS 3.1.3 and iOS 4.2.1. It is also the tool to apply them by hand.
 *
 *   /System/Library/VOT2G/vot2g-firstboot [--now] [--force] [--triple-click] [--voiceover-on] [--language-rotor]
 *
 * At boot (no --now): launchd runs it as root (System/Library/LaunchDaemons/com.vot2g.firstboot.plist,
 * RunAtLoad, no KeepAlive; the plist's arguments are the choices). When its done marker
 * /var/mobile/Library/Preferences/com.vot2g.firstboot.done exists, it does only the language-rotor
 * check (below), at every boot, and nothing else; without --language-rotor it exits at once.
 * By hand, as root over SSH: "--now" ignores the done marker and prints what it did (it still writes the
 * marker, so the boot job does not do it again); "--force" also sets keys that are already set.
 * Either way it then:
 *   1. waits (up to 30 s) until /private/var is mounted, so nothing lands under the mount point;
 *   2. with --voiceover-on, makes sure launchd has VoiceOver's job (com.apple.VoiceOverTouch, KeepAlive
 *      PathState on the trigger file): launchctl loads every /System/Library/LaunchDaemons plist at boot,
 *      so it waits up to 10 s for that, then runs "/bin/launchctl load" on the plist itself (stock 3.1.3
 *      and 4.2.1 both have /bin/launchctl, and nothing else in /bin), as Stephen's working 4.2.1 test did;
 *   3. a child becomes mobile (uid and gid 501, HOME /var/mobile) before touching CoreFoundation, as
 *      src/tests/votctl.c does when it is run as root: libAccessibility's setters write the current
 *      user's preferences (VOT2G's 3.1.3 libAccessibility has no root handling; Apple's 4.2.1 one copies
 *      only its boolean setters to mobile when run as root, not TripleClickChoice or the trigger file).
 *      It reads which keys of mobile's com.apple.Accessibility domain are already set, then sets only the
 *      missing ones in the order of the sequence Stephen ran on the iPhone 3G on 4.2.1 ("votctl axenabled
 *      on; votctl on; votctl confirm", VoiceOver on and working):
 *        AccessibilityEnabled = true        (votctl "axenabled on": CFPreferences, then its notification;
 *                                            UIKit loads AccessibilitySettingsLoader, which handles the
 *                                            triple-click, only when it is true at app launch)
 *        ApplicationAccessibilityEnabled     (_AXSApplicationAccessibilitySetEnabled(1), then
 *        VoiceOverTouchEnabled                _AXSVoiceOverTouchSetEnabled(1): votctl "on", which also
 *                                            creates launchd's trigger file com.apple.voiceover.enabled.launchd
 *                                            (mobile, 0600), so launchd starts vot, and posts the notifications)
 *        VoiceOverTouchUsageConfirmed = true (_AXSVoiceOverTouchSetUsageConfirmed(1), votctl "confirm";
 *                                            without it vot turns VoiceOver off again after 30 s)
 *        TripleClickChoice = 1               (_AXSSetTripleClickOption(1), votctl "tripleclick voiceover";
 *                                            1 is VoiceOver in 3.1.3 and 4.2.1 alike)
 *        VoiceOverTouchLanguageRotor          (--language-rotor, iOS 4.2.1 only; see below)
 *      --triple-click asks for the first and last, --voiceover-on for the first four. Without --force an
 *      existing value, whatever it is, is never changed, and VoiceOver is one decision: when
 *      VoiceOverTouchEnabled is already set (on or off), the next three are left alone too, so a phone
 *      whose owner switched VoiceOver off never gets application accessibility (an AX server in every
 *      app) or a confirmation behind their back. When the job does switch VoiceOver on,
 *      libAccessibility's boolean setters recompute AccessibilityEnabled to true, as they do for
 *      Settings; vot does not start without it.
 *   4. if anything was set and SpringBoard is already running (launchd's GetJob), sends it SIGTERM, as
 *      "killall SpringBoard" does; launchd starts it again and it reads the new preferences (vot, if
 *      it started meanwhile, retries its SpringBoard connection on its own);
 *   5. writes the done marker, a short plain-text record of what it did. A failure before this exits 1
 *      without the marker, so the next boot tries again (every step is safe to repeat).
 * The language rotor (--language-rotor; the 4.2.1 payloads always pass it): on iOS 4.2.1 VoiceOver's
 * Language Rotor list (Settings > General > Accessibility > VoiceOver > Language Rotor, and vot's rotor)
 * is mobile's com.apple.Accessibility VoiceOverTouchLanguageRotor, an array of {RotorItem = <language
 * code>, Enabled = <bool>}. libAccessibility's _AXSVoiceOverTouchCopyLanguageRotorItems fills it from
 * lockdownd's AccessibilityLanguages (domain com.apple.mobile.iTunes) plus zh-HK, zh-CN and zh-TW, each
 * added as Enabled = false. On the iPhone 3G and the iPod touch 2G, Apple's 4.2.1 lockdownd removes
 * SupportsAccessibility and AccessibilityLanguages for these models, so the list stays empty and the
 * rotor has no languages. When the list is missing or empty, the job builds it exactly as that function
 * would: the AccessibilityLanguages array of /System/Library/Lockdown/Checkpoint.xml (the file lockdownd
 * reads it from; 38 codes on both devices' 4.2.1), or a built-in copy of those 38 codes when the file
 * cannot be read or parsed, then zh-HK, zh-CN, zh-TW, every one {RotorItem, Enabled = false}, and sets
 * it with libAccessibility's own _AXSVoiceOverTouchSetLanguageRotorItems, which posts the change
 * notification vot listens for. A list that has any item is never changed, not even with --force. The
 * setter is looked up at run time: iPhone OS 3.1.3's libAccessibility (VOT2G's, like Apple's 3.1.3 one)
 * has no language rotor, so there the step says so and does nothing. It needs no SpringBoard restart.
 * Built with VOT2G_FIRSTBOOT_TEST for a host test (scripts/vot2g/test_firstboot.sh): paths come from
 * the environment, the four setters are stand-ins that record their call and write the preference
 * as libAccessibility does, and the mount wait, the user change, the signal and the notification are
 * recorded instead of done. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef int pid_t;
typedef uint32_t uid_t;
typedef uint32_t gid_t;
typedef uint16_t mode_t;
typedef long ssize_t;
extern int open(const char *path, int flags, ...);
extern ssize_t write(int fd, const void *buf, size_t n);
extern int close(int fd);
extern int rename(const char *from, const char *to);
extern int unlink(const char *path);
extern int stat(const char *path, void *buf);
extern int mkdir(const char *path, mode_t mode);
extern int chown(const char *path, uid_t uid, gid_t gid);
extern pid_t fork(void);
extern pid_t waitpid(pid_t pid, int *status, int options);
extern void _exit(int status) __attribute__((noreturn));
extern int kill(pid_t pid, int sig);
extern uid_t geteuid(void);
extern int setuid(uid_t uid);
extern int setgid(gid_t gid);
extern int setenv(const char *name, const char *value, int overwrite);
extern unsigned int sleep(unsigned int seconds);
extern int strcmp(const char *a, const char *b);
extern size_t strlen(const char *s);
extern int notify_post(const char *name);
extern int execv(const char *path, char *const argv[]);
extern ssize_t read(int fd, void *buf, size_t n);
extern void *dlsym(void *handle, const char *symbol);
#define RTLD_DEFAULT ((void *)-2)
#define O_RDONLY 0x0000
#define O_WRONLY 0x0001
#define O_APPEND 0x0008
#define O_CREAT 0x0200
#define O_TRUNC 0x0400
#define SIGTERM 15

typedef struct _launch_data *launch_data_t;
#define LAUNCH_DATA_DICTIONARY 1
#define LAUNCH_DATA_INTEGER 4
extern launch_data_t launch_data_alloc(int type);
extern launch_data_t launch_data_new_string(const char *val);
extern bool launch_data_dict_insert(launch_data_t dict, launch_data_t val, const char *key);
extern launch_data_t launch_data_dict_lookup(launch_data_t dict, const char *key);
extern launch_data_t launch_msg(launch_data_t msg);
extern int launch_data_get_type(launch_data_t data);
extern long long launch_data_get_integer(launch_data_t data);
extern void launch_data_free(launch_data_t data);

typedef const void *CFTypeRef;
typedef CFTypeRef CFPropertyListRef;
typedef const struct __CFString *CFStringRef;
typedef const struct __CFBoolean *CFBooleanRef;
typedef const struct __CFAllocator *CFAllocatorRef;
typedef const struct __CFArray *CFArrayRef;
typedef struct __CFArray *CFMutableArrayRef;
typedef const struct __CFDictionary *CFDictionaryRef;
typedef const struct __CFData *CFDataRef;
typedef unsigned char Boolean;
typedef long CFIndex;
typedef unsigned long CFTypeID;
typedef unsigned long CFOptionFlags;
typedef struct { CFIndex version; const void *retain, *release, *copyDescription, *equal; } CFArrayCallBacks;
typedef struct { CFIndex version; const void *retain, *release, *copyDescription, *equal, *hash; } CFDictionaryKeyCallBacks;
typedef struct { CFIndex version; const void *retain, *release, *copyDescription, *equal; } CFDictionaryValueCallBacks;
#define CFSTR(s) ((CFStringRef)__builtin___CFStringMakeConstantString("" s ""))
extern const CFBooleanRef kCFBooleanTrue;
extern const CFBooleanRef kCFBooleanFalse;
extern const CFArrayCallBacks kCFTypeArrayCallBacks;
extern const CFDictionaryKeyCallBacks kCFTypeDictionaryKeyCallBacks;
extern const CFDictionaryValueCallBacks kCFTypeDictionaryValueCallBacks;
extern CFTypeID CFGetTypeID(CFTypeRef cf);
extern CFTypeID CFArrayGetTypeID(void);
extern CFTypeID CFDictionaryGetTypeID(void);
extern CFTypeID CFStringGetTypeID(void);
extern CFIndex CFArrayGetCount(CFArrayRef a);
extern const void *CFArrayGetValueAtIndex(CFArrayRef a, CFIndex i);
extern CFMutableArrayRef CFArrayCreateMutable(CFAllocatorRef allocator, CFIndex capacity, const CFArrayCallBacks *cb);
extern void CFArrayAppendValue(CFMutableArrayRef a, const void *value);
extern CFDictionaryRef CFDictionaryCreate(CFAllocatorRef allocator, const void **keys, const void **values, CFIndex n,
                                          const CFDictionaryKeyCallBacks *kcb, const CFDictionaryValueCallBacks *vcb);
extern const void *CFDictionaryGetValue(CFDictionaryRef d, const void *key);
extern CFDataRef CFDataCreate(CFAllocatorRef allocator, const uint8_t *bytes, CFIndex length);
extern CFPropertyListRef CFPropertyListCreateFromXMLData(CFAllocatorRef allocator, CFDataRef xml, CFOptionFlags options,
                                                         CFStringRef *errorString);
extern CFStringRef CFStringCreateWithCString(CFAllocatorRef allocator, const char *s, uint32_t encoding);
extern CFPropertyListRef CFPreferencesCopyAppValue(CFStringRef key, CFStringRef applicationID);
extern void CFPreferencesSetAppValue(CFStringRef key, CFPropertyListRef value, CFStringRef applicationID);
extern Boolean CFPreferencesAppSynchronize(CFStringRef applicationID);
extern void CFRelease(CFTypeRef cf);

/* libAccessibility (/usr/lib/libAccessibility.dylib: VOT2G's own on 3.1.3, Apple's on 4.2.1). */
extern void _AXSSetTripleClickOption(int32_t option);
extern void _AXSVoiceOverTouchSetUsageConfirmed(Boolean confirmed);
extern void _AXSApplicationAccessibilitySetEnabled(Boolean enabled);
extern void _AXSVoiceOverTouchSetEnabled(Boolean enabled);

/* iOS 4.2.1 only (looked up at run time): sets VoiceOverTouchLanguageRotor and posts its notification. */
typedef void (*SetLanguageRotorItems)(CFArrayRef items);

#define kMobileID 501
#define kPrefsDir "/var/mobile/Library/Preferences"
#define kTripleClickVoiceOver 1 /* TripleHomeController: 0 off, 1 VoiceOver, 2 White on Black, 3 Ask */

/* The keys, in the order they are set; bit = the exit status bit the child reports it with. */
enum { kAX = 1, kAppAX = 2, kVoiceOver = 4, kConfirmed = 8, kTriple = 16, kRotor = 32, kFailed = 64,
       kRotorBuiltIn = 128 /* with kRotor: the built-in copy of the codes was used, not Checkpoint.xml */ };
static const struct {
    int bit;
    const char *name;
} kKeys[] = {
    { kAX, "AccessibilityEnabled" },
    { kAppAX, "ApplicationAccessibilityEnabled" },
    { kVoiceOver, "VoiceOverTouchEnabled" },
    { kConfirmed, "VoiceOverTouchUsageConfirmed" },
    { kTriple, "TripleClickChoice" },
    { kRotor, "VoiceOverTouchLanguageRotor" },
};
#define kKeyCount ((int)(sizeof(kKeys) / sizeof(kKeys[0])))

#ifdef VOT2G_FIRSTBOOT_TEST
extern char *getenv(const char *name);
extern CFTypeRef CFNumberCreate(CFAllocatorRef allocator, long type, const void *value);
static const char *env_or(const char *name, const char *fallback) {
    const char *v = getenv(name);
    return (v != NULL && v[0] != '\0') ? v : fallback;
}
static void test_record(const char *what, const char *detail) {
    int fd = open(env_or("VOT2G_FB_LOG", "/dev/null"), O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd >= 0) {
        write(fd, what, strlen(what));
        write(fd, " ", 1);
        write(fd, detail, strlen(detail));
        write(fd, "\n", 1);
        close(fd);
    }
}
#define MARKER env_or("VOT2G_FB_MARKER", "")
#define DOMAIN CFStringCreateWithCString(NULL, env_or("VOT2G_FB_DOMAIN", ""), 0x08000100)
/* Stand-ins for libAccessibility: record the call, write the preference, and do what its own
 * side effects do (AccessibilityEnabled recomputed to true, the trigger file for VoiceOver). */
static void test_set(const char *setter, CFStringRef key, CFPropertyListRef value, bool recompute) {
    CFStringRef domain = DOMAIN;
    test_record("setter", setter);
    CFPreferencesSetAppValue(key, value, domain);
    if (recompute) {
        CFPreferencesSetAppValue(CFSTR("AccessibilityEnabled"), kCFBooleanTrue, domain);
    }
    CFPreferencesAppSynchronize(domain);
}
void _AXSSetTripleClickOption(int32_t option) {
    CFTypeRef n = CFNumberCreate(NULL, 3, &option);
    test_set(option == 1 ? "_AXSSetTripleClickOption 1" : "_AXSSetTripleClickOption other", CFSTR("TripleClickChoice"), n, false);
    CFRelease(n);
}
void _AXSVoiceOverTouchSetUsageConfirmed(Boolean on) {
    test_set(on ? "_AXSVoiceOverTouchSetUsageConfirmed 1" : "_AXSVoiceOverTouchSetUsageConfirmed 0",
             CFSTR("VoiceOverTouchUsageConfirmed"), kCFBooleanTrue, true);
}
void _AXSApplicationAccessibilitySetEnabled(Boolean on) {
    test_set(on ? "_AXSApplicationAccessibilitySetEnabled 1" : "_AXSApplicationAccessibilitySetEnabled 0",
             CFSTR("ApplicationAccessibilityEnabled"), kCFBooleanTrue, true);
}
void _AXSVoiceOverTouchSetEnabled(Boolean on) {
    test_set(on ? "_AXSVoiceOverTouchSetEnabled 1" : "_AXSVoiceOverTouchSetEnabled 0", CFSTR("VoiceOverTouchEnabled"),
             kCFBooleanTrue, true);
    int fd = open(env_or("VOT2G_FB_TRIGGER", "/dev/null"), O_WRONLY | O_CREAT, 0600);
    if (fd >= 0) {
        close(fd);
    }
}
static void test_set_language_rotor(CFArrayRef items) {
    test_set("_AXSVoiceOverTouchSetLanguageRotorItems", CFSTR("VoiceOverTouchLanguageRotor"), items, false);
    test_record("notify", "com.apple.voiceovertouch.langrotor (posted by the setter)");
}
/* VOT2G_FB_NO_ROTOR=1 stands for a libAccessibility without the setter (iPhone OS 3.1.3). */
static SetLanguageRotorItems language_rotor_setter(void) {
    return env_or("VOT2G_FB_NO_ROTOR", "")[0] == '1' ? NULL : test_set_language_rotor;
}
#define CHECKPOINT env_or("VOT2G_FB_CHECKPOINT", "/nonexistent")
#else
#define MARKER kPrefsDir "/com.vot2g.firstboot.done"
#define DOMAIN CFSTR("com.apple.Accessibility")
#define CHECKPOINT "/System/Library/Lockdown/Checkpoint.xml"
static SetLanguageRotorItems language_rotor_setter(void) {
    return (SetLanguageRotorItems)dlsym(RTLD_DEFAULT, "_AXSVoiceOverTouchSetLanguageRotorItems");
}
#endif

static bool exists(const char *path) {
    uint8_t buf[512]; /* larger than struct stat on every Darwin */
    return stat(path, buf) == 0;
}

static bool is_set(CFStringRef key, CFStringRef domain) {
    CFPropertyListRef old = CFPreferencesCopyAppValue(key, domain);
    if (old == NULL) {
        return false;
    }
    CFRelease(old);
    return true;
}

/* The AccessibilityLanguages array of iOS 4.2.1's /System/Library/Lockdown/Checkpoint.xml, the same on
 * the iPhone 3G and the iPod touch 2G: used when the file cannot be read or parsed. */
static const char *const kBuiltInLanguages[] = {
    "fr-CA", "nl-BE", "en-US", "en-GB", "en-UK", "en-AU", "pt-BR", "es-MX", "zh-Hans", "zh-Hant", "pt-PT", "nb", "ms",
    "zh", "cs", "da", "nl", "en", "fi", "fr", "de", "el", "hi", "hu", "id", "it", "ja", "ko", "no", "pl", "pt", "ro",
    "ru", "sk", "es", "sv", "th", "tr",
};
/* What _AXSVoiceOverTouchCopyLanguageRotorItems appends after lockdownd's list. */
static const char *const kAddedLanguages[] = { "zh-HK", "zh-CN", "zh-TW" };

static void append_item(CFMutableArrayRef items, CFStringRef code) {
    const void *keys[2] = { CFSTR("RotorItem"), CFSTR("Enabled") };
    const void *values[2] = { code, kCFBooleanFalse };
    CFDictionaryRef item = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);
    if (item != NULL) {
        CFArrayAppendValue(items, item);
        CFRelease(item);
    }
}
static void append_code(CFMutableArrayRef items, const char *code) {
    CFStringRef s = CFStringCreateWithCString(NULL, code, 0x08000100 /* UTF-8 */);
    if (s != NULL) {
        append_item(items, s);
        CFRelease(s);
    }
}

/* Appends one item per string of Checkpoint.xml's AccessibilityLanguages; false (nothing appended)
 * when the file cannot be read, is not a property list, or has no such array of strings. */
static uint8_t gCheckpoint[256 * 1024]; /* 38 KB on 4.2.1 */
static bool append_checkpoint_languages(CFMutableArrayRef items) {
    int fd = open(CHECKPOINT, O_RDONLY);
    if (fd < 0) {
        return false;
    }
    size_t n = 0;
    ssize_t r;
    while (n < sizeof(gCheckpoint) && (r = read(fd, gCheckpoint + n, sizeof(gCheckpoint) - n)) > 0) {
        n += (size_t)r;
    }
    close(fd);
    if (n == 0 || n == sizeof(gCheckpoint)) {
        return false; /* empty, or larger than any Checkpoint.xml */
    }
    CFDataRef data = CFDataCreate(NULL, gCheckpoint, (CFIndex)n);
    if (data == NULL) {
        return false;
    }
    CFPropertyListRef plist = CFPropertyListCreateFromXMLData(NULL, data, 0 /* immutable */, NULL);
    CFRelease(data);
    if (plist == NULL) {
        return false;
    }
    bool ok = false;
    if (CFGetTypeID(plist) == CFDictionaryGetTypeID()) {
        CFArrayRef langs = CFDictionaryGetValue((CFDictionaryRef)plist, CFSTR("AccessibilityLanguages"));
        if (langs != NULL && CFGetTypeID(langs) == CFArrayGetTypeID() && CFArrayGetCount(langs) > 0) {
            ok = true;
            for (CFIndex i = 0; i < CFArrayGetCount(langs); i++) {
                if (CFGetTypeID(CFArrayGetValueAtIndex(langs, i)) != CFStringGetTypeID()) {
                    ok = false;
                }
            }
            for (CFIndex i = 0; ok && i < CFArrayGetCount(langs); i++) {
                append_item(items, (CFStringRef)CFArrayGetValueAtIndex(langs, i));
            }
        }
    }
    CFRelease(plist);
    return ok;
}

/* As mobile: the language-rotor step. Returns 0 when the list already has items, kRotor when it was
 * set from Checkpoint.xml, kRotor | kRotorBuiltIn from the built-in codes, kFailed on an error. */
static int set_language_rotor(CFStringRef domain, SetLanguageRotorItems setter) {
    CFPropertyListRef old = CFPreferencesCopyAppValue(CFSTR("VoiceOverTouchLanguageRotor"), domain);
    if (old != NULL) {
        bool has_items = CFGetTypeID(old) != CFArrayGetTypeID() || CFArrayGetCount((CFArrayRef)old) > 0;
        CFRelease(old);
        if (has_items) {
            return 0; /* never changed once it has anything (an unexpected type is left alone too) */
        }
    }
    CFMutableArrayRef items = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    if (items == NULL) {
        return kFailed;
    }
    int result = kRotor;
    if (!append_checkpoint_languages(items)) {
        for (size_t i = 0; i < sizeof(kBuiltInLanguages) / sizeof(kBuiltInLanguages[0]); i++) {
            append_code(items, kBuiltInLanguages[i]);
        }
        result |= kRotorBuiltIn;
    }
    for (size_t i = 0; i < sizeof(kAddedLanguages) / sizeof(kAddedLanguages[0]); i++) {
        append_code(items, kAddedLanguages[i]);
    }
    setter(items); /* CFPreferences, synchronize, then the Darwin notification vot listens for */
    CFRelease(items);
    return result;
}

/* Child, as mobile: set the missing keys (every wanted key with force; the language rotor only when
 * missing or empty, force or not). Exit status: the bits of the keys it set, or kFailed. */
static int set_missing_keys(int wanted, bool force, SetLanguageRotorItems rotor_setter) {
    CFStringRef domain = DOMAIN;
    if (domain == NULL) {
        return kFailed;
    }
    int missing = wanted;
    if (!force) {
        /* Which keys are set is read first: the setters below change AccessibilityEnabled themselves. */
        if ((wanted & kVoiceOver) && is_set(CFSTR("VoiceOverTouchEnabled"), domain)) {
            missing &= ~(kAppAX | kVoiceOver | kConfirmed); /* VoiceOver was already decided on this phone */
        }
        if ((missing & kAX) && is_set(CFSTR("AccessibilityEnabled"), domain)) missing &= ~kAX;
        if ((missing & kAppAX) && is_set(CFSTR("ApplicationAccessibilityEnabled"), domain)) missing &= ~kAppAX;
        if ((missing & kConfirmed) && is_set(CFSTR("VoiceOverTouchUsageConfirmed"), domain)) missing &= ~kConfirmed;
        if ((missing & kTriple) && is_set(CFSTR("TripleClickChoice"), domain)) missing &= ~kTriple;
    }
    if (missing & kAX) { /* votctl "axenabled on" */
        CFPreferencesSetAppValue(CFSTR("AccessibilityEnabled"), kCFBooleanTrue, domain);
        if (!CFPreferencesAppSynchronize(domain)) {
            return kFailed;
        }
#ifdef VOT2G_FIRSTBOOT_TEST
        test_record("notify", "com.apple.accessibility.status");
#else
        notify_post("com.apple.accessibility.status");
#endif
    }
    if (missing & kAppAX) { /* votctl "on" */
        _AXSApplicationAccessibilitySetEnabled(1);
    }
    if (missing & kVoiceOver) {
        _AXSVoiceOverTouchSetEnabled(1);
    }
    if (missing & kConfirmed) { /* votctl "confirm" */
        _AXSVoiceOverTouchSetUsageConfirmed(1);
    }
    if (missing & kTriple) { /* votctl "tripleclick voiceover" */
        _AXSSetTripleClickOption(kTripleClickVoiceOver);
    }
    missing &= ~kRotor;
    if ((wanted & kRotor) && rotor_setter != NULL) {
        int r = set_language_rotor(domain, rotor_setter);
        if (r & kFailed) {
            return kFailed;
        }
        missing |= r;
    }
    return missing;
}

static int run_as_mobile(int wanted, bool force, SetLanguageRotorItems rotor_setter) {
    pid_t pid = fork();
    if (pid < 0) {
        return kFailed;
    }
    if (pid == 0) {
#ifdef VOT2G_FIRSTBOOT_TEST
        test_record("become-mobile", "skipped in the host test");
#else
        if (geteuid() == 0 && (setgid(kMobileID) != 0 || setuid(kMobileID) != 0)) {
            _exit(kFailed);
        }
        setenv("HOME", "/var/mobile", 1);
        setenv("USER", "mobile", 1);
        mkdir("/var/mobile/Library", 0755);
        mkdir(kPrefsDir, 0755);
#endif
        _exit(set_missing_keys(wanted, force, rotor_setter));
    }
    int status = 0;
    if (waitpid(pid, &status, 0) != pid || (status & 0x7f) != 0) {
        return kFailed; /* the child did not exit normally */
    }
    return (status >> 8) & 0xff;
}

/* launchd's job <label>: false when it is not loaded; *pid its process ID, 0 when not running. */
static bool launchd_job(const char *label, long *pid) {
    *pid = 0;
#ifdef VOT2G_FIRSTBOOT_TEST
    const char *v = strcmp(label, "com.apple.SpringBoard") == 0 ? env_or("VOT2G_FB_SPRINGBOARD_PID", "0")
                                                                : env_or("VOT2G_FB_VOT_JOB", "loaded");
    while (*v >= '0' && *v <= '9') {
        *pid = *pid * 10 + (*v++ - '0');
    }
    return strcmp(v, "missing") != 0;
#else
    bool loaded = false;
    launch_data_t req = launch_data_alloc(LAUNCH_DATA_DICTIONARY);
    if (req == NULL) {
        return false;
    }
    launch_data_dict_insert(req, launch_data_new_string(label), "GetJob");
    launch_data_t resp = launch_msg(req);
    launch_data_free(req);
    if (resp != NULL) {
        if (launch_data_get_type(resp) == LAUNCH_DATA_DICTIONARY) {
            loaded = true;
            launch_data_t p = launch_data_dict_lookup(resp, "PID");
            if (p != NULL && launch_data_get_type(p) == LAUNCH_DATA_INTEGER) {
                *pid = (long)launch_data_get_integer(p);
            }
        }
        launch_data_free(resp);
    }
    return loaded;
#endif
}

/* VoiceOver's launchd job must be loaded for the trigger file to start vot. */
#define kVOTJob "com.apple.VoiceOverTouch"
#define kVOTPlist "/System/Library/LaunchDaemons/com.apple.VoiceOverTouch.plist"
static const char *ensure_vot_job(void) {
    long pid;
    for (int i = 0; i < 10; i++) {
        if (launchd_job(kVOTJob, &pid)) {
            return "VoiceOver's launchd job was loaded";
        }
#ifndef VOT2G_FIRSTBOOT_TEST
        sleep(1); /* launchctl may still be loading the boot daemons */
#endif
    }
#ifdef VOT2G_FIRSTBOOT_TEST
    test_record("launchctl", "load " kVOTPlist);
    return "VoiceOver's launchd job was not loaded; loaded it with launchctl";
#else
    pid_t child = fork();
    if (child == 0) {
        char *const args[] = { "launchctl", "load", kVOTPlist, NULL };
        execv("/bin/launchctl", args);
        _exit(127);
    }
    int status = 0;
    if (child > 0 && waitpid(child, &status, 0) == child && status == 0 && launchd_job(kVOTJob, &pid)) {
        return "VoiceOver's launchd job was not loaded; loaded it with launchctl";
    }
    return "VoiceOver's launchd job was not loaded, and launchctl could not load it";
#endif
}

static bool var_mounted(void) {
#ifdef VOT2G_FIRSTBOOT_TEST
    return true;
#else
    uint8_t root[512], var[512]; /* st_dev is the first field of struct stat on Darwin */
    for (int i = 0; i < 30; i++) {
        if (stat("/", root) == 0 && stat("/private/var", var) == 0 && *(int32_t *)root != *(int32_t *)var) {
            return true;
        }
        sleep(1);
    }
    return false;
#endif
}

/* The record, built in a fixed buffer (no stdio). */
static char gRecord[1024];
static size_t gLen;
static void add(const char *s) {
    while (*s != '\0' && gLen < sizeof(gRecord) - 1) {
        gRecord[gLen++] = *s++;
    }
    gRecord[gLen] = '\0';
}
static void add_number(long n) {
    char digits[24];
    int i = 0;
    if (n < 0) {
        add("-");
        n = -n;
    }
    do {
        digits[i++] = (char)('0' + n % 10);
        n /= 10;
    } while (n > 0 && i < (int)sizeof(digits));
    while (i > 0) {
        char c[2] = { digits[--i], '\0' };
        add(c);
    }
}
static void add_keys(const char *title, int bits) {
    add(title);
    if ((bits & ~kRotorBuiltIn) == 0) {
        add(" none");
    }
    for (int i = 0; i < kKeyCount; i++) {
        if (bits & kKeys[i].bit) {
            add(" ");
            add(kKeys[i].name);
        }
    }
    add("\n");
}

/* Written to <marker>.tmp, then renamed, so a marker is never half-written. Owned by mobile. */
static bool write_marker(const char *marker) {
    char tmp[256];
    size_t n = strlen(marker);
    if (n == 0 || n + 5 > sizeof(tmp)) {
        return false;
    }
    for (size_t i = 0; i < n; i++) {
        tmp[i] = marker[i];
    }
    tmp[n] = '.'; tmp[n + 1] = 't'; tmp[n + 2] = 'm'; tmp[n + 3] = 'p'; tmp[n + 4] = '\0';
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        return false;
    }
    bool ok = write(fd, gRecord, gLen) == (ssize_t)gLen;
    ok = close(fd) == 0 && ok;
#ifndef VOT2G_FIRSTBOOT_TEST
    chown(tmp, kMobileID, kMobileID);
#endif
    if (!ok || rename(tmp, marker) != 0) {
        unlink(tmp);
        return false;
    }
    return true;
}

int main(int argc, const char **argv) {
    int wanted = 0;
    bool now = false, force = false;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--triple-click") == 0) {
            wanted |= kAX | kTriple;
        } else if (strcmp(argv[i], "--voiceover-on") == 0) {
            wanted |= kAX | kAppAX | kVoiceOver | kConfirmed;
        } else if (strcmp(argv[i], "--language-rotor") == 0) {
            wanted |= kRotor;
        } else if (strcmp(argv[i], "--now") == 0) {
            now = true;
        } else if (strcmp(argv[i], "--force") == 0) {
            force = true;
        } else {
            static const char usage[] =
                "usage: vot2g-firstboot [--now] [--force] [--triple-click] [--voiceover-on] [--language-rotor]\n";
            write(2, usage, sizeof(usage) - 1);
            return 2;
        }
    }
    if (wanted == 0) {
        return 0;
    }
    if (!var_mounted()) {
        return 1; /* no marker: the next boot tries again */
    }
    const char *marker = MARKER;
    SetLanguageRotorItems rotor_setter = (wanted & kRotor) ? language_rotor_setter() : NULL;
    if (!now && exists(marker)) {
        /* Done before: only the language-rotor check runs again, at every boot (a cheap read when the
         * list is there), so a phone restored or installed with an older job gets it too. The marker
         * gets a line when it sets the list. */
        if (!(wanted & kRotor) || rotor_setter == NULL) {
            return 0;
        }
        int set = run_as_mobile(kRotor, false, rotor_setter);
        if (set & kFailed) {
            return 1;
        }
        if (set & kRotor) {
            add(set & kRotorBuiltIn ? "Language rotor set at a later boot (built-in language list).\n"
                                    : "Language rotor set at a later boot (languages from Checkpoint.xml).\n");
            int fd = open(marker, O_WRONLY | O_APPEND);
            if (fd >= 0) {
                write(fd, gRecord, gLen);
                close(fd);
            }
        }
        return 0;
    }
    add(now ? "VOT2G first-boot job, run by hand: done.\n" : "VOT2G first-boot job: done.\n");
    if (wanted & kVoiceOver) {
        add(ensure_vot_job());
        add(".\n");
    }
    if ((wanted & kRotor) && rotor_setter == NULL) {
        add("This iOS has no VoiceOver language rotor (libAccessibility has no _AXSVoiceOverTouchSetLanguageRotorItems); "
            "nothing to do for it.\n");
        wanted &= ~kRotor;
    }
    int set = run_as_mobile(wanted, force, rotor_setter);
    if (set & kFailed) {
        return 1;
    }
    add_keys("Set:", set);
    add_keys("Left as they were:", wanted & ~set);
    if (set & kRotor) {
        add(set & kRotorBuiltIn ? "Language rotor: every language from the built-in list (Checkpoint.xml was not readable), "
                                  "plus zh-HK, zh-CN and zh-TW, all off; turn them on in Settings > General > "
                                  "Accessibility > VoiceOver > Language Rotor.\n"
                                : "Language rotor: every language from Checkpoint.xml, plus zh-HK, zh-CN and zh-TW, all off; "
                                  "turn them on in Settings > General > Accessibility > VoiceOver > Language Rotor.\n");
    }
    if (set & kVoiceOver) {
        add("VoiceOver switched on the way Settings does it; launchd starts vot from its trigger file.\n");
    }
    if ((set & ~(kRotor | kRotorBuiltIn)) != 0) { /* the language rotor needs no restart: vot is notified */
        long sb = 0;
        launchd_job("com.apple.SpringBoard", &sb);
        if (sb > 0) {
#ifdef VOT2G_FIRSTBOOT_TEST
            test_record("sigterm", "SpringBoard");
#else
            kill((pid_t)sb, SIGTERM);
#endif
            add("SpringBoard was running (pid ");
            add_number(sb);
            add("); restarted it so it reads the new preferences.\n");
        } else {
            add("SpringBoard was not running yet; it reads the new preferences when it starts.\n");
        }
    }
    if (now) {
        write(1, gRecord, gLen);
    }
    return write_marker(marker) ? 0 : 1;
}
