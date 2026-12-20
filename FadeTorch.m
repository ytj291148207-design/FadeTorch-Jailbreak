// FadeTorch — smooth fade-in/fade-out and strobe mode for the system flashlight
// (iOS 15–17.3.1).
//
// SpringBoard's flashlight stack:
//   CC / Lock Screen / Siri / Back Tap
//     -> SBUIFlashlightController (SpringBoardUI)
//       -> AVFlashlight (AVFCapture, private)
//         -> FigFlashlight server -> LED
//
// Two mutually exclusive modes are handled here:
//   • fade mode: hook -[AVFlashlight setFlashlightLevel:withError:] and turnPowerOff,
//     replacing the hard step with a timed brightness ramp.
//   • strobe mode: toggle the LED between 0 and the requested level at a configurable
//     frequency (1–15 Hz, 50% duty).
// While either mode is active we suppress the "flashlightLevel" KVO callback inside
// SBUIFlashlightController so the system's logical on/off state stays stable as the
// real LED level changes.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <math.h>
#import <QuartzCore/QuartzCore.h>
#import <notify.h>
#import "FTConfig.h"

// Private class from AVFCapture.framework (iOS 14–17).
@interface AVFlashlight : NSObject
@property (getter=isAvailable, nonatomic, readonly) BOOL available;
@property (nonatomic, readonly) float flashlightLevel;
@property (getter=isOverheated, nonatomic, readonly) BOOL overheated;
+ (BOOL)hasFlashlight;
- (BOOL)setFlashlightLevel:(float)level withError:(NSError **)error;
- (BOOL)turnPowerOnWithError:(NSError **)error;
- (void)turnPowerOff;
@end

typedef BOOL (*FTSetLevelIMP)(id, SEL, float, NSError **);
typedef void (*FTPowerOffIMP)(id, SEL);
typedef BOOL (*FTPowerOnIMP)(id, SEL, NSError **);
typedef void (*FTObserveIMP)(id, SEL, NSString *, id, NSDictionary *, void *);

static FTSetLevelIMP gOrigSetLevel = NULL;
static FTPowerOffIMP gOrigPowerOff = NULL;
static FTPowerOnIMP gOrigPowerOn = NULL;
static FTObserveIMP gOrigObserve = NULL;

static const NSTimeInterval FTFadeTickInterval = 1.0 / 60.0;
static const NSTimeInterval FTFadeMinimumDuration = 0.02;

static float FTReadActualLevel(id device) {
    if (!device) return 0.0f;
    float level = [(AVFlashlight *)device flashlightLevel];
    if (!isfinite(level) || level < 0.0f) return 0.0f;
    if (level > 1.0f) return 1.0f;
    return level;
}

@interface FTTorchAnimator : NSObject
+ (instancetype)shared;
- (BOOL)handleLevelRequest:(float)level device:(id)device error:(NSError **)error;
- (void)handleTurnPowerOffForDevice:(id)device;
- (BOOL)isLevelControlled;
@end

@implementation FTTorchAnimator {
    dispatch_queue_t _queue;
    dispatch_source_t _timer;
    dispatch_source_t _strobeTimer;
    id _device;
    float _currentLevel;
    float _startLevel;
    float _targetLevel;
    CFTimeInterval _startTime;
    CFTimeInterval _duration;
    BOOL _animating;
    BOOL _powerOffPending;
    BOOL _strobing;
    BOOL _strobeOn;
    float _strobeLevel;
    double _strobeFrequency;
}

+ (instancetype)shared {
    static FTTorchAnimator *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[FTTorchAnimator alloc] init];
    });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("com.ntonia.fadetorch.animator", DISPATCH_QUEUE_SERIAL);
        dispatch_set_target_queue(_queue, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));
        __weak typeof(self) weakSelf = self;
        int token = 0;
        notify_register_dispatch("com.ntonia.fadetorch.settingschanged", &token, _queue, ^(int t) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf settingsDidChange];
        });
    }
    return self;
}

