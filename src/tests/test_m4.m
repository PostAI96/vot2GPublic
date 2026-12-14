/* VOT2G Milestone 4 on-device test: the vot output pipeline and bootstrap pieces, silently.
 *
 * Built from the same sources as vot (everything but VOTMain.m). Copy it into
 * /System/Library/CoreServices/VoiceOverTouch.app/ and run it from there, so +[NSBundle mainBundle]
 * is VoiceOverTouch.app and the localized strings and sounds resolve as they do for vot.
 * Nothing is spoken or played: the fake workspace has speech and sound muted, and VOTSound is
 * only loaded. The one cross-process step is a single AX attribute query to SpringBoard's
 * system-wide server (what vot does before its greeting); skip it with --no-ax.
 *
 * Milestone 5 (scripts/m5/build_vot.sh builds it as build/m5/test_m4 with the M5 sources) adds offline
 * checks of the navigation classes: their layout on the 2G runtime, a synthetic GS hand event, the
 * word ranges, the scrubber's markers and the practice-mode strings (all silent, no AX query).
 *
 * Prints PASS:/FAIL:/INFO: lines, ends with "test_m4 done: fails=N"; exit status = N. */
#include "VOTInternal.h"

extern int strcmp(const char *a, const char *b);
extern int access(const char *path, int mode);
extern int fflush(void *stream);
extern Class objc_getClass(const char *name);
extern size_t class_getInstanceSize(Class cls);
extern id class_createInstance(Class cls, size_t extraBytes);
typedef struct objc_ivar *Ivar;
extern Ivar class_getInstanceVariable(Class cls, const char *name);
extern ptrdiff_t ivar_getOffset(Ivar ivar);

@interface NSBundle (VOTTestM4)
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext inDirectory:(NSString *)subpath;
@end

static int g_fails = 0;
static BOOL g_skipAX = NO;
static BOOL g_skipTTS = NO;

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
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static long ivar_offset(const char *cls, const char *ivar) {
    Class c = objc_getClass(cls);
    Ivar v = (c != Nil) ? class_getInstanceVariable(c, ivar) : NULL;
    return (v != NULL) ? (long)ivar_getOffset(v) : -1;
}

/* ---- class layout on the 2G runtime vs the 3GS (analysis/headers_3gs/vot.h) ---- */

typedef struct { const char *cls; unsigned size; const char *ivar; long offset; } VOTLayout;

static void test_layouts(void) {
    static const VOTLayout layouts[] = {
        { "VOTOutputRequest", 24, "_language", 0x14 },
        { "VOTOutputAction", 44, "_outputRequest", 0x28 },
        { "VOTOutputAction", 44, "_outputActionID", 0x20 },
        { "VOTOutputComponent", 12, "_currentOutputActionID", 0x4 },
        { "VOTOutputManager", 32, "_cachedRate", 0x1c },
        { "VOTOutputRequestRunner", 20, "_currentActions", 0x10 },
        { "VOTConfiguration", 4, NULL, 0 },
        { "VOTOutputTextComponent", 12, NULL, 0 },
        { "VOTSound", 28, "_owner", 0x18 },
        { "VOTEvent", 40, "_fingerCount", 0x24 },
        { "VOTOutputSoundComponent", 20, "_volume", 0x10 },
        { "VOTOutputSpeechComponent", 58, "_isPaused", 0x39 },
        { "VOTOutputSpeechComponent", 58, "_languageExceptions", 0x34 },
        { "VOTSpringBoardConnection", 8, "_sbPort", 0x4 },
        { "VOTDisplayManager", 24, "_cursorFrame", 0x8 },
        { "VOTGestureFactory", 2292, NULL, 0 },
        { "VOTWorkspace", 143, "_retryState", 0x34 },
        { "VOTWorkspace", 143, "_tapHoldTimer", 0x4c },
        { "VOTWorkspace", 143, "_typingFeedback", 0x64 },
        { "VOTWorkspace", 143, "_lastLockButtonPress", 0x78 },
        { "VOTWorkspace", 143, "_vtwFlags", 0x80 },
        { "SCRCUIElement", 17, "_isValid", 0x10 },
        { "VOTElement", 8, "_uiElement", 0x4 },
    };
    int ok = 1;
    NSMutableString *bad = [NSMutableString string];
    for (unsigned i = 0; i < sizeof(layouts) / sizeof(layouts[0]); i++) {
        Class c = objc_getClass(layouts[i].cls);
        unsigned size = (c != Nil) ? (unsigned)class_getInstanceSize(c) : 0;
        long offset = (layouts[i].ivar != NULL) ? ivar_offset(layouts[i].cls, layouts[i].ivar) : 0;
        unsigned aligned = (layouts[i].size + 3) & ~3U;   /* class_getInstanceSize() rounds up to a word */
        if (size != aligned || offset != layouts[i].offset) {
            ok = 0;
            [bad appendFormat:@"%s size %u (3GS %u) %s@0x%lx (3GS 0x%lx); ", layouts[i].cls, size, layouts[i].size,
                              layouts[i].ivar ? layouts[i].ivar : "-", offset, layouts[i].offset];
        }
    }
    check(ok, "instance_sizes_and_ivar_offsets_match_3gs_on_2g_runtime",
          ok ? @"18 classes, 23 ivars (word-aligned sizes; VOTMain is checked statically)" : bad);
}

