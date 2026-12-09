/* VOT2G: VoiceOverTouch (vot) for the original iPhone, rewritten for armv6 from the iPhone 3GS
 * iPhone OS 3.1.3 binary (analysis/ghidra/core/vot.c, analysis/headers_3gs/vot.h).
 *
 * Milestone 4 ("vot core talking") covers the bootstrap and the output pipeline:
 * VOTMain, VOTConfiguration, VOTWorkspace (life cycle), VOTOutputRequest, VOTOutputAction,
 * VOTOutputComponent and its speech/sound/text subclasses, VOTOutputManager,
 * VOTOutputRequestRunner, VOTSound, VOTEvent and VOTSpringBoardConnection.
 * Every class keeps the 3GS instance size and ivar offsets (checked by scripts/m4_static_checks.sh).
 *
 * VOTElement and SCRCUIElement are Milestone 5 classes; M4 carries only the few methods the
 * greeting needs (marked "M4 subset"), with the 3GS ivar layout so M5 can fill them in place.
 */
#ifndef VOT_INTERNAL_H
#define VOT_INTERNAL_H

#include "vo2g_objc.h"
#include "vo2g_cf.h"
#include "vo2g_cg.h"
#include "vo2g_system.h"
#include "ScreenReaderCore.h"
#include "AXRuntime.h"
#include "VoiceServices.h"
#include "libAccessibility.h"
#include "VOTFoundation.h"

#define VOT_HIDDEN __attribute__((visibility("hidden")))

/* VOT2G's optional typing modes (VOTTouchTyping.h), each built only when asked for
 * (scripts/m5/build_vot.sh): VOT2G_TOUCH_TYPING=1, the iPad's 3.2 Touch typing; and
 * VOT2G_DIRECT_TOUCH_TYPING=1, Direct Touch Typing, as later iOS versions have it (not in 3.2).
 * VOT2G_TYPING_MODES is the machinery both share (the rotor's Typing mode item, the saved mode, typing
 * on lift). With neither, vot is the exact 3GS 3.1.3 port. */
#ifndef VOT2G_TOUCH_TYPING
#define VOT2G_TOUCH_TYPING 0
#endif
#ifndef VOT2G_DIRECT_TOUCH_TYPING
#define VOT2G_DIRECT_TOUCH_TYPING 0
#endif
#define VOT2G_TYPING_MODES (VOT2G_TOUCH_TYPING || VOT2G_DIRECT_TOUCH_TYPING)
/* VOT2G_SECURE_CHARACTER=1: the iPad's 3.2 secure-field sound (VOT2GSecureCharacter.h), built only
 * when asked for. It needs Touch typing's control-key labels (VOTTouchTyping.h) too, so a secure field
 * still speaks shift, delete and return; VOT2G_CONTROL_KEYS compiles them for either feature. */
#ifndef VOT2G_SECURE_CHARACTER
#define VOT2G_SECURE_CHARACTER 0
#endif
#define VOT2G_CONTROL_KEYS (VOT2G_TOUCH_TYPING || VOT2G_SECURE_CHARACTER)
/* VOT2G_PIEZO_EARCONS=1: every earcon also on the iPod touch 1G's piezo buzzer (VOT2GPiezo.h and .m,
 * docs/piezo-earcons.md), an add-on offered for the iPod1,1 build only, off by default. */
#ifndef VOT2G_PIEZO_EARCONS
#define VOT2G_PIEZO_EARCONS 0
#endif

/* VOT2G's optional Braille Screen Input (VOTBrailleScreenInput.h, docs/bsi-design.md milestone 2),
 * built only with VOT2G_BRAILLE_SCREEN_INPUT=1; on its own or with either typing mode. Without it, vot
 * is the same as before. */
#ifndef VOT2G_BRAILLE_SCREEN_INPUT
#define VOT2G_BRAILLE_SCREEN_INPUT 0
#endif

/* ---- SCRCIndexMap keys of the events that move between the output threads ----
 * (vot is stripped, so these names are VOT2G's; the numbers are the 3GS ones.) */
enum {
    kVOTEventKeyType           = 1,    /* NSNumber: one of the kVOTOutputEvent* below */
    kVOTEventKeyNotification   = 10,   /* NSNumber: kVOTOutputNotification* (with kVOTOutputEventNotification) */
    kVOTEventKeyCompletedAction= 11,   /* VOTOutputAction a component finished (copied to kVOTEventKeyObject) */
    kVOTEventKeyOwner          = 13,   /* the VOTOutputRequestRunner that dispatched the action */
    kVOTEventKeyObject         = 14,   /* VOTOutputRequest or VOTOutputAction */
    kVOTEventKeyLanguage       = 15,   /* NSString language of the request */
    kVOTEventKeyActionSucceeded= 19,   /* NSNumber BOOL: the action ran to completion */
};

/* Values of kVOTEventKeyType. */
enum {
    kVOTOutputEventProcessRequest  = 2,   /* VOTOutputManager: queue a sent request */
    kVOTOutputEventRequestFinished = 3,   /* VOTOutputManager: the runner finished a request */
    kVOTOutputEventProcessActions  = 4,   /* VOTOutputRequestRunner: start a request's actions */
    kVOTOutputEventNotification    = 5,   /* VOTOutputRequestRunner: a component reported back */
    kVOTOutputEventPerformAction   = 6,   /* component: perform one action */
};

/* Values of kVOTEventKeyNotification. */
enum {
    kVOTOutputNotificationActionComplete = 0x12,
    kVOTOutputNotificationRequestStopped = 0x14,
};

/* VOTOutputAction -component */
enum {
    kVOTOutputComponentSpeech = 0,
    kVOTOutputComponentSound  = 1,
    kVOTOutputComponentText   = 2,
};

/* VOTOutputAction variants (-setObject:forVariant:) used by the M4 pipeline. */
enum {
    kVOTVariantTextDisplayDirection = 0x0b,
    kVOTVariantSoundDelegate        = 0x0c,
    kVOTVariantLanguage             = 0x0f,
    kVOTVariantCannotBeInterrupted  = 0x15,
    kVOTVariantPhoneNumber          = 0x19,
    kVOTVariantClockTime            = 0x1a,
    kVOTVariantNumber               = 0x1b,
    kVOTVariantDurationHHMM         = 0x1c,
    kVOTVariantDurationMMSS         = 0x1d,
    kVOTVariantDate                 = 0x1e,
    kVOTVariantPhoneContext         = 0x1f,
};

/* ---- vot globals (the 3GS binary keeps these in __DATA) ---- */
#ifdef __OBJC__
@class VOTWorkspace;
extern VOTWorkspace *VOTSharedWorkspace;
extern NSString *const kVOTLocalizedStringsTable;       /* @"VOTLocalizedStrings" */
#if VOT2G_TYPING_MODES
/* Touch Typing (VOTTouchTyping.h): the iPad's two typing modes (VOT2G's third, Direct Touch Typing,
 * is made from a C string in VOTElementManager.m). Each is also the VOTLocalizedStrings key of
 * the mode's spoken name, and the value kept in vot's TypingMode preference. */
extern NSString *kVOTTypingModeStandard;                /* @"TypingModeStandard" */
extern NSString *kVOTTypingModeTouchTyping;             /* @"TypingModeTouchTyping" */
#endif
extern NSString *const kVOTLocalizedInstructionsTable;  /* @"VOTElementInstructions" */
#endif
extern CGSize VOTMainScreenSize;
extern BOOL SCRCLogMaskFleizach;        /* vot's own log flags (exported by the 3GS vot); off */
extern BOOL SCRCLogMaskScrubberFiller;
extern const int kVOTDefaultRequestRunnerID;      /* 1 */
extern const int kVOTVoiceWPMRateMax;             /* 800 words per minute */
extern const int kVOTVoiceWPMRateMin;             /* 75 */
extern const float kVOTTextToHintTransitionDelay; /* 1.0 */

