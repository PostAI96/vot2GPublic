#include "VSInternal.h"

#define VS_PREFS_DOMAIN CFSTR("com.apple.voiceservices")
#define VS_PREFS_LANG_KEY CFSTR("lang-id")

static pthread_mutex_t g_prefs_lock = PTHREAD_MUTEX_INITIALIZER;
static Boolean g_observing_changes = false;
static uint32_t g_spoken_lang_changed_count = 0;
static CFSetRef g_valid_spoken_lang_ids = NULL;
static CFStringRef g_default_spoken_lang = NULL;
static CFSetRef g_valid_output_lang_ids = NULL;
static CFStringRef g_default_output_lang = NULL;
static CFStringRef g_spoken_lang = NULL;

static pthread_mutex_t g_lang_lock = PTHREAD_MUTEX_INITIALIZER;
static CFStringRef g_sys_lang = NULL;
static CFStringRef g_sys_lang_code = NULL;
static pthread_once_t g_lang_reg_once = PTHREAD_ONCE_INIT;

static pthread_once_t g_bundle_once = PTHREAD_ONCE_INIT;
static CFBundleRef g_vs_bundle = NULL;

static void vs_set_framework_bundle(void) {
    CFURLRef url = CFURLCreateWithFileSystemPath(kCFAllocatorDefault, kVSFrameworkPath, kCFURLPOSIXPathStyle, true);
    if (url != NULL) {
        g_vs_bundle = CFBundleCreate(kCFAllocatorDefault, url);
        CFRelease(url);
    }
}

static void vs_device_lang_changed_handler(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center;
    (void)observer;
    (void)name;
    (void)object;
    (void)userInfo;
    pthread_mutex_lock(&g_lang_lock);
    if (g_sys_lang != NULL) {
        CFRelease(g_sys_lang);
        g_sys_lang = NULL;
    }
    if (g_sys_lang_code != NULL) {
        CFRelease(g_sys_lang_code);
        g_sys_lang_code = NULL;
    }
    pthread_mutex_unlock(&g_lang_lock);
    VSPreferencesHandleLanguageChange();
}

static void vs_register_lang_changes(void) {
    CFNotificationCenterAddObserver(
        CFNotificationCenterGetDarwinNotifyCenter(),
        NULL,
        vs_device_lang_changed_handler,
        CFSTR("com.apple.language.changed"),
        NULL,
        CFNotificationSuspensionBehaviorDrop);
}

static void vs_copy_language_codes(CFStringRef *outLanguage, CFStringRef *outLanguageCode) {
    pthread_mutex_lock(&g_lang_lock);
    if (g_sys_lang == NULL) {
        pthread_once(&g_lang_reg_once, vs_register_lang_changes);
        CFArrayRef langs = CFLocaleCopyPreferredLanguages();
        if (langs != NULL) {
            if (CFArrayGetCount(langs) > 0) {
                CFStringRef first = (CFStringRef)CFArrayGetValueAtIndex(langs, 0);
                if (first != NULL && CFGetTypeID(first) == CFStringGetTypeID()) {
                    CFIndex flen = CFStringGetLength(first);
                    CFRange hyphen = CFStringFind(first, CFSTR("-"), 0);
                    if (hyphen.location >= 0 && (hyphen.location + hyphen.length == flen - 2)) {
                        g_sys_lang_code = (CFStringRef)CFRetain(first);
                    } else {
                        CFRange zh = CFStringFind(first, CFSTR("zh-Hans"), kCFCompareAnchored);
                        if (zh.location >= 0) {
                            g_sys_lang_code = (CFStringRef)CFRetain(CFSTR("zh-CN"));
                        }
                    }
                    g_sys_lang = _VSCopyLanguageCodeFromLanguageIdentifier(first);
                }
            }
            CFRelease(langs);
        }
    }
    if (outLanguage != NULL) {
        *outLanguage = g_sys_lang != NULL ? (CFStringRef)CFRetain(g_sys_lang) : NULL;
    }
    if (outLanguageCode != NULL) {
        *outLanguageCode = g_sys_lang_code != NULL ? (CFStringRef)CFRetain(g_sys_lang_code) : NULL;
    }
    pthread_mutex_unlock(&g_lang_lock);
}