/* ---- VOTOutputAction / VOTOutputRequest ---- */

static void test_actions(void) {
    VOTOutputAction *speech = [[VOTOutputAction alloc] initWithString:@"VoiceOver on."];
    VOTOutputAction *sound = [[VOTOutputAction alloc] initWithSoundPath:@"Sounds/ScreenChange.aiff"];
    VOTOutputAction *text = [[VOTOutputAction alloc] initWithTextDisplay:@"x"];
    check([speech component] == kVOTOutputComponentSpeech && [speech synchronization] == 1 &&
          [sound component] == kVOTOutputComponentSound && [sound synchronization] == 0 &&
          [text component] == kVOTOutputComponentText && [text synchronization] == 0,
          "action_components_and_synchronization", nil);
    VOTOutputAction *copy = [speech copyWithZone:NULL];
    check([[copy string] isEqualToString:@"VoiceOver on."] && [copy outputActionID] != [speech outputActionID],
          "action_copy_has_new_id", [NSString stringWithFormat:@"%llx vs %llx", [copy outputActionID], [speech outputActionID]]);
    [speech setObject:nil forVariant:kVOTVariantLanguage];
    [speech setObject:@"en-US" forVariant:kVOTVariantLanguage];
    check([[speech objectForVariant:kVOTVariantLanguage] isEqualToString:@"en-US"], "action_variants", nil);
    [copy release];
    [speech release];
    [sound release];
    [text release];
}

static void test_requests(void) {
    VOTOutputRequest *request = [[VOTOutputRequest alloc] init];
    [request addString:@"one"];
    [request addSound:@"Sounds/ScreenChange.aiff"];
    [request setCannotBeInterrupted:YES];
    NSArray *actions = [request outputActions];
    check([actions count] == 2 && [request cannotBeInterrupted] &&
          [[actions objectAtIndex:0] objectForVariant:kVOTVariantCannotBeInterrupted] == (id)kCFBooleanTrue &&
          [[actions objectAtIndex:1] objectForVariant:kVOTVariantCannotBeInterrupted] == (id)kCFBooleanTrue &&
          [[actions objectAtIndex:0] outputRequest] == request,
          "request_add_and_cannot_be_interrupted", [request description]);
    [request release];

    /* breakWords: chunks of at most 40 characters split at whitespace */
    request = [[VOTOutputRequest alloc] init];
    NSString *longText = @"The quick brown fox jumps over the lazy dog and keeps running far away";
    [request addString:longText breakWords:YES withLanguage:nil];
    NSMutableString *joined = [NSMutableString string];
    BOOL short40 = YES;
    for (VOTOutputAction *a in [request outputActions]) {
        if ([[a string] length] > 41) {
            short40 = NO;
        }
        if ([joined length] != 0) {
            [joined appendString:@" "];
        }
        [joined appendString:[a string]];
    }
    check([[request outputActions] count] == 2 && short40 && [joined isEqualToString:longText],
          "request_break_words_at_whitespace", [request description]);
    [request release];

    /* the VOT2G fix: one >40-character word is one action, not two */
    request = [[VOTOutputRequest alloc] init];
    [request addString:@"Supercalifragilisticexpialidocious-and-more-words" breakWords:YES withLanguage:nil];
    check([[request outputActions] count] == 1, "request_break_words_long_word_not_repeated",
          [NSString stringWithFormat:@"%u actions", (unsigned)[[request outputActions] count]]);
    [request release];

    /* attributed runs: a UIAccessibilityTokenNumber run becomes variant 0x1b. iPhone OS 3.1.3 has
     * no NSAttributedString (3.2 added it); attributed AX text arrives as AXRuntime's
     * AXAttributedString, an NSString subclass, which is what vot gets. */
    AXAttributedString *attributed = [[AXAttributedString alloc] initWithString:@"call 5551234 now"];
    [attributed setAttribute:(id)kCFBooleanTrue forKey:(NSString *)UIAccessibilityTokenNumber withRange:NSMakeRange(5, 7)];
    request = [[VOTOutputRequest alloc] init];
    [request addAttributedString:attributed];
    actions = [request outputActions];
    check([actions count] == 3 && [[[actions objectAtIndex:1] string] isEqualToString:@"5551234"] &&
          [[actions objectAtIndex:1] objectForVariant:kVOTVariantNumber] == (id)kCFBooleanTrue &&
          [[actions objectAtIndex:0] objectForVariant:kVOTVariantNumber] == nil,
          "request_attributed_string_token_variants", [request description]);
    [request release];
    [attributed release];
}

/* ---- resources through the main bundle ---- */

