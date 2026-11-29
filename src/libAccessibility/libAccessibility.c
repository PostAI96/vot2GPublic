#include "libAccessibility.h"
#include "vo2g_system.h"

#define kVOTLaunchdPathState "/var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd"

const CFStringRef kAXSAccessibilityPreferenceDomain = CFSTR("com.apple.Accessibility");
const CFStringRef kAXSAccessibilityEnabledPreference = CFSTR("AccessibilityEnabled");
const CFStringRef kAXSZoomTouchEnabledPreference = CFSTR("ZoomTouchEnabled");
const CFStringRef kAXSVoiceOverTouchEnabledPreference = CFSTR("VoiceOverTouchEnabled");
const CFStringRef kAXSApplicationAccessibilityEnabledPreference = CFSTR("ApplicationAccessibilityEnabled");
const CFStringRef kAXSSpeakCorrectionsEnabledPreference = CFSTR("SpeakCorrectionsEnabled");
const CFStringRef kAXSVoiceOverTouchSpeakingRatePreference = CFSTR("VoiceOverTouchSpeakingRate");
const CFStringRef kAXSMonoAudioEnabledPreference = CFSTR("MonoAudioEnabled");
const CFStringRef kAXSInvertColorsEnabledPreference = CFSTR("InvertColorsEnabled");
const CFStringRef kAXSAXInspectorPreference = CFSTR("AXInspectorEnabled");
const CFStringRef kAXSTripleClickPreference = CFSTR("TripleClickChoice");
const CFStringRef kAXSVoiceOverTouchHintsEnabledPreference = CFSTR("VoiceOverTouchHintsEnabled");
const CFStringRef kAXSVoiceOverTouchUsageConfirmedPreference = CFSTR("VoiceOverTouchUsageConfirmed");
const CFStringRef kAXSVoiceOverTouchTypingFeedbackPreference = CFSTR("VoiceOverTouchTypingFeedback");
const CFStringRef kAXSZoomTouchToggledByVoiceOverPreference = CFSTR("ZoomTouchToggledByVoiceOverPreference");

const CFStringRef kAXSAccessibilityEnabledNotification = CFSTR("com.apple.accessibility.status");
const CFStringRef kAXSVoiceOverTouchEnabledNotification = CFSTR("com.apple.accessibility.voiceovertouch.status");
const CFStringRef kAXSZoomTouchEnabledNotification = CFSTR("com.apple.accessibility.zoomtouch.status");
const CFStringRef kAXSApplicationAccessibilityEnabledNotification = CFSTR("com.apple.accessibility.application.status");
const CFStringRef kAXSVoiceOverTouchSpeakingRateChangedNotification = CFSTR("com.apple.voiceovertouch.speakingrate");
const CFStringRef kAXSVoiceOverTouchHintsEnabledNotification = CFSTR("com.apple.voiceovertouch.hintsenabled");
const CFStringRef kAXSSpeakCorrectionsEnabledNotification = CFSTR("com.apple.accessibility.speakcorrections.status");
const CFStringRef kAXSMonoAudioEnabledNotification = CFSTR("com.apple.accessibility.monoaudio.status");
const CFStringRef kAXSInvertColorsEnabledNotification = CFSTR("com.apple.accessibility.wob.status");
const CFStringRef kAXSVoiceOverTouchUsageConfirmedNotification = CFSTR("com.apple.voiceovertouch.confirmed");
const CFStringRef kAXSVoiceOverTouchTypingFeedbackNotification = CFSTR("com.apple.voiceovertouch.typingfeedback");
const CFStringRef kAXSTripleHomeEnabledNotification = CFSTR("com.apple.accessibility.triplehome.status");
const CFStringRef kAXSTripleHomeFiredNotification = CFSTR("com.apple.accessibility.triplehome.fired");
const CFStringRef kAXSiTunesAccessibilityStatusChangedNotification = CFSTR("com.apple.accessibility.status.itunes");

