/* VOT2G: VOTConfiguration, vot's preferences in the com.apple.Accessibility domain (3GS vot 0x5450-0x54a8). */
#include "VOTInternal.h"

static VOTConfiguration *sRootConfiguration = nil;

@implementation VOTConfiguration

+ (VOTConfiguration *)rootConfiguration {
    return sRootConfiguration;
}

- (id)preferenceForKey:(NSString *)key {
    if (key == nil) {
        return nil;
    }
    return [(id)CFPreferencesCopyAppValue((CFStringRef)key, kAXPreferenceDomain) autorelease];
}

- (void)setPreference:(id)value forKey:(NSString *)key {
    if (key != nil) {
        CFPreferencesSetAppValue((CFStringRef)key, (CFPropertyListRef)value, kAXPreferenceDomain);
        CFPreferencesAppSynchronize(kAXPreferenceDomain);
    }
}

+ (void)initialize {
    if ([VOTConfiguration class] == self) {
        CFPreferencesAppSynchronize(kAXPreferenceDomain);
        sRootConfiguration = [[VOTConfiguration allocWithZone:NULL] init];
    }
}

@end