static void test_resources(void) {
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
    if (![bundlePath hasSuffix:@"VoiceOverTouch.app"]) {
        info([NSString stringWithFormat:@"main bundle is %@, not VoiceOverTouch.app: resource checks skipped", bundlePath]);
        return;
    }
    NSString *on = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"welcome.message", nil);
    NSString *off = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"voiceover.off", nil);
    NSString *missing = VOTLocalizedStringForOptionalKey(kVOTLocalizedStringsTable, @"vot2g.no.such.key", nil);
    check([on isEqualToString:@"VoiceOver on."] && [off isEqualToString:@"VoiceOver off."] && missing == nil,
          "localized_greeting_strings", [NSString stringWithFormat:@"welcome.message=%@ voiceover.off=%@ missing=%@", on, off, missing]);
    NSString *duration = VOTFormatTimeDuration(75);
    check([duration length] != 0 && [duration rangeOfString:@"75"].location == NSNotFound, "format_time_duration",
          [NSString stringWithFormat:@"75 s -> %@, 1 s -> %@, 7322 s -> %@", duration, VOTFormatTimeDuration(1), VOTFormatTimeDuration(7322)]);
    VOTSound *sound = [[VOTSound alloc] initWithSoundPath:@"Sounds/ScreenChange.aiff"];
    VOTSound *none = [[VOTSound alloc] initWithSoundPath:@"Sounds/VOT2GNoSuchSound.aiff"];
    unsigned int soundID = (sound != nil) ? *(unsigned int *)((char *)sound + 0x10) : 0;
    check(sound != nil && soundID != 0 && none == nil, "sound_loads_from_app_bundle",
          [NSString stringWithFormat:@"SystemSoundID=%u (not played)", soundID]);
    [sound release];
    unsigned found = 0;
    NSArray *names = [NSArray arrayWithObjects:@"Alert", @"BubbleAppear", @"BubbleDisappear", @"Drill", @"ElementBorder",
                      @"ElementCenter", @"EmptySpace", @"InsertionPoint", @"Reorder", @"RotorLeft", @"RotorRight",
                      @"ScreenChange", @"ScrollPage", @"Select", @"Volume", @"WebPageLoaded-Alternate", @"WebPageLoaded",
                      @"WrapBack-Louder", @"WrapBack", @"WrapBoundary-Alternate", @"WrapBoundary", @"WrapForward-Louder",
                      @"WrapForward", nil];
    for (NSString *name in names) {
        if ([[NSBundle mainBundle] pathForResource:name ofType:@"aiff" inDirectory:@"Sounds"] != nil) {
            found++;
        }
    }
    check(found == 23, "all_23_sounds_present", [NSString stringWithFormat:@"%u/23", found]);
    NSArray *plists = [NSArray arrayWithObjects:@"VOTEmojiCharacters", @"VOTLanguageExceptions", @"VOTLanguageToLocale",
                       @"VOTOutputTextProcessing", nil];
    unsigned plistCount = 0;
    for (NSString *name in plists) {
        if ([[NSBundle mainBundle] pathForResource:name ofType:@"plist"] != nil) {
            plistCount++;
        }
    }
    check(plistCount == 4, "vot_plists_present", [NSString stringWithFormat:@"%u/4", plistCount]);
}

/* ---- the speech component's text processing (-preprocessAction:, nothing is spoken) ---- */

static NSString *visible(NSString *string) {
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < [string length]; i++) {
        unichar c = [string characterAtIndex:i];
        if (c == 0x1b) {
            [out appendString:@"<ESC>"];
        } else if (c == '\n') {
            [out appendString:@"<NL>"];
        } else if (c < 0x20 || c > 0x7e) {
            [out appendFormat:@"<U+%04X>", (unsigned)c];
        } else {
            [out appendFormat:@"%C", c];
        }
    }
    return out;
}

static NSString *processed(NSString *text, int variant) {
    VOTOutputSpeechComponent *speech = [[VOTOutputManager outputManager] componentForType:kVOTOutputComponentSpeech];
    VOTOutputAction *action = [[VOTOutputAction alloc] initWithString:text];
    if (variant != 0) {
        [action setObject:(id)kCFBooleanTrue forVariant:variant];
    }
    [speech preprocessAction:action];
    NSString *result = [[[action string] copyWithZone:NULL] autorelease];
    [action release];
    return result;
}

static void test_text_processing(void) {
    if (![[[NSBundle mainBundle] bundlePath] hasSuffix:@"VoiceOverTouch.app"]) {
        info(@"main bundle is not VoiceOverTouch.app: text processing skipped");
        return;
    }
    struct { NSString *text; int variant; const char *what; } samples[] = {
        { @"VoiceOver on.", 0, "greeting" },
        { @"VoiceOver off.", 0, "goodbye" },
        { @"Hello, world. Bye", 0, "commas and periods" },
        { @"Call 555-1234 now", 0, "telephone in text" },
        { @"5035551234", kVOTVariantPhoneNumber, "phone-number token" },
        { @"03:25", kVOTVariantDurationMMSS, "MM:SS duration token" },
        { @"10.30", kVOTVariantClockTime, "clock time with a dot" },
        { @"192.168.1.20", 0, "IPv4 address" },
        { @"a [[x]] b", 0, "embedded TTS command split" },
        { @"#", 0, "one symbol" },
        { @"a", 0, "one letter" },
    };
    int ok = 1;
    for (unsigned i = 0; i < sizeof(samples) / sizeof(samples[0]); i++) {
        NSString *result = processed(samples[i].text, samples[i].variant);
        info([NSString stringWithFormat:@"text %-28s \"%@\" -> \"%@\"", samples[i].what, samples[i].text, visible(result)]);
        if ([result length] == 0) {
            ok = 0;
        }
    }
    NSString *greeting = processed(@"VoiceOver on.", 0);
    check(ok && [greeting hasPrefix:@"VoiceOver on"] && ![greeting isEqualToString:@"VoiceOver on."],
          "speech_text_processing_runs", @"see the INFO lines; the 3GS turns a final period into a pause command");
}