const CFStringRef kAXSZoomTouchEnabledByiTunesPreference = CFSTR("ZoomTouchEnabledByiTunes");
const CFStringRef kAXSVoiceOverTouchEnabledByiTunesPreference = CFSTR("VoiceOverTouchEnabledByiTunes");
const CFStringRef kAXSInvertColorsEnabledByiTunesPreference = CFSTR("InvertDisplayEnabledByiTunes");
const CFStringRef kAXSMonoAudioEnabledByiTunesPreference = CFSTR("MonoAudioEnabledByiTunes");
const CFStringRef kAXSSpeakAutoCorrectionsEnabledByiTunesPreference = CFSTR("SpeakAutoCorrectionsEnabledByiTunes");

static void _postDarwinNotification(CFStringRef name) {
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    CFNotificationCenterPostNotification(center, name, NULL, NULL, 1);
}

static Boolean _getPreference(CFStringRef key, Boolean synchronize, Boolean *exists) {
    if (synchronize) {
        CFPreferencesAppSynchronize(kAXSAccessibilityPreferenceDomain);
    }
    return CFPreferencesGetAppBooleanValue(key, kAXSAccessibilityPreferenceDomain, exists);
}

static void _setPreference(CFStringRef key, Boolean enabled) {
    CFPreferencesSetAppValue(key, enabled ? kCFBooleanTrue : kCFBooleanFalse, kAXSAccessibilityPreferenceDomain);
    _updateAccessibilitySettings(enabled);
}

static void _setInt32PreferenceAndNotify(CFStringRef key, CFStringRef notification, int32_t value) {
    CFNumberRef num = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &value);
    CFPreferencesSetAppValue(key, num, kAXSAccessibilityPreferenceDomain);
    CFRelease(num);
    CFPreferencesAppSynchronize(kAXSAccessibilityPreferenceDomain);
    _postDarwinNotification(notification);
}

static int32_t _getInt32Preference(CFStringRef key, int32_t defaultValue) {
    CFPreferencesAppSynchronize(kAXSAccessibilityPreferenceDomain);
    CFTypeRef val = CFPreferencesCopyAppValue(key, kAXSAccessibilityPreferenceDomain);
    if (val == NULL) {
        return defaultValue;
    }
    int32_t result = defaultValue;
    CFNumberGetValue((CFNumberRef)val, kCFNumberSInt32Type, &result);
    CFRelease(val);
    return result;
}

void _updateAccessibilitySettings(Boolean enabled) {
    Boolean anyEnabled = enabled;
    if (!anyEnabled) {
        anyEnabled = _getPreference(kAXSZoomTouchEnabledPreference, 1, NULL) ||
                     _getPreference(kAXSVoiceOverTouchEnabledPreference, 0, NULL) ||
                     _getPreference(kAXSSpeakCorrectionsEnabledPreference, 0, NULL) ||
                     _getPreference(kAXSApplicationAccessibilityEnabledPreference, 0, NULL);
    }
    CFPreferencesSetAppValue(
        kAXSAccessibilityEnabledPreference,
        anyEnabled ? kCFBooleanTrue : kCFBooleanFalse,
        kAXSAccessibilityPreferenceDomain);
    CFPreferencesAppSynchronize(kAXSAccessibilityPreferenceDomain);
    _postDarwinNotification(kAXSAccessibilityEnabledNotification);
}

void _setLockdownPreference(CFStringRef key, Boolean enabled) {
    LockdownConnectionRef conn = lockdown_connect();
    if (conn != NULL) {
        lockdown_set_value(
            conn,
            kAXSAccessibilityPreferenceDomain,
            key,
            enabled ? kCFBooleanTrue : kCFBooleanFalse);
        lockdown_disconnect(conn);
    }
}

void _AXSSetTripleClickOption(int32_t option) {
    _setInt32PreferenceAndNotify(kAXSTripleClickPreference, kAXSTripleHomeEnabledNotification, option);
}

int32_t _AXSTripleClickOption(void) {
    return _getInt32Preference(kAXSTripleClickPreference, 0);
}

void _AXSVoiceOverTouchSetTypingFeedback(int32_t mode) {
    _setInt32PreferenceAndNotify(
        kAXSVoiceOverTouchTypingFeedbackPreference,
        kAXSVoiceOverTouchTypingFeedbackNotification,
        mode);
}

