// Pure Objective-C interface between the emulator core and the SwiftUI layer.
// Keep this header free of C++ so it can be imported by the Swift bridging header.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, PlaySetting) {
	PlaySettingShowFps,
	PlaySettingShowVirtualPad,
	PlaySettingVirtualPadOpacity,
	PlaySettingHideVirtualPadWithController,
	PlaySettingVirtualPadHaptics,
	PlaySettingAudioEnabled,
	PlaySettingGsHandler,
	PlaySettingResolutionFactor,
	PlaySettingWidescreen,
	PlaySettingForceBilinear,
	PlaySettingAltServerJit,
	PlaySettingTvMode,
};

typedef NS_ENUM(NSInteger, PlayPauseAction) {
	PlayPauseActionResume,
	PlayPauseActionSaveState,
	PlayPauseActionLoadState,
	PlayPauseActionReset,
	PlayPauseActionExit,
};

@interface PlayGame : NSObject
@property(nonatomic, copy) NSString* path;
@property(nonatomic, copy) NSString* title;
@property(nonatomic, copy) NSString* discId;
@property(nonatomic, copy) NSString* coverUrl;
@property(nonatomic, copy) NSString* overview;
@property(nonatomic, strong, nullable) NSDate* lastPlayed;
@property(nonatomic, assign) BOOL isHomebrew;
@end

typedef void (^PlayPauseHandler)(PlayPauseAction action, NSInteger slot);
typedef UIViewController* _Nonnull (^PlayPauseMenuFactory)(NSString* title, NSArray<NSNumber*>* occupiedSlots, PlayPauseHandler handler);

@interface PlayBridge : NSObject

// Library
+ (NSArray<PlayGame*>*)games;
+ (void)rescanWithFullDeviceScan:(BOOL)fullScan progress:(void (^)(NSString* message))progress completion:(void (^)(void))completion;
+ (void)registerGameAtPath:(NSString*)path;
+ (void)removeGameAtPath:(NSString*)path;
+ (NSString*)gamesDirectory;

// Emulator
+ (BOOL)isJitAvailable;
+ (void)startJitService;
+ (BOOL)isVulkanAvailable;
+ (BOOL)isEmulatorRunning;
+ (void)setEmulatorRunning:(BOOL)running;
+ (void)launchGameAtPath:(NSString*)path from:(UIViewController*)presenter;

// Settings
+ (BOOL)boolForSetting:(PlaySetting)setting;
+ (void)setBool:(BOOL)value forSetting:(PlaySetting)setting;
+ (NSInteger)intForSetting:(PlaySetting)setting;
+ (void)setInt:(NSInteger)value forSetting:(PlaySetting)setting;
+ (void)saveSettings;
+ (NSString*)versionString;

// Swift-provided UI (installed at startup by the Swift layer)
@property(class, nonatomic, copy, nullable) PlayPauseMenuFactory pauseMenuFactory;
@property(class, nonatomic, copy, nullable) UIViewController* _Nonnull (^settingsFactory)(void (^onClose)(void));

@end

NS_ASSUME_NONNULL_END