- (BOOL)isLevelControlled {
    @synchronized (self) {
        return _animating || _strobing;
    }
}

- (void)settingsDidChange {
    @synchronized (self) {
        if (!_strobing) return;
        if (!FTConfigStrobeEnabled()) {
            // Strobe mode was switched off while the light was flashing:
            // stop the timer and leave the LED steady at the current target level.
            [self stopStrobeTimerLocked];
            _strobing = NO;
            _strobeOn = NO;
            [self sendLevelLocked:_strobeLevel];
            _currentLevel = _strobeLevel;
            return;
        }
        double frequency = FTConfigStrobeFrequency();
        if (fabs(frequency - _strobeFrequency) < 0.001) return;
        _strobeFrequency = frequency;
        [self startStrobeTimerLocked];
    }
}

- (void)stopTimerLocked {
    if (_timer) {
        dispatch_source_cancel(_timer);
        _timer = nil;
    }
}

- (void)stopAnimationLocked {
    _animating = NO;
    _powerOffPending = NO;
    _device = nil;
    [self stopTimerLocked];
}

- (void)stopStrobeTimerLocked {
    if (_strobeTimer) {
        dispatch_source_cancel(_strobeTimer);
        _strobeTimer = nil;
    }
}

- (void)stopStrobeLocked {
    _strobing = NO;
    _strobeOn = NO;
    _device = nil;
    [self stopStrobeTimerLocked];
}

- (void)startStrobeTimerLocked {
    [self stopStrobeTimerLocked];
    if (!_strobing || _strobeFrequency <= 0.0) return;
    double halfPeriod = 0.5 / _strobeFrequency;
    uint64_t interval = (uint64_t)(halfPeriod * (double)NSEC_PER_SEC);
    if (interval < 1000000ULL) interval = 1000000ULL; // safety floor: 1 ms
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _queue);
    if (!timer) return;
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_timer(timer,
                              dispatch_time(DISPATCH_TIME_NOW, (int64_t)interval),
                              interval,
                              (uint64_t)(NSEC_PER_SEC / 1000));
    dispatch_source_set_event_handler(timer, ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf strobeTick];
    });
    _strobeTimer = timer;
    dispatch_resume(timer);
}

- (void)strobeTick {
    @synchronized (self) {
        if (!_strobing || !_device) return;
        _strobeOn = !_strobeOn;
        float level = _strobeOn ? _strobeLevel : 0.0f;
        [self sendLevelLocked:level];
        _currentLevel = level;
    }
}

- (void)ensureTimerLocked {
    if (_timer) return;
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _queue);
    if (!timer) return;
    __weak typeof(self) weakSelf = self;
    uint64_t interval = (uint64_t)(FTFadeTickInterval * (double)NSEC_PER_SEC);
    uint64_t leeway = (uint64_t)(NSEC_PER_SEC / 2000); // 0.5 ms
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), interval, leeway);
    dispatch_source_set_event_handler(timer, ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf tick];
    });
    _timer = timer;
    dispatch_resume(timer);
}

- (void)sendLevelLocked:(float)level {
    if (!_device || !gOrigSetLevel) return;
    NSError *error = nil;
    BOOL ok = gOrigSetLevel(_device, @selector(setFlashlightLevel:withError:), level, &error);
    if (!ok && level > 0.0f && gOrigPowerOn) {
        // A cold FigFlashlight session can reject the very first low-level command.
        // Power the session on (level is still 0, so nothing visibly flashes) and retry.
        NSError *powerError = nil;
        if (gOrigPowerOn(_device, @selector(turnPowerOnWithError:), &powerError)) {
            error = nil;
            ok = gOrigSetLevel(_device, @selector(setFlashlightLevel:withError:), level, &error);
        }
    }
    if (!ok) {
        NSLog(@"[FadeTorch] setFlashlightLevel(%.4f) failed: %@", level, error);
    }
}

