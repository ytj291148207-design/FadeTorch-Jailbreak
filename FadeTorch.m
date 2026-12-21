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
#import <CallKit/CallKit.h>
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

// Private notification classes (UserNotificationsKit, loaded in SpringBoard).
@interface NCNotificationRequest : NSObject
- (NSString *)sectionIdentifier;
- (NSString *)notificationIdentifier;
@end

@interface NCNotificationDispatcher : NSObject
- (void)postNotificationWithRequest:(id)request;
@end

// SpringBoard classes used for special flash triggers.
@interface SBLockScreenManager : NSObject
- (void)lockScreenViewControllerDidDismiss;
@end

@interface SBRingerControl : NSObject
- (void)setRingerMuted:(BOOL)muted;
@end

typedef BOOL (*FTSetLevelIMP)(id, SEL, float, NSError **);
typedef void (*FTPowerOffIMP)(id, SEL);
typedef BOOL (*FTPowerOnIMP)(id, SEL, NSError **);
typedef void (*FTObserveIMP)(id, SEL, NSString *, id, NSDictionary *, void *);
typedef void (*FTPostNotificationIMP)(id, SEL, id);
typedef void (*FTLockDidDismissIMP)(id, SEL);
typedef void (*FTRinger1IMP)(id, SEL, BOOL);
typedef void (*FTRinger2IMP)(id, SEL, BOOL, BOOL);
typedef void (*FTRinger3IMP)(id, SEL, BOOL, BOOL, id);
typedef void (*FTRinger4IMP)(id, SEL, BOOL, BOOL, id, unsigned int);

static FTSetLevelIMP gOrigSetLevel = NULL;
static FTPowerOffIMP gOrigPowerOff = NULL;
static FTPowerOnIMP gOrigPowerOn = NULL;
static FTObserveIMP gOrigObserve = NULL;
static FTPostNotificationIMP gOrigPostNotification = NULL;
static FTLockDidDismissIMP gOrigLockDidDismiss = NULL;
static FTRinger1IMP gOrigRinger1 = NULL;
static FTRinger2IMP gOrigRinger2 = NULL;
static FTRinger3IMP gOrigRinger3 = NULL;
static FTRinger4IMP gOrigRinger4 = NULL;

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
- (void)handleIncomingNotificationForSection:(NSString *)section identifier:(NSString *)identifier;
- (void)triggerSpecialFlash;
- (BOOL)isLevelControlled;
@end

@implementation FTTorchAnimator {
    dispatch_queue_t _queue;
    dispatch_source_t _timer;
    dispatch_source_t _strobeTimer;
    dispatch_source_t _notifyTimer;
    id _device;
    id _fallbackFlashlight;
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
    BOOL _notifyFlashing;
    BOOL _notifyOn;
    NSInteger _notifyRemaining;
    float _notifyLevel;
    double _notifyFrequency;
    CFTimeInterval _lastSpecialFlashTime;
    NSMutableDictionary<NSString *, NSNumber *> *_recentNotifications;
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
        return _animating || _strobing || _notifyFlashing;
    }
}

