#ifndef LIBACCESSIBILITY_H
#define LIBACCESSIBILITY_H

#include "vo2g_cf.h"

#ifdef __cplusplus
extern "C" {
#endif

extern const CFStringRef kAXSAXInspectorPreference;
extern const CFStringRef kAXSAccessibilityEnabledNotification;
extern const CFStringRef kAXSAccessibilityEnabledPreference;
extern const CFStringRef kAXSAccessibilityPreferenceDomain;
extern const CFStringRef kAXSApplicationAccessibilityEnabledNotification;
extern const CFStringRef kAXSApplicationAccessibilityEnabledPreference;
extern const CFStringRef kAXSInvertColorsEnabledByiTunesPreference;
extern const CFStringRef kAXSInvertColorsEnabledNotification;
extern const CFStringRef kAXSInvertColorsEnabledPreference;
extern const CFStringRef kAXSMonoAudioEnabledByiTunesPreference;
extern const CFStringRef kAXSMonoAudioEnabledNotification;
extern const CFStringRef kAXSMonoAudioEnabledPreference;
extern const CFStringRef kAXSSpeakAutoCorrectionsEnabledByiTunesPreference;
extern const CFStringRef kAXSSpeakCorrectionsEnabledNotification;
extern const CFStringRef kAXSSpeakCorrectionsEnabledPreference;
extern const CFStringRef kAXSTripleClickPreference;
extern const CFStringRef kAXSTripleHomeEnabledNotification;
extern const CFStringRef kAXSTripleHomeFiredNotification;
extern const CFStringRef kAXSVoiceOverTouchEnabledByiTunesPreference;
extern const CFStringRef kAXSVoiceOverTouchEnabledNotification;
extern const CFStringRef kAXSVoiceOverTouchEnabledPreference;
extern const CFStringRef kAXSVoiceOverTouchHintsEnabledNotification;
extern const CFStringRef kAXSVoiceOverTouchHintsEnabledPreference;
extern const CFStringRef kAXSVoiceOverTouchSpeakingRateChangedNotification;
extern const CFStringRef kAXSVoiceOverTouchSpeakingRatePreference;
extern const CFStringRef kAXSVoiceOverTouchTypingFeedbackNotification;
extern const CFStringRef kAXSVoiceOverTouchTypingFeedbackPreference;
extern const CFStringRef kAXSVoiceOverTouchUsageConfirmedNotification;
extern const CFStringRef kAXSVoiceOverTouchUsageConfirmedPreference;
extern const CFStringRef kAXSZoomTouchEnabledByiTunesPreference;
extern const CFStringRef kAXSZoomTouchEnabledNotification;
extern const CFStringRef kAXSZoomTouchEnabledPreference;
extern const CFStringRef kAXSZoomTouchToggledByVoiceOverPreference;
extern const CFStringRef kAXSiTunesAccessibilityStatusChangedNotification;

extern Boolean _AXSAXInspectorEnabled(void);
extern void _AXSAXInspectorSetEnabled(Boolean enabled);
extern Boolean _AXSAccessibilityEnabled(void);
extern Boolean _AXSAccessibilityOptionEnabledByiTunes(CFStringRef option);
extern void _AXSAccessibilityOptionSetEnabledByiTunes(CFStringRef option, Boolean enabled, Boolean updateLockdown);
extern Boolean _AXSApplicationAccessibilityEnabled(void);
extern void _AXSApplicationAccessibilitySetEnabled(Boolean enabled);
extern Boolean _AXSInvertColorsEnabled(void);
extern void _AXSInvertColorsSetEnabled(Boolean enabled);
extern Boolean _AXSMonoAudioEnabled(void);
extern void _AXSMonoAudioSetEnabled(Boolean enabled);
extern void _AXSSetTripleClickOption(int32_t option);
extern Boolean _AXSSpeakCorrectionsEnabled(void);
extern void _AXSSpeakCorrectionsSetEnabled(Boolean enabled);
extern int32_t _AXSTripleClickOption(void);
extern Boolean _AXSVoiceOverTouchEnabled(void);
extern Boolean _AXSVoiceOverTouchHintsEnabled(void);
extern void _AXSVoiceOverTouchSetEnabled(Boolean enabled);
extern void _AXSVoiceOverTouchSetHintsEnabled(Boolean enabled);
extern void _AXSVoiceOverTouchSetSpeakingRate(float rate);
extern void _AXSVoiceOverTouchSetTypingFeedback(int32_t mode);
extern void _AXSVoiceOverTouchSetUsageConfirmed(Boolean confirmed);
extern float _AXSVoiceOverTouchSpeakingRate(void);
extern int32_t _AXSVoiceOverTouchTypingFeedback(void);
extern Boolean _AXSVoiceOverTouchUsageConfirmed(void);
extern Boolean _AXSZoomTouchEnabled(void);
extern void _AXSZoomTouchSetEnabled(Boolean enabled);
extern void _AXSZoomTouchSetToggledByVoiceOver(Boolean toggled);
extern Boolean _AXSZoomTouchToggledByVoiceOver(void);
extern void _setLockdownPreference(CFStringRef key, Boolean enabled);
extern int _startLaunchdJobWithLabel(const char *label);
extern void _updateAccessibilitySettings(Boolean enabled);

#ifdef __cplusplus
}
#endif

#endif /* LIBACCESSIBILITY_H */