- (void)tick {
    @synchronized (self) {
        if (!_animating || !_device) return;
        CFTimeInterval now = CACurrentMediaTime();
        double progress = (now - _startTime) / _duration;
        if (progress < 0.0) progress = 0.0;
        BOOL done = (progress >= 1.0);
        float level;
        if (done) {
            level = _targetLevel;
        } else {
            level = (float)((double)_startLevel + ((double)_targetLevel - (double)_startLevel) * progress);
        }
        if (level < 0.0f) level = 0.0f;
        if (level > 1.0f) level = 1.0f;
        BOOL isOff = (level <= 0.00001f);
        [self sendLevelLocked:isOff ? 0.0f : level];
        _currentLevel = isOff ? 0.0f : level;

        if (done) {
            id device = _device;
            BOOL needPowerOff = (isOff && _powerOffPending);
            _powerOffPending = NO;
            if (needPowerOff && gOrigPowerOff) {
                gOrigPowerOff(device, @selector(turnPowerOff));
            }
            _animating = NO;
            _device = nil;
            [self stopTimerLocked];
        }
    }
}

- (BOOL)handleStrobeLevelRequest:(float)level device:(id)device error:(NSError **)error {
    if (!isfinite(level) || level < 0.0f || level > 1.0f) {
        return gOrigSetLevel(device, @selector(setFlashlightLevel:withError:), level, error);
    }
    double frequency = FTConfigStrobeFrequency();

    @synchronized (self) {
        if (_animating) {
            [self stopAnimationLocked];
        }
        if (_strobing && _device != device) {
            [self stopStrobeLocked];
        }

        if (level <= 0.00001f) {
            BOOL needPowerOff = _powerOffPending;
            _powerOffPending = NO;
            if (_strobing) {
                _device = device;
                [self sendLevelLocked:0.0f]; // KVO stays suppressed while _strobing is still YES
                _currentLevel = 0.0f;
                _strobing = NO;
                _strobeOn = NO;
                [self stopStrobeTimerLocked];
                _device = nil;
                if (needPowerOff && gOrigPowerOff) {
                    gOrigPowerOff(device, @selector(turnPowerOff));
                }
                return YES;
            }
            _device = device;
            _currentLevel = 0.0f;
            BOOL ok = gOrigSetLevel(device, @selector(setFlashlightLevel:withError:), 0.0f, error);
            if (needPowerOff && gOrigPowerOff) {
                gOrigPowerOff(device, @selector(turnPowerOff));
            }
            _device = nil;
            return ok;
        }

        _device = device;
        _strobeLevel = level;
        _powerOffPending = NO;
        if (!_strobing) {
            _strobeFrequency = frequency;
            _strobing = YES;
            _strobeOn = YES;
            _currentLevel = level;
            [self sendLevelLocked:level]; // first flash on immediately
            [self startStrobeTimerLocked];
        } else {
            if (fabs(frequency - _strobeFrequency) >= 0.001) {
                _strobeFrequency = frequency;
                [self startStrobeTimerLocked];
            }
            if (_strobeOn) {
                [self sendLevelLocked:level];
                _currentLevel = level;
            }
        }
        return YES;
    }
}