static CFSetRef vs_prefs_get_available_spoken_locked(void) {
    if (g_valid_spoken_lang_ids == NULL) {
        g_valid_spoken_lang_ids = _VSCopyAvailableLanguageIdentifiers();
    }
    return g_valid_spoken_lang_ids;
}

static CFSetRef vs_prefs_get_available_output_locked(void) {
    if (g_valid_output_lang_ids == NULL) {
        g_valid_output_lang_ids = _VSCopyAvailableOutputLanguageIdentifiers();
    }
    return g_valid_output_lang_ids;
}

static CFStringRef vs_prefs_copy_default_spoken_locked(void) {
    if (g_default_spoken_lang == NULL) {
        CFLocaleRef loc = CFLocaleCopyCurrent();
        if (loc != NULL) {
            CFStringRef cand = _VSCopyLanguageIdentifierForLocale(loc);
            CFSetRef avail = vs_prefs_get_available_spoken_locked();
            if (cand != NULL && avail != NULL && CFSetContainsValue(avail, cand)) {
                g_default_spoken_lang = cand;
            } else {
                if (cand != NULL) {
                    CFRelease(cand);
                }
                CFURLRef mapURL = _VSCopyDefaultLanguageIdentifierFallbackMapURL();
                if (mapURL != NULL) {
                    g_default_spoken_lang = _VSCopyFallbackLanguageIdentifierForLocale(loc, mapURL);
                    CFRelease(mapURL);
                }
            }
            CFRelease(loc);
        }
    }
    return g_default_spoken_lang != NULL ? (CFStringRef)CFRetain(g_default_spoken_lang) : NULL;
}

static CFStringRef vs_prefs_copy_default_output_locked(void) {
    if (g_default_output_lang == NULL) {
        CFLocaleRef loc = CFLocaleCopyCurrent();
        if (loc != NULL) {
            CFStringRef cand = _VSCopyLanguageIdentifierForLocale(loc);
            CFSetRef avail = vs_prefs_get_available_output_locked();
            if (cand != NULL && avail != NULL && CFSetContainsValue(avail, cand)) {
                g_default_output_lang = cand;
            } else {
                if (cand != NULL) {
                    CFRelease(cand);
                }
                CFURLRef mapURL = _VSCopyDefaultOutputLanguageIdentifierFallbackMapURL();
                if (mapURL != NULL) {
                    g_default_output_lang = _VSCopyFallbackLanguageIdentifierForLocale(loc, mapURL);
                    CFRelease(mapURL);
                }
            }
            CFRelease(loc);
        }
        if (g_default_output_lang == NULL) {
            g_default_output_lang = CFSTR("en-US");
        }
    }
    return (CFStringRef)CFRetain(g_default_output_lang);
}

static CFStringRef vs_prefs_get_spoken_locked(void) {
    if (g_spoken_lang == NULL) {
        CFPropertyListRef val = CFPreferencesCopyAppValue(VS_PREFS_LANG_KEY, VS_PREFS_DOMAIN);
        if (val != NULL && CFGetTypeID(val) == CFStringGetTypeID()) {
            g_spoken_lang = (CFStringRef)val;
        } else {
            if (val != NULL) {
                CFRelease(val);
            }
            g_spoken_lang = vs_prefs_copy_default_spoken_locked();
            if (g_spoken_lang == NULL) {
                g_spoken_lang = (CFStringRef)CFRetain(CFSTR("en-US"));
            }
        }
    }
    return g_spoken_lang;
}