int32_t _AXSVoiceOverTouchTypingFeedback(void) {
    return _getInt32Preference(kAXSVoiceOverTouchTypingFeedbackPreference, 2);
}

void _AXSVoiceOverTouchSetSpeakingRate(float rate) {
    float clamped = rate;
    if (clamped < 0.0f) {
        clamped = 0.0f;
    } else if (clamped > 1.0f) {
        clamped = 1.0f;
    }
    CFNumberRef num = CFNumberCreate(kCFAllocatorDefault, kCFNumberFloat32Type, &clamped);
    CFPreferencesSetAppValue(kAXSVoiceOverTouchSpeakingRatePreference, num, kAXSAccessibilityPreferenceDomain);
    CFRelease(num);
    CFPreferencesAppSynchronize(kAXSAccessibilityPreferenceDomain);
    _postDarwinNotification(kAXSVoiceOverTouchSpeakingRateChangedNotification);
}

float _AXSVoiceOverTouchSpeakingRate(void) {
    CFPreferencesAppSynchronize(kAXSAccessibilityPreferenceDomain);
    CFTypeRef val = CFPreferencesCopyAppValue(
        kAXSVoiceOverTouchSpeakingRatePreference,
        kAXSAccessibilityPreferenceDomain);
    if (val == NULL) {
        return 0.32f;
    }
    float result = 0.32f;
    CFNumberGetValue((CFNumberRef)val, kCFNumberFloat32Type, &result);
    CFRelease(val);
    return result;
}

Boolean _AXSAXInspectorEnabled(void) {
    return _getPreference(kAXSAXInspectorPreference, 1, NULL);
}

Boolean _AXSAccessibilityOptionEnabledByiTunes(CFStringRef option) {
    if (option == NULL) {
        return 0;
    }
    return _getPreference(option, 1, NULL);
}

Boolean _AXSMonoAudioEnabled(void) {
    return _getPreference(kAXSMonoAudioEnabledPreference, 1, NULL);
}

Boolean _AXSInvertColorsEnabled(void) {
    return _getPreference(kAXSInvertColorsEnabledPreference, 1, NULL);
}

Boolean _AXSSpeakCorrectionsEnabled(void) {
    return _getPreference(kAXSSpeakCorrectionsEnabledPreference, 1, NULL);
}

Boolean _AXSZoomTouchEnabled(void) {
    return _getPreference(kAXSZoomTouchEnabledPreference, 1, NULL);
}

Boolean _AXSZoomTouchToggledByVoiceOver(void) {
    return _getPreference(kAXSZoomTouchToggledByVoiceOverPreference, 1, NULL);
}

Boolean _AXSVoiceOverTouchUsageConfirmed(void) {
    return _getPreference(kAXSVoiceOverTouchUsageConfirmedPreference, 1, NULL);
}

Boolean _AXSVoiceOverTouchHintsEnabled(void) {
    Boolean exists = 1;
    Boolean val = _getPreference(kAXSVoiceOverTouchHintsEnabledPreference, 1, &exists);
    return exists ? val : 1;
}

Boolean _AXSVoiceOverTouchEnabled(void) {
    return _getPreference(kAXSVoiceOverTouchEnabledPreference, 1, NULL);
}

Boolean _AXSApplicationAccessibilityEnabled(void) {
    return _getPreference(kAXSApplicationAccessibilityEnabledPreference, 1, NULL);
}

Boolean _AXSAccessibilityEnabled(void) {
    return _getPreference(kAXSAccessibilityEnabledPreference, 1, NULL);
}

void _AXSAXInspectorSetEnabled(Boolean enabled) {
    _setPreference(kAXSAXInspectorPreference, enabled);
    if (!enabled) {
        _postDarwinNotification(kAXSVoiceOverTouchEnabledNotification);
    }
}

void _AXSZoomTouchSetToggledByVoiceOver(Boolean toggled) {
    _setPreference(kAXSZoomTouchToggledByVoiceOverPreference, toggled);
}

void _AXSVoiceOverTouchSetUsageConfirmed(Boolean confirmed) {
    _setPreference(kAXSVoiceOverTouchUsageConfirmedPreference, confirmed);
    _postDarwinNotification(kAXSVoiceOverTouchUsageConfirmedNotification);
}