- (BOOL)handleLevelRequest:(float)level device:(id)device error:(NSError **)error {
    if (!gOrigSetLevel) return NO;
    if (!isfinite(level) || level < 0.0f || level > 1.0f) {
        // Includes FLT_MAX ("query current level") and invalid values: pass through.
        return gOrigSetLevel(device, @selector(setFlashlightLevel:withError:), level, error);
    }

    if (FTConfigStrobeEnabled()) {
        return [self handleStrobeLevelRequest:level device:device error:error];
    }

    BOOL enabled = FTConfigEnabled();
    double onDuration = FTConfigOnDuration();
    double offDuration = FTConfigOffDuration();

    @synchronized (self) {
        if (_strobing) {
            [self stopStrobeLocked]; // leaving strobe mode; next request is handled as fade/pass-through
        }
        if (!enabled) {
            [self stopAnimationLocked];
            _device = device;
            _currentLevel = level;
            _targetLevel = level;
            return gOrigSetLevel(device, @selector(setFlashlightLevel:withError:), level, error);
        }

        if (_animating && _device != device) {
            [self stopAnimationLocked];
        }
        if (!_animating) {
            _currentLevel = FTReadActualLevel(device);
        }
        _device = device;
        _targetLevel = level;
        if (level > 0.0f) {
            _powerOffPending = NO;
        }

        float delta = _targetLevel - _currentLevel;
        if (fabsf(delta) < 0.0001f) {
            if (_animating) {
                BOOL isOff = (_targetLevel <= 0.0001f);
                if (isOff) {
                    [self sendLevelLocked:0.0f];
                }
                BOOL needPowerOff = (isOff && _powerOffPending);
                _powerOffPending = NO;
                if (needPowerOff && gOrigPowerOff) {
                    gOrigPowerOff(device, @selector(turnPowerOff));
                }
                _currentLevel = isOff ? 0.0f : _targetLevel;
                _animating = NO;
                _device = nil;
                [self stopTimerLocked];
                return YES;
            }
            // Already at the requested brightness (or already dark): behave like the system.
            return gOrigSetLevel(device, @selector(setFlashlightLevel:withError:), level, error);
        }

        double fullDuration = (delta > 0.0f) ? onDuration : offDuration;
        _startLevel = _currentLevel;
        _startTime = CACurrentMediaTime();
        _duration = fullDuration * (double)fabsf(delta);
        if (_duration < FTFadeMinimumDuration) _duration = FTFadeMinimumDuration;
        _animating = YES;
        [self ensureTimerLocked];
        return YES;
    }
}

- (void)handleTurnPowerOffForDevice:(id)device {
    if (!gOrigPowerOff) return;
    BOOL strobeMode = FTConfigStrobeEnabled();

    @synchronized (self) {
        if (strobeMode || _strobing) {
            _animating = NO;
            _strobing = NO;
            _strobeOn = NO;
            _powerOffPending = NO;
            _currentLevel = 0.0f;
            _device = device;
            [self stopTimerLocked];
            [self stopStrobeTimerLocked];
            if (gOrigSetLevel) {
                gOrigSetLevel(device, @selector(setFlashlightLevel:withError:), 0.0f, NULL);
            }
            _device = nil;
            gOrigPowerOff(device, @selector(turnPowerOff));
            return;
        }

        BOOL enabled = FTConfigEnabled();
        double offDuration = FTConfigOffDuration();

        if (!enabled) {
            [self stopAnimationLocked];
            gOrigPowerOff(device, @selector(turnPowerOff));
            return;
        }

        if (_animating && _device != device) {
            [self stopAnimationLocked];
        }
        if (!_animating) {
            _currentLevel = FTReadActualLevel(device);
        }
        _device = device;

        if (_currentLevel <= 0.0001f) {
            // Already dark: finish immediately.
            _animating = NO;
            _powerOffPending = NO;
            _currentLevel = 0.0f;
            [self stopTimerLocked];
            if (gOrigSetLevel) {
                gOrigSetLevel(device, @selector(setFlashlightLevel:withError:), 0.0f, NULL);
            }
            gOrigPowerOff(device, @selector(turnPowerOff));
            _device = nil;
            return;
        }

        _powerOffPending = YES;
        _targetLevel = 0.0f;
        _startLevel = _currentLevel;
        _startTime = CACurrentMediaTime();
        _duration = offDuration * (double)_currentLevel;
        if (_duration < FTFadeMinimumDuration) _duration = FTFadeMinimumDuration;
        _animating = YES;
        [self ensureTimerLocked];
    }
}

@end

#pragma mark - Hooks

static BOOL FT_setFlashlightLevel(id self, SEL _cmd, float level, NSError **error) {
    if (!gOrigSetLevel) return NO;
    return [[FTTorchAnimator shared] handleLevelRequest:level device:self error:error];
}

