#import "PlayBridge.h"
#import "EmulatorViewController.h"
#import "AltServerJitService.h"
#include "AppConfig.h"
#include "PathUtils.h"
#include "PreferenceDefs.h"
#include "../gs/GSHandler.h"
#include "../gs/GSH_OpenGL/GSH_OpenGL.h"
#include "../ui_shared/BootablesProcesses.h"
#include "../ui_shared/BootablesDbClient.h"
#include <unistd.h>

@implementation PlayGame
@end

static BOOL g_emulatorRunning = NO;
static PlayPauseMenuFactory g_pauseMenuFactory = nil;
static UIViewController* (^g_settingsFactory)(void (^)(void)) = nil;

static NSString* ToNSString(const std::string& value)
{
	NSString* result = [NSString stringWithUTF8String:value.c_str()];
	return result ? result : @"";
}

static const char* KeyForSetting(PlaySetting setting)
{
	switch(setting)
	{
	case PlaySettingShowFps:
		return PREFERENCE_UI_SHOWFPS;
	case PlaySettingShowVirtualPad:
		return PREFERENCE_UI_SHOWVIRTUALPAD;
	case PlaySettingVirtualPadOpacity:
		return PREFERENCE_UI_VIRTUALPADOPACITY;
	case PlaySettingHideVirtualPadWithController:
		return PREFERENCE_UI_HIDEVIRTUALPAD_CONTROLLER_CONNECTED;
	case PlaySettingVirtualPadHaptics:
		return PREFERENCE_UI_VIRTUALPAD_HAPTICFEEDBACK;
	case PlaySettingAudioEnabled:
		return PREFERENCE_AUDIO_ENABLEOUTPUT;
	case PlaySettingGsHandler:
		return PREFERENCE_VIDEO_GS_HANDLER;
	case PlaySettingResolutionFactor:
		return PREF_CGSH_OPENGL_RESOLUTION_FACTOR;
	case PlaySettingWidescreen:
		return PREF_CGSHANDLER_WIDESCREEN;
	case PlaySettingForceBilinear:
		return PREF_CGSH_OPENGL_FORCEBILINEARTEXTURES;
	case PlaySettingAltServerJit:
		return PREFERENCE_ALTSTORE_JIT_ENABLED;
	case PlaySettingTvMode:
		return PREFERENCE_TV_MODE;
	}
	return "";
}

@implementation PlayBridge

#pragma mark - Library

+ (NSArray<PlayGame*>*)games
{
	auto bootables = BootablesDb::CClient::GetInstance().GetBootables(BootablesDb::CClient::SORT_METHOD_NONE);
	NSMutableArray<PlayGame*>* result = [NSMutableArray arrayWithCapacity:bootables.size()];
	for(const auto& bootable : bootables)
	{
		PlayGame* game = [[PlayGame alloc] init];
		game.path = ToNSString(bootable.path.native());
		game.title = bootable.title.empty() ? ToNSString(bootable.path.filename().native()) : ToNSString(bootable.title);
		game.discId = ToNSString(bootable.discId);
		game.coverUrl = ToNSString(bootable.coverUrl);
		game.overview = ToNSString(bootable.overview);
		game.lastPlayed = bootable.lastBootedTime > 0 ? [NSDate dateWithTimeIntervalSince1970:bootable.lastBootedTime] : nil;
		game.isHomebrew = (bootable.bootableType & BootableUtils::PS2_ELF) != 0;
		[result addObject:game];
	}
	return result;
}

+ (void)rescanWithFullDeviceScan:(BOOL)fullScan progress:(void (^)(NSString*))progress completion:(void (^)(void))completion
{
	auto report = ^(NSString* message) {
	  dispatch_async(dispatch_get_main_queue(), ^{
		progress(message);
	  });
	};
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
	  if(fullScan)
	  {
		  report(@"Procurando jogos no aparelho…");
		  ScanBootables("/private/var/mobile");
	  }
	  else
	  {
		  auto activeDirs = GetActiveBootableDirectories();
		  if(!activeDirs.empty())
		  {
			  report(@"Verificando pastas conhecidas…");
			  for(const auto& activeDir : activeDirs)
			  {
				  ScanBootables(activeDir, false);
			  }
		  }
	  }
	  report(@"Verificando jogos importados…");
	  ScanBootables(Framework::PathUtils::GetPersonalDataPath());
	  report(@"Limpando arquivos removidos…");
	  PurgeInexistingFiles();
	  report(@"Buscando nomes e capas…");
	  FetchGameTitles();
	  dispatch_async(dispatch_get_main_queue(), ^{
		completion();
	  });
	});
}

