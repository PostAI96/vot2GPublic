#include "vo2g_objc.h"
#include "vo2g_system.h"
#include "VoiceServices.h"

extern int fflush(void *stream);
extern FILE *fopen(const char *filename, const char *mode);
extern int fseek(FILE *stream, long offset, int whence);
extern long ftell(FILE *stream);
extern size_t fread(void *ptr, size_t size, size_t nmemb, FILE *stream);
extern int fclose(FILE *stream);
extern int strcmp(const char *s1, const char *s2);
extern double atof(const char *str);

#ifndef SEEK_SET
#define SEEK_SET 0
#endif
#ifndef SEEK_END
#define SEEK_END 2
#endif

extern NSString *AVController_ActiveAudioRouteAttribute;
extern NSString *AVSystemController_HeadphoneJackIsConnectedAttribute;

@interface AVSystemController : NSObject
+ (id)sharedAVSystemController;
- (id)attributeForKey:(NSString *)key;
- (BOOL)getVolume:(float *)outVolume forCategory:(NSString *)category;
- (BOOL)setVolumeTo:(float)volume forCategory:(NSString *)category;
- (BOOL)getActiveCategoryVolume:(float *)outVolume andName:(NSString **)outName;
- (BOOL)getActiveCategoryMuted:(BOOL *)outMuted;
@end

static int g_fails = 0;

static void check_cond(int ok, const char *label) {
    if (ok) {
        printf("PASS: %s\n", label);
    } else {
        printf("FAIL: %s\n", label);
        g_fails++;
    }
    fflush(NULL);
}

@interface TestSpeechDelegate : NSObject <VSSpeechSynthesizerDelegate> {
@public
    BOOL started;
    BOOL finished;
    BOOL finishedSuccess;
    BOOL paused;
    BOOL continued;
    BOOL capturedLiveRoute;
    NSUInteger markCount;
    NSUInteger lastMarkLoc;
    NSUInteger lastMarkLen;
    NSError *lastError;
    NSString *liveRoute;
    NSString *liveActiveCat;
    float liveActiveVol;
    BOOL liveActiveMuted;
}
- (void)reset;
@end

@implementation TestSpeechDelegate

- (void)reset {
    started = NO;
    finished = NO;
    finishedSuccess = NO;
    paused = NO;
    continued = NO;
    capturedLiveRoute = NO;
    markCount = 0;
    lastMarkLoc = 0;
    lastMarkLen = 0;
    liveActiveVol = -1.0f;
    liveActiveMuted = NO;
    [liveRoute release];
    liveRoute = nil;
    [liveActiveCat release];
    liveActiveCat = nil;
    [lastError release];
    lastError = nil;
}

- (void)dealloc {
    [liveRoute release];
    liveRoute = nil;
    [liveActiveCat release];
    liveActiveCat = nil;
    [lastError release];
    lastError = nil;
    [super dealloc];
}

- (void)speechSynthesizerDidStartSpeaking:(VSSpeechSynthesizer *)sender {
    (void)sender;
    started = YES;
}

- (void)speechSynthesizerDidPauseSpeaking:(VSSpeechSynthesizer *)sender {
    (void)sender;
    paused = YES;
}

- (void)speechSynthesizerDidContinueSpeaking:(VSSpeechSynthesizer *)sender {
    (void)sender;
    continued = YES;
}

- (void)speechSynthesizer:(VSSpeechSynthesizer *)sender didFinishSpeaking:(BOOL)finishedSpeaking withError:(NSError *)error {
    (void)sender;
    finished = YES;
    finishedSuccess = finishedSpeaking;
    [lastError release];
    lastError = [error retain];
    CFRunLoopStop(CFRunLoopGetCurrent());
}

- (void)speechSynthesizer:(VSSpeechSynthesizer *)sender willSpeakRangeOfSpeechString:(NSRange)characterRange {
    (void)sender;
    markCount++;
    lastMarkLoc = characterRange.location;
    lastMarkLen = characterRange.length;
    if (!capturedLiveRoute) {
        capturedLiveRoute = YES;
        AVSystemController *sc = [AVSystemController sharedAVSystemController];
        NSString *r = [sc attributeForKey:AVController_ActiveAudioRouteAttribute];
        NSString *cat = nil;
        float vol = -1.0f;
        BOOL muted = NO;
        [sc getActiveCategoryVolume:&vol andName:&cat];
        [sc getActiveCategoryMuted:&muted];
        liveRoute = [r retain];
        liveActiveCat = [cat retain];
        liveActiveVol = vol;
        liveActiveMuted = muted;
    }
}

@end