#ifdef __cplusplus
extern "C" {
#endif
#ifdef __OBJC__
extern NSString *VOTLocalizedStringForOptionalKey(NSString *table, NSString *key, NSString *fallback);
extern NSString *VOTLocalizedStringForCharacter(unsigned int character, NSString *prefix, NSString *table);
extern NSString *VOTFormatTimeDuration(int seconds);
extern NSString *NSStringFromCGRect(CGRect rect);
#endif
extern void VOTInitializeUtilities(void);
/* VOT2G debug trace: while /var/tmp/vot2g-m4-debug exists, appends one line per call to
 * /var/tmp/vot2g-m4-debug.log (the 2G keeps no syslog). Not in the 3GS. */
#define VOT2G_DEBUG_FLAG_PATH "/var/tmp/vot2g-m4-debug"
#define VOT2G_DEBUG_LOG_PATH  "/var/tmp/vot2g-m4-debug.log"
#ifdef __OBJC__
VOT_HIDDEN extern void VOT2GDebugLog(NSString *format, ...);
VOT_HIDDEN extern BOOL VOT2GDebugEnabled(void);   /* the flag file exists (checked once) */
#endif
#if VOT2G_PIEZO_EARCONS
VOT_HIDDEN extern void VOT2GPiezoSetAudioRoute(CFTypeRef route);      /* VOT2GPiezo.m */
VOT_HIDDEN extern void VOT2GPiezoPlaySoundPath(CFStringRef soundPath);
#endif
extern void VOTNormalizePoint(CGPoint *out, CGPoint point);
extern void VOTDenormalizePoint(CGPoint *out, CGPoint point);
#ifdef __cplusplus
}
#endif

#ifdef __OBJC__

@class VOTOutputRequest, VOTOutputAction, VOTElementManager, VOTGestureFactory, SCRCUIElement, VOTElement;

@protocol VOTOutputRequestCompletionProtocol
- (void)outputRequestFinished:(VOTOutputRequest *)request;
@end

/* ---- VOTMain (instanceSize 51) ---- */
@interface VOTMain : SCRCArgumentParser {
    CFRunLoopSourceRef _serverSource;   /* 0x28 */
    BOOL _logMaskSet;                   /* 0x2c */
    BOOL _muteSpeech;                   /* 0x2d */
    BOOL _muteSound;                    /* 0x2e */
    BOOL _hintsEnabled;                 /* 0x2f */
    BOOL _axInspectorEnabled;           /* 0x30 */
    BOOL _testingMode;                  /* 0x31 */
    BOOL _commandHelpEnabled;           /* 0x32 */
}
+ (NSString *)commandPath;
+ (NSString *)versionString;
+ (NSString *)processIdentifier;
- (id)_setAXInspectorEnabled:(id)arg;
- (id)_setCommandHelpEnabled:(id)arg;
- (id)_setLogMask:(id)arg;
- (id)_setMuteSpeech:(id)arg;
- (id)_setMuteSound:(id)arg;
- (id)_setHintsEnabled:(id)arg;
- (id)_setTestMode:(id)arg;
- (void)stop;
- (int)run;
- (void)_registerMachServer;
- (void)dealloc;
- (id)initWithArgc:(int)argc argv:(const char **)argv;
@end

/* ---- VOTOutputRequest (instanceSize 24) ---- */
@interface VOTOutputRequest : NSObject {
    NSMutableArray *_outputActions;     /* 0x04 */
    BOOL _doesNotInterrupt;             /* 0x08 */
    BOOL _sendsToDisplay;               /* 0x09 */
    BOOL _cannotBeInterrupted;          /* 0x0a */
    BOOL _interruptsEverything;         /* 0x0b */
    int _textDisplayDirection;          /* 0x0c */
    id<VOTOutputRequestCompletionProtocol> _completionDelegate; /* 0x10 */
    NSString *_language;                /* 0x14 */
}
- (NSString *)description;
- (BOOL)cannotBeInterrupted;
- (void)setCannotBeInterrupted:(BOOL)flag;
- (BOOL)sendsToDisplay;
- (void)setSendsToDisplay:(BOOL)flag fromDirection:(int)direction;
- (void)addNotificationEvent:(unsigned long)event forDelegate:(id)delegate;
- (void)addSound:(NSString *)soundPath;
- (void)addString:(NSString *)string breakWords:(BOOL)breakWords withLanguage:(NSString *)language;
- (void)addString:(NSString *)string withLanguage:(NSString *)language;
- (void)addString:(NSString *)string;
- (void)addAttributedString:(id)attributedString;
- (BOOL)interruptsEverything;
- (void)setInterruptsEverything:(BOOL)flag;
- (void)setDoesNotInterrupt:(BOOL)flag;
- (BOOL)doesNotInterrupt;
- (NSMutableArray *)outputActions;
- (void)send;
- (NSString *)language;
- (void)setLanguage:(NSString *)language;
- (id<VOTOutputRequestCompletionProtocol>)completionDelegate;
- (void)addCompletionDelegate:(id<VOTOutputRequestCompletionProtocol>)delegate;
- (void)dealloc;
- (id)init;
@end

/* ---- VOTOutputAction (instanceSize 44) ---- */
@interface VOTOutputAction : NSObject <NSCopying> {
    NSString *_string;                  /* 0x04 */
    NSString *_soundPath;               /* 0x08 */
    int _component;                     /* 0x0c */
    BOOL _hasBeenDispatched;            /* 0x10 */
    int _synchronization;               /* 0x14 */
    SCRCIndexMap *_variants;            /* 0x18 */
    BOOL _wasDivided;                   /* 0x1c */
    unsigned long long _outputActionID; /* 0x20 */
    VOTOutputRequest *_outputRequest;   /* 0x28 */
}
+ (unsigned long long)newOutputActionID;
- (VOTOutputRequest *)outputRequest;
- (void)setOutputRequest:(VOTOutputRequest *)request;
- (void)setWasDivided:(BOOL)flag;
- (BOOL)wasDivided;
- (NSString *)description;
- (id)objectForVariant:(int)variant;
- (void)setObject:(id)object forVariant:(int)variant;
- (int)component;
- (void)setSynchronization:(int)synchronization;
- (int)synchronization;
- (void)setHasBeenDispatched:(BOOL)flag;
- (BOOL)hasBeenDispatched;
- (NSString *)string;
- (void)setString:(NSString *)string;
- (NSString *)soundPath;
- (void)_setSoundPath:(NSString *)soundPath;
- (unsigned long long)outputActionID;
- (void)dealloc;
- (id)copyWithZone:(NSZone *)zone;
- (id)initWithTextDisplay:(NSString *)string;
- (id)initWithSoundPath:(NSString *)soundPath;
- (id)initWithString:(NSString *)string;
@end

/* ---- VOTOutputComponent (instanceSize 12) and subclasses ---- */
@interface VOTOutputComponent : NSObject {
    unsigned long long _currentOutputActionID; /* 0x04 */
}
- (void)notifyActionComplete:(SCRCIndexMap *)info;
- (void)handleEvent:(SCRCIndexMap *)event;
- (void)preprocessAction:(VOTOutputAction *)action;
- (void)setCurrentOutputActionID:(unsigned long long)actionID;
- (void)performAction:(VOTOutputAction *)action owner:(id)owner;
@end

@interface VOTOutputTextComponent : VOTOutputComponent
- (void)_handlePerformAction:(SCRCIndexMap *)event;
- (void)handleEvent:(SCRCIndexMap *)event;
@end