/* ---- does voiced honour the pause escape the text processing inserts? (to a file, silent) ---- */

@interface VOTTestTTSDelegate : NSObject <VSSpeechSynthesizerDelegate> {
@public
    volatile int done;
    BOOL finishedOK;
}
@end

@implementation VOTTestTTSDelegate
- (void)speechSynthesizer:(VSSpeechSynthesizer *)sender didFinishSpeaking:(BOOL)finished withError:(NSError *)error {
    (void)sender; (void)error;
    finishedOK = finished;
    done = 1;
}
@end

extern int remove(const char *path);
extern size_t fread(void *ptr, size_t size, size_t nmemb, FILE *stream);
extern int fseek(FILE *stream, long offset, int whence);
extern long ftell(FILE *stream);

/* Synthesizes text to a 16 kHz 16-bit WAV with Samantha; returns its length in seconds (or -1)
 * and the length of the silence at its end. */
static double tts_seconds(NSString *text, const char *path, double *trailingSilence) {
    VSSpeechSynthesizer *synth = [[VSSpeechSynthesizer alloc] init];
    VOTTestTTSDelegate *delegate = [[VOTTestTTSDelegate alloc] init];
    [synth setDelegate:delegate];
    remove(path);
    NSError *error = [synth startSpeakingString:text toURL:[NSURL fileURLWithPath:[NSString stringWithUTF8String:path]]];
    double start = CFAbsoluteTimeGetCurrent();
    while (error == nil && !delegate->done && CFAbsoluteTimeGetCurrent() - start < 20.0) {
        spin_runloop(0.05);
    }
    double seconds = -1.0;
    *trailingSilence = 0.0;
    FILE *fp = fopen(path, "rb");
    if (fp != NULL && delegate->done && delegate->finishedOK) {
        fseek(fp, 0, 2);
        long size = ftell(fp);
        long samples = (size - 44) / 2;
        seconds = samples / 16000.0;
        long quiet = 0;
        int16_t buffer[512];
        fseek(fp, 44, 0);
        size_t n;
        while ((n = fread(buffer, sizeof(int16_t), 512, fp)) > 0) {
            for (size_t i = 0; i < n; i++) {
                int v = buffer[i] < 0 ? -buffer[i] : buffer[i];
                quiet = (v < 300) ? quiet + 1 : 0;
            }
        }
        *trailingSilence = quiet / 16000.0;
    }
    if (fp != NULL) {
        fclose(fp);
    }
    remove(path);
    [synth release];
    [delegate release];
    return seconds;
}

static void test_tts_pause_escape(void) {
    if (g_skipTTS) {
        info(@"--no-tts: synthesis check skipped");
        return;
    }
    NSString *escaped = [NSString stringWithFormat:@"VoiceOver on%C\\pause=400\\", (unichar)0x1b];
    double silentPlain = 0, silentEscaped = 0, silentLiteral = 0;
    double plain = tts_seconds(@"VoiceOver on", "/tmp/vot2g_tts_plain.wav", &silentPlain);
    double withEscape = tts_seconds(escaped, "/tmp/vot2g_tts_escape.wav", &silentEscaped);
    double literal = tts_seconds(@"VoiceOver on backslash pause equals four hundred backslash", "/tmp/vot2g_tts_literal.wav", &silentLiteral);
    info([NSString stringWithFormat:@"Samantha to file: \"VoiceOver on\" %.2f s (%.2f s silent at the end); with <ESC>\\pause=400\\ %.2f s (%.2f s); "
                                    @"the escape spelled out as words %.2f s", plain, silentPlain, withEscape, silentEscaped, literal]);
    check(plain > 0 && withEscape > 0 && literal > 0 && withEscape < literal - 0.5 && withEscape > plain + 0.2,
          "voiced_honours_the_pause_escape", @"the escaped greeting is the plain one plus a pause, not words");
}

/* ---- SpringBoard connection without SpringBoard.axbundle ---- */