static BOOL pump_until_finished(TestSpeechDelegate *del, CFTimeInterval timeoutSec) {
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + timeoutSec;
    while (!del->finished && CFAbsoluteTimeGetCurrent() < deadline) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.2, false);
    }
    return del->finished;
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSString *liveText = @"Hello Stephen. This is Samantha speaking live from your original iPhone speaker.";
    float targetVol = 0.85f;
    BOOL explicitVol = NO;
    for (int i = 1; i + 1 < argc; i++) {
        if (strcmp(argv[i], "--text") == 0) {
            liveText = [NSString stringWithUTF8String:argv[i + 1]];
            i++;
        } else if (strcmp(argv[i], "--volume") == 0) {
            targetVol = (float)atof(argv[i + 1]);
            explicitVol = YES;
            i++;
        }
    }

    printf("test_voiceservices starting...\n");
    fflush(NULL);

    /* 0. Audio route & Celestial volume check / unmute Speaker Audio/Video if muted */
    AVSystemController *sc = [AVSystemController sharedAVSystemController];
    id routeBefore = [sc attributeForKey:AVController_ActiveAudioRouteAttribute];
    id hpBefore = [sc attributeForKey:AVSystemController_HeadphoneJackIsConnectedAttribute];
    BOOL mutedBefore = NO;
    BOOL okMute = [sc getActiveCategoryMuted:&mutedBefore];
    float volAV = -1.0f, volVO = -1.0f, volRing = -1.0f;
    [sc getVolume:&volAV forCategory:@"Audio/Video"];
    [sc getVolume:&volVO forCategory:@"VoiceOver"];
    [sc getVolume:&volRing forCategory:@"Ringtone"];
    NSLog(@"audio before: route=%@ headphone=%@ activeMuted=%d(ok=%d) Audio/Video=%.3f VoiceOver=%.3f Ringtone=%.3f",
          routeBefore, hpBefore, (int)mutedBefore, (int)okMute, volAV, volVO, volRing);

    if (volAV < 0.5f || explicitVol) {
        BOOL s1 = [sc setVolumeTo:targetVol forCategory:@"Audio/Video"];
        BOOL s2 = [sc setVolumeTo:targetVol forCategory:@"VoiceOver"];
        float volAV2 = -1.0f, volVO2 = -1.0f;
        [sc getVolume:&volAV2 forCategory:@"Audio/Video"];
        [sc getVolume:&volVO2 forCategory:@"VoiceOver"];
        NSLog(@"audio adjusted target=%.2f: setAV=%d(->%.3f) setVO=%d(->%.3f) route=%@",
              targetVol, (int)s1, volAV2, (int)s2, volVO2,
              [sc attributeForKey:AVController_ActiveAudioRouteAttribute]);
        volAV = volAV2;
    }
    check_cond(volAV >= 0.5f, "speaker_audio_video_volume_nonzero");

    /* 1. Preferences & available output languages */
    CFStringRef defLang = VSPreferencesCopyDefaultOutputLanguageIdentifierForUserPreferences();
    char defBuf[64] = { 0 };
    if (defLang != NULL) {
        CFStringGetCString(defLang, defBuf, sizeof(defBuf), kCFStringEncodingUTF8);
    }
    NSArray *langs = [VSSpeechSynthesizer availableLanguageCodes];
    NSLog(@"defaultOutputLang=%s availableLanguageCodes=%@", defBuf, langs);
    check_cond(defLang != NULL && CFStringCompare(defLang, CFSTR("en-US"), 0) == kCFCompareEqualTo, "default_output_language_en_US");
    check_cond(langs != nil && [(NSSet *)langs containsObject:@"en-US"], "availableLanguageCodes_contains_en_US");
    if (defLang != NULL) {
        CFRelease(defLang);
    }

    /* 2. Mach service & voices discovery */
    NSArray *voices = [VSSpeechSynthesizer availableVoices];
    NSLog(@"availableVoices=%@", voices);
    check_cond(voices != nil && [voices count] > 0 && [voices containsObject:@"Samantha"], "availableVoices_contains_Samantha");

    /* 3. Offline synthesis to WAV/CAF file + PCM waveform amplitude check */
    VSSpeechSynthesizer *synth = [[VSSpeechSynthesizer alloc] init];
    TestSpeechDelegate *del = [[TestSpeechDelegate alloc] init];
    [synth setDelegate:del];
    [synth setVoice:@"Samantha"];
    [synth setRate:1.0f];
    [synth setPitch:0.5f];
    [synth setVolume:1.0f];

    NSString *cafPath = @"/tmp/vo2g_samantha_test.caf";
    (void)remove([cafPath UTF8String]);
    [del reset];
    NSError *startErr = [synth startSpeakingString:@"Testing Samantha file synthesis on original iPhone."
                                             toURL:[NSURL fileURLWithPath:cafPath]];
    NSLog(@"file synthesis startErr=%@", startErr);
    BOOL doneFile = pump_until_finished(del, 20.0);

    long cafSize = -1;
    uint8_t cafMagic[4] = { 0, 0, 0, 0 };
    int pcmPeak = 0;
    long pcmAvgAbs = 0;
    long pcmSamples = 0;
    FILE *fp = fopen([cafPath UTF8String], "rb");
    if (fp != NULL) {
        fread(cafMagic, 1, 4, fp);
        fseek(fp, 0, SEEK_END);
        cafSize = ftell(fp);
        if (cafSize > 44) {
            fseek(fp, 44, SEEK_SET);
            int16_t sbuf[512];
            long long sumAbs = 0;
            size_t nread = 0;
            while ((nread = fread(sbuf, sizeof(int16_t), 512, fp)) > 0) {
                for (size_t i = 0; i < nread; i++) {
                    int v = (int)sbuf[i];
                    int av = v < 0 ? -v : v;
                    if (av > pcmPeak) pcmPeak = av;
                    sumAbs += av;
                    pcmSamples++;
                }
            }
            if (pcmSamples > 0) {
                pcmAvgAbs = (long)(sumAbs / pcmSamples);
            }
        }
        fclose(fp);
    }
    printf("file synthesis: done=%d started=%d finished=%d ok=%d marks=%u size=%ld magic=%02x%02x%02x%02x samples=%ld peak=%d avgAbs=%ld err=%p\n",
           (int)doneFile, (int)del->started, (int)del->finished, (int)del->finishedSuccess,
           (unsigned)del->markCount, cafSize,
           cafMagic[0], cafMagic[1], cafMagic[2], cafMagic[3],
           pcmSamples, pcmPeak, pcmAvgAbs, (void *)del->lastError);
    fflush(NULL);
    check_cond(startErr == nil && doneFile && del->started && del->finishedSuccess && del->lastError == nil && del->markCount > 0 && cafSize > 4096 && pcmPeak > 1000,
               "file_synthesis_samantha_caf");

    /* 4. Live audible playback on iPhone 2G speaker */
    [del reset];
    [synth setMaintainPersistentConnection:YES];
    NSError *liveErr = [synth startSpeakingString:liveText];
    NSLog(@"live speech startErr=%@ voice=%@ rate=%.2f pitch=%.2f vol=%.2f",
          liveErr, [synth voice], [synth rate], [synth pitch], [synth volume]);
    BOOL doneLive = pump_until_finished(del, 25.0);
    NSLog(@"live speech audio: route=%@ activeCat=%@ activeVol=%.3f activeMuted=%d",
          del->liveRoute, del->liveActiveCat, del->liveActiveVol, (int)del->liveActiveMuted);
    printf("live speech: done=%d started=%d finished=%d ok=%d marks=%u lastMark=(%u,%u) err=%p\n",
           (int)doneLive, (int)del->started, (int)del->finished, (int)del->finishedSuccess,
           (unsigned)del->markCount, (unsigned)del->lastMarkLoc, (unsigned)del->lastMarkLen,
           (void *)del->lastError);
    fflush(NULL);
    check_cond(liveErr == nil && doneLive && del->started && del->finishedSuccess && del->lastError == nil && del->markCount > 0,
               "live_audible_samantha_playback");

    /* 5. Synchronous stop exercise */
    [del reset];
    NSError *stopStartErr = [synth startSpeakingString:@"Stopping this sentence synchronously to verify stop control."];
    CFAbsoluteTime stopWait = CFAbsoluteTimeGetCurrent() + 1.5;
    while (!del->started && !del->finished && CFAbsoluteTimeGetCurrent() < stopWait) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);
    }
    NSError *stopErr = [synth stopSpeakingAtNextBoundary:0 synchronously:YES];
    BOOL stillSpeaking = [synth isSpeaking];
    printf("sync stop: startErr=%p stopErr=%p started=%d finished=%d ok=%d errCode=%ld stillSpeaking=%d\n",
           (void *)stopStartErr, (void *)stopErr, (int)del->started, (int)del->finished,
           (int)del->finishedSuccess, del->lastError ? (long)[del->lastError code] : 0L, (int)stillSpeaking);
    fflush(NULL);
    check_cond(stopStartErr == nil && stopErr == nil && del->finished && !stillSpeaking, "sync_stop_speaking");

    [synth setMaintainPersistentConnection:NO];
    [synth setDelegate:nil];
    [synth release];
    [del release];

    printf("test_voiceservices done: fails=%d\n", g_fails);
    fflush(NULL);
    [pool drain];
    return g_fails == 0 ? 0 : 1;
}