static void FT_turnPowerOff(id self, SEL _cmd) {
    if (!gOrigPowerOff) return;
    [[FTTorchAnimator shared] handleTurnPowerOffForDevice:self];
}

static void FT_observeValueForKeyPath(id self, SEL _cmd, NSString *keyPath, id object, NSDictionary *change, void *context) {
    if (!gOrigObserve) return;
    if ([keyPath isKindOfClass:[NSString class]] && [(NSString *)keyPath isEqualToString:@"flashlightLevel"]) {
        if ([[FTTorchAnimator shared] isLevelControlled]) {
            // Keep SBUIFlashlightController's logical level stable while the LED ramps/strobes.
            return;
        }
    }
    gOrigObserve(self, _cmd, keyPath, object, change, context);
}

static BOOL FTHookInstanceMethod(Class cls, SEL sel, IMP replacement, IMP *outOriginal) {
    if (!cls) return NO;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return NO;
    IMP original = method_getImplementation(method);
    if (original == replacement) {
        if (outOriginal) *outOriginal = original;
        return YES;
    }
    if (outOriginal) *outOriginal = original;
    method_setImplementation(method, replacement);
    return YES;
}

static Class FTLoadClass(NSString *name, NSString *frameworkPath) {
    Class cls = NSClassFromString(name);
    if (cls) return cls;
    if (frameworkPath.length) {
        dlopen(frameworkPath.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
    }
    return NSClassFromString(name);
}

static BOOL gFTHooksComplete = NO;
static int gFTInstallAttempts = 0;

static void FTInstallHooks(void);

static void FTScheduleHookRetry(void) {
    if (gFTInstallAttempts >= 40) {
        if (gOrigSetLevel) {
            gFTHooksComplete = YES;
        }
        NSLog(@"[FadeTorch] hook install stopped after %d attempts (setLevel=%d observer=%d)",
              gFTInstallAttempts, gOrigSetLevel != NULL, gOrigObserve != NULL);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        FTInstallHooks();
    });
}

static void FTInstallHooks(void) {
    if (gFTHooksComplete) return;
    gFTInstallAttempts++;

    Class flashlightClass = FTLoadClass(@"AVFlashlight",
        @"/System/Library/PrivateFrameworks/AVFCapture.framework/AVFCapture");
    Class controllerClass = FTLoadClass(@"SBUIFlashlightController",
        @"/System/Library/PrivateFrameworks/SpringBoardUI.framework/SpringBoardUI");

    if (flashlightClass) {
        if (!gOrigSetLevel) {
            FTHookInstanceMethod(flashlightClass, @selector(setFlashlightLevel:withError:),
                                 (IMP)FT_setFlashlightLevel, (IMP *)&gOrigSetLevel);
        }
        if (!gOrigPowerOff) {
            FTHookInstanceMethod(flashlightClass, @selector(turnPowerOff),
                                 (IMP)FT_turnPowerOff, (IMP *)&gOrigPowerOff);
        }
        if (!gOrigPowerOn) {
            Method powerOnMethod = class_getInstanceMethod(flashlightClass, @selector(turnPowerOnWithError:));
            if (powerOnMethod) {
                gOrigPowerOn = (FTPowerOnIMP)method_getImplementation(powerOnMethod);
            }
        }
    }

    if (controllerClass && !gOrigObserve) {
        FTHookInstanceMethod(controllerClass, @selector(observeValueForKeyPath:ofObject:change:context:),
                             (IMP)FT_observeValueForKeyPath, (IMP *)&gOrigObserve);
    }

    BOOL flashlightReady = (gOrigSetLevel != NULL);
    BOOL controllerReady = (controllerClass != NULL && gOrigObserve != NULL);

    if (flashlightReady && controllerReady) {
        gFTHooksComplete = YES;
        NSLog(@"[FadeTorch] hooks installed (AVFlashlight + SBUIFlashlightController)");
    } else {
        FTScheduleHookRetry();
    }
}

__attribute__((constructor)) static void FadeTorchInitialize(void) {
    @autoreleasepool {
        FTInstallHooks();
    }
}