static void test_springboard_connection(void) {
    VOTSpringBoardConnection *connection = [VOTSpringBoardConnection defaultConnection];
    double start = CFAbsoluteTimeGetCurrent();
    [connection setSpringBoardCaptureMode:1];
    [connection showSpringBoardVOConfirmation:NO];
    double elapsed = CFAbsoluteTimeGetCurrent() - start;
    mach_port_t service = MACH_PORT_NULL;
    kern_return_t kr = bootstrap_look_up(bootstrap_port, "com.apple.SpringBoard.VOT", &service);
    info([NSString stringWithFormat:@"bootstrap_look_up(com.apple.SpringBoard.VOT) = 0x%x (SpringBoard.axbundle registers it, Milestone 5)", kr]);
    if (access("/System/Library/AccessibilityBundles/SpringBoard.axbundle/SpringBoard", 0) == 0) {
        /* Milestone 5: SpringBoard.axbundle serves com.apple.SpringBoard.VOT, so vot registers. */
        check(connection != nil && kr == 0 && [connection _sbPort] != nil && elapsed < 2.0,
              "springboard_connection_registers_with_axbundle",
              [NSString stringWithFormat:@"two posts in %.3f s, port %@", elapsed, [connection _sbPort]]);
    } else {
        check(connection != nil && [connection _sbPort] == nil && elapsed < 2.0, "springboard_connection_fails_fast_without_axbundle",
              [NSString stringWithFormat:@"two posts in %.3f s, port %@", elapsed, [connection _sbPort]]);
    }
}

/* ---- the system-wide element (one AX query to SpringBoard) ---- */

static void VOTTestObserverCallback(AXObserverRef observer, AXUIElementRef element, uint32_t notification, CFTypeRef data,
                                    void *refcon) {
    (void)observer; (void)element; (void)notification; (void)data; (void)refcon;
}

/* The raw AX errors vot's start-up meets: one attribute query and the observer registration on the
 * system-wide element, from this process (uid/gid as run). */
static void test_ax_errors(void) {
    AXUIElementRef systemWide = AXUIElementCreateSystemWide();
    CFTypeRef value = NULL;
    AXError queryError = AXUIElementCopyAttributeValue(systemWide, 1002, &value);
    AXObserverRef observer = NULL;
    AXError createError = AXObserverCreate(0, VOTTestObserverCallback, &observer);
    AXError add1000 = (observer != NULL) ? AXObserverAddNotification(observer, systemWide, 1000, NULL) : 1;
    AXError add1016 = (observer != NULL) ? AXObserverAddNotification(observer, systemWide, 1016, NULL) : 1;
    AXError remove1000 = (observer != NULL) ? AXObserverRemoveNotification(observer, systemWide, 1000) : 1;
    AXError remove1016 = (observer != NULL) ? AXObserverRemoveNotification(observer, systemWide, 1016) : 1;
    info([NSString stringWithFormat:@"AX from uid %d gid %d: copy 1002 -> %d (value %@); AXObserverCreate(0) -> %d; "
                                    @"add 1000 -> %d, add 1016 -> %d, remove 1000 -> %d, remove 1016 -> %d",
                                    (int)geteuid(), (int)getegid(), (int)queryError, value, (int)createError,
                                    (int)add1000, (int)add1016, (int)remove1000, (int)remove1016]);
    if (value != NULL) {
        CFRelease(value);
    }
    if (observer != NULL) {
        CFRelease(observer);
    }
    CFRelease(systemWide);
}

static void test_system_wide(VOTWorkspace *workspace) {
    if (g_skipAX) {
        info(@"--no-ax: system-wide AX query skipped");
        return;
    }
    test_ax_errors();
    int before = [workspace _pidForLaunchLabel:@"com.apple.SpringBoard"];
    VOTElement *systemWide = [VOTElement systemWideElement];
    pid_t pid = 0;
    AXError pidError = AXUIElementGetPid([SCRCUIElement systemWideAXUIElement], &pid);
    BOOL sleeping = [systemWide isSystemSleeping];
    int orientation = [systemWide applicationOrientation];
    spin_runloop(0.5);
    int after = [workspace _pidForLaunchLabel:@"com.apple.SpringBoard"];
    /* launch_msg GetJob only answers root, so as mobile the SpringBoard pid is -1 and not compared.
     * Until UIKit.axbundle exists (Milestone 5) SpringBoard runs no AX server, so the query fails
     * with -25204 and reads as "not sleeping", which is what lets vot greet. */
    /* Milestone 5: with SpringBoard's server up the answer is real (1 while the screen is off), and
     * the system-wide element's pid reads 0 (the server answers for SpringBoard itself). */
    BOOL serverUp = (access("/System/Library/AccessibilityBundles/UIKit.axbundle/UIKit", 0) == 0);
    check(systemWide != nil && (serverUp || !sleeping) && (before <= 0 || before == after), "system_wide_element_query_springboard_survives",
          [NSString stringWithFormat:@"server pid=%d (err %d) isSystemSleeping=%d applicationOrientation=%d SpringBoard pid %d -> %d",
                                     (int)pid, (int)pidError, sleeping, orientation, before, after]);
}

/* ---- the output pipeline, speech and sound muted ---- */

@interface VOTTestCompletion : NSObject <VOTOutputRequestCompletionProtocol> {
@public
    volatile int finished;
    VOTOutputRequest *lastRequest;
}
@end

@implementation VOTTestCompletion
- (void)outputRequestFinished:(VOTOutputRequest *)request {
    lastRequest = request;
    finished++;
}
@end