- (void)settingsDidChange {
    @synchronized (self) {
        BOOL pluginEnabled = FTConfigPluginEnabled();
        if (_notifyFlashing && (!pluginEnabled || !FTConfigNotifyEnabled())) {
            [self stopNotificationFlashLocked];
        }
        if (!_strobing) return;
        if (!pluginEnabled || !FTConfigStrobeEnabled()) {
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
        if (frequency <= 0.0) {
            [self stopStrobeTimerLocked];
            if (!_strobeOn) {
                _strobeOn = YES;
                [self sendLevelLocked:_strobeLevel];
                _currentLevel = _strobeLevel;
            }
        } else {
            [self startStrobeTimerLocked];
        }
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

#pragma mark - Notification flash

- (void)stopNotifyTimerLocked {
    if (_notifyTimer) {
        dispatch_source_cancel(_notifyTimer);
        _notifyTimer = nil;
    }
}

- (void)stopNotificationFlashLocked {
    if (!_notifyFlashing) return;
    [self sendLevelLocked:0.0f];
    _currentLevel = 0.0f;
    _notifyFlashing = NO;
    _notifyOn = NO;
    [self stopNotifyTimerLocked];
    _device = nil;
}

- (id)sharedFlashlightDeviceLocked {
    if (_device) return _device;
    Class controllerClass = NSClassFromString(@"SBUIFlashlightController");
    if (controllerClass) {
        SEL sharedSel = sel_registerName("sharedInstance");
        if ([controllerClass respondsToSelector:sharedSel]) {
            id controller = ((id (*)(id, SEL))objc_msgSend)((id)controllerClass, sharedSel);
            if (controller) {
                Ivar ivar = class_getInstanceVariable(controllerClass, "_flashlight");
                if (ivar) {
                    id device = object_getIvar(controller, ivar);
                    if (device) return device;
                }
            }
        }
    }
    if (!_fallbackFlashlight) {
        Class avClass = NSClassFromString(@"AVFlashlight");
        if (avClass) {
            SEL allocSel = sel_registerName("alloc");
            SEL initSel = sel_registerName("init");
            id allocated = ((id (*)(id, SEL))objc_msgSend)((id)avClass, allocSel);
            if (allocated) {
                _fallbackFlashlight = ((id (*)(id, SEL))objc_msgSend)(allocated, initSel);
            }
        }
    }
    return _fallbackFlashlight;
}

- (void)startNotifyTimerLocked {
    [self stopNotifyTimerLocked];
    if (!_notifyFlashing || _notifyFrequency <= 0.0) return;
    double halfPeriod = 0.5 / _notifyFrequency;
    uint64_t interval = (uint64_t)(halfPeriod * (double)NSEC_PER_SEC);
    if (interval < 1000000ULL) interval = 1000000ULL;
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
        [strongSelf notifyFlashTick];
    });
    _notifyTimer = timer;
    dispatch_resume(timer);
}

- (void)notifyFlashTick {
    @synchronized (self) {
        if (!_notifyFlashing || !_device) return;
        if (_notifyOn) {
            _notifyOn = NO;
            [self sendLevelLocked:0.0f];
            _currentLevel = 0.0f;
            if (_notifyRemaining <= 1) {
                _notifyFlashing = NO;
                [self stopNotifyTimerLocked];
                _device = nil;
            }
            return;
        }
        if (_notifyRemaining > 1) {
            _notifyRemaining--;
        }
        _notifyOn = YES;
        [self sendLevelLocked:_notifyLevel];
        _currentLevel = _notifyLevel;
    }
}

- (void)startBurstLockedWithCount:(NSInteger)count frequency:(double)frequency {
    if (count <= 0 || frequency <= 0.0) return; // 0 Hz or 0 times = no flashing
    if (_animating || _strobing || _notifyFlashing) return;
    id device = [self sharedFlashlightDeviceLocked];
    if (!device) return;
    if (FTReadActualLevel(device) > 0.0001f) return; // flashlight already on: don't interfere

    _device = device;
    _notifyFlashing = YES;
    _notifyOn = YES;
    _notifyRemaining = count;
    _notifyLevel = 1.0f;
    _notifyFrequency = frequency;
    _currentLevel = _notifyLevel;
    [self sendLevelLocked:_notifyLevel];
    [self startNotifyTimerLocked];
}

- (void)handleIncomingNotificationForSection:(NSString *)section identifier:(NSString *)identifier {
    if (![section isKindOfClass:[NSString class]] || section.length == 0) return;
    if (!FTConfigPluginEnabled()) return;
    if (!FTConfigNotifyEnabled()) return;

    if (FTConfigNotifyOnlySelectedApps()) {
        NSArray<NSString *> *apps = FTConfigNotifyApps();
        BOOL allowed = NO;
        for (NSString *app in apps) {
            if ([app caseInsensitiveCompare:section] == NSOrderedSame) {
                allowed = YES;
                break;
            }
        }
        if (!allowed) return;
    }

    CFTimeInterval now = CACurrentMediaTime();
    NSString *key = identifier.length ? identifier : section;
    @synchronized (self) {
        if (!_recentNotifications) _recentNotifications = [NSMutableDictionary dictionary];
        NSNumber *seen = _recentNotifications[key];
        if (seen && (now - seen.doubleValue) < 2.0) return;
        if (_recentNotifications.count > 200) [_recentNotifications removeAllObjects];
        _recentNotifications[key] = @(now);

        NSInteger count = FTConfigNotifyCount();
        double frequency = FTConfigNotifyFrequency();
        [self startBurstLockedWithCount:count frequency:frequency];
    }
}

- (void)triggerSpecialFlash {
    if (!FTConfigPluginEnabled()) return;
    NSInteger count = FTConfigSpecialCount();
    double frequency = FTConfigSpecialFrequency();
    if (count <= 0 || frequency <= 0.0) return;
    CFTimeInterval now = CACurrentMediaTime();
    @synchronized (self) {
        if (now - _lastSpecialFlashTime < 1.0) return; // de-dupe unlock/mute hooks firing twice
        _lastSpecialFlashTime = now;
        [self startBurstLockedWithCount:count frequency:frequency];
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
                if (frequency <= 0.0) {
                    [self stopStrobeTimerLocked];
                    _strobeOn = YES;
                } else {
                    [self startStrobeTimerLocked];
                }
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

    if (!FTConfigPluginEnabled()) {
        @synchronized (self) {
            if (_notifyFlashing) [self stopNotificationFlashLocked];
            if (_animating) [self stopAnimationLocked];
            if (_strobing) [self stopStrobeLocked];
            _device = device;
            _currentLevel = level;
            _targetLevel = level;
        }
        return gOrigSetLevel(device, @selector(setFlashlightLevel:withError:), level, error);
    }

    @synchronized (self) {
        if (_notifyFlashing) {
            [self stopNotificationFlashLocked];
        }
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
        if (!FTConfigPluginEnabled()) {
            _animating = NO;
            _strobing = NO;
            _strobeOn = NO;
            _notifyFlashing = NO;
            _notifyOn = NO;
            _powerOffPending = NO;
            _currentLevel = 0.0f;
            _device = device;
            [self stopTimerLocked];
            [self stopStrobeTimerLocked];
            [self stopNotifyTimerLocked];
            if (gOrigSetLevel) {
                gOrigSetLevel(device, @selector(setFlashlightLevel:withError:), 0.0f, NULL);
            }
            _device = nil;
            gOrigPowerOff(device, @selector(turnPowerOff));
            return;
        }
        if (_notifyFlashing) {
            [self stopNotificationFlashLocked];
        }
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

#pragma mark - Incoming call observer

@interface FTCallObserver : NSObject <CXCallObserverDelegate>
+ (instancetype)shared;
- (void)start;
@end

@implementation FTCallObserver {
    CXCallObserver *_observer;
    NSMutableSet<NSUUID *> *_seenCalls;
}

+ (instancetype)shared {
    static FTCallObserver *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[FTCallObserver alloc] init];
    });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _seenCalls = [NSMutableSet set];
    }
    return self;
}

