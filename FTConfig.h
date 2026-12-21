#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const FTConfigDomain;
extern NSString *const FTConfigPath;

/// Reads both CFPreferences and the on-disk plist so SpringBoard sees changes
/// immediately after the Preferences pane writes them.
id _Nullable FTConfigObject(NSString *key);
double FTConfigDouble(NSString *key, double fallback);
NSInteger FTConfigInteger(NSString *key, NSInteger fallback);
BOOL FTConfigBool(NSString *key, BOOL fallback);
void FTConfigSetObject(NSString *key, id value);
NSMutableDictionary *FTConfigDictionary(void);

BOOL FTConfigPluginEnabled(void);

BOOL FTConfigEnabled(void);
double FTConfigOnDuration(void);
double FTConfigOffDuration(void);

/// Strobe mode ("闪光灯模式") is mutually exclusive with the fade mode.
BOOL FTConfigStrobeEnabled(void);
double FTConfigStrobeFrequency(void);

/// Notification flash ("通知闪烁").
BOOL FTConfigNotifyEnabled(void);
double FTConfigNotifyFrequency(void);
NSInteger FTConfigNotifyCount(void);
BOOL FTConfigNotifyOnlySelectedApps(void);
NSArray<NSString *> *FTConfigNotifyApps(void);

/// Special flash ("特殊闪烁": unlock / mute switch / incoming call).
BOOL FTConfigUnlockFlashEnabled(void);
BOOL FTConfigMuteFlashEnabled(void);
BOOL FTConfigCallFlashEnabled(void);
double FTConfigSpecialFrequency(void);
NSInteger FTConfigSpecialCount(void);

NS_ASSUME_NONNULL_END