static void test_pipeline(void) {
    VOTOutputManager *manager = [VOTOutputManager outputManager];
    id speech = [manager componentForType:kVOTOutputComponentSpeech];
    id sound = [manager componentForType:kVOTOutputComponentSound];
    id text = [manager componentForType:kVOTOutputComponentText];
    check(manager != nil && [speech isKindOfClass:[VOTOutputSpeechComponent class]] &&
          [sound isKindOfClass:[VOTOutputSoundComponent class]] && [text isKindOfClass:[VOTOutputTextComponent class]],
          "output_manager_components", [NSString stringWithFormat:@"%@ %@ %@", speech, sound, text]);
    float rate = [manager defaultSpeechRate];
    float expected = _AXSVoiceOverTouchSpeakingRate() * 1.8f + 0.7f;
    check(rate > expected - 0.001f && rate < expected + 0.001f, "default_speech_rate_formula",
          [NSString stringWithFormat:@"slider %.3f -> rate %.3f", _AXSVoiceOverTouchSpeakingRate(), rate]);

    /* With speech muted the speech component drops the action without reporting back (3GS
     * -_handlePerformAction: returns early unless variant 0x17 "speak even when muted" is set),
     * so a speech request never finishes; the next request replaces it. */
    VOTTestCompletion *mutedDone = [[VOTTestCompletion alloc] init];
    VOTOutputRequest *muted = [[VOTOutputRequest alloc] init];
    [muted addString:@"VoiceOver on."];
    [muted addCompletionDelegate:mutedDone];
    [muted send];
    double start = CFAbsoluteTimeGetCurrent();
    while (CFAbsoluteTimeGetCurrent() - start < 1.5) {
        spin_runloop(0.05);
    }
    check(mutedDone->finished == 0, "pipeline_muted_speech_is_dropped_like_3gs",
          [NSString stringWithFormat:@"finished=%d after 1.5 s", mutedDone->finished]);

    /* A sound request (asynchronous action; sound muted, so VOTSound -play does nothing)
     * interrupts it and completes. */
    VOTTestCompletion *completion = [[VOTTestCompletion alloc] init];
    VOTOutputRequest *request = [[VOTOutputRequest alloc] init];
    [request addSound:@"Sounds/ScreenChange.aiff"];
    [request addCompletionDelegate:completion];
    start = CFAbsoluteTimeGetCurrent();
    [request send];
    while (completion->finished == 0 && CFAbsoluteTimeGetCurrent() - start < 10.0) {
        spin_runloop(0.05);
    }
    double elapsed = CFAbsoluteTimeGetCurrent() - start;
    check(completion->finished == 1 && completion->lastRequest == request && mutedDone->finished == 0,
          "pipeline_sound_request_interrupts_and_completes",
          [NSString stringWithFormat:@"finished=%d after %.3f s (muted request finished=%d)", completion->finished, elapsed,
                                     mutedDone->finished]);
    [request release];
    [completion release];
    [muted release];
    [mutedDone release];
}

/* ---- Milestone 5 (navigation and gestures), offline: nothing is spoken, no AX query ---- */

static void test_m5_layouts(void) {
    static const VOTLayout layouts[] = {
        { "VOTGestureEvent", 60, "_eventRecordDataLength", 0x38 },
        { "VOTElementManager", 109, "_rotor", 0x54 },
        { "VOTElementManager", 109, "_flags", 0x64 },
        { "VOTRotor", 16, "_currentRotorType", 0xc },
        { "VOTCommandHelper", 40, "_lastCommand", 0x24 },
        { "VOTScrubberMarker", 36, "_elementMarker", 0x20 },
        { "VOTScrubber", 99, "_ignoreSpeakingCallbacks", 0x62 },
        { "VOTScrubber", 99, "_text", 0x24 },
        { "VOTScrubberManager", 48, "_flags", 0x2c },
        { "VOTTesterHelper", 4, NULL, 0 },
    };
    int ok = 1;
    NSMutableString *bad = [NSMutableString string];
    for (unsigned i = 0; i < sizeof(layouts) / sizeof(layouts[0]); i++) {
        Class c = objc_getClass(layouts[i].cls);
        unsigned size = (c != Nil) ? (unsigned)class_getInstanceSize(c) : 0;
        long offset = (layouts[i].ivar != NULL) ? ivar_offset(layouts[i].cls, layouts[i].ivar) : 0;
        unsigned aligned = (layouts[i].size + 3) & ~3U;
        if (size != aligned || offset != layouts[i].offset) {
            ok = 0;
            [bad appendFormat:@"%s size %u (3GS %u) %s@0x%lx (3GS 0x%lx); ", layouts[i].cls, size, layouts[i].size,
                              layouts[i].ivar ? layouts[i].ivar : "-", offset, layouts[i].offset];
        }
    }
    check(ok, "m5_instance_sizes_and_ivar_offsets_match_3gs_on_2g_runtime",
          ok ? @"9 classes, 9 ivars (VOTGestureEvent's ivars follow ScreenReaderCore's SCRCGestureEvent)" : bad);
}

