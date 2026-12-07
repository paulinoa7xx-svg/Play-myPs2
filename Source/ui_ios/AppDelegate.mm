#import "AppDelegate.h"
#import <AVFoundation/AVFoundation.h>
#import "EmulatorViewController.h"
#include "../gs/GSH_OpenGL/GSH_OpenGL.h"
#include "DebuggerSimulator.h"

@interface AppDelegate ()

@end

@implementation AppDelegate

- (BOOL)application:(UIApplication*)application didFinishLaunchingWithOptions:(NSDictionary*)launchOption
{
	[EmulatorViewController registerPreferences];
	CGSH_OpenGL::RegisterPreferences();

	// Low-latency audio: playback category (follows HDMI/AirPlay to the TV), the core's
	// 44.1 kHz rate to avoid resampling, and a small hardware buffer (~5 ms).
	AVAudioSession* session = [AVAudioSession sharedInstance];
	[session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:AVAudioSessionCategoryOptionMixWithOthers error:nil];
	[session setPreferredSampleRate:44100 error:nil];
	[session setPreferredIOBufferDuration:0.005 error:nil];
	[session setActive:YES error:nil];

	// The library and menus are SwiftUI (Nimbus/*.swift); the game screen stays in the storyboard.
	Class bootstrap = NSClassFromString(@"NimbusBootstrap");
	UIViewController* root = nil;
	if(bootstrap)
	{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
		root = [bootstrap performSelector:@selector(makeRootViewController)];
#pragma clang diagnostic pop
	}
	if(!root)
	{
		root = [[UIStoryboard storyboardWithName:@"Main" bundle:nil] instantiateInitialViewController];
	}
	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.rootViewController = root;
	[self.window makeKeyAndVisible];
	return YES;
}

- (void)applicationWillResignActive:(UIApplication*)application
{
}

- (void)applicationDidEnterBackground:(UIApplication*)application
{
}

- (void)applicationWillEnterForeground:(UIApplication*)application
{
}

- (void)applicationDidBecomeActive:(UIApplication*)application
{
}

- (void)applicationWillTerminate:(UIApplication*)application
{
	StopSimulateDebugger();
}

@end