static void vs_prefs_spoken_lang_changed_handler(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center;
    (void)observer;
    (void)name;
    (void)object;
    (void)userInfo;
    pthread_mutex_lock(&g_prefs_lock);
    if (g_spoken_lang_changed_count > 0) {
        g_spoken_lang_changed_count--;
        pthread_mutex_unlock(&g_prefs_lock);
        return;
    }
    CFPreferencesAppSynchronize(VS_PREFS_DOMAIN);
    if (g_default_spoken_lang != NULL) {
        CFRelease(g_default_spoken_lang);
        g_default_spoken_lang = NULL;
    }
    if (g_default_output_lang != NULL) {
        CFRelease(g_default_output_lang);
        g_default_output_lang = NULL;
    }
    CFStringRef oldLang = g_spoken_lang;
    g_spoken_lang = NULL;
    if (oldLang != NULL) {
        CFStringRef newLang = vs_prefs_get_spoken_locked();
        Boolean same = (newLang != NULL && CFStringCompare(oldLang, newLang, 0) == kCFCompareEqualTo);
        CFRelease(oldLang);
        if (same) {
            pthread_mutex_unlock(&g_prefs_lock);
            return;
        }
    }
    pthread_mutex_unlock(&g_prefs_lock);
    CFNotificationCenterPostNotification(
        CFNotificationCenterGetLocalCenter(),
        kVSPreferencesSpokenLanguageChangedNotification,
        NULL,
        NULL,
        true);
}

void VSPreferencesInitialize(void) {
    pthread_mutex_lock(&g_prefs_lock);
    if (!g_observing_changes) {
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            vs_prefs_spoken_lang_changed_handler,
            kVSPreferencesSpokenLanguageChangedNotification,
            NULL,
            CFNotificationSuspensionBehaviorDrop);
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetLocalCenter(),
            NULL,
            vs_prefs_spoken_lang_changed_handler,
            kCFLocaleCurrentLocaleDidChangeNotification,
            NULL,
            CFNotificationSuspensionBehaviorDrop);
        g_observing_changes = true;
    }
    pthread_mutex_unlock(&g_prefs_lock);
}

void VSPreferencesHandleLanguageChange(void) {
    vs_prefs_spoken_lang_changed_handler(NULL, NULL, NULL, NULL, NULL);
}

CFSetRef VSPreferencesCopyAvailableLanguageIdentifiers(void) {
    pthread_mutex_lock(&g_prefs_lock);
    CFSetRef s = vs_prefs_get_available_spoken_locked();
    CFSetRef ret = s != NULL ? (CFSetRef)CFRetain(s) : NULL;
    pthread_mutex_unlock(&g_prefs_lock);
    return ret;
}

CFSetRef VSPreferencesCopyAvailableOutputLanguageIdentifiers(void) {
    pthread_mutex_lock(&g_prefs_lock);
    CFSetRef s = vs_prefs_get_available_output_locked();
    CFSetRef ret = s != NULL ? (CFSetRef)CFRetain(s) : NULL;
    pthread_mutex_unlock(&g_prefs_lock);
    return ret;
}

CFStringRef VSPreferencesCopyDefaultSpokenLanguageIdentifierForUserPreferences(void) {
    pthread_mutex_lock(&g_prefs_lock);
    CFStringRef ret = vs_prefs_copy_default_spoken_locked();
    pthread_mutex_unlock(&g_prefs_lock);
    return ret;
}

CFStringRef VSPreferencesCopyDefaultOutputLanguageIdentifierForUserPreferences(void) {
    VSPreferencesInitialize();
    pthread_mutex_lock(&g_prefs_lock);
    CFStringRef ret = vs_prefs_copy_default_output_locked();
    pthread_mutex_unlock(&g_prefs_lock);
    return ret;
}

CFStringRef _VSPreferencesCopyDefaultOutputLanguageIdentifierForUserPreferences(void) {
    return VSPreferencesCopyDefaultOutputLanguageIdentifierForUserPreferences();
}

void VSPreferencesSetValueForKey(CFStringRef key, CFPropertyListRef value) {
    if (key == NULL) {
        return;
    }
    CFPreferencesSetAppValue(key, value, VS_PREFS_DOMAIN);
    CFPreferencesAppSynchronize(VS_PREFS_DOMAIN);
}

CFPropertyListRef VSPreferencesCopyValueForKey(CFStringRef key) {
    if (key == NULL) {
        return NULL;
    }
    return CFPreferencesCopyAppValue(key, VS_PREFS_DOMAIN);
}

CFStringRef VSPreferencesCopySpokenLanguageIdentifier(void) {
    VSPreferencesInitialize();
    pthread_mutex_lock(&g_prefs_lock);
    CFStringRef s = vs_prefs_get_spoken_locked();
    CFStringRef ret = s != NULL ? (CFStringRef)CFRetain(s) : NULL;
    pthread_mutex_unlock(&g_prefs_lock);
    return ret;
}