/* A synthetic GS hand event as SpringBoard.axbundle forwards it: two paths, only the first touching. */
static void test_m5_gesture_event(void) {
    char buffer[0x34 + 0x24 + 2 * 0x18];
    memset(buffer, 0, sizeof(buffer));
    VOTGSEventRecord *record = (VOTGSEventRecord *)buffer;
    VOTGSHandInfo *hand = (VOTGSHandInfo *)(buffer + 0x34);
    record->type = 3001;
    record->infoSize = sizeof(buffer) - 0x34;
    record->windowLocation = CGPointMake(10.0f, 20.0f);
    record->flags = 1 << 25;                  /* simulates a press */
    hand->type = 1;
    hand->pathCount = 2;
    hand->paths[0].pathIndex = 3;
    hand->paths[0].pathProximity = 0x02;
    hand->paths[0].pathLocation = CGPointMake(160.0f, 240.0f);
    hand->paths[1].pathIndex = 4;
    hand->paths[1].pathProximity = 0x01;      /* bit 1 clear: not a finger */
    VOTGestureEvent *event = [VOTGestureEvent gestureEventWithGSEventRecord:record];
    SCRCGestureFinger *finger = [event fingerAtIndex:0];
    check(event != nil && [event fingerCount] == 1 && [finger identifier] == 3 && [event eventSimulatesPress] &&
          ![event didFallThruToDevice] && [event eventRecord]->location.x == 10.0f,
          "m5_gesture_event_from_gs_hand_record",
          [NSString stringWithFormat:@"event %p fingers %u id %u simulatesPress %d fellThru %d", event,
                                     [event fingerCount], [finger identifier], (int)[event eventSimulatesPress],
                                     (int)[event didFallThruToDevice]]);
    hand->type = 6;
    VOTGestureEvent *lift = [VOTGestureEvent gestureEventWithGSEventRecord:record];
    hand->type = 3;
    VOTGestureEvent *other = [VOTGestureEvent gestureEventWithGSEventRecord:record];
    record->type = 1000;
    VOTGestureEvent *button = [VOTGestureEvent gestureEventWithGSEventRecord:record];
    check(lift != nil && [lift fingerCount] == 0 && other == nil && button == nil,
          "m5_gesture_event_filters_hand_types_and_buttons", nil);
}

static void test_m5_words(void) {
    NSString *text = @"Hello big world";
    NSRange a = [text wordFromPosition:7 inDirection:1];
    NSRange b = [text wordFromPosition:7 inDirection:2];
    NSRange c = [text wordFromPosition:5 inDirection:1];
    check(a.location == 7 && a.length == 2 && b.location == 5 && b.length == 3 && c.location == 6 && c.length == 3,
          "m5_word_from_position_3gs_ranges",
          [NSString stringWithFormat:@"{%u,%u} {%u,%u} {%u,%u}", (unsigned)a.location, (unsigned)a.length,
                                     (unsigned)b.location, (unsigned)b.length, (unsigned)c.location, (unsigned)c.length]);
}

/* The scrubber's element string and its markers (pure CoreFoundation, no threads). */
static void test_m5_scrubber_markers(void) {
    VOTScrubber *scrubber = class_createInstance([VOTScrubber class], 0);
    CFMutableAttributedStringRef content = CFAttributedStringCreateMutable(NULL, 0);
    CFAttributedStringReplaceString(content, CFRangeMake(0, 0), CFSTR("Hello big world"));
    VOTScrubberMarker *elementMarker = nil;
    CFMutableAttributedStringRef element = [scrubber _createElementWithContent:content context:@"context"
                                                                         marker:&elementMarker];
    VOTScrubberMarker *head = (id)CFAttributedStringGetAttribute(element, 0, CFSTR("votswh"), NULL);
    VOTScrubberMarker *tail = (id)CFAttributedStringGetAttribute(element, 0, CFSTR("votswt"), NULL);
    VOTScrubberMarker *second = [head nextMarker];
    check(elementMarker != nil && [elementMarker type] == 1 && [elementMarker length] == 15 &&
          [head location] == 0 && [head length] == 6 && [second location] == 6 && [[second nextMarker] location] == 10 &&
          [second nextMarker] == tail && [tail length] == 5 && [[tail context] isEqual:@"context"],
          "m5_scrubber_element_and_word_markers",
          [NSString stringWithFormat:@"element %ld, words at %ld/%ld, %ld/%ld, %ld/%ld", [elementMarker length],
                                     [head location], [head length], [second location], [second length],
                                     [tail location], [tail length]]);
    CFRelease(element);
    CFRelease(content);
}

/* VOT2G: the text the rotor's Characters and Words walk for an element
 * (-[VOTScrubberManager _createScrubberAttributeStringForElement:], VOTScrubberText.h). A stand-in
 * answers the four questions the manager asks a VOTElement. */
@interface VOTTestScrubberElement : NSObject {
    NSString *_label;
    NSString *_value;
    unsigned long long _traits;
}
- (id)initWithLabel:(NSString *)label value:(NSString *)value traits:(unsigned long long)traits;
@end