void _AXSVoiceOverTouchSetHintsEnabled(Boolean enabled) {
    _setPreference(kAXSVoiceOverTouchHintsEnabledPreference, enabled);
    _postDarwinNotification(kAXSVoiceOverTouchHintsEnabledNotification);
}

void _AXSApplicationAccessibilitySetEnabled(Boolean enabled) {
    if (_AXSApplicationAccessibilityEnabled() != enabled) {
        _setPreference(kAXSApplicationAccessibilityEnabledPreference, enabled);
        _postDarwinNotification(kAXSApplicationAccessibilityEnabledNotification);
    }
}

void _AXSAccessibilityOptionSetEnabledByiTunes(CFStringRef option, Boolean enabled, Boolean updateLockdown) {
    _setPreference(option, enabled);
    if (updateLockdown) {
        _setLockdownPreference(option, enabled);
    }
}

void _AXSMonoAudioSetEnabled(Boolean enabled) {
    _setPreference(kAXSMonoAudioEnabledPreference, enabled);
    _postDarwinNotification(kAXSMonoAudioEnabledNotification);
    _setLockdownPreference(kAXSMonoAudioEnabledByiTunesPreference, enabled);
}

void _AXSInvertColorsSetEnabled(Boolean enabled) {
    SBSetDisplayColorsInverted(SBSSpringBoardServerPort(), enabled);
    _setPreference(kAXSInvertColorsEnabledPreference, enabled);
    _setLockdownPreference(kAXSInvertColorsEnabledByiTunesPreference, enabled);
    _postDarwinNotification(kAXSInvertColorsEnabledNotification);
}

void _AXSSpeakCorrectionsSetEnabled(Boolean enabled) {
    _setPreference(kAXSSpeakCorrectionsEnabledPreference, enabled);
    _postDarwinNotification(kAXSSpeakCorrectionsEnabledNotification);
    _setLockdownPreference(kAXSSpeakAutoCorrectionsEnabledByiTunesPreference, enabled);
}

void _AXSZoomTouchSetEnabled(Boolean enabled) {
    _setPreference(kAXSZoomTouchEnabledPreference, enabled);
    SBSetZoomTouchEnabled(SBSSpringBoardServerPort(), enabled);
    _postDarwinNotification(kAXSZoomTouchEnabledNotification);
    _setLockdownPreference(kAXSZoomTouchEnabledByiTunesPreference, enabled);
}

void _AXSVoiceOverTouchSetEnabled(Boolean enabled) {
    _setPreference(kAXSVoiceOverTouchEnabledPreference, enabled);

    struct vo2g_stat_buf st;
    if (enabled) {
        if (stat(kVOTLaunchdPathState, &st) != 0) {
            int fd = creat(kVOTLaunchdPathState, 0600);
            if (fd >= 0) {
                close(fd);
            }
        }
    } else {
        /* LaunchDaemon KeepAlive.PathState watches this trigger file; delete if present. */
        if (stat(kVOTLaunchdPathState, &st) == 0) {
            remove(kVOTLaunchdPathState);
        }
    }

    _postDarwinNotification(kAXSVoiceOverTouchEnabledNotification);
    _setLockdownPreference(kAXSVoiceOverTouchEnabledByiTunesPreference, enabled);
}

int _startLaunchdJobWithLabel(const char *label) {
    launch_data_t req = launch_data_alloc(LAUNCH_DATA_DICTIONARY);
    launch_data_t str = launch_data_new_string(label);
    launch_data_dict_insert(req, str, "StartJob");

    launch_data_t resp = launch_msg(req);
    launch_data_free(req);

    int err;
    if (resp != NULL && launch_data_get_type(resp) == LAUNCH_DATA_ERRNO) {
        err = launch_data_get_errno(resp);
    } else {
        err = *__error();
    }

    if (err != 0) {
        printf("Unable to start job with label %s. Error: %s", label, strerror(err));
    }

    if (resp != NULL) {
        launch_data_free(resp);
    }
    return (err == 0) ? 1 : 0;
}