@class VOTSound;
@interface VOTOutputSoundComponent : VOTOutputComponent {
    NSMutableDictionary *_cachedSounds; /* 0x0c */
    float _volume;                      /* 0x10 */
}
- (void)sound:(VOTSound *)sound didFinishPlaying:(BOOL)finished;
- (void)playSoundFast:(VOTOutputAction *)action;
- (void)setVolume:(float)volume;
- (void)_handlePerformAction:(SCRCIndexMap *)event;
- (VOTSound *)_findSound:(VOTOutputAction *)action;
- (void)handleEvent:(SCRCIndexMap *)event;
- (void)dealloc;
- (id)init;
@end

@interface VOTOutputSpeechComponent : VOTOutputComponent <VSSpeechSynthesizerDelegate> {
    SCRCThread *_speechThread;          /* 0x0c */
    VSSpeechSynthesizer *_synthesizer;  /* 0x10 */
    SCRCIndexMap *_letterPunctuationTable; /* 0x14 */
    SCRCIndexMap *_wordPunctuationTable;   /* 0x18 */
    NSDictionary *_emojiTable;          /* 0x1c */
    BOOL _userStopped;                  /* 0x20 */
    VOTOutputAction *_currentAction;    /* 0x24 */
    id _currentOwner;                   /* 0x28 */
    NSMutableDictionary *_languageToLangLocale; /* 0x2c */
    NSString *_spokenLanguage;          /* 0x30 */
    SCRCIndexMap *_languageExceptions;  /* 0x34 */
    BOOL _isSpeaking;                   /* 0x38 */
    BOOL _isPaused;                     /* 0x39 */
}
- (BOOL)isSpeaking;
- (BOOL)isPaused;
- (void)stopSpeakingAtBoundary:(int)boundary;
- (void)stopSpeakingAtBoundary:(int)boundary allRequests:(BOOL)allRequests;
- (void)continueSpeaking;
- (void)pauseSpeakingAtBoundary:(int)boundary;
- (void)setRate:(float)rate;
- (float)volume;
- (void)setVolume:(float)volume;
- (id)init;
/* The full 3GS method list is declared in VOTOutputSpeechComponent.m. */
@end

/* ---- VOTOutputManager (instanceSize 32) ---- */
@interface VOTOutputManager : NSObject {
    CFMutableArrayRef _queuedOutputRequests;        /* 0x04 */
    NSMutableArray *_requestRunners;                /* 0x08 */
    SCRCIndexMap *_components;                      /* 0x0c */
    NSLock *_queueLock;                             /* 0x10 */
    BOOL _lastRequestShouldNotBeInterrupted;        /* 0x14 */
    BOOL _requestIsRunning;                         /* 0x15 */
    unsigned int _numberOfRequestSinceLastUninterruptable; /* 0x18 */
    float _cachedRate;                              /* 0x1c */
}
+ (VOTOutputRequest *)createRequest;
+ (VOTOutputManager *)outputManager;
+ (void)initialize;
+ (CFStringRef)copyUnicodeDescriptionStringForCharacter:(int)character;
- (void)playSoundFast:(NSString *)soundPath;
- (void)speakSimpleString:(NSString *)string;
- (float)defaultSpeechRate;
- (BOOL)isSpeaking;
- (BOOL)isPaused;
- (void)stopSpeakingAtBoundary:(int)boundary allRequests:(BOOL)allRequests;
- (void)stopSpeakingAtBoundary:(int)boundary;
- (void)continueSpeaking;
- (void)pauseSpeakingAtBoundary:(int)boundary;
- (void)setRate:(float)rate;
- (void)resetSpeechRate;
- (void)setVolume:(float)volume;
- (void)alterVoiceOverVolume:(BOOL)flag;
- (float)volume;
- (void)updateVolume;
- (void)synchVolumeWithSystem;
- (id)componentForType:(int)type;
- (void)finishedOutputRequest:(VOTOutputRequest *)request;
- (void)_dispatchNextQueuedRequest;
- (void)_handleProcessRequest:(SCRCIndexMap *)event;
- (void)_handleRequestFinished:(SCRCIndexMap *)event;
- (void)handleEvent:(SCRCIndexMap *)event;
- (void)dealloc;
- (id)init;
@end

/* ---- VOTOutputRequestRunner (instanceSize 20) ---- */
@interface VOTOutputRequestRunner : NSObject {
    BOOL _isActive;                     /* 0x04 */
    unsigned int _currentActionIndex;   /* 0x08 */
    VOTOutputRequest *_currentRequest;  /* 0x0c */
    NSArray *_currentActions;           /* 0x10 */
}
- (void)_processActions;
- (void)_handleProcessActions:(SCRCIndexMap *)event;
- (void)_handleNotifications:(SCRCIndexMap *)event;
- (void)handleEvent:(SCRCIndexMap *)event;
- (void)sendNotification:(unsigned long)notification;
- (void)runOutputRequest:(VOTOutputRequest *)request;
- (BOOL)isActive;
- (void)setIsActive:(BOOL)flag;
- (void)dealloc;
@end

/* ---- VOTConfiguration (instanceSize 4) ---- */
@interface VOTConfiguration : NSObject
+ (VOTConfiguration *)rootConfiguration;
+ (void)initialize;
- (void)setPreference:(id)value forKey:(NSString *)key;
- (id)preferenceForKey:(NSString *)key;
@end

/* ---- VOTSound (instanceSize 28) ---- */
@interface VOTSound : NSObject {
    VOTOutputAction *_action;           /* 0x04 */
    void *_audioFileID;                 /* 0x08 AudioFileID */
    void *_audioUnit;                   /* 0x0c AudioComponentInstance */
    unsigned int _soundID;              /* 0x10 SystemSoundID */
    id _delegate;                       /* 0x14 */
    id _owner;                          /* 0x18 */
}
- (void)play;
- (void)_finishedPlaying;
- (VOTOutputAction *)action;
- (void)setAction:(VOTOutputAction *)action;
- (id)owner;
- (void)setOwner:(id)owner;
- (id)delegate;
- (void)setDelegate:(id)delegate;
- (void)dealloc;
- (void)setVolume:(float)volume;
- (id)initWithSoundPath:(NSString *)soundPath;
@end

/* ---- VOTEvent (instanceSize 40) ---- */
@interface VOTEvent : NSObject {
    double _time;                       /* 0x04 */
    int _type;                          /* 0x0c */
    int _command;                       /* 0x10 */
    SCRCIndexMap *_info;                /* 0x14 */
    CGPoint _touchPoint;                /* 0x18 */
    float _touchVelocity;               /* 0x20 */
    unsigned int _fingerCount;          /* 0x24 */
}
+ (VOTEvent *)touchEventWithCommand:(int)command point:(CGPoint)point info:(SCRCIndexMap *)info;
+ (VOTEvent *)simpleEventWithCommand:(int)command info:(SCRCIndexMap *)info;
- (unsigned int)fingerCount;
- (void)setFingerCount:(unsigned int)count;
- (float)touchVelocity;
- (void)setTouchVelocity:(float)velocity;
- (id)objectForIndex:(unsigned long)index;
- (void)setObject:(id)object forIndex:(unsigned long)index;
- (void)setInfo:(SCRCIndexMap *)info;
- (BOOL)isTouchEvent;
- (CGPoint)touchPoint;
- (void)setTouchPoint:(CGPoint)point;
- (int)command;
- (void)setCommand:(int)command;
- (int)type;
- (void)setType:(int)type;
- (double)time;
- (void)dealloc;
- (id)initWithType:(int)type;
@end

/* GraphicsServices' event record as vot sees it (encoding {?=iI{CGPoint}{CGPoint}IQ^viiI*}); the
 * field names are VOT2G's, the layout the 3GS one. Milestone 5 reads it (VOTGestureEvent). */
typedef struct {
    int type;
    unsigned int subtype;
    CGPoint location;
    CGPoint windowLocation;
    unsigned int windowContextId;
    unsigned long long timestamp;
    void *window;
    int flags;
    int senderPID;
    unsigned int infoSize;
    char *info;
} VOTGSEventRecord;
/* The offsets GraphicsServices uses on both devices (2G vs 3GS GS accessors compared,
 * Milestone 5 groundwork); the hand info follows the 0x34-byte header in the event data. */
