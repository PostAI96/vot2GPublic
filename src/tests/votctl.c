/* VOT2G votctl: turn VoiceOver on or off on the phone the way Settings does
 * (-[VoiceOverController setVoiceOverEnabled:]: application accessibility, then VoiceOver, which
 * creates or deletes launchd's trigger file /var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd).
 *
 *   votctl status          print the preferences and whether the trigger file exists
 *   votctl on | off        switch VoiceOver (launchd then starts or stops vot)
 *   votctl confirm | unconfirm   set VoiceOverTouchUsageConfirmed
 *   votctl tripleclick off | voiceover | whiteonblack | ask
 *                          Settings > General > Accessibility > Triple-click Home
 *                          (TripleClickChoice 0-3; SpringBoard's TripleHomeController follows it)
 *   votctl axenabled on | off   AccessibilityEnabled itself (what Milestone 3 set): UIKit loads the
 *                          AccessibilitySettingsLoader, and with it Triple-click Home, only when it is
 *                          true at app launch; libAccessibility clears it when the last option goes off
 *   votctl appax on | off  only application accessibility: UIKit then starts (or stops) the AX
 *                          server in every running app, SpringBoard's being the system-wide one;
 *                          VoiceOver itself stays as it is
 *
 * The preferences live in mobile's com.apple.Accessibility domain, so when run as root it becomes
 * mobile (uid/gid 501) before touching CoreFoundation. */
#include "vo2g_cf.h"
#include "vo2g_system.h"
#include "libAccessibility.h"

extern int printf(const char *format, ...);
extern int strcmp(const char *a, const char *b);
extern int setuid(uid_t uid);
extern int setgid(gid_t gid);
extern int setenv(const char *name, const char *value, int overwrite);
extern int access(const char *path, int mode);

#define kMobileID 501
#define kTrigger "/var/mobile/Library/Preferences/com.apple.voiceover.enabled.launchd"

static void status(void) {
    printf("AccessibilityEnabled=%d ApplicationAccessibilityEnabled=%d VoiceOverTouchEnabled=%d "
           "VoiceOverTouchUsageConfirmed=%d TripleClickChoice=%d trigger=%s\n",
           (int)_AXSAccessibilityEnabled(), (int)_AXSApplicationAccessibilityEnabled(), (int)_AXSVoiceOverTouchEnabled(),
           (int)_AXSVoiceOverTouchUsageConfirmed(), (int)_AXSTripleClickOption(), access(kTrigger, 0) == 0 ? "present" : "absent");
}

int main(int argc, const char **argv) {
    if (argc != 2 && !(argc == 3 && (strcmp(argv[1], "appax") == 0 || strcmp(argv[1], "tripleclick") == 0 ||
                                      strcmp(argv[1], "axenabled") == 0))) {
        printf("usage: votctl status|on|off|confirm|unconfirm|appax on|off|axenabled on|off|"
               "tripleclick off|voiceover|whiteonblack|ask\n");
        return 2;
    }
    if (geteuid() == 0) {
        if (setgid(kMobileID) != 0 || setuid(kMobileID) != 0) {
            printf("votctl: could not become mobile\n");
            return 1;
        }
        setenv("HOME", "/var/mobile", 1);
        setenv("USER", "mobile", 1);
    }
    const char *command = argv[1];
    if (strcmp(command, "on") == 0) {
        _AXSApplicationAccessibilitySetEnabled(1);
        _AXSVoiceOverTouchSetEnabled(1);
    } else if (strcmp(command, "off") == 0) {
        _AXSApplicationAccessibilitySetEnabled(0);
        _AXSVoiceOverTouchSetEnabled(0);
    } else if (strcmp(command, "confirm") == 0) {
        _AXSVoiceOverTouchSetUsageConfirmed(1);
    } else if (strcmp(command, "unconfirm") == 0) {
        _AXSVoiceOverTouchSetUsageConfirmed(0);
    } else if (strcmp(command, "tripleclick") == 0) {
        static const char *const choices[] = { "off", "voiceover", "whiteonblack", "ask" };
        int choice = -1;
        for (int i = 0; i < 4; i++) {
            if (strcmp(argv[2], choices[i]) == 0) {
                choice = i;
            }
        }
        if (choice < 0) {
            printf("votctl: tripleclick off|voiceover|whiteonblack|ask\n");
            return 2;
        }
        _AXSSetTripleClickOption(choice);
    } else if (strcmp(command, "axenabled") == 0) {
        CFPreferencesSetAppValue(kAXSAccessibilityEnabledPreference,
                                 strcmp(argv[2], "on") == 0 ? kCFBooleanTrue : kCFBooleanFalse, kAXSAccessibilityPreferenceDomain);
        CFPreferencesAppSynchronize(kAXSAccessibilityPreferenceDomain);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), kAXSAccessibilityEnabledNotification,
                                             NULL, NULL, true);
    } else if (strcmp(command, "appax") == 0) {
        _AXSApplicationAccessibilitySetEnabled(strcmp(argv[2], "on") == 0 ? 1 : 0);
    } else if (strcmp(command, "status") != 0) {
        printf("votctl: unknown command %s\n", command);
        return 2;
    }
    status();
    return 0;
}
