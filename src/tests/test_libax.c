#include "libAccessibility.h"

extern Boolean CFStringGetCString(CFStringRef theString, char *buffer, CFIndex bufferSize, uint32_t encoding);
extern int printf(const char *fmt, ...);

static void print_cfstr(const char *label, CFStringRef s) {
    char buf[256];
    buf[0] = '\0';
    if (s && CFStringGetCString(s, buf, (CFIndex)sizeof(buf), 0x08000100u)) {
        printf("%s=%s\n", label, buf);
    } else {
        printf("%s=<null_or_err>\n", label);
    }
}

int main(void) {
    print_cfstr("domain", kAXSAccessibilityPreferenceDomain);
    print_cfstr("vot_pref", kAXSVoiceOverTouchEnabledPreference);
    print_cfstr("rate_pref", kAXSVoiceOverTouchSpeakingRatePreference);

    printf("AXSAccessibilityEnabled=%d\n", (int)_AXSAccessibilityEnabled());
    printf("AXSVoiceOverTouchEnabled=%d\n", (int)_AXSVoiceOverTouchEnabled());
    printf("AXSVoiceOverTouchHintsEnabled=%d\n", (int)_AXSVoiceOverTouchHintsEnabled());
    printf("AXSVoiceOverTouchSpeakingRate=%.6f\n", (double)_AXSVoiceOverTouchSpeakingRate());
    printf("AXSVoiceOverTouchTypingFeedback=%d\n", (int)_AXSVoiceOverTouchTypingFeedback());
    printf("AXSTripleClickOption=%d\n", (int)_AXSTripleClickOption());
    printf("AXSZoomTouchEnabled=%d\n", (int)_AXSZoomTouchEnabled());
    printf("AXSInvertColorsEnabled=%d\n", (int)_AXSInvertColorsEnabled());
    printf("AXSMonoAudioEnabled=%d\n", (int)_AXSMonoAudioEnabled());
    return 0;
}
