#import "FTConfig.h"
#import <math.h>

NSString *const FTConfigDomain = @"com.ntonia.fadetorch";
NSString *const FTConfigPath = @"/var/mobile/Library/Preferences/com.ntonia.fadetorch.plist";
static NSString *const FTLegacyDomain = @"com.minis.fadetorch";
static NSString *const FTLegacyPath = @"/var/mobile/Library/Preferences/com.minis.fadetorch.plist";

static const double FTMinDuration = 0.1;
static const double FTMaxDuration = 3.0;
static const double FTDefaultDuration = 0.8;
static const double FTMinStrobeFrequency = 0.0;
static const double FTMaxStrobeFrequency = 15.0;
static const double FTDefaultStrobeFrequency = 5.0;
static const double FTMinNotifyFrequency = 0.0;
static const double FTMaxNotifyFrequency = 15.0;
static const double FTDefaultNotifyFrequency = 5.0;
static const NSInteger FTMinNotifyCount = 0;
static const NSInteger FTMaxNotifyCount = 10;
static const NSInteger FTDefaultNotifyCount = 3;

static NSDictionary *FTFileDictionary(NSString *path) {
    id value = [NSDictionary dictionaryWithContentsOfFile:path];
    return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}

static NSDictionary *FTDaemonDictionary(NSString *domain) {
    CFPropertyListRef value = CFPreferencesCopyMultiple(NULL,
        (__bridge CFStringRef)domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSDictionary *dictionary = (__bridge_transfer NSDictionary *)value;
    return [dictionary isKindOfClass:[NSDictionary class]] ? dictionary : nil;
}

NSMutableDictionary *FTConfigDictionary(void) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    // Migrate settings from the 1.0.x bundle id (com.minis.fadetorch) if present.
    NSDictionary *legacyFile = FTFileDictionary(FTLegacyPath);
    if (legacyFile) [result addEntriesFromDictionary:legacyFile];
    NSDictionary *legacyDaemon = FTDaemonDictionary(FTLegacyDomain);
    if (legacyDaemon) [result addEntriesFromDictionary:legacyDaemon];

    NSDictionary *daemon = FTDaemonDictionary(FTConfigDomain);
    if (daemon) [result addEntriesFromDictionary:daemon];
    NSDictionary *file = FTFileDictionary(FTConfigPath);
    if (file) [result addEntriesFromDictionary:file]; // direct write wins for immediate UI feedback
    return result;
}

id FTConfigObject(NSString *key) {
    id value = FTConfigDictionary()[key];
    if (value == nil || value == (id)kCFNull) return nil;
    return value;
}

double FTConfigDouble(NSString *key, double fallback) {
    id value = FTConfigObject(key);
    return [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : fallback;
}

NSInteger FTConfigInteger(NSString *key, NSInteger fallback) {
    id value = FTConfigObject(key);
    return [value isKindOfClass:[NSNumber class]] ? [value integerValue] : fallback;
}

BOOL FTConfigBool(NSString *key, BOOL fallback) {
    id value = FTConfigObject(key);
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : fallback;
}

void FTConfigSetObject(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)FTConfigDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)FTConfigDomain);

    NSMutableDictionary *dict = FTConfigDictionary();
    dict[key] = value;
    BOOL ok = [dict writeToFile:FTConfigPath atomically:YES];
    if (!ok) {
        NSLog(@"[FadeTorch] settings write failed: %@", FTConfigPath);
    }
    NSLog(@"[FadeTorch] setting %@=%@", key, value);
}

static double FTClampDuration(double value) {
    if (!isfinite(value) || value <= 0.0) return FTDefaultDuration;
    if (value < FTMinDuration) return FTMinDuration;
    if (value > FTMaxDuration) return FTMaxDuration;
    return value;
}

BOOL FTConfigPluginEnabled(void) {
    return FTConfigBool(@"pluginEnabled", YES);
}

BOOL FTConfigEnabled(void) {
    return FTConfigBool(@"enabled", YES);
}

double FTConfigOnDuration(void) {
    return FTClampDuration(FTConfigDouble(@"onDuration", FTDefaultDuration));
}

double FTConfigOffDuration(void) {
    return FTClampDuration(FTConfigDouble(@"offDuration", FTDefaultDuration));
}

BOOL FTConfigStrobeEnabled(void) {
    return FTConfigBool(@"strobeEnabled", NO);
}

double FTConfigStrobeFrequency(void) {
    double value = FTConfigDouble(@"strobeFrequency", FTDefaultStrobeFrequency);
    if (!isfinite(value) || value < 0.0) return FTDefaultStrobeFrequency;
    if (value < FTMinStrobeFrequency) return FTMinStrobeFrequency;
    if (value > FTMaxStrobeFrequency) return FTMaxStrobeFrequency;
    return value;
}

BOOL FTConfigNotifyEnabled(void) {
    return FTConfigBool(@"notifyEnabled", NO);
}

double FTConfigNotifyFrequency(void) {
    double value = FTConfigDouble(@"notifyFrequency", FTDefaultNotifyFrequency);
    if (!isfinite(value) || value < 0.0) return FTDefaultNotifyFrequency;
    if (value < FTMinNotifyFrequency) return FTMinNotifyFrequency;
    if (value > FTMaxNotifyFrequency) return FTMaxNotifyFrequency;
    return value;
}

NSInteger FTConfigNotifyCount(void) {
    NSInteger value = FTConfigInteger(@"notifyCount", FTDefaultNotifyCount);
    if (value < FTMinNotifyCount) return FTMinNotifyCount;
    if (value > FTMaxNotifyCount) return FTMaxNotifyCount;
    return value;
}

BOOL FTConfigNotifyOnlySelectedApps(void) {
    return FTConfigBool(@"notifyOnlySelectedApps", NO);
}

NSArray<NSString *> *FTConfigNotifyApps(void) {
    id value = FTConfigObject(@"notifyApps");
    if (![value isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    for (id item in (NSArray *)value) {
        if (![item isKindOfClass:[NSString class]]) continue;
        NSString *bundleID = [(NSString *)item stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (bundleID.length == 0) continue;
        if (![result containsObject:bundleID]) [result addObject:bundleID];
    }
    return [result copy];
}

BOOL FTConfigUnlockFlashEnabled(void) {
    return FTConfigBool(@"unlockFlashEnabled", NO);
}

BOOL FTConfigMuteFlashEnabled(void) {
    return FTConfigBool(@"muteFlashEnabled", NO);
}

BOOL FTConfigCallFlashEnabled(void) {
    return FTConfigBool(@"callFlashEnabled", NO);
}

double FTConfigSpecialFrequency(void) {
    double value = FTConfigDouble(@"specialFrequency", FTDefaultNotifyFrequency);
    if (!isfinite(value) || value < 0.0) return FTDefaultNotifyFrequency;
    if (value < FTMinNotifyFrequency) return FTMinNotifyFrequency;
    if (value > FTMaxNotifyFrequency) return FTMaxNotifyFrequency;
    return value;
}

NSInteger FTConfigSpecialCount(void) {
    NSInteger value = FTConfigInteger(@"specialCount", FTDefaultNotifyCount);
    if (value < FTMinNotifyCount) return FTMinNotifyCount;
    if (value > FTMaxNotifyCount) return FTMaxNotifyCount;
    return value;
}
