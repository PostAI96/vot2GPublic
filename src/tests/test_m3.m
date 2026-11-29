#include "UIAccessibility.h"
#include "libAccessibility.h"

/* Milestone 3 on-device test for the iPhone 2G.
 *
 *   test_m3              UIAccessibility.framework (element storage, safe categories, server start,
 *                        AX server callbacks through AXRuntime's _AXXMIG* routines, raw finger
 *                        events, NSBundle hook), then loads AccessibilitySettingsLoader.bundle and
 *                        AccessibilitySettings.bundle from their installed paths and checks classes,
 *                        instance sizes, Info.plists and resources.
 *   test_m3 --settings-ui  Instantiates AccessibilitySettingsController in this CLI process and lists
 *                        its specifiers (Zoom row should be absent). Run separately: outside
 *                        Preferences.app this may legitimately fail, and a crash must not hide the
 *                        results of the main run.
 *
 * Prints PASS:/FAIL:/INFO: lines and ends with "test_m3 done: fails=N"; exit status = N. */

extern int fflush(void *stream);
typedef struct objc_ivar *Ivar;
extern Ivar class_getInstanceVariable(Class cls, const char *name);
extern ptrdiff_t ivar_getOffset(Ivar ivar);
extern struct group *getgrnam(const char *name);