#define VOT_GS_OFFSET(field) __builtin_offsetof(VOTGSEventRecord, field)
_Static_assert(VOT_GS_OFFSET(location) == 0x08 && VOT_GS_OFFSET(windowLocation) == 0x10, "GSEvent record layout");
_Static_assert(VOT_GS_OFFSET(windowContextId) == 0x18 && VOT_GS_OFFSET(timestamp) == 0x1c, "GSEvent timestamp 4-aligned");
_Static_assert(VOT_GS_OFFSET(window) == 0x24 && VOT_GS_OFFSET(flags) == 0x28 && VOT_GS_OFFSET(senderPID) == 0x2c, "GSEvent record layout");
_Static_assert(VOT_GS_OFFSET(infoSize) == 0x30 && VOT_GS_OFFSET(info) == 0x34, "GSEvent record header is 0x34 bytes");

/* ---- VOTSpringBoardConnection (instanceSize 8) ---- */
@class NSMachPort;
@interface VOTSpringBoardConnection : NSObject {
    NSMachPort *_sbPort;                /* 0x04 */
}
+ (VOTSpringBoardConnection *)defaultConnection;
+ (void)initialize;
- (void)setScreenCurtainEnabled:(BOOL)enabled;
- (void)setAXInspectorInfo:(id)info;
- (void)postFingerLiftAtPoint:(CGPoint)point;
- (void)postFingerDragAtPoint:(CGPoint)point;
- (void)postFingerTouchAtPoint:(CGPoint)point;
- (void)performSimpleTapAtPoint:(CGPoint)point;
- (void)sendUserEventOccurred;
- (void)toggleCallState;
- (void)setSpringBoardCursorFrame:(CGRect)frame;
- (void)springBoardRepostEvent:(VOTGSEventRecord *)eventRecord length:(unsigned long)length;
- (void)setSpringBoardCaptureMode:(int)mode;
- (void)setDeviceOrientation:(int)orientation;
- (void)showSpringBoardVOConfirmation:(BOOL)show;
- (void)setSpringBoardEventLocationOffset:(CGPoint)offset;
- (NSMachPort *)_sbPort;
- (void)informConnectionDied;
- (void)restartConnection;
- (void)dealloc;
@end

/* ---- SCRCUIElement (instanceSize 17), M4 subset ---- */
@interface SCRCUIElement : NSObject {
    AXUIElementRef _axElement;          /* 0x04 */
    unsigned int _cachedRefCount;       /* 0x08 */
    CFMutableDictionaryRef _cachedAttributes; /* 0x0c */
    BOOL _isValid;                      /* 0x10 */
}
+ (void)initialize;
+ (AXUIElementRef)systemWideAXUIElement;
+ (SCRCUIElement *)uiSystemWideApplication;
+ (SCRCUIElement *)uiElementWithAXElement:(AXUIElementRef)element;
- (id)initWithAXElement:(AXUIElementRef)element;
- (void)dealloc;
- (void)_invalidate;
- (void)enableCache;
- (void)disableCache;
- (void)_createCache;
- (void *)_cachedValueForAttribute:(int)attribute;
- (void)updateCache:(int)attribute;
- (id)objectWithAXAttribute:(int)attribute;
- (NSNumber *)numberWithAXAttribute:(int)attribute;
- (BOOL)boolWithAXAttribute:(int)attribute;
@end

/* ---- VOTElement (instanceSize 8), M4 subset ---- */
@interface VOTElement : NSObject {
    SCRCUIElement *_uiElement;          /* 0x04 */
}
+ (VOTElement *)systemWideElement;
- (id)initWithUIElement:(SCRCUIElement *)uiElement;
- (void)dealloc;
- (BOOL)isSystemSleeping;
- (int)applicationOrientation;
@end

/* ---- VOTDisplayManager (instanceSize 24) ---- */
@interface VOTDisplayManager : NSObject {
    NSLock *_lock;                      /* 0x04 */
    CGRect _cursorFrame;                /* 0x08 */
}
+ (VOTDisplayManager *)displayManager;
+ (void)initialize;
- (void)setCursorFrame:(CGRect)frame;
- (void)setCursorFrameForElement:(id)element;
- (void)dealloc;
- (id)init;
@end

/* ---- VOTGestureFactory (instanceSize 2292): an empty SCRCGestureFactory subclass on the 3GS ---- */
@interface VOTGestureFactory : SCRCGestureFactory
@end

/* ---- VOTWorkspace (instanceSize 143) ---- */
typedef struct {
    unsigned int count;                 /* +0x00 */
    double delay;                       /* +0x04 */
    double lastTime;                    /* +0x0c */
    BOOL connected;                     /* +0x14 */
} VOTRetryState;

typedef struct {
    BOOL isRunLoopEnabled;              /* +0 */
    BOOL isDown;
    BOOL previousEventWasUp;
    BOOL elementCenterSoundPlaying;
    BOOL usesDoubleTap;                 /* +4 */
    BOOL playsSoundForElementCenter;
    BOOL speakAutocorrectionsEnabled;
    BOOL tapAndHoldMode;
    BOOL homeButtonHeld;                /* +8 */
    BOOL rotating;
    BOOL voiceOverConfirmed;            /* +10 */
    BOOL ringerSwitchSilent;
    BOOL audioIsRoutedToSpeaker;        /* +12 */
    BOOL firedScrollStatus;
    BOOL testingMode;                   /* +14 */
} VOTWorkspaceFlags;

@interface VOTWorkspace : NSObject <VOTOutputRequestCompletionProtocol> {
    VOTGestureFactory *_gestureFactory; /* 0x04 */
    int _state;                         /* 0x08 */
    int _direction;                     /* 0x0c */
    BOOL _lastEventSimulatesPress;      /* 0x10 */
    int _rotorSoundZone;                /* 0x14 */
    int _continuityZone;                /* 0x18 */
    float _travelDistance;              /* 0x1c */
    VOTElementManager *_elementManager; /* 0x20 */
    double _lastEchoTime;               /* 0x24 */
    CFRunLoopRef _runLoop;              /* 0x2c */
    AXObserverRef _axEventObserver;     /* 0x30 */
    VOTRetryState _retryState;          /* 0x34 */
    SCRCTargetSelectorTimer *_tapHoldTimer;      /* 0x4c */
    SCRCTargetSelectorTimer *_scrollStatusTimer; /* 0x50 */
    CGPoint _tapHoldOffset;             /* 0x54 */
    BOOL _soundMuted;                   /* 0x5c */
    BOOL _speechMuted;                  /* 0x5d */
    BOOL _voiceOverMuted;               /* 0x5e */
    BOOL _hintsEnabled;                 /* 0x5f */
    BOOL _AXInspectorEnabled;           /* 0x60 */
    int _typingFeedback;                /* 0x64 */
    VOTOutputRequest *_completionRequest; /* 0x68 */
    unsigned int _fingerCount;          /* 0x6c */
    int _orientation;                   /* 0x70 */
    int _lockButtonPressCount;          /* 0x74 */
    double _lastLockButtonPress;        /* 0x78 */
    VOTWorkspaceFlags _vtwFlags;        /* 0x80 */
}
- (void)setSpeechMuted:(BOOL)flag;
- (void)setSoundMuted:(BOOL)flag;
- (BOOL)soundMuted;
- (BOOL)voiceOverMuted;
- (void)setHintsEnabled:(BOOL)flag;
- (BOOL)hintsEnabled;
- (void)setAXInspectorEnabled:(BOOL)flag;
- (BOOL)AXInspectorEnabled;
- (void)setTypingFeedback:(int)feedback;
- (int)typingFeedback;
- (double)lastLockButtonPressTime;
- (BOOL)isRingerSwitchSilent;
- (BOOL)isAudioRoutedToSpeaker;
- (BOOL)tapAndHoldMode;
- (void)_activeAudioRouteChanged:(NSNotification *)notification;
- (void)rotateDeviceOrientation:(BOOL)clockwise;
- (void)resetOrientation;
- (void)_setDeviceOrientation:(int)orientation;
- (void)_handleOrientationChangedNotification:(CFDataRef)data;
- (CGPoint)fingerPosition;
- (void)_handleGSEventWithData:(id)data;
- (void)_cancelTapAndHold;
- (void)_scrollStatusFired;
- (void)_updateRingerSwitchStatus;
- (BOOL)speechMuted;
- (BOOL)testingMode;
- (void)setTestingMode:(BOOL)flag;
- (int)deviceOrientation;
- (BOOL)speakAutocorrectionsEnabled;
- (void)_speakCorrectionsChanged;
- (void)_languageChanged;
- (unsigned int)fingerCount;
- (BOOL)isHomeButtonBeingHeld;
- (void)_springBoardReturn;
- (void)_selfDestruct;
- (int)_pidForLaunchLabel:(NSString *)label;
- (void)setVoiceOverMuted:(BOOL)flag;
- (void)_processIdle;
- (VOTElementManager *)_elementManager;
- (void)preferencesSpeechRateChange:(id)arg;
- (void)preferencesSpeakHintsChange:(id)arg;
- (void)preferencesTypingFeedbackChange:(id)arg;
- (void)_voiceOverTouchEnabledChange;
- (void)_voiceOverUsageConfirmed;
- (void)_checkVoiceOverWasConfirmed;
- (void)_showConfirmPanel;
- (BOOL)_voiceOverIsConfirmed;
- (void)stop;
- (void)outputRequestFinished:(VOTOutputRequest *)request;
- (void)_stopRunLoop;
- (void)run;
- (long)_registerForAXNotifications:(BOOL)registering;
- (void)_sendGreetingMessage;
- (void)_registerForGSEvents;
- (BOOL)isVoiceOverTouchPreferenceEnabled;
- (BOOL)isAccessibilityEnabled;
- (void)_systemWideServerDied;
- (BOOL)isSystemWideServerAlive;
- (void)dealloc;
- (void)_initialize;
- (id)init;
@end