CFArrayRef VSPreferencesCopySpokenLanguageIdentifierArray(void) {
    CFStringRef langID = VSPreferencesCopySpokenLanguageIdentifier();
    if (langID == NULL) {
        return NULL;
    }
    CFArrayRef arr = _VSCopyLanguageArrayForLanguageIdentifier(langID);
    CFRelease(langID);
    return arr;
}

void VSPreferencesSetSpokenLanguageIdentifier(CFStringRef languageIdentifier) {
    CFStringRef cur = VSPreferencesCopySpokenLanguageIdentifier();
    Boolean changed = (cur != languageIdentifier) &&
        (cur == NULL || languageIdentifier == NULL || CFStringCompare(cur, languageIdentifier, 0) != kCFCompareEqualTo);
    if (changed) {
        VSPreferencesSetValueForKey(VS_PREFS_LANG_KEY, languageIdentifier);
        pthread_mutex_lock(&g_prefs_lock);
        if (g_spoken_lang != NULL) {
            CFRelease(g_spoken_lang);
        }
        g_spoken_lang = languageIdentifier != NULL ? (CFStringRef)CFRetain(languageIdentifier) : NULL;
        g_spoken_lang_changed_count++;
        pthread_mutex_unlock(&g_prefs_lock);
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            kVSPreferencesSpokenLanguageChangedNotification,
            NULL,
            NULL,
            true);
    }
    if (cur != NULL) {
        CFRelease(cur);
    }
}

CFURLRef _VSBundleCopyResourceURL(CFBundleRef bundle, CFStringRef localizationPref, CFStringRef resourceName, CFStringRef resourceType, CFStringRef subDirName) {
    if (bundle == NULL) {
        return NULL;
    }
    CFURLRef resURL = NULL;
    if (localizationPref != NULL) {
        CFArrayRef bundleLocs = CFBundleCopyBundleLocalizations(bundle);
        if (bundleLocs != NULL) {
            const void *prefVal = localizationPref;
            CFArrayRef prefArr = CFArrayCreate(kCFAllocatorDefault, &prefVal, 1, &kCFTypeArrayCallBacks);
            if (prefArr != NULL) {
                CFArrayRef matched = CFBundleCopyLocalizationsForPreferences(bundleLocs, prefArr);
                if (matched != NULL) {
                    if (CFArrayGetCount(matched) > 0) {
                        CFStringRef loc = (CFStringRef)CFArrayGetValueAtIndex(matched, 0);
                        resURL = CFBundleCopyResourceURLForLocalization(bundle, resourceName, resourceType, subDirName, loc);
                    }
                    CFRelease(matched);
                }
                CFRelease(prefArr);
            }
            CFRelease(bundleLocs);
        }
    }
    if (resURL == NULL) {
        resURL = CFBundleCopyResourceURL(bundle, resourceName, resourceType, subDirName);
    }
    return resURL;
}

CFMutableSetRef _VSCopyAvailableLanguageIdentifiers(void) {
    pthread_once(&g_bundle_once, vs_set_framework_bundle);
    if (g_vs_bundle == NULL) {
        return NULL;
    }
    CFArrayRef urls = CFBundleCopyResourceURLsOfType(g_vs_bundle, CFSTR("bin"), CFSTR("RecognitionResources/Express"));
    if (urls == NULL) {
        return NULL;
    }
    CFIndex count = CFArrayGetCount(urls);
    CFMutableSetRef result = count > 0 ? CFSetCreateMutable(kCFAllocatorDefault, count, &kCFTypeSetCallBacks) : NULL;
    for (CFIndex i = 0; i < count; i++) {
        CFURLRef u = (CFURLRef)CFArrayGetValueAtIndex(urls, i);
        CFStringRef last = CFURLCopyLastPathComponent(u);
        if (last != NULL) {
            CFRange r = CFStringFind(last, CFSTR(".bin"), kCFCompareBackwards | kCFCompareAnchored);
            if (r.location > 0) {
                CFStringRef trimmed = CFStringCreateWithSubstring(kCFAllocatorDefault, last, CFRangeMake(0, r.location));
                if (trimmed != NULL) {
                    CFSetAddValue(result, trimmed);
                    CFRelease(trimmed);
                }
            }
            CFRelease(last);
        }
    }
    CFRelease(urls);
    if (result != NULL && CFSetGetCount(result) == 0) {
        CFRelease(result);
        result = NULL;
    }
    return result;
}