/* AXRuntime server routines (exported; the same entry points its MIG server dispatches to). */
extern kern_return_t _AXXMIGCopyAttributeValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGPerformAction(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t action, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyParameterizedAttributeValue(mach_port_t serverPort, pid_t pid, uint64_t uid, uint32_t attr, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);
extern kern_return_t _AXXMIGCopyMultipleAttributeValues(mach_port_t serverPort, pid_t pid, uint64_t uid, const void *inData, uint32_t inLen, vm_address_t inOOLAddr, uint32_t inOOLSize, uint32_t options, void *outData, uint32_t *outLen, vm_address_t *outOOLAddr, uint32_t *outOOLSize, AXError *outErr, uid_t clientUid, gid_t clientGid);

#define LOADER_BUNDLE_PATH "/System/Library/AccessibilityBundles/AccessibilitySettingsLoader.bundle"
#define SETTINGS_BUNDLE_PATH "/System/Library/PreferenceBundles/AccessibilitySettings.bundle"

static int g_fails = 0;

static void check(int ok, const char *name, NSString *detail) {
    printf("%s: %s", ok ? "PASS" : "FAIL", name);
    if (detail != nil) {
        printf(" (%s)", [detail UTF8String]);
    }
    printf("\n");
    fflush(NULL);
    if (!ok) {
        g_fails++;
    }
}

static void info(NSString *text) {
    printf("INFO: %s\n", [text UTF8String]);
    fflush(NULL);
}

static void spin_runloop(double seconds) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

/* ---- test fixtures ---- */

@interface VO2GTestElement : NSObject {
@public
    int activated;
}
@end

@implementation VO2GTestElement
- (void)accessibilityActivate {
    activated++;
}
@end

@interface VO2GSafeTarget : NSObject
+ (NSString *)classGreeting;
- (NSString *)greeting;
@end

@implementation VO2GSafeTarget
+ (NSString *)classGreeting {
    return @"class-orig";
}
- (NSString *)greeting {
    return @"orig";
}
@end

@interface VO2GSafeTargetAccessibility_super : UIAccessibilitySafeCategory
@end

/* Installed at run time on _super by installCategoryOnClassNamed:. */
@interface VO2GSafeTargetAccessibility_super (VO2GOriginals)
+ (NSString *)classGreeting;
- (NSString *)greeting;
@end

@interface VO2GSafeTargetAccessibility : VO2GSafeTargetAccessibility_super
@end

@implementation VO2GSafeTargetAccessibility_super
@end

@implementation VO2GSafeTargetAccessibility
+ (void)_initializeSafeCategory {
    [self installCategoryOnClassNamed:@"VO2GSafeTarget"];
}
+ (NSString *)classGreeting {
    return [@"ax+" stringByAppendingString:[super classGreeting]];
}
- (NSString *)greeting {
    return [@"ax+" stringByAppendingString:[super greeting]];
}
@end

/* ---- helpers ---- */

static id call_id(id target, const char *selector) {
    return objc_msgSend(target, NSSelectorFromString([NSString stringWithUTF8String:selector]));
}

static id call_id1(id target, const char *selector, id arg) {
    return objc_msgSend(target, NSSelectorFromString([NSString stringWithUTF8String:selector]), arg);
}

static size_t class_size(const char *name) {
    Class cls = objc_getClass(name);
    return (cls != Nil) ? class_getInstanceSize(cls) : 0;
}

/* class_getInstanceSize() reports the word-aligned size; the 3GS headers list the raw instanceSize. */
static int size_is(const char *name, size_t raw) {
    return class_size(name) == ((raw + 3) & ~(size_t)3);
}

static long ivar_offset(const char *cls, const char *ivar) {
    Class c = objc_getClass(cls);
    Ivar iv = (c != Nil) ? class_getInstanceVariable(c, ivar) : NULL;
    return (iv != NULL) ? (long)ivar_getOffset(iv) : -1;
}

static gid_t accessibility_gid(void) {
    struct group *gr = getgrnam("accessibility");
    return (gr != NULL) ? gr->gr_gid : getegid();
}

static CFTypeRef copy_ax_attribute(uint64_t uid, uint32_t attribute, AXError *err) {
    uint8_t buf[4096];
    uint32_t len = 0;
    vm_address_t ool = 0;
    uint32_t oolSize = 0;
    *err = kAXErrorFailure;
    kern_return_t kr = _AXXMIGCopyAttributeValue(0, getpid(), uid, attribute, buf, &len, &ool, &oolSize, err, geteuid(), accessibility_gid());
    if (kr != KERN_SUCCESS || *err != kAXErrorSuccess) {
        return NULL;
    }
    CFTypeRef value = NULL;
    AXUnserializeWrapper(buf, len, ool, oolSize, &value);
    if (oolSize != 0 && ool != 0) {
        munmap((void *)(uintptr_t)ool, oolSize);
    }
    return value;
}

/* ---- UIAccessibility.framework ---- */

static void test_element_storage(void) {
    NSObject *o = [[NSObject alloc] init];
    [o setAccessibilityLabel:@"Hello world"];
    [o setAccessibilityHint:@"a hint"];
    [o setAccessibilityValue:@"42"];
    [o setAccessibilityLanguage:@"en-US"];
    [o setIsAccessibilityElement:YES];
    [o setAccessibilityTraits:0x41ULL];
    [o setAccessibilityFrame:CGRectMake(10.0f, 20.0f, 30.0f, 40.0f)];
    NSObject *container = [[NSObject alloc] init];
    [o setAccessibilityContainer:container];

    CGRect f = [o accessibilityFrame];
    CGPoint c = [o accessibilityCenterPoint];
    int ok = [[o accessibilityLabel] isEqualToString:@"Hello world"] &&
             [[o accessibilityHint] isEqualToString:@"a hint"] &&
             [[o accessibilityValue] isEqualToString:@"42"] &&
             [[o accessibilityLanguage] isEqualToString:@"en-US"] &&
             [o isAccessibilityElement] && [o accessibilityTraits] == 0x41ULL &&
             f.origin.x == 10.0f && f.size.height == 40.0f && c.x == 25.0f && c.y == 40.0f &&
             [o accessibilityContainer] == container &&
             [_UIAccessibilityElementStorageForKey(o, @"Label") isEqualToString:@"Hello world"];
    check(ok, "element_storage_roundtrip",
          [NSString stringWithFormat:@"label=%@ traits=0x%llx frame=%@ center=(%.1f,%.1f)",
                                     [o accessibilityLabel], [o accessibilityTraits], NSStringFromCGRect(f), c.x, c.y]);

    NSRange r = NSMakeRange(0, 5);
    NSRange past = NSMakeRange(50, 3);
    id part = [o accessibilityLabelForRange:&r];
    id none = [o accessibilityLabelForRange:&past];
    check([part isEqualToString:@"Hello"] && none == nil, "accessibilityLabelForRange",
          [NSString stringWithFormat:@"%@ / %@", part, none]);

    id label = [o accessibilityAttributeValue:2001];
    id frame = [o accessibilityAttributeValue:2003];
    id center = [o accessibilityAttributeValue:2007];
    check([label isEqualToString:@"Hello world"] && CGRectEqualToRect([frame rectValue], f) &&
          [center pointValue].x == 25.0f, "accessibilityAttributeValue_2001_2003_2007", nil);

    _UIAccessibilityRemoveElementStorage(o);
    check([o accessibilityLabel] == nil && ![o isAccessibilityElement], "element_storage_removed", nil);
    [container release];
    [o release];
}

static void test_ivars_and_symbols(void) {
    NSObject *key = [[NSObject alloc] init];
    UIAccessibilitySetObjectIvarForKey(CFSTR("value-1"), key);
    id got = UIAccessibilityObjectIvarForKey(key);
    UIAccessibilitySetObjectIvarForKey(NULL, key);
    check([got isEqualToString:@"value-1"] && UIAccessibilityObjectIvarForKey(key) == nil, "object_ivar_set_get_clear", nil);
    [key release];

    void *found = UIAccessibilitySymbolWithName(CFSTR("CFRetain"));
    void *missing = UIAccessibilitySymbolWithName(CFSTR("vo2g_no_such_symbol"));
    check(found == (void *)CFRetain && missing == NULL, "UIAccessibilitySymbolWithName", nil);
}

static void test_safe_category(void) {
    UIAccessibilityInstallSafeCategory(@"VO2GSafeTargetAccessibility");
    VO2GSafeTarget *t = [[VO2GSafeTarget alloc] init];
    NSString *g = [t greeting];
    NSString *cg = [VO2GSafeTarget classGreeting];
    check([g isEqualToString:@"ax+orig"] && [cg isEqualToString:@"ax+class-orig"], "safe_category_install_and_super",
          [NSString stringWithFormat:@"-greeting=%@ +classGreeting=%@", g, cg]);
    [t release];

    int raised = 0;
    @try {
        UIAccessibilityInstallSafeCategory(@"VO2GNoSuchCategory");
    } @catch (id e) {
        raised = 1;
    }
    check(raised, "safe_category_missing_class_raises", nil);
}

static void test_server_start(void) {
    check(UIAccessibilityTraitHeader == 0 && UIAccessibilityElementMovedNotification == 0,
          "globals_zero_before_start", nil);
    _UIAccessibilityStart(false);
    int traits = UIAccessibilityTraitButton == kAXButtonTrait && UIAccessibilityTraitHeader == kAXHeaderTrait &&
                 UIAccessibilityTraitPopupButton == kAXPopupButtonTrait && UIAccessibilityTraitSearchField == kAXSearchFieldTrait;
    int notes = UIAccessibilityScreenChangedNotification == 1000 && UIAccessibilityLayoutChangedNotification == 1001 &&
                UIAccessibilityAnnouncementNotification == 1008 && UIAccessibilityElementMovedNotification == 1016;
    int actions = UIAccessibilityScrollToVisibleAction == 2003 && UIAccessibilityActivateAction == 2010 &&
                  UIAccessibilityScrollRightPageAction == 2009 && UIAccessibilityScrollLeftPageAction == 2008 &&
                  kUIAccessibilityGSEventFlagEventFallThru == 0x1000000;
    check(traits && notes && actions, "UIAccessibilityStart_assigns_traits_notifications_actions",
          [NSString stringWithFormat:@"Button=0x%llx Header=0x%llx Popup=0x%llx ScreenChanged=%u ElementMoved=%u",
                                     UIAccessibilityTraitButton, UIAccessibilityTraitHeader, UIAccessibilityTraitPopupButton,
                                     UIAccessibilityScreenChangedNotification, UIAccessibilityElementMovedNotification]);

    NSObject *container = [[NSObject alloc] init];
    id el = [[UIAccessibilityElement alloc] initWithAccessibilityContainer:container];
    int ok = el != nil && [el isAccessibilityElement] && [el accessibilityContainer] == container &&
             _UIAccessibilityIsInElementCache(el) != 0;
    check(ok, "UIAccessibilityElement_supercategory_init", [el description]);
    id nilEl = [[UIAccessibilityElement alloc] initWithAccessibilityContainer:nil];
    int raised = 0;
    @try {
        [[UIAccessibilityElement alloc] init];
    } @catch (id e) {
        raised = 1;
    }
    check(nilEl == nil && raised, "UIAccessibilityElement_nil_container_and_plain_init", nil);
    [el release];
    check(_UIAccessibilityIsInElementCache(el) == 0, "UIAccessibilityElement_dealloc_unregisters", nil);
    [container release];
}

static void test_server_callbacks(void) {
    VO2GTestElement *e = [[VO2GTestElement alloc] init];
    [e setAccessibilityLabel:@"Hello world"];
    [e setIsAccessibilityElement:YES];
    [e setAccessibilityTraits:(UIAccessibilityTraitButton | UIAccessibilityTraitHeader)];
    [e setAccessibilityFrame:CGRectMake(1.0f, 2.0f, 3.0f, 4.0f)];
    uint32_t cacheId = _UIAccessibilityAddToElementCache(e);
    uint64_t uid = ((uint64_t)(uintptr_t)e << 32) | cacheId;
    info([NSString stringWithFormat:@"AXAPIEnabled=%d accessibility gid=%d egid=%d cacheId=%u",
                                    (int)AXAPIEnabled(), (int)accessibility_gid(), (int)getegid(), cacheId]);

    AXError err;
    CFTypeRef label = copy_ax_attribute(uid, 2001, &err);
    if (err == kAXErrorAPIDisabled) {
        info(@"AX server reports API disabled for this client; callback round trips skipped "
             @"(re-run after AccessibilityEnabled is set, or with an 'accessibility' group)");
        [e release];
        return;
    }
    check(label != NULL && CFEqual(label, CFSTR("Hello world")), "server_copyAttributeValue_label",
          [NSString stringWithFormat:@"err=%d value=%@", (int)err, (id)label]);
    if (label != NULL) CFRelease(label);

    CFTypeRef traits = copy_ax_attribute(uid, 2004, &err);
    unsigned long long tv = traits != NULL ? [(id)traits unsignedLongLongValue] : 0;
    check(tv == (kAXButtonTrait | kAXHeaderTrait), "server_copyAttributeValue_traits",
          [NSString stringWithFormat:@"err=%d traits=0x%llx", (int)err, tv]);
    if (traits != NULL) CFRelease(traits);

    CFTypeRef frame = copy_ax_attribute(uid, 2003, &err);
    CGRect fr = CGRectZero;
    int frameOk = frame != NULL && CFGetTypeID(frame) == AXValueGetTypeID() &&
                  AXValueGetValue((AXValueRef)frame, kAXValueCGRectType, &fr) && fr.size.height == 4.0f;
    check(frameOk, "server_copyAttributeValue_frame_as_AXValue", NSStringFromCGRect(fr));
    if (frame != NULL) CFRelease(frame);

    CFTypeRef app = copy_ax_attribute(kAXApplicationUID, 2001, &err);
    check(app == NULL && err == kAXErrorInvalidUIElement, "server_application_uid_without_UIApp",
          [NSString stringWithFormat:@"err=%d", (int)err]);
    uint64_t stale = ((uint64_t)0x1234u << 32) | 7u;
    CFTypeRef bogus = copy_ax_attribute(stale, 2001, &err);
    check(bogus == NULL && err == kAXErrorInvalidUIElement, "server_uncached_element_rejected",
          [NSString stringWithFormat:@"err=%d", (int)err]);

    AXError aerr = kAXErrorFailure;
    _AXXMIGPerformAction(0, getpid(), uid, 2010, &aerr, geteuid(), accessibility_gid());
    check(aerr == kAXErrorSuccess && e->activated == 1, "server_performAction_activate",
          [NSString stringWithFormat:@"err=%d activated=%d", (int)aerr, e->activated]);

    CFRange range = CFRangeMake(0, 5);
    AXValueRef rangeValue = AXValueCreate(kAXValueCFRangeType, &range);
    uint8_t in[4096], out[4096];
    uint32_t inLen = 0, inOOLSize = 0, outLen = 0, outOOLSize = 0;
    vm_address_t inOOL = 0, outOOL = 0;
    AXSerializeWrapper(rangeValue, false, in, &inLen, &inOOL, &inOOLSize);
    _AXXMIGCopyParameterizedAttributeValue(0, getpid(), uid, 2500, in, inLen, inOOL, inOOLSize, out, &outLen, &outOOL, &outOOLSize,
                                           &aerr, geteuid(), accessibility_gid());
    CFTypeRef sub = NULL;
    if (aerr == kAXErrorSuccess) {
        AXUnserializeWrapper(out, outLen, outOOL, outOOLSize, &sub);
    }
    check(sub != NULL && CFEqual(sub, CFSTR("Hello")), "server_parameterized_label_for_range",
          [NSString stringWithFormat:@"err=%d value=%@", (int)aerr, (id)sub]);
    if (sub != NULL) CFRelease(sub);
    CFRelease(rangeValue);

    NSArray *attrs = [NSArray arrayWithObjects:[NSNumber numberWithUnsignedInt:2001], [NSNumber numberWithUnsignedInt:77777], nil];
    inLen = inOOLSize = outLen = outOOLSize = 0;
    inOOL = outOOL = 0;
    AXSerializeWrapper((CFTypeRef)attrs, false, in, &inLen, &inOOL, &inOOLSize);
    _AXXMIGCopyMultipleAttributeValues(0, getpid(), uid, in, inLen, inOOL, inOOLSize, 0, out, &outLen, &outOOL, &outOOLSize,
                                       &aerr, geteuid(), accessibility_gid());
    CFTypeRef multi = NULL;
    if (aerr == kAXErrorSuccess) {
        AXUnserializeWrapper(out, outLen, outOOL, outOOLSize, &multi);
    }
    AXError second = 0;
    int multiOk = multi != NULL && CFGetTypeID(multi) == CFArrayGetTypeID() && CFArrayGetCount((CFArrayRef)multi) == 2 &&
                  CFEqual(CFArrayGetValueAtIndex((CFArrayRef)multi, 0), CFSTR("Hello world")) &&
                  AXValueGetValue((AXValueRef)CFArrayGetValueAtIndex((CFArrayRef)multi, 1), kAXValueAXErrorType, &second) &&
                  second == kAXErrorAttributeUnsupported;
    check(multiOk, "server_copyMultipleAttributeValues", [NSString stringWithFormat:@"err=%d second=%d", (int)aerr, (int)second]);
    if (multi != NULL) CFRelease(multi);

    _UIAccessibilityRemoveFromElementCache(e);
    [e release];
}

static void test_observers_hit_test_finger(void) {
    NSObject *el = [[NSObject alloc] init];
    CFStringRef cookie = CFSTR("vo2g-test-observer");
    _UIAccessibilityAddObserver((AXObserverCookieRef)cookie, el, 1005);
    _UIAccessibilityAddObserver((AXObserverCookieRef)cookie, el, 1005);
    _UIAccessibilityRemoveObserver((AXObserverCookieRef)cookie, el, 1005);
    _UIAccessibilityAddObserver((AXObserverCookieRef)cookie, el, 1008);
    _UIAccessibilityRemoveObserverFromAllNotifications((AXObserverCookieRef)cookie);
    _UIAccessibilityRemoveFromNotificationCache(el);
    UIAccessibilityPostNotificationForObservedElement(el, nil, 1005, NULL);
    check(1, "observer_registry_add_remove_post_without_observers", nil);

    [el setIsAccessibilityElement:YES];
    [el setAccessibilityFrame:CGRectMake(0.0f, 0.0f, 50.0f, 50.0f)];
    id hit = [el _accessibilityHitTest:CGPointMake(5.0f, 5.0f) withEvent:nil];
    check(hit == el, "hit_test_self_when_element_frame_contains_point", nil);
    _UIAccessibilityRemoveElementStorage(el);
    [el release];

    /* With a NULL record the function first builds one and probes it through
     * GSEventCreateWithEventRecord(); GraphicsServices only registers its GSEvent CF type inside a
     * real UIApplication, so in this CLI process that probe halts in CoreFoundation (first hardware
     * run, 2026-11-22). Exercise the caller-supplied-record path instead, which the .axbundles also use. */
    uint8_t input[0x70];
    memset(input, 0, sizeof(input));
    uint32_t inType = 3001;
    memcpy(input, &inType, 4);
    uint8_t *rec = (uint8_t *)accessibilityCreateRawFingerEvent(1, CGPointMake(100.0f, 200.0f), 0, input);
    uint32_t type, hand;
    uint16_t paths;
    float radius;
    memcpy(&type, rec + 0x00, 4);
    memcpy(&hand, rec + 0x34, 4);
    memcpy(&paths, rec + 0x3a, 2);
    memcpy(&radius, rec + 0x5c, 4);
    int downOk = rec != input && type == 3001 && hand == 1 && paths == 1 && radius == 5.0f && rec[0x5a] == 2;
    free(rec);
    rec = (uint8_t *)accessibilityCreateRawFingerEvent(6, CGPointMake(100.0f, 200.0f), 0, input);
    memcpy(&hand, rec + 0x34, 4);
    memcpy(&paths, rec + 0x3a, 2);
    int upOk = hand == 6 && paths == 0 && rec[0x5a] == 0;
    free(rec);
    check(downOk && upOk, "accessibilityCreateRawFingerEvent_supplied_record_down_and_lift", nil);
}

static void test_start_server_and_nsbundle_hook(void) {
    [UIAccessibilityLoader _accessibilityStartServer];
    IMP current = method_getImplementation(class_getInstanceMethod([NSBundle class], @selector(loadAndReturnError:)));
    IMP ours = method_getImplementation(class_getInstanceMethod([NSBundleAccessibility class], @selector(loadAndReturnError:)));
    IMP parked = method_getImplementation(class_getInstanceMethod([NSBundleAccessibility_super class], @selector(loadAndReturnError:)));
    check(current == ours && parked != NULL && parked != ours, "accessibilityStartServer_installs_NSBundle_hook",
          @"guarded _accessibilityInitialize did not raise without UIKit.axbundle");
}

/* ---- the two bundles ---- */

static void test_loader_bundle(void) {
    NSBundle *b = [NSBundle bundleWithPath:@LOADER_BUNDLE_PATH];
    BOOL loaded = [b load];
    Class principal = [b principalClass];
    check(loaded && principal == objc_getClass("AccessibilitySettingsLoader"), "loader_bundle_load_principal_class",
          [NSString stringWithFormat:@"loaded=%d principal=%@ id=%@", loaded, NSStringFromClass(principal), [b bundleIdentifier]]);
    check([[b bundleIdentifier] isEqualToString:@"com.apple.AccessibilitySettingsLoader"], "loader_bundle_identifier", nil);
    check([b pathForResource:@"KeyboardToLanguage" ofType:@"plist"] != nil, "loader_resource_KeyboardToLanguage_plist",
          @"3GS resource; copied from Stephen's vot/3gs_3.1.3 by scripts/stage_m3_resources.sh");
    /* TripleHomeController's ask sheet reads these dotted keys (3GS spelling) from this table. */
    NSString *askTitle = [b localizedStringForKey:@"ask.sheet.title" value:@"" table:@"AccessibilitySettings"];
    NSString *askVO = [b localizedStringForKey:@"ask.sheet.option.VoiceOver.on" value:@"" table:@"AccessibilitySettings"];
    check([askTitle length] != 0 && ![askTitle isEqualToString:@"ask.sheet.title"] &&
          [askVO length] != 0 && ![askVO isEqualToString:@"ask.sheet.option.VoiceOver.on"],
          "loader_ask_sheet_localized_strings", [NSString stringWithFormat:@"title=%@ voiceOverOn=%@", askTitle, askVO]);
    check(size_is("SpeakCorrections", 20) && size_is("TripleHomeController", 12) && size_is("AccessibilitySettingsLoader", 4) &&
          ivar_offset("SpeakCorrections", "_availableLanguageCodes") == 0x10 &&
          ivar_offset("TripleHomeController", "_presentationWindow") == 8, "loader_instance_sizes_and_ivar_offsets_match_3gs",
          [NSString stringWithFormat:@"SpeakCorrections=%u TripleHomeController=%u", (unsigned)class_size("SpeakCorrections"),
                                     (unsigned)class_size("TripleHomeController")]);
    if (principal == Nil) {
        return;
    }
    objc_msgSend(principal, @selector(update));
    objc_msgSend(principal, @selector(updateITunesSettings));
    id controller = objc_msgSend(objc_getClass("TripleHomeController"), @selector(controller));
    BOOL enabled = ((BOOL (*)(id, SEL))(void *)objc_msgSend)(controller, @selector(isTripleHomeEnabled));
    check(controller != nil && enabled == (_AXSTripleClickOption() != 0), "loader_update_and_triple_home_controller",
          [NSString stringWithFormat:@"tripleClickOption=%d enabled=%d", (int)_AXSTripleClickOption(), enabled]);
    BOOL wasSet = NO;
    BOOL fromITunes = ((BOOL (*)(id, SEL, CFStringRef, BOOL *))(void *)objc_msgSend)(principal, @selector(_lockdownOptionEnabled:wasSet:),
                                                                            kAXSVoiceOverTouchEnabledByiTunesPreference, &wasSet);
    info([NSString stringWithFormat:@"lockdown VoiceOverTouchEnabledByiTunes value=%d wasSet=%d", fromITunes, wasSet]);
    spin_runloop(1.0); /* let the detached _update / _updateITunesSettings threads finish */
    check(1, "loader_threads_finished_without_crash", nil);
}

static void test_settings_bundle(void) {
    NSBundle *b = [NSBundle bundleWithPath:@SETTINGS_BUNDLE_PATH];
    BOOL loaded = [b load];
    Class principal = [b principalClass];
    check(loaded && principal == objc_getClass("AccessibilitySettingsController"), "settings_bundle_load_principal_class",
          [NSString stringWithFormat:@"loaded=%d principal=%@ id=%@", loaded, NSStringFromClass(principal), [b bundleIdentifier]]);
    Class super_ = principal != Nil ? class_getSuperclass(principal) : Nil;
    check(super_ != Nil && strcmp(class_getName(super_), "PSListController") == 0, "settings_superclass_PSListController", nil);
    int sizes = size_is("AccessibilitySettingsController", 97) && size_is("VoiceOverController", 104) &&
                size_is("ZoomController", 100) && size_is("AXHeaderValueCell", 112) &&
                size_is("AccessibilityListController", 96) && size_is("TripleClickController", 104) &&
                size_is("VoiceOverGestureHelpView", 44) && size_is("VOGestureMat", 33);
    /* Ivar offsets prove the 2G runtime did not slide our ivars, i.e. the real PSListController,
     * PSTableCell and UIView on the 2G have the sizes the 3GS layout assumes. */
    int offsets = ivar_offset("AccessibilitySettingsController", "_didConfirmDisabling") == 0x60 &&
                  ivar_offset("VoiceOverController", "_gestureHelpView") == 0x64 &&
                  ivar_offset("AXHeaderValueCell", "_contentLabel") == 0x6c &&
                  ivar_offset("VoiceOverGestureHelpView", "_infoLabel") == 0x28;
    check(sizes && offsets, "settings_instance_sizes_and_ivar_offsets_match_3gs_on_2g_runtime",
          [NSString stringWithFormat:@"aligned sizes ASC=%u VOC=%u ZC=%u AXHVC=%u ALC=%u TCC=%u VOGHV=%u VOGM=%u; "
                                     @"_didConfirmDisabling@0x%lx _gestureHelpView@0x%lx _contentLabel@0x%lx _infoLabel@0x%lx",
                                     (unsigned)class_size("AccessibilitySettingsController"), (unsigned)class_size("VoiceOverController"),
                                     (unsigned)class_size("ZoomController"), (unsigned)class_size("AXHeaderValueCell"),
                                     (unsigned)class_size("AccessibilityListController"), (unsigned)class_size("TripleClickController"),
                                     (unsigned)class_size("VoiceOverGestureHelpView"), (unsigned)class_size("VOGestureMat"),
                                     ivar_offset("AccessibilitySettingsController", "_didConfirmDisabling"),
                                     ivar_offset("VoiceOverController", "_gestureHelpView"),
                                     ivar_offset("AXHeaderValueCell", "_contentLabel"),
                                     ivar_offset("VoiceOverGestureHelpView", "_infoLabel")]);
    int resources = [b pathForResource:@"Accessibility" ofType:@"plist"] != nil &&
                    [b pathForResource:@"VoiceOverSettings" ofType:@"plist"] != nil &&
                    [b pathForResource:@"TripleClickSettings" ofType:@"plist"] != nil;
    check([[b bundleIdentifier] isEqualToString:@"com.apple.AccessibilitySettings"], "settings_bundle_identifier", nil);
    check(resources, "settings_resource_specifier_plists",
          @"3GS resources; copied from Stephen's vot/3gs_3.1.3 by scripts/stage_m3_resources.sh");
    /* As on the 3GS, the bundle exports no symbols, so accessibilitySettingLocalizedStringForKey is reached
     * through -[AccessibilitySettingsController voiceOverTouchEnabled:] (an alloc'd, uninitialised instance:
     * the getter touches no ivars), which looks up ON/OFF in Accessibility.strings. */
    check(dlsym(RTLD_DEFAULT, "accessibilitySettingLocalizedStringForKey") == NULL, "settings_bundle_exports_nothing_like_3gs", nil);
    NSString *onOff = principal != Nil ? call_id1([principal alloc], "voiceOverTouchEnabled:", nil) : nil;
    NSString *raw = _AXSVoiceOverTouchEnabled() ? @"ON" : @"OFF";
    info([NSString stringWithFormat:@"voiceOverTouchEnabled: -> %@ (key %@)", onOff, raw]);
    check([onOff length] != 0 && ![onOff isEqualToString:raw], "settings_localized_string_lookup",
          [NSString stringWithFormat:@"%@ -> %@", raw, onOff]);
}

static int run_settings_ui(void) {
    NSBundle *b = [NSBundle bundleWithPath:@SETTINGS_BUNDLE_PATH];
    if (![b load]) {
        check(0, "settings_ui_bundle_load", nil);
        return g_fails;
    }
    Class principal = [b principalClass];
    id controller = ((id (*)(id, SEL, CGSize))(void *)objc_msgSend)([principal alloc], @selector(initForContentSize:), CGSizeMake(320.0f, 460.0f));
    NSArray *specifiers = call_id(controller, "specifiers");
    NSUInteger count = [specifiers count];
    int zoomFound = 0;
    for (NSUInteger i = 0; i < count; i++) {
        id spec = [specifiers objectAtIndex:i];
        NSString *name = call_id(spec, "name");
        NSString *ident = call_id(spec, "identifier");
        info([NSString stringWithFormat:@"specifier[%u] name=%@ id=%@", (unsigned)i, name, ident]);
        if ([name rangeOfString:@"Zoom"].location != NSNotFound || [ident rangeOfString:@"ZOOM"].location != NSNotFound) {
            zoomFound = 1;
        }
    }
    check(controller != nil && count > 0, "settings_ui_controller_specifiers",
          [NSString stringWithFormat:@"count=%u", (unsigned)count]);
    check(!zoomFound, "settings_ui_zoom_row_hidden", nil);
    return g_fails;
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    printf("test_m3 (VOT2G Milestone 3) pid=%d uid=%d\n", (int)getpid(), (int)geteuid());
    fflush(NULL);

    if (argc > 1 && strcmp(argv[1], "--settings-ui") == 0) {
        run_settings_ui();
    } else {
        test_element_storage();
        test_ivars_and_symbols();
        test_safe_category();
        test_server_start();
        test_server_callbacks();
        test_observers_hit_test_finger();
        test_start_server_and_nsbundle_hook();
        test_loader_bundle();
        test_settings_bundle();
    }

    printf("test_m3 done: fails=%d\n", g_fails);
    fflush(NULL);
    [pool release];
    return g_fails;
}