/* ==== Milestone 5: navigation and gestures ==== */

/* GraphicsServices' hand (touch) info, which follows the 0x34-byte record header in a GS event
 * (encoding {?=iSSffffffCC[0{?=CCCff{CGPoint}^v}]}); vot reads only the type, the path count and,
 * per path, the index, the proximity flags and the location. Field names are VOT2G's. */
typedef struct {
    unsigned char pathIndex;            /* +0x00: vot uses it as the finger identifier */
    unsigned char pathIdentity;         /* +0x01 */
    unsigned char pathProximity;        /* +0x02: bit 1 = finger on the surface */
    float pathPressure;                 /* +0x04 */
    float pathMajorRadius;              /* +0x08 */
    CGPoint pathLocation;               /* +0x0c: screen points */
    void *pathWindow;                   /* +0x14 */
} VOTGSPathInfo;
typedef struct {
    int type;                           /* +0x00: 1, 2, 5 or 6 for VoiceOver (6 adds no fingers) */
    unsigned short deltaX;              /* +0x04 */
    unsigned short deltaY;              /* +0x06 */
    float f08, f0c, f10, f14, f18, f1c; /* +0x08 */
    unsigned char unknown20;            /* +0x20 */
    unsigned char pathCount;            /* +0x21 */
    VOTGSPathInfo paths[0];             /* +0x24 */
} VOTGSHandInfo;
_Static_assert(sizeof(VOTGSPathInfo) == 0x18 && __builtin_offsetof(VOTGSPathInfo, pathLocation) == 0x0c, "GS path info");
_Static_assert(__builtin_offsetof(VOTGSHandInfo, pathCount) == 0x21 && __builtin_offsetof(VOTGSHandInfo, paths) == 0x24, "GS hand info");

/* VOTEvent commands (the numbers are the 3GS ones; names VOT2G's, from the handlers they reach). */
enum {
    kVOTCommandIdle               = 1,
    kVOTCommandTracking           = 2,    /* a finger moving over the screen */
    kVOTCommandSimulatedPress     = 3,    /* the touch fell through to the device */
    kVOTCommandTapAndHold         = 4,
    kVOTCommandPreviousElement    = 5,    /* flick left */
    kVOTCommandNextElement        = 6,    /* flick right */
    kVOTCommandIncreaseVolume     = 7,
    kVOTCommandDecreaseVolume     = 8,
    kVOTCommandRotateLeft         = 9,
    kVOTCommandRotateRight        = 10,
    kVOTCommandCancelSpeaking     = 11,
    kVOTCommandContinueSpeaking   = 12,
    kVOTCommandPauseSpeaking      = 13,
    kVOTCommandReadAll            = 14,
    kVOTCommandReadFromTop        = 15,
    kVOTCommandPerformTapAutofill = 16,
    kVOTCommandRotorLeft          = 17,
    kVOTCommandRotorRight         = 18,
    kVOTCommandRotorUp            = 19,
    kVOTCommandRotorDown          = 20,
    kVOTCommandRotorEcho          = 21,
    kVOTCommandSimpleTap          = 22,   /* double tap: activate */
    kVOTCommandStartStopToggle    = 23,
    kVOTCommandScrollUpPage       = 24,
    kVOTCommandScrollDownPage     = 25,
    kVOTCommandScrollLeftPage     = 26,
    kVOTCommandScrollRightPage    = 27,
    kVOTCommandScrollStatus       = 28,
    kVOTCommandSelectionRight     = 29,
    kVOTCommandSelectionLeft      = 30,
    kVOTCommandToggleMute         = 31,
    kVOTCommandToggleScreenCurtain= 32,
};

@class VOTScrubber, VOTScrubberManager, VOTScrubberMarker, VOTRotor;

/* ---- VOTGestureEvent (instanceSize 60): a touch event built from a GS hand event ---- */
@interface VOTGestureEvent : SCRCGestureEvent {
    VOTGSEventRecord *_eventRecord;     /* 0x30: a private copy of the record and its hand info */
    VOTGSHandInfo *_eventRecordData;    /* 0x34: points into _eventRecord */
    unsigned int _eventRecordDataLength;/* 0x38 */
}
+ (id)gestureEventWithGSEventRecord:(VOTGSEventRecord *)record;
- (BOOL)eventSimulatesPress;
- (BOOL)didFallThruToDevice;
- (void)_addFingerInformation;
- (VOTGSEventRecord *)eventRecord;
- (void)setEventRecord:(VOTGSEventRecord *)record;
- (void)dealloc;
- (id)_initWithDeviceIdentifier:(unsigned int)deviceIdentifier andEventRecord:(VOTGSEventRecord *)record;
@end

/* ---- VOTRotor (instanceSize 16) ---- */
@interface VOTRotor : NSObject {
    NSString *_typeKey;                 /* 0x04: preference key of the remembered rotor type */
    unsigned int _currentRotorMask;     /* 0x08: kVOTRotorType* bits available here */
    unsigned int _currentRotorType;     /* 0x0c: one kVOTRotorType* bit */
}
- (void)decrement:(BOOL *)wrapped;
- (void)increment:(BOOL *)wrapped;
- (unsigned int)currentRotorType;
- (void)speakRotorType;
- (void)updateRotorForElement:(VOTElement *)element application:(VOTElement *)application;
- (id)init;
@end