- (void)start {
    if (_observer) return;
    _observer = [CXCallObserver new];
    [_observer setDelegate:self queue:dispatch_get_main_queue()];
}

- (void)callObserver:(CXCallObserver *)callObserver callChanged:(CXCall *)call {
    @synchronized (self) {
        if (call.hasEnded) {
            [_seenCalls removeObject:call.UUID];
            return;
        }
        if ([_seenCalls containsObject:call.UUID]) return;
        [_seenCalls addObject:call.UUID];
        if (!call.isOutgoing && FTConfigCallFlashEnabled()) {
            [[FTTorchAnimator shared] triggerSpecialFlash];
        }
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

static void FT_postNotificationWithRequest(id self, SEL _cmd, id request) {
    if (gOrigPostNotification) gOrigPostNotification(self, _cmd, request);
    @autoreleasepool {
        if (![request isKindOfClass:[NCNotificationRequest class]]) return;
        NCNotificationRequest *note = (NCNotificationRequest *)request;
        NSString *section = [note sectionIdentifier];
        NSString *identifier = [note notificationIdentifier];
        if (section.length > 0) {
            [[FTTorchAnimator shared] handleIncomingNotificationForSection:section identifier:identifier];
        }
    }
}

static void FT_lockScreenDidDismiss(id self, SEL _cmd) {
    if (gOrigLockDidDismiss) gOrigLockDidDismiss(self, _cmd);
    if (FTConfigUnlockFlashEnabled()) {
        [[FTTorchAnimator shared] triggerSpecialFlash];
    }
}

static BOOL FTRingerMutedState(id self, BOOL *found) {
    Ivar ivar = class_getInstanceVariable([self class], "_ringerMuted");
    if (!ivar) {
        if (found) *found = NO;
        return NO;
    }
    if (found) *found = YES;
    const uint8_t *base = (const uint8_t *)(__bridge void *)self;
    return *(const BOOL *)(base + ivar_getOffset(ivar));
}

static void FT_ringerMuted1(id self, SEL _cmd, BOOL muted) {
    BOOL found = NO;
    BOOL old = FTRingerMutedState(self, &found);
    if (gOrigRinger1) gOrigRinger1(self, _cmd, muted);
    if ((!found || old != muted) && FTConfigMuteFlashEnabled()) {
        [[FTTorchAnimator shared] triggerSpecialFlash];
    }
}

static void FT_ringerMuted2(id self, SEL _cmd, BOOL muted, BOOL feedback) {
    BOOL found = NO;
    BOOL old = FTRingerMutedState(self, &found);
    if (gOrigRinger2) gOrigRinger2(self, _cmd, muted, feedback);
    if ((!found || old != muted) && FTConfigMuteFlashEnabled()) {
        [[FTTorchAnimator shared] triggerSpecialFlash];
    }
}

static void FT_ringerMuted3(id self, SEL _cmd, BOOL muted, BOOL feedback, id reason) {
    BOOL found = NO;
    BOOL old = FTRingerMutedState(self, &found);
    if (gOrigRinger3) gOrigRinger3(self, _cmd, muted, feedback, reason);
    if ((!found || old != muted) && FTConfigMuteFlashEnabled()) {
        [[FTTorchAnimator shared] triggerSpecialFlash];
    }
}

static void FT_ringerMuted4(id self, SEL _cmd, BOOL muted, BOOL feedback, id reason, unsigned int clientType) {
    BOOL found = NO;
    BOOL old = FTRingerMutedState(self, &found);
    if (gOrigRinger4) gOrigRinger4(self, _cmd, muted, feedback, reason, clientType);
    if ((!found || old != muted) && FTConfigMuteFlashEnabled()) {
        [[FTTorchAnimator shared] triggerSpecialFlash];
    }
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

static void FTInstallRingerHooks(Class cls) {
    if (!cls) return;
    if (!gOrigRinger1) {
        FTHookInstanceMethod(cls, sel_registerName("setRingerMuted:"),
                             (IMP)FT_ringerMuted1, (IMP *)&gOrigRinger1);
    }
    if (!gOrigRinger2) {
        FTHookInstanceMethod(cls, sel_registerName("setRingerMuted:withFeedback:"),
                             (IMP)FT_ringerMuted2, (IMP *)&gOrigRinger2);
    }
    if (!gOrigRinger3) {
        FTHookInstanceMethod(cls, sel_registerName("setRingerMuted:withFeedback:reason:"),
                             (IMP)FT_ringerMuted3, (IMP *)&gOrigRinger3);
    }
    if (!gOrigRinger4) {
        FTHookInstanceMethod(cls, sel_registerName("setRingerMuted:withFeedback:reason:clientType:"),
                             (IMP)FT_ringerMuted4, (IMP *)&gOrigRinger4);
    }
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

    Class notifierClass = FTLoadClass(@"NCNotificationDispatcher",
        @"/System/Library/PrivateFrameworks/UserNotificationsKit.framework/UserNotificationsKit");
    if (notifierClass && !gOrigPostNotification) {
        FTHookInstanceMethod(notifierClass, @selector(postNotificationWithRequest:),
                             (IMP)FT_postNotificationWithRequest, (IMP *)&gOrigPostNotification);
    }

    Class lockScreenClass = FTLoadClass(@"SBLockScreenManager",
        @"/System/Library/PrivateFrameworks/SpringBoard.framework/SpringBoard");
    if (lockScreenClass && !gOrigLockDidDismiss) {
        FTHookInstanceMethod(lockScreenClass, @selector(lockScreenViewControllerDidDismiss),
                             (IMP)FT_lockScreenDidDismiss, (IMP *)&gOrigLockDidDismiss);
    }

    Class ringerClass = FTLoadClass(@"SBRingerControl",
        @"/System/Library/PrivateFrameworks/SpringBoard.framework/SpringBoard");
    if (ringerClass) {
        FTInstallRingerHooks(ringerClass);
    }

    BOOL flashlightReady = (gOrigSetLevel != NULL);
    BOOL controllerReady = (controllerClass != NULL && gOrigObserve != NULL);
    BOOL notifierReady = (notifierClass != NULL && gOrigPostNotification != NULL);
    BOOL specialReady = (gOrigLockDidDismiss != NULL) &&
                        (gOrigRinger1 || gOrigRinger2 || gOrigRinger3 || gOrigRinger4);

    if (flashlightReady && controllerReady && notifierReady && specialReady) {
        gFTHooksComplete = YES;
        NSLog(@"[FadeTorch] hooks installed (AVFlashlight + SBUI + NCNotification + LockScreen + Ringer)");
    } else {
        FTScheduleHookRetry();
    }
}

static void FTRefreshInstalledApps(void) {
    Class workspaceClass = FTLoadClass(@"LSApplicationWorkspace",
        @"/System/Library/PrivateFrameworks/MobileCoreServices.framework/MobileCoreServices");
    if (!workspaceClass) return;
    SEL defaultSel = sel_registerName("defaultWorkspace");
    if (![workspaceClass respondsToSelector:defaultSel]) return;
    id workspace = ((id (*)(id, SEL))objc_msgSend)((id)workspaceClass, defaultSel);
    if (!workspace) return;
    SEL allSel = sel_registerName("allInstalledApplications");
    if (![workspace respondsToSelector:allSel]) return;
    id listObject = ((id (*)(id, SEL))objc_msgSend)(workspace, allSel);
    if (![listObject isKindOfClass:[NSArray class]]) return;

    NSMutableArray<NSDictionary *> *apps = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (id proxy in (NSArray *)listObject) {
        @autoreleasepool {
            SEL bidSel = sel_registerName("bundleIdentifier");
            if (![proxy respondsToSelector:bidSel]) continue;
            id bidObject = ((id (*)(id, SEL))objc_msgSend)(proxy, bidSel);
            if (![bidObject isKindOfClass:[NSString class]]) continue;
            NSString *bundleID = (NSString *)bidObject;
            if (bundleID.length == 0 || [seen containsObject:bundleID]) continue;

            BOOL keep = NO;
            SEL typeSel = sel_registerName("applicationType");
            if ([proxy respondsToSelector:typeSel]) {
                id typeObject = ((id (*)(id, SEL))objc_msgSend)(proxy, typeSel);
                if ([typeObject isKindOfClass:[NSString class]] &&
                    [(NSString *)typeObject isEqualToString:@"User"] &&
                    ![bundleID hasPrefix:@"com.apple."]) {
                    keep = YES;
                }
            }
            if ([bundleID isEqualToString:@"com.apple.MobileSMS"]) keep = YES;
            if (!keep) continue;

            NSString *name = nil;
            SEL shortSel = sel_registerName("localizedShortName");
            if ([proxy respondsToSelector:shortSel]) {
                id value = ((id (*)(id, SEL))objc_msgSend)(proxy, shortSel);
                if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) name = value;
            }
            if (name.length == 0) {
                SEL nameSel = sel_registerName("localizedName");
                if ([proxy respondsToSelector:nameSel]) {
                    id value = ((id (*)(id, SEL))objc_msgSend)(proxy, nameSel);
                    if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) name = value;
                }
            }
            if (name.length == 0) name = bundleID;
            [seen addObject:bundleID];
            [apps addObject:@{@"id": bundleID, @"name": name}];
        }
    }

    [apps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];

    id oldValue = FTConfigObject(@"installedApps");
    if ([oldValue isKindOfClass:[NSArray class]] && [(NSArray *)oldValue isEqualToArray:apps]) return;
    FTConfigSetObject(@"installedApps", apps);
    NSLog(@"[FadeTorch] installed app list updated (%lu apps)", (unsigned long)apps.count);
}

__attribute__((constructor)) static void FadeTorchInitialize(void) {
    @autoreleasepool {
        [[FTCallObserver shared] start];
        FTInstallHooks();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                       dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            @autoreleasepool {
                FTRefreshInstalledApps();
            }
        });
    }
}