CFMutableSetRef _VSCopyAvailableOutputLanguageIdentifiers(void) {
    pthread_once(&g_bundle_once, vs_set_framework_bundle);
    if (g_vs_bundle == NULL) {
        return NULL;
    }
    CFArrayRef urls = CFBundleCopyResourceURLsOfType(g_vs_bundle, NULL, CFSTR("TTSResources"));
    if (urls == NULL) {
        return NULL;
    }
    CFIndex count = CFArrayGetCount(urls);
    CFMutableSetRef result = CFSetCreateMutable(kCFAllocatorDefault, 0, &kCFTypeSetCallBacks);
    for (CFIndex i = 0; i < count; i++) {
        CFURLRef u = (CFURLRef)CFArrayGetValueAtIndex(urls, i);
        CFStringRef name = CFURLCopyLastPathComponent(u);
        if (name != NULL) {
            CFRange dash = CFStringFind(name, CFSTR("-"), 0);
            if (dash.location >= 0) {
                CFSetAddValue(result, name);
            }
            CFRelease(name);
        }
    }
    CFRelease(urls);
    if (result != NULL && CFSetGetCount(result) == 0) {
        CFRelease(result);
        result = NULL;
    }
    return result;
}

CFStringRef _VSCopyLanguageCodeFromLanguageIdentifier(CFStringRef languageIdentifier) {
    if (languageIdentifier == NULL) {
        return NULL;
    }
    CFRange r = CFStringFind(languageIdentifier, CFSTR("-"), 0);
    if (r.location < 0) {
        return (CFStringRef)CFRetain(languageIdentifier);
    }
    return CFStringCreateWithSubstring(kCFAllocatorDefault, languageIdentifier, CFRangeMake(0, r.location));
}

CFArrayRef _VSCopyLanguageArrayForLanguageIdentifier(CFStringRef languageIdentifier) {
    if (languageIdentifier == NULL) {
        return NULL;
    }
    const void *items[3];
    CFIndex n = 0;
    items[n++] = languageIdentifier;
    if (CFStringCompare(languageIdentifier, CFSTR("zh-HK"), 0) == kCFCompareEqualTo) {
        items[n++] = CFSTR("zh-TW");
    }
    CFStringRef base = _VSCopyLanguageCodeFromLanguageIdentifier(languageIdentifier);
    if (base != NULL) {
        items[n++] = base;
    }
    CFArrayRef arr = CFArrayCreate(kCFAllocatorDefault, items, n, &kCFTypeArrayCallBacks);
    if (base != NULL) {
        CFRelease(base);
    }
    return arr;
}

CFStringRef _VSCopyLanguageIdentifierForLocale(CFLocaleRef locale) {
    CFStringRef lang = NULL;
    CFStringRef langCode = NULL;
    vs_copy_language_codes(&lang, &langCode);
    if (langCode == NULL && locale != NULL && lang != NULL) {
        CFTypeRef country = CFLocaleGetValue(locale, kCFLocaleCountryCode);
        if (country != NULL) {
            langCode = CFStringCreateWithFormat(kCFAllocatorDefault, NULL, CFSTR("%@-%@"), lang, country);
        }
    }
    if (lang != NULL) {
        CFRelease(lang);
    }
    return langCode;
}