/* Rotor types (bits of _currentRotorMask); the names follow the search.rotor.* strings. */
enum {
    kVOTRotorTypeAdjust          = 0x0001,
    kVOTRotorTypeAutofill        = 0x0002,
    kVOTRotorTypeCharacter       = 0x0004,
    kVOTRotorTypeWord            = 0x0008,
    kVOTRotorTypeHeader          = 0x0010,
    kVOTRotorTypeLink            = 0x0020,
    kVOTRotorTypeFormElement     = 0x0040,
    kVOTRotorTypeVisitedLink     = 0x0080,
    kVOTRotorTypeNonVisitedLink  = 0x0100,
    kVOTRotorTypeImage           = 0x0200,
    kVOTRotorTypeStaticText      = 0x0400,
    kVOTRotorTypeTextOperation   = 0x0800,
    kVOTRotorTypeZoom            = 0x1000,
#if VOT2G_TYPING_MODES
    kVOTRotorTypeTypingMode      = 0x2000,  /* Touch Typing: search.rotor.typing.mode */
#endif
#if VOT2G_BRAILLE_SCREEN_INPUT
    kVOTRotorTypeBrailleScreenInput = 0x4000,  /* Braille Screen Input (VOT2G's; iOS 8 has the item) */
#endif
};
/* How many kVOTRotorType bits there are (the rotor walks bits 0 ... count - 1). */
#if VOT2G_BRAILLE_SCREEN_INPUT
#define kVOTRotorTypeBitCount 15
#elif VOT2G_TYPING_MODES
#define kVOTRotorTypeBitCount 14
#else
#define kVOTRotorTypeBitCount 13
#endif

/* ---- VOTCommandHelper (instanceSize 40): VoiceOver practice ("command help") mode ---- */
@interface VOTCommandHelper : NSObject {
    VOTElement *_practiceElement;       /* 0x04 */
    CGRect _practiceRegion;             /* 0x08 */
    BOOL _helpEnabled;                  /* 0x18 */
    double _lastCommandOutputTime;      /* 0x1c */
    int _lastCommand;                   /* 0x24 */
}
@property (nonatomic) BOOL helpEnabled;
@property (nonatomic) CGRect practiceRegion;
@property (nonatomic, retain) VOTElement *practiceElement;
+ (id)commandHelper;
- (void)processHelpForCommand:(int)command forGestureType:(int)gestureType;
- (void)processHelpForEvent:(VOTEvent *)event;
- (id)_stringForGesture:(int)gesture gestureType:(int)gestureType;
- (void)_stringsForCommand:(int)command commandString:(NSString **)commandString gestureString:(NSString **)gestureString;
- (void)dealloc;
@end

/* ---- NSString (VOTStringExtras) ---- */
@interface NSString (VOTStringExtras)
- (NSRange)wordFromPosition:(int)position inDirection:(int)direction;
@end

/* ---- the scrubber: VoiceOver's reading engine (an element, a word, a letter, "read all") ---- */
@protocol VOTScrubberDataSourceProtocol
- (void)didFinishSpeakingContinously:(BOOL)finished;
- (void)contentWasLoaded;
- (void)contentWasLoadedWithContext:(id)context;
- (void)getContentArray:(const CFArrayRef *)contentArray andContextArray:(const CFArrayRef *)contextArray
            fromContext:(id)context count:(long)count reverse:(BOOL)reverse;
@end

@interface NSObject (VOTScrubberDelegateCategory)
- (void)willSendOutputRequest:(VOTOutputRequest *)request forContext:(id)context;
- (void)willScrubPosition:(unsigned long)position forContext:(id)context shouldSpeak:(BOOL *)shouldSpeak;
- (void)willScrubContentWithContext:(id)context;
@end

typedef struct { int location; int length; } VOTScrubberRange;   /* {?=ii} */

/* VOTScrubberMarker (instanceSize 36): one chunk of the scrubber's text (an element, a word ...),
 * in doubly linked lists. */
@interface VOTScrubberMarker : NSObject {
    CFMutableAttributedStringRef _string;  /* 0x04 (not retained) */
    int _type;                          /* 0x08 */
    struct { int location; int length; } _range; /* 0x0c */
    id _context;                        /* 0x14 */
    VOTScrubberMarker *_previousMarker; /* 0x18 */
    VOTScrubberMarker *_nextMarker;     /* 0x1c */
    VOTScrubberMarker *_elementMarker;  /* 0x20 */
}
- (VOTScrubberMarker *)elementMarker;
- (void)setElementMarker:(VOTScrubberMarker *)marker;
- (VOTScrubberMarker *)nextMarker;
- (void)setNextMarker:(VOTScrubberMarker *)marker;
- (VOTScrubberMarker *)previousMarker;
- (void)setPreviousMarker:(VOTScrubberMarker *)marker;
- (id)context;
- (void)setContext:(id)context;
- (long)length;
- (void)setLength:(long)length;
- (long)location;
- (void)setLocation:(long)location;
- (VOTScrubberRange)range;
- (void)setRange:(VOTScrubberRange)range;
- (CFMutableAttributedStringRef)string;
- (int)type;
- (void)dealloc;
- (id)initWithString:(CFMutableAttributedStringRef)string type:(int)type;
@end

typedef struct { VOTScrubberMarker *head; VOTScrubberMarker *tail; } VOTScrubberMarkerList;

