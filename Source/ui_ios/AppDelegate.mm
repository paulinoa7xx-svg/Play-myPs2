#import "AppDelegate.h"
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
