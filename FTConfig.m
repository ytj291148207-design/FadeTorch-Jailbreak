#import "FTConfig.h"
#import <math.h>

NSString *const FTConfigDomain = @"com.minis.fadetorch";
NSString *const FTConfigPath = @"/var/mobile/Library/Preferences/com.minis.fadetorch.plist";

static const double FTMinDuration = 0.1;
static const double FTMaxDuration = 3.0;
static const double FTDefaultDuration = 0.8;

static NSDictionary *FTFileDictionary(NSString *path) {
    id value = [NSDictionary dictionaryWithContentsOfFile:path];
    return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}

static NSDictionary *FTDaemonDictionary(void) {
    CFPropertyListRef value = CFPreferencesCopyMultiple(NULL,
        (__bridge CFStringRef)FTConfigDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSDictionary *dictionary = (__bridge_transfer NSDictionary *)value;
    return [dictionary isKindOfClass:[NSDictionary class]] ? dictionary : nil;
}

NSMutableDictionary *FTConfigDictionary(void) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSDictionary *daemon = FTDaemonDictionary();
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

BOOL FTConfigEnabled(void) {
    return FTConfigBool(@"enabled", YES);
}

double FTConfigOnDuration(void) {
    return FTClampDuration(FTConfigDouble(@"onDuration", FTDefaultDuration));
}

double FTConfigOffDuration(void) {
    return FTClampDuration(FTConfigDouble(@"offDuration", FTDefaultDuration));
}