/* VOTScrubber (instanceSize 99) */
@interface VOTScrubber : NSObject {
    SCRCThread *_fillerThread;          /* 0x04 */
    SCRCThread *_outputThread;          /* 0x08 */
    id _dataSource;                     /* 0x0c */
    id _delegate;                       /* 0x10 */
    CFMutableArrayRef _retainer;        /* 0x14 */
    int _lastFillIndex;                 /* 0x18 */
    struct { VOTScrubberMarker *head; VOTScrubberMarker *tail; } _bookEndMarkers; /* 0x1c */
    struct {
        int index;
        VOTScrubberMarker *marker;
        VOTScrubberMarker *lastMarker;
        struct { VOTScrubberMarker *head; VOTScrubberMarker *tail; } wordMarkers;
        struct { VOTScrubberMarker *head; VOTScrubberMarker *tail; } elementMarkers;
    } _text;                            /* 0x24 */
    int _speakingBase;                  /* 0x40 */
    int _rate;                          /* 0x44 */
    SCRCTargetSelectorTimer *_searchTimer; /* 0x48 */
    CFMutableAttributedStringRef _searchStartString; /* 0x4c */
    id _searchStartContext;             /* 0x50 */
    NSDictionary *_searchDictionary;    /* 0x54 */
    VOTScrubberMarker *_searchStopMarker; /* 0x58 */
    BOOL _reverse;                      /* 0x5c */
    BOOL _stopping;                     /* 0x5d */
    BOOL _continuous;                   /* 0x5e */
    BOOL _changing;                     /* 0x5f */
    BOOL _borderHit;                    /* 0x60 */
    BOOL _isSpeaking;                   /* 0x61 */
    BOOL _ignoreSpeakingCallbacks;      /* 0x62 */
}
- (void)speechSynthesizer:(VSSpeechSynthesizer *)synthesizer didFinishSpeaking:(BOOL)finished withError:(NSError *)error;
- (void)speechSynthesizer:(VSSpeechSynthesizer *)synthesizer willSpeakRangeOfSpeechString:(NSRange)range;
- (void)_speechFinished:(NSNumber *)finished;
- (void)_willSpeakWordAtLocation:(NSNumber *)location;
- (void)setDelegate:(id)delegate;
- (id)delegate;
- (void)_stopSpeaking;
- (void)_speakString:(id)string;
- (void)_speakChunk:(NSNumber *)chunk withRate:(NSNumber *)rate;
- (void)_speakContinuouslyWithRate:(NSNumber *)rate reverse:(NSNumber *)reverse;
- (void)_performSearch;
- (BOOL)_cancelSearchAndReset:(BOOL)reset;
- (void)_startSearchWithAttribute:(NSString *)attribute skip:(NSNumber *)skip reverse:(NSNumber *)reverse;
- (id)_nextMarkerAfterMarker:(VOTScrubberMarker *)marker skip:(NSNumber *)skip reverse:(NSNumber *)reverse;
- (void)_moveToNextChunk:(NSNumber *)chunk attribute:(CFMutableStringRef)attribute skip:(NSNumber *)skip reverse:(NSNumber *)reverse;
- (void)_moveToNextAttribute:(CFMutableStringRef)attribute skip:(NSNumber *)skip reverse:(NSNumber *)reverse;
- (void)_moveToNextAttributeIfNeeded:(CFMutableStringRef)attribute reverse:(NSNumber *)reverse;
- (void)_moveToNextChunk:(NSNumber *)chunk skip:(NSNumber *)skip reverse:(NSNumber *)reverse;
- (void)_moveToMarkerWithType:(int)type usingAttribute:(CFMutableStringRef)attribute;
- (void)_speakCurrentElement;
- (CFMutableStringRef)_currentElement;
- (CFMutableStringRef)_currentWord;
- (CFMutableStringRef)_currentLetter;
- (void)_purgeGarbage:(CFMutableArrayRef)garbage leftElement:(CFMutableAttributedStringRef)left rightElement:(CFMutableAttributedStringRef)right;
- (void)_appendElement:(CFMutableAttributedStringRef)element;
- (void)_prependElement:(CFMutableAttributedStringRef)element;
- (void)_setCurrentElement:(CFMutableAttributedStringRef)element withReplacement:(CFMutableAttributedStringRef)replacement;
- (void)_purgeElementsWithGarbage:(CFMutableArrayRef)garbage;
- (void)_checkTankAndSearch;
- (void)_checkTank;
- (void)_checkTankAlways;
- (void)_notifyContentWasLoaded;
- (void)_notifyContentWasLoadedWithContext:(id)context;
- (void)_startSearchFromFillerThread;
- (void)_topOffFromElement:(CFMutableAttributedStringRef)element;
- (CFMutableAttributedStringRef)_createElementWithContent:(CFMutableAttributedStringRef)content context:(id)context marker:(VOTScrubberMarker **)marker;
- (long)_addContentWithCount:(long)count context:(id)context reverse:(BOOL)reverse;
- (void)_setContent:(CFMutableAttributedStringRef)content withContext:(id)context topOff:(NSNumber *)topOff;
- (void)stopSpeaking;
- (void)speakChunk:(int)chunk withRate:(int)rate;
- (void)speakContinuouslyWithRate:(int)rate reverse:(BOOL)reverse;
- (void)moveToNextAttributeIfNeeded:(CFMutableStringRef)attribute reverse:(BOOL)reverse;
- (void)moveToNextAttribute:(CFMutableStringRef)attribute skip:(long)skip reverse:(BOOL)reverse;
- (void)moveToNextChunk:(int)chunk skip:(long)skip reverse:(BOOL)reverse;
- (void)replaceContent:(CFMutableAttributedStringRef)content withContext:(id)context;
- (void)setContent:(CFMutableAttributedStringRef)content withContext:(id)context;
- (void)dealloc;
- (id)initWithDataSource:(id)dataSource;
@end

/* VOTScrubberManager (instanceSize 48): feeds the scrubber with elements and holds the current one */
typedef struct {
    unsigned int startReadingAll:1;
    unsigned int startMovingScrubElement:1;
    unsigned int isReadingAll:1;
    unsigned int movingDirectionReverse:1;
    unsigned int wasMovingDirectionReverse:1;
    unsigned int scrubberNeedsLoading:1;
    unsigned int reserved:26;
} VOTScrubberManagerFlags;

@interface VOTScrubberManager : NSObject <VOTScrubberDataSourceProtocol> {
    id _threadKey;                      /* 0x04: the element manager */
    VOTElement *_scrubberElement;       /* 0x08 */
    VOTScrubber *_scrubber;             /* 0x0c */
    unsigned long long _scrubberTraits; /* 0x10 */
    int _currentScrubberType;           /* 0x18: chunk type (0 letter, 1 word, 2 element, 3 attribute) */
    NSString *_scrubberAttribute;       /* 0x1c */
    SCRCTargetSelectorTimer *_reloadTimer; /* 0x20 */
    id _lastContext;                    /* 0x24 */
    unsigned int _lastPosition;         /* 0x28 */
    VOTScrubberManagerFlags _flags;     /* 0x2c */
}
- (VOTElement *)scrubberElement;
- (void)setScrubberElement:(VOTElement *)element;
- (void)_setScrubberElement:(VOTElement *)element;
- (void)forceReload;
- (void)moveInDirection:(int)direction withChunkType:(int)chunkType;
- (void)_speakAndMoveInDirection:(NSNumber *)reverse;
- (BOOL)isReadingAll;
- (void)stopReadAll;
- (void)readAll;
- (void)willScrubContentWithContext:(id)context;
- (void)setLastContext:(id)context;
- (void)willScrubPosition:(unsigned long)position forContext:(id)context shouldSpeak:(BOOL *)shouldSpeak;
- (void)willSendOutputRequest:(VOTOutputRequest *)request forContext:(id)context;
- (CFMutableAttributedStringRef)_createScrubberAttributeStringForElement:(VOTElement *)element;
- (void)_addScrubberMarkerAttributes:(CFMutableAttributedStringRef)string toRange:(VOTScrubberRange)range
                           forTraits:(unsigned long long)traits;
- (void)cancelReloadScrubber;
- (void)reloadScrubberAfterDelay:(double)delay;
- (void)_reloadScrubberForReadAll:(BOOL)readAll;
- (void)reloadScrubber;
- (NSString *)scrubberAttribute;
- (void)setScrubberAttribute:(NSString *)attribute;
- (void)dealloc;
- (id)initWithThreadKey:(id)threadKey;
@end

/* VOTTesterHelper (instanceSize 4) */
@interface VOTTesterHelper : NSObject
+ (id)readPlist:(NSString *)name;
@end

/* ---- VOTElementManager (instanceSize 109): navigation, the heart of VoiceOver by touch ---- */
typedef struct {
    BOOL playsSoundForElementCenter;    /* +0 */
    BOOL lastEventWasIdle;
    BOOL elementCenterSoundPlaying;
    BOOL inStatusBar;
    BOOL focusIsOnElement;              /* +4 */
    BOOL tapShouldHandleAutofill;
    BOOL tapShouldHandleTextOperation;
    BOOL usePenumbraForKeyboardKeys;
    BOOL shouldSpeakNextLayoutChange;   /* +8 */
} VOTElementManagerFlags;