+ (void)registerGameAtPath:(NSString*)path
{
	TryRegisterBootable(fs::path([path fileSystemRepresentation]));
}

+ (void)removeGameAtPath:(NSString*)path
{
	BootablesDb::CClient::GetInstance().UnregisterBootable(fs::path([path fileSystemRepresentation]));
}

+ (NSString*)gamesDirectory
{
	auto dir = Framework::PathUtils::GetPersonalDataPath() / "Jogos";
	std::error_code errorCode;
	fs::create_directories(dir, errorCode);
	return ToNSString(dir.native());
}

#pragma mark - Emulator

+ (BOOL)isJitAvailable
{
	//If ppid != 1, we're being run under a debugger (StikDebug, Xcode, etc.)
	if(getppid() != 1) return YES;
	if([[AltServerJitService sharedAltServerJitService] jitEnabled]) return YES;
	std::error_code errorCode;
	fs::directory_iterator dirIterator("/private/var/mobile", errorCode);
	return !errorCode;
}

+ (void)startJitService
{
	[[AltServerJitService sharedAltServerJitService] startProcess];
}

+ (BOOL)isVulkanAvailable
{
#ifdef HAS_GSH_VULKAN
	return YES;
#else
	return NO;
#endif
}

+ (BOOL)isEmulatorRunning
{
	return g_emulatorRunning;
}

+ (void)setEmulatorRunning:(BOOL)running
{
	g_emulatorRunning = running;
}

+ (void)launchGameAtPath:(NSString*)path from:(UIViewController*)presenter
{
	fs::path bootablePath([path fileSystemRepresentation]);
	BootablesDb::CClient::GetInstance().SetLastBootedTime(bootablePath, time(nullptr));
	UIStoryboard* storyboard = [UIStoryboard storyboardWithName:@"Main" bundle:nil];
	EmulatorViewController* emulator = [storyboard instantiateViewControllerWithIdentifier:@"EmulatorViewController"];
	emulator.bootablePath = path;
	emulator.modalPresentationStyle = UIModalPresentationFullScreen;
	emulator.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
	[presenter presentViewController:emulator animated:YES completion:nil];
}

#pragma mark - Settings

+ (BOOL)boolForSetting:(PlaySetting)setting
{
	return CAppConfig::GetInstance().GetPreferenceBoolean(KeyForSetting(setting));
}

+ (void)setBool:(BOOL)value forSetting:(PlaySetting)setting
{
	CAppConfig::GetInstance().SetPreferenceBoolean(KeyForSetting(setting), value);
}

+ (NSInteger)intForSetting:(PlaySetting)setting
{
	return CAppConfig::GetInstance().GetPreferenceInteger(KeyForSetting(setting));
}

+ (void)setInt:(NSInteger)value forSetting:(PlaySetting)setting
{
	CAppConfig::GetInstance().SetPreferenceInteger(KeyForSetting(setting), static_cast<int>(value));
}

+ (void)saveSettings
{
	CAppConfig::GetInstance().Save();
}

+ (NSString*)versionString
{
#ifdef PLAY_VERSION
	return [NSString stringWithFormat:@"%s (%s)", PLAY_VERSION, __DATE__];
#else
	return [NSString stringWithFormat:@"%s", __DATE__];
#endif
}

#pragma mark - Swift UI factories

+ (PlayPauseMenuFactory)pauseMenuFactory
{
	return g_pauseMenuFactory;
}

+ (void)setPauseMenuFactory:(PlayPauseMenuFactory)factory
{
	g_pauseMenuFactory = [factory copy];
}

+ (UIViewController* (^)(void (^)(void)))settingsFactory
{
	return g_settingsFactory;
}

+ (void)setSettingsFactory:(UIViewController* (^)(void (^)(void)))factory
{
	g_settingsFactory = [factory copy];
}

@end