static CFDictionaryRef vs_copy_fallback_dict(CFURLRef fallbackMapURL) {
    if (fallbackMapURL == NULL) {
        return NULL;
    }
    CFReadStreamRef stream = CFReadStreamCreateWithFile(kCFAllocatorDefault, fallbackMapURL);
    if (stream == NULL) {
        return NULL;
    }
    CFDictionaryRef dict = NULL;
    if (CFReadStreamOpen(stream)) {
        CFPropertyListRef plist = CFPropertyListCreateFromStream(kCFAllocatorDefault, stream, 0, kCFPropertyListImmutable, NULL, NULL);
        if (plist != NULL) {
            if (CFGetTypeID(plist) == CFDictionaryGetTypeID()) {
                dict = (CFDictionaryRef)plist;
            } else {
                CFRelease(plist);
            }
        }
        CFReadStreamClose(stream);
    }
    CFRelease(stream);
    return dict;
}

CFStringRef _VSCopyFallbackLanguageIdentifierForLanguageIdentifier(CFStringRef languageIdentifier, CFURLRef fallbackMapURL) {
    if (languageIdentifier == NULL || fallbackMapURL == NULL) {
        return NULL;
    }
    CFDictionaryRef dict = vs_copy_fallback_dict(fallbackMapURL);
    if (dict == NULL) {
        return NULL;
    }
    const void *val = CFDictionaryGetValue(dict, languageIdentifier);
    if (val == NULL) {
        CFStringRef base = _VSCopyLanguageCodeFromLanguageIdentifier(languageIdentifier);
        if (base != NULL) {
            val = CFDictionaryGetValue(dict, base);
            CFRelease(base);
        }
    }
    CFStringRef ret = NULL;
    if (val != NULL && CFGetTypeID(val) == CFStringGetTypeID()) {
        ret = (CFStringRef)CFRetain(val);
    }
    CFRelease(dict);
    return ret;
}

CFStringRef _VSCopyFallbackLanguageIdentifierForLocale(CFLocaleRef locale, CFURLRef fallbackMapURL) {
    if (locale == NULL || fallbackMapURL == NULL) {
        return NULL;
    }
    CFDictionaryRef dict = vs_copy_fallback_dict(fallbackMapURL);
    if (dict == NULL) {
        return NULL;
    }
    const void *val = NULL;
    CFStringRef locID = _VSCopyLanguageIdentifierForLocale(locale);
    if (locID != NULL) {
        val = CFDictionaryGetValue(dict, locID);
        CFRelease(locID);
    }
    if (val == NULL) {
        CFStringRef lang = NULL;
        vs_copy_language_codes(&lang, NULL);
        if (lang != NULL) {
            val = CFDictionaryGetValue(dict, lang);
            CFRelease(lang);
        }
    }
    CFStringRef ret = NULL;
    if (val != NULL && CFGetTypeID(val) == CFStringGetTypeID()) {
        ret = (CFStringRef)CFRetain(val);
    }
    CFRelease(dict);
    return ret;
}

CFStringRef _VSCopyLocalizedString(CFStringRef key, CFStringRef tableName) {
    if (key == NULL) {
        return NULL;
    }
    pthread_once(&g_bundle_once, vs_set_framework_bundle);
    if (g_vs_bundle == NULL) {
        return (CFStringRef)CFRetain(key);
    }
    return CFBundleCopyLocalizedString(g_vs_bundle, key, key, tableName);
}

CFURLRef _VSCopyDefaultOutputLanguageIdentifierFallbackMapURL(void) {
    pthread_once(&g_bundle_once, vs_set_framework_bundle);
    if (g_vs_bundle == NULL) {
        return NULL;
    }
    return CFBundleCopyResourceURL(g_vs_bundle, CFSTR("language_fallbacks.plist"), NULL, CFSTR("TTSResources"));
}

CFURLRef _VSCopyDefaultLanguageIdentifierFallbackMapURL(void) {
    pthread_once(&g_bundle_once, vs_set_framework_bundle);
    if (g_vs_bundle == NULL) {
        return NULL;
    }
    return CFBundleCopyResourceURL(g_vs_bundle, CFSTR("language_fallbacks.plist"), NULL, CFSTR("RecognitionResources/Express"));
}

CFArrayRef VSRecognitionModelCopyActiveLanguageIdentifierArray(void) {
    return VSPreferencesCopySpokenLanguageIdentifierArray();
}

CFStringRef VSRecognitionModelCopyActiveLanguageIdentifier(void) {
    return VSPreferencesCopySpokenLanguageIdentifier();
}