@interface VOTElementManager : NSObject {
    SCRCIndexMap *_commands;            /* 0x04: command number -> SCRCTargetSelector */
    VOTElement *_lastValidElement;      /* 0x08 */
    VOTElement *_currentApplication;    /* 0x0c */
    int _autofillElementIndex;          /* 0x10 */
    VOTScrubberManager *_scrubberManager; /* 0x14: holds the current element */
    double _timeSpentOnNothing;         /* 0x18 */
    double _lastScreenChange;           /* 0x20 */
    double _lastAlertTime;              /* 0x28 */
    double _lastScreenNotificationTime; /* 0x30 */
    NSMutableString *_elementTypingBuffer; /* 0x38 */
    VOTElement *_firstResponderElement; /* 0x3c */
    SCRCTargetSelectorTimer *_updateApplicationTimer; /* 0x40 */
    SCRCTargetSelectorTimer *_updateLayoutTimer;      /* 0x44 */
    NSString *_lastScrollStatus;        /* 0x48 */
    CGPoint _fingerLocation;            /* 0x4c */
    VOTRotor *_rotor;                   /* 0x54 */
    NSString *_cachedSpringBoardIcon;   /* 0x58 */
    int _selectedTextStartLocation;     /* 0x5c */
    int _selectedTextOperation;         /* 0x60 */
    VOTElementManagerFlags _flags;      /* 0x64 */
#if VOT2G_TYPING_MODES
    /* Touch Typing, after the 3GS layout (instanceSize 109 -> 120); the iPad's 3.2 vot has the same
     * two ivars, in this order. */
    NSArray *_availableTypingModes;     /* 0x70: Standard, Touch typing, Direct Touch Typing (VOT2G) */
    NSString *_typingMode;              /* 0x74: the current one (retained) */
#endif
}
- (void)_handleDecreaseVolume:(VOTEvent *)event;
- (void)_handleIncreaseVolume:(VOTEvent *)event;
- (void)_handleRotateOrientation:(VOTEvent *)event;
- (void)_handleScrollByPageNotification:(id)status;
- (void)_handleAutoCorrectionMadeNotification:(id)data;
- (void)_handleAutoCorrectionDisplayNotification:(id)data;
- (void)_handleWebPageLoaded:(id)data;
- (void)_handleScreenChange:(id)data sound:(NSString *)sound;
- (void)_handleAlertReceived:(id)data;
- (void)_handleAnnouncement:(id)announcement;
- (void)_updateApplicationAndSpeak:(NSNumber *)speak;
- (void)_updateApplication;
- (void)updateApplicationAndSpeak:(NSNumber *)speak;
- (void)updateApplication;
- (id)_cachedSpringBoardIcon:(VOTElement *)element;
- (void)_handleKeyboardKeySelectedNotification:(id)data;
- (void)_handleKeyboardChangedNotification:(id)data;
- (void)_handleElementMoved:(AXUIElementRef)element;
- (void)_handleValueChangedNotification:(id)data;
- (id)_handleValueChangeForPhoneDeletionWithOldString:(NSString *)oldString newString:(NSString *)newString;
- (int)findLocationOfDifferenceInOldString:(NSString *)oldString withNewString:(NSString *)newString;
- (void)_updateFirstResponder;
- (void)_handleLayoutChange:(BOOL)speak;
- (void)_handleElementChangedNotification:(id)data;
- (void)_updateLayout;
- (void)_handleScreenLock;
- (BOOL)_handleSimulatedPress:(VOTEvent *)event;
- (void)_echoDifferentElement:(VOTElement *)element forEvent:(VOTEvent *)event;
- (void)_echoNoElementForEvent:(VOTEvent *)event;
- (void)_echoSameElement:(VOTElement *)element forEvent:(VOTEvent *)event;
- (void)_echoStatusBarStatus:(VOTElement *)element;
- (void)_handleTracking:(VOTEvent *)event;
#if VOT2G_TYPING_MODES
- (float)keyboardKeyPenumbra:(VOTElement *)element;
- (void)_handleRotorTypingModeMovement:(int)direction withEvent:(VOTEvent *)event;
#endif
- (void)_handleScrollStatus:(VOTEvent *)event;
- (void)_resetOtherTapInputModes;
- (void)_handleScrollDownPage:(VOTEvent *)event;
- (void)_handleScrollByPage:(VOTEvent *)event;
- (id)_nearestScrollableElement:(VOTElement *)element;
- (void)_handleUserSelection:(VOTEvent *)event;
- (void)_handleToggleScreenCurtain:(VOTEvent *)event;
- (void)_handleToggleMute:(VOTEvent *)event;
- (void)_handleSimpleTap:(VOTEvent *)event;
- (void)_handlePerformTextOperation:(VOTEvent *)event;
- (void)_handleNextTextOperationInDirection:(int)direction withEvent:(VOTEvent *)event;
- (id)_currentResponder;
- (void)_handleStartStopToggle:(VOTEvent *)event;
- (void)_handleAdjustValue:(VOTEvent *)event reverse:(BOOL)reverse;
- (BOOL)_handleNextAutofill:(VOTEvent *)event reverse:(BOOL)reverse;
- (void)_handlePerformTapAutofill:(VOTEvent *)event;
- (void)_handlePreviousWord:(VOTEvent *)event;
- (void)_handleNextWord:(VOTEvent *)event;
- (void)_handleZoomMovement:(int)direction event:(VOTEvent *)event;
- (void)_handleWordMovement:(VOTEvent *)event direction:(int)direction;
- (void)_handleNextLetter:(VOTEvent *)event;
- (void)_handlePreviousLetter:(VOTEvent *)event;
- (void)_handleLetterMovement:(VOTEvent *)event direction:(int)direction;
- (void)_moveCursorForElement:(VOTElement *)element direction:(int)direction unit:(int)unit;
- (void)_handleSearchRotorDown:(VOTEvent *)event;
- (void)_handleSearchRotorUp:(VOTEvent *)event;
- (void)_handleSearchRotorMovement:(BOOL)up event:(VOTEvent *)event;
- (void)_handleSearchRotorRight:(VOTEvent *)event;
- (void)_handleSearchRotorLeft:(VOTEvent *)event;
- (void)_handleSearchRotorDirection:(int)direction event:(VOTEvent *)event;
- (void)_handleSearchRotorEcho:(VOTEvent *)event;
- (void)_handleCancelSpeaking:(VOTEvent *)event;
- (void)_handlePauseSpeaking:(VOTEvent *)event;
- (void)_handleContinueSpeaking:(VOTEvent *)event;
- (void)_handleReadFromTop:(VOTEvent *)event;
- (void)_handleReadAll:(VOTEvent *)event;
- (void)_handleNextElement:(VOTEvent *)event;
- (void)_handlePreviousElement:(VOTEvent *)event;
- (void)_setNearestElementMovingForward:(BOOL)forward;
- (id)_sonarElementInForwardDirection:(BOOL)forward limit:(int)limit;
- (void)_handleIdle:(VOTEvent *)event;
- (void)handleNotification:(int)notification withData:(id)data;
- (void)_notificationThreadCancel;
- (void)_handleHomeButtonPress;
- (void)handleHomeButtonPress;
- (void)stopReadAll;
- (id)currentElement;
- (void)_setCurrentElement:(VOTElement *)element;
- (void)_handleEvent:(VOTEvent *)event;
- (void)handleEvent:(VOTEvent *)event;
- (void)dealloc;
- (id)init;
@end

#if VOT2G_BRAILLE_SCREEN_INPUT
/* Braille Screen Input (VOTBrailleScreenInput.m). Plain C functions, hidden, so that vot gains no
 * class, method, ivar or export. All but the three marked run on vot's main thread. */
enum {
    kVOTBSITouchesVoiceOver = 0,   /* Braille Screen Input is off: VoiceOver's own gestures */
    kVOTBSITouchesTaken = 1,       /* on: the core has the touches (the gesture factory still sees them) */
    kVOTBSITouchesDropped = 2,     /* on: a press vot itself made (a key it typed); nobody reads it */
};
VOT_HIDDEN extern int VOTBSITakeTouches(const VOTGSEventRecord *record, float tapSpeed);
VOT_HIDDEN extern BOOL VOTBSIIsActive(void);
VOT_HIDDEN extern void VOTBSILeave(void);
VOT_HIDDEN extern void VOTBSIGestureFrameDone(BOOL factoryPinching); /* the gesture factory saw a record it took */
VOT_HIDDEN extern void VOTBSIAXNotification(int notification);
VOT_HIDDEN extern void VOTBSIRequestEnter(void);     /* any thread: taken with the next touch record */
VOT_HIDDEN extern void VOTBSIRequestLeave(void);     /* any thread: likewise */
VOT_HIDDEN extern BOOL VOTBSIConsumeDeleteEcho(void); /* the element manager's thread */
VOT_HIDDEN extern NSString *VOTBSIRotorName(void);
VOT_HIDDEN extern NSString *VOTBSIRotorStringKey(void);
#endif

#endif /* __OBJC__ */

/* Milestone 5: the rest of SCRCUIElement and VOTElement (class extensions). */
#include "VOTElementM5.h"

#endif /* VOT_INTERNAL_H */