@implementation VOTTestScrubberElement
- (id)initWithLabel:(NSString *)label value:(NSString *)value traits:(unsigned long long)traits {
    self = [super init];
    if (self != nil) {
        _label = [label retain];
        _value = [value retain];
        _traits = traits;
    }
    return self;
}
- (void)dealloc {
    [_label release];
    [_value release];
    [super dealloc];
}
- (id)label { return _label; }
- (id)value { return _value; }
- (unsigned long long)traits { return _traits; }
- (BOOL)doesHaveTraits:(unsigned long long)traits { return (_traits & traits) == traits; }
@end

static void scrubber_text_case(VOTScrubberManager *manager, const char *name, NSString *label, NSString *value,
                               unsigned long long traits, NSString *want) {
    VOTTestScrubberElement *element = [[VOTTestScrubberElement alloc] initWithLabel:label value:value traits:traits];
    CFMutableAttributedStringRef content = [manager _createScrubberAttributeStringForElement:(VOTElement *)element];
    NSString *got = (content != NULL) ? (NSString *)CFAttributedStringGetString(content) : nil;
    check(got != nil && [got isEqualToString:want], name, [NSString stringWithFormat:@"\"%@\"", got]);
    if (content != NULL) {
        CFRelease(content);
    }
    [element release];
}

static void test_m5_scrubber_text(void) {
    VOTScrubberManager *manager = class_createInstance([VOTScrubberManager class], 0);
    scrubber_text_case(manager, "vot2g_scrubber_text_about_model_title_and_value", @"Model", @"MB046LL",
                       kAXStaticTextTrait, @"Model MB046LL");
    scrubber_text_case(manager, "vot2g_scrubber_text_wifi_row_title_and_network", @"Wi-Fi", @"HomeNet",
                       kAXButtonTrait, @"Wi-Fi HomeNet");
    scrubber_text_case(manager, "vot2g_scrubber_text_detail_row_trimmed", @" Auto-Lock ", @" 1 Minute\n",
                       kAXButtonTrait, @"Auto-Lock 1 Minute");
    scrubber_text_case(manager, "vot2g_scrubber_text_title_only_row", @"Wi-Fi Networks", nil, kAXStaticTextTrait,
                       @"Wi-Fi Networks");
    scrubber_text_case(manager, "vot2g_scrubber_text_text_field_value", @"Name", @"iPhone", kAXTextEntryTrait,
                       @"iPhone");
    scrubber_text_case(manager, "vot2g_scrubber_text_header_label_only", @"Section", @"Detail", kAXHeaderTrait,
                       @"Section");
    scrubber_text_case(manager, "vot2g_scrubber_text_value_only", @"", @"42%", kAXStaticTextTrait, @"42%");
    scrubber_text_case(manager, "vot2g_scrubber_text_spacer_skipped", @"", @"", kAXSpacerTrait, @"__SKIP__");
}

/* Practice-mode strings, from VOTLocalizedStrings (needs VoiceOverTouch.app as the main bundle). */
static void test_m5_command_help(void) {
    NSString *command = nil, *gesture = nil;
    [[VOTCommandHelper commandHelper] _stringsForCommand:kVOTCommandNextElement commandString:&command
                                           gestureString:&gesture];
    check(command != nil && gesture != nil && ![command isEqualToString:@"command.help.nextElement"],
          "m5_command_help_strings_for_flick_right",
          [NSString stringWithFormat:@"gesture \"%@\", command \"%@\"", gesture, command]);
}

int main(int argc, const char **argv) {
    void *pool = NSPushAutoreleasePool(NULL);
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--no-ax") == 0) {
            g_skipAX = YES;
        } else if (strcmp(argv[i], "--no-tts") == 0) {
            g_skipTTS = YES;
        }
    }
    printf("test_m4 (VOT2G Milestone 4) pid=%d uid=%d bundle=%s\n", (int)getpid(), (int)geteuid(),
           [[[NSBundle mainBundle] bundlePath] UTF8String]);
    fflush(NULL);

    /* A workspace without -init (which needs accessibility on and starts everything): just the
     * singleton the pipeline consults, with speech and sound muted so nothing is heard. */
    VOTWorkspace *workspace = class_createInstance([VOTWorkspace class], 0);
    [workspace setSpeechMuted:YES];
    [workspace setSoundMuted:YES];
    VOTSharedWorkspace = workspace;
    info([NSString stringWithFormat:@"AXAPIEnabled=%d VoiceOverTouchEnabled=%d UsageConfirmed=%d",
                                    (int)AXAPIEnabled(), (int)_AXSVoiceOverTouchEnabled(), (int)_AXSVoiceOverTouchUsageConfirmed()]);

    test_layouts();
    test_actions();
    test_requests();
    test_resources();
    test_text_processing();
    test_tts_pause_escape();
    test_springboard_connection();
    test_system_wide(workspace);
    test_pipeline();
    test_m5_layouts();
    test_m5_gesture_event();
    test_m5_words();
    test_m5_scrubber_markers();
    test_m5_scrubber_text();
    test_m5_command_help();

    printf("test_m4 done: fails=%d\n", g_fails);
    fflush(NULL);
    NSPopAutoreleasePool(pool);
    return g_fails;
}
