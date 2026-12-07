#include "PathUtils.h"
#import <QuartzCore/CAMetalLayer.h>
#import "EmulatorViewController.h"
#import "SaveStateViewController.h"
#import "SettingsViewController.h"
#import "RenderView.h"
#import "PlayBridge.h"
#include "../PS2VM.h"
#include "../PS2VM_Preferences.h"
#include "AppConfig.h"
#include "PreferenceDefs.h"
#include "GSH_OpenGLiOS.h"
#ifdef HAS_GSH_VULKAN
#include "GSH_VulkaniOS.h"
#endif
#include "../ui_shared/BootableUtils.h"
#include "PH_Generic.h"
#include "sound/SH_OpenAL/SH_OpenAL.h"
#include "../ui_shared/StatsManager.h"

CPS2VM* g_virtualMachine = nullptr;
CGSHandler::NewFrameEvent::Connection g_gsNewFrameConnection;
#ifdef PROFILE
CPS2VM::NewFrameEvent::Connection g_newFrameConnection;
#endif

@interface EmulatorViewController () <SaveStateDelegate>
@property(nonatomic, strong) SaveStateViewController* saveStateViewController;
@end

@implementation EmulatorViewController

+ (void)registerPreferences
{
	CAppConfig::GetInstance().RegisterPreferenceBoolean(PREFERENCE_UI_SHOWFPS, false);
	CAppConfig::GetInstance().RegisterPreferenceBoolean(PREFERENCE_UI_SHOWVIRTUALPAD, true);
	CAppConfig::GetInstance().RegisterPreferenceBoolean(PREFERENCE_AUDIO_ENABLEOUTPUT, true);
	CAppConfig::GetInstance().RegisterPreferenceInteger(PREFERENCE_VIDEO_GS_HANDLER, PREFERENCE_VALUE_VIDEO_GS_HANDLER_OPENGL);
	CAppConfig::GetInstance().RegisterPreferenceInteger(PREFERENCE_UI_VIRTUALPADOPACITY, 100);
	CAppConfig::GetInstance().RegisterPreferenceBoolean(PREFERENCE_UI_HIDEVIRTUALPAD_CONTROLLER_CONNECTED, true);
	CAppConfig::GetInstance().RegisterPreferenceBoolean(PREFERENCE_UI_VIRTUALPAD_HAPTICFEEDBACK, true);
	CAppConfig::GetInstance().RegisterPreferenceBoolean(PREFERENCE_TV_MODE, true);
}

- (void)viewDidLoad
{
	[[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillResignActiveNotification
	                                                  object:nil
	                                                   queue:[NSOperationQueue mainQueue]
	                                              usingBlock:^(NSNotification* note) {
		                                            [self appResignedActive];
	                                              }];

	[[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
	                                                  object:nil
	                                                   queue:[NSOperationQueue mainQueue]
	                                              usingBlock:^(NSNotification* note) {
		                                            [self appBecameActive];
	                                              }];

	// Turn the storyboard's plain "Menu" button into a discreet floating pill.
	for(UIView* subview in self.view.subviews)
	{
		if(![subview isKindOfClass:[UIButton class]]) continue;
		UIButton* button = (UIButton*)subview;
		[button setTitle:@"☰" forState:UIControlStateNormal];
		[button setTitleColor:[UIColor colorWithWhite:1 alpha:0.85] forState:UIControlStateNormal];
		button.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
		button.layer.cornerRadius = 10;
		button.accessibilityLabel = @"Menu";
	}

	self.iCadeReader = [[iCadeReaderView alloc] init];
	[self.view addSubview:self.iCadeReader];
	self.iCadeReader.delegate = self;
	self.iCadeReader.active = YES;

	self.saveStateViewController = [[UIStoryboard storyboardWithName:@"Main" bundle:nil] instantiateViewControllerWithIdentifier:@"SaveStateViewController"];
	self.saveStateViewController.delegate = self;
	[self addChildViewController:self.saveStateViewController];
	[self.saveStateViewController didMoveToParentViewController:self];
	[self.view addSubview:self.saveStateViewController.view];
	self.saveStateViewController.view.hidden = YES;
	self.saveStateViewController.view.translatesAutoresizingMaskIntoConstraints = false;
	[[self.saveStateViewController.view.topAnchor constraintEqualToAnchor:self.view.topAnchor] setActive:YES];
	[[self.saveStateViewController.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor] setActive:YES];
	[[self.saveStateViewController.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor] setActive:YES];
	[[self.saveStateViewController.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor] setActive:YES];
}

- (void)viewDidAppear:(BOOL)animated
{
	assert(g_virtualMachine == nullptr);
	g_virtualMachine = new CPS2VM();
	g_virtualMachine->Initialize();

	// Keep the screen awake and the system gestures out of the way while playing.
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	[self setNeedsUpdateOfHomeIndicatorAutoHidden];
	[self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];

	// TV mode: if a display is plugged in (USB-C hub / HDMI, AirPlay), the game is drawn there.
	[self attachExternalScreen:[self externalScreen]];
	[self createGSHandler];
	__weak EmulatorViewController* weakSelfForScreens = self;
	self.screenConnectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:UIScreenDidConnectNotification
	                                                                               object:nil
	                                                                                queue:[NSOperationQueue mainQueue]
	                                                                           usingBlock:^(NSNotification* note) {
		                                                                         [weakSelfForScreens moveGameToScreen:note.object];
	                                                                           }];
	self.screenDisconnectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:UIScreenDidDisconnectNotification
	                                                                                  object:nil
	                                                                                   queue:[NSOperationQueue mainQueue]
	                                                                              usingBlock:^(NSNotification* note) {
		                                                                            if(note.object == weakSelfForScreens.externalWindow.screen)
		                                                                            {
			                                                                            [weakSelfForScreens moveGameToScreen:nil];
		                                                                            }
	                                                                              }];

	self.connectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:GCControllerDidConnectNotification
	                                                                         object:nil
	                                                                          queue:[NSOperationQueue mainQueue]
	                                                                     usingBlock:^(NSNotification* note) {
		                                                                   // Switch to the controller that just connected, even mid-game.
		                                                                   [self toggleHardwareController:NO];
		                                                                   [self toggleHardwareController:YES];
		                                                                   [self showBanner:@"Controle conectado"];
	                                                                     }];
	self.disconnectObserver = [[NSNotificationCenter defaultCenter] addObserverForName:GCControllerDidDisconnectNotification
	                                                                            object:nil
	                                                                             queue:[NSOperationQueue mainQueue]
	                                                                        usingBlock:^(NSNotification* note) {
		                                                                      [self toggleHardwareController:NO];
		                                                                      if([[GCController controllers] count])
		                                                                      {
			                                                                      [self toggleHardwareController:YES];
		                                                                      }
		                                                                      else
		                                                                      {
			                                                                      [self showBanner:@"Controle desconectado"];
		                                                                      }
	                                                                        }];

	if(@available(iOS 14.0, *))
	{
		self.currentObserver = [[NSNotificationCenter defaultCenter] addObserverForName:GCControllerDidBecomeCurrentNotification
		                                                                         object:nil
		                                                                          queue:[NSOperationQueue mainQueue]
		                                                                     usingBlock:^(NSNotification* note) {
			                                                                   if(note.object != self.gController)
			                                                                   {
				                                                                   [self toggleHardwareController:NO];
				                                                                   [self toggleHardwareController:YES];
			                                                                   }
		                                                                     }];
	}

	g_virtualMachine->CreatePadHandler(CPH_Generic::GetFactoryFunction());

	if([[GCController controllers] count])
	{
		[self toggleHardwareController:YES];
	}

	[self setupSoundHandler];
	[self updateOnScreenWidgets];

	[PlayBridge setEmulatorRunning:YES];
	[self bootGame];
	if([NSProcessInfo processInfo].lowPowerModeEnabled)
	{
		[self showBanner:@"Modo Pouca Energia ligado: o jogo pode ficar lento"];
	}
}

- (void)bootGame
{
	g_virtualMachine->Pause();
	g_virtualMachine->Reset();

	auto bootablePath = fs::path([self.bootablePath fileSystemRepresentation]);
	if(BootableUtils::IsBootableExecutablePath(bootablePath))
	{
		g_virtualMachine->m_ee->m_os->BootFromFile(bootablePath);
	}
	else
	{
		CAppConfig::GetInstance().SetPreferencePath(PREF_PS2_CDROM0_PATH, bootablePath);
		g_virtualMachine->Reset();
		g_virtualMachine->m_ee->m_os->BootFromCDROM();
	}

	g_virtualMachine->Resume();
}

- (void)viewDidDisappear:(BOOL)animated
{
	// The pause menu is presented over this controller: keep the game alive while it is up.
	if(self.presentedViewController) return;
	[PlayBridge setEmulatorRunning:NO];
	[UIApplication sharedApplication].idleTimerDisabled = NO;
	[[NSNotificationCenter defaultCenter] removeObserver:self.screenConnectObserver];
	[[NSNotificationCenter defaultCenter] removeObserver:self.screenDisconnectObserver];
	[[NSNotificationCenter defaultCenter] removeObserver:self.connectObserver];
	[[NSNotificationCenter defaultCenter] removeObserver:self.currentObserver];
	[[NSNotificationCenter defaultCenter] removeObserver:self.disconnectObserver];
	[self toggleHardwareController:NO];

	[self resetStatsTimer];
	g_virtualMachine->Pause();
	g_virtualMachine->Destroy();
	delete g_virtualMachine;
	g_virtualMachine = nullptr;
	[self attachExternalScreen:nil];
	g_gsNewFrameConnection.reset();
#ifdef PROFILE
	g_newFrameConnection.reset();
#endif
}

- (void)appResignedActive
{
	if(g_virtualMachine)
	{
		g_virtualMachine->Pause();
	}
}

- (void)appBecameActive
{
	if(g_virtualMachine && !self.presentedViewController)
	{
		g_virtualMachine->Resume();
	}
}

- (void)toggleHardwareController:(BOOL)useHardware
{
	if(useHardware)
	{
		GCController* chosen = nil;
		if(@available(iOS 14.0, *))
		{
			if(GCController.current.extendedGamepad) chosen = GCController.current;
		}
		if(!chosen)
		{
			for(GCController* controller in [GCController controllers])
			{
				if(controller.extendedGamepad)
				{
					chosen = controller;
					break;
				}
			}
		}
		self.gController = chosen;
		if(@available(iOS 14.0, *))
		{
			// Xbox / PS / Home button opens the pause menu instead of the system overlay.
			GCControllerButtonInput* homeButton = self.gController.extendedGamepad.buttonHome;
			if(homeButton)
			{
				homeButton.preferredSystemGestureState = GCSystemGestureStateDisabled;
				__weak EmulatorViewController* weakSelf = self;
				homeButton.pressedChangedHandler = ^(GCControllerButtonInput*, float, BOOL pressed) {
				  if(pressed && !weakSelf.presentedViewController)
				  {
					  [weakSelf onPauseButtonClick:nil];
				  }
				};
			}
		}
		if(self.gController.extendedGamepad)
		{
			self.gController.extendedGamepad.valueChangedHandler =
			    ^(GCExtendedGamepad* gamepad, GCControllerElement* element) {
				  auto padHandler = static_cast<CPH_Generic*>(g_virtualMachine->GetPadHandler());
				  if(!padHandler) return;
				  if(element == gamepad.buttonA)
					  padHandler->SetButtonState(PS2::CControllerInfo::CROSS, gamepad.buttonA.pressed);
				  else if(element == gamepad.buttonB)
					  padHandler->SetButtonState(PS2::CControllerInfo::CIRCLE, gamepad.buttonB.pressed);
				  else if(element == gamepad.buttonX)
					  padHandler->SetButtonState(PS2::CControllerInfo::SQUARE, gamepad.buttonX.pressed);
				  else if(element == gamepad.buttonY)
					  padHandler->SetButtonState(PS2::CControllerInfo::TRIANGLE, gamepad.buttonY.pressed);
				  else if(element == gamepad.leftShoulder)
					  padHandler->SetButtonState(PS2::CControllerInfo::L1, gamepad.leftShoulder.pressed);
				  else if(element == gamepad.rightShoulder)
					  padHandler->SetButtonState(PS2::CControllerInfo::R1, gamepad.rightShoulder.pressed);
				  else if(element == gamepad.leftTrigger)
					  padHandler->SetButtonState(PS2::CControllerInfo::L2, gamepad.leftTrigger.pressed);
				  else if(element == gamepad.rightTrigger)
					  padHandler->SetButtonState(PS2::CControllerInfo::R2, gamepad.rightTrigger.pressed);
				  else if(element == gamepad.dpad)
				  {
					  padHandler->SetButtonState(PS2::CControllerInfo::DPAD_UP, gamepad.dpad.up.pressed);
					  padHandler->SetButtonState(PS2::CControllerInfo::DPAD_DOWN, gamepad.dpad.down.pressed);
					  padHandler->SetButtonState(PS2::CControllerInfo::DPAD_LEFT, gamepad.dpad.left.pressed);
					  padHandler->SetButtonState(PS2::CControllerInfo::DPAD_RIGHT, gamepad.dpad.right.pressed);
				  }
				  else if(element == gamepad.leftThumbstick)
				  {
					  padHandler->SetAxisState(PS2::CControllerInfo::ANALOG_LEFT_X, gamepad.leftThumbstick.xAxis.value);
					  padHandler->SetAxisState(PS2::CControllerInfo::ANALOG_LEFT_Y, -gamepad.leftThumbstick.yAxis.value);
				  }
				  else if(element == gamepad.rightThumbstick)
				  {
					  padHandler->SetAxisState(PS2::CControllerInfo::ANALOG_RIGHT_X, gamepad.rightThumbstick.xAxis.value);
					  padHandler->SetAxisState(PS2::CControllerInfo::ANALOG_RIGHT_Y, -gamepad.rightThumbstick.yAxis.value);
				  }
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 120100
				  if(@available(iOS 12.1, *))
				  {
					  if(element == gamepad.leftThumbstickButton)
						  padHandler->SetButtonState(PS2::CControllerInfo::L3, gamepad.leftThumbstickButton.pressed);
					  else if(element == gamepad.rightThumbstickButton)
						  padHandler->SetButtonState(PS2::CControllerInfo::R3, gamepad.rightThumbstickButton.pressed);
				  }
#endif
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 130000
				  if(@available(iOS 13.0, *))
				  {
					  if(element == gamepad.buttonOptions)
						  padHandler->SetButtonState(PS2::CControllerInfo::SELECT, gamepad.buttonOptions.pressed);
					  else if(element == gamepad.buttonMenu)
						  padHandler->SetButtonState(PS2::CControllerInfo::START, gamepad.buttonMenu.pressed);
				  }
#endif
			    };
		}
	}
	else
	{
		if(self.gController)
		{
			if(self.gController.extendedGamepad)
			{
				self.gController.extendedGamepad.valueChangedHandler = nil;
				if(@available(iOS 14.0, *))
				{
					self.gController.extendedGamepad.buttonHome.pressedChangedHandler = nil;
				}
			}
		}
		self.gController = nil;
	}
	[self updateOnScreenWidgets];
}

- (void)resetStatsTimer
{
	if(self.fpsCounterTimer)
	{
		[self.fpsCounterTimer invalidate];
		self.fpsCounterTimer = nil;
	}
}

- (void)updateOnScreenWidgets
{
	auto screenBounds = [[UIScreen mainScreen] bounds];
	if(@available(iOS 11, *))
	{
		UIEdgeInsets insets = self.view.safeAreaInsets;
		screenBounds = UIEdgeInsetsInsetRect(screenBounds, insets);
	}

	//Remove previous widgets
	if(self.virtualPadView)
	{
		[self.virtualPadView removeFromSuperview];
		self.virtualPadView = nil;
	}

	if(self.fpsCounterLabel)
	{
		[self.fpsCounterLabel removeFromSuperview];
		self.fpsCounterLabel = nil;
	}

#ifdef PROFILE
	if(self.profilerStatsLabel)
	{
		[self.profilerStatsLabel removeFromSuperview];
		self.profilerStatsLabel = nil;
	}
#endif

	[self resetStatsTimer];

	if(CAppConfig::GetInstance().GetPreferenceBoolean(PREFERENCE_UI_SHOWVIRTUALPAD) &&
	   !(self.gController && CAppConfig::GetInstance().GetPreferenceBoolean(PREFERENCE_UI_HIDEVIRTUALPAD_CONTROLLER_CONNECTED)))
	{
		auto padHandler = static_cast<CPH_Generic*>(g_virtualMachine->GetPadHandler());
		self.virtualPadView = [[VirtualPadView alloc] initWithFrame:screenBounds padHandler:padHandler];
		[self.view addSubview:self.virtualPadView];
		[self.view sendSubviewToBack:self.virtualPadView];
		int prefTransparency = CAppConfig::GetInstance().GetPreferenceInteger(PREFERENCE_UI_VIRTUALPADOPACITY);
		self.virtualPadView.alpha = CGFloat(prefTransparency / 100.0);
	}

	if(CAppConfig::GetInstance().GetPreferenceBoolean(PREFERENCE_UI_SHOWFPS))
	{
		[self setupFpsCounterWithBounds:screenBounds];
	}
}

- (void)setupSoundHandler
{
	if(CAppConfig::GetInstance().GetPreferenceBoolean(PREFERENCE_AUDIO_ENABLEOUTPUT))
	{
		g_virtualMachine->CreateSoundHandler(&CSH_OpenAL::HandlerFactory);
	}
	else
	{
		g_virtualMachine->DestroySoundHandler();
	}
}

- (void)setupFpsCounterWithBounds:(CGRect)screenBounds
{
	self.fpsCounterLabel = [[UILabel alloc] initWithFrame:screenBounds];
	self.fpsCounterLabel.textColor = [UIColor whiteColor];
	[self.view addSubview:self.fpsCounterLabel];

#ifdef PROFILE
	self.profilerStatsLabel = [[UILabel alloc] initWithFrame:screenBounds];
	self.profilerStatsLabel.textColor = [UIColor whiteColor];
	self.profilerStatsLabel.font = [UIFont fontWithName:@"Courier" size:10.f];
	self.profilerStatsLabel.numberOfLines = 0;
	[self.view addSubview:self.profilerStatsLabel];
#endif

	g_gsNewFrameConnection = g_virtualMachine->GetGSHandler()->OnNewFrame.Connect(std::bind(&CStatsManager::OnGsNewFrame, &CStatsManager::GetInstance(), std::placeholders::_1));
#ifdef PROFILE
	g_newFrameConnection = g_virtualMachine->OnNewFrame.Connect(std::bind(&CStatsManager::OnNewFrame, &CStatsManager::GetInstance(), g_virtualMachine));
#endif
	self.fpsCounterTimer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(updateFpsCounter) userInfo:nil repeats:YES];
}

- (void)updateFpsCounter
{
	uint32 drawCallCount = CStatsManager::GetInstance().GetDrawCalls();
	uint32 frames = CStatsManager::GetInstance().GetFrames();
	uint32 dcpf = (frames != 0) ? (drawCallCount / frames) : 0;
	self.fpsCounterLabel.text = [NSString stringWithFormat:@"%d f/s, %d dc/f", frames, dcpf];
	[self.fpsCounterLabel sizeToFit];
#ifdef PROFILE
	self.profilerStatsLabel.text = [NSString stringWithUTF8String:CStatsManager::GetInstance().GetProfilingInfo().c_str()];
#endif
	CStatsManager::GetInstance().ClearStats();
}

- (void)onLoadStateButtonClick
{
	self.saveStateViewController.action = SaveStateActionLoad;
	self.saveStateViewController.view.hidden = false;
}

- (void)onSaveStateButtonClick
{
	self.saveStateViewController.action = SaveStateActionSave;
	self.saveStateViewController.view.hidden = false;
}

- (void)onExitButtonClick
{
	[self dismissViewControllerAnimated:YES completion:nil];
}

- (IBAction)onPauseButtonClick:(id)sender
{
	if(self.presentedViewController) return;
	PlayPauseMenuFactory factory = PlayBridge.pauseMenuFactory;
	if(!factory)
	{
		[self showLegacyPauseMenu];
		return;
	}
	g_virtualMachine->Pause();

	NSMutableArray<NSNumber*>* occupied = [NSMutableArray array];
	for(uint32 slot = 0; slot < 10; slot++)
	{
		std::error_code errorCode;
		if(fs::exists(g_virtualMachine->GenerateStatePath(slot), errorCode))
		{
			[occupied addObject:@(slot)];
		}
	}

	NSString* title = [[self.bootablePath lastPathComponent] stringByDeletingPathExtension];
	for(PlayGame* game in [PlayBridge games])
	{
		if([game.path isEqualToString:self.bootablePath])
		{
			title = game.title;
			break;
		}
	}

	__weak EmulatorViewController* weakSelf = self;
	UIViewController* menu = factory(title, occupied, ^(PlayPauseAction action, NSInteger slot) {
	  EmulatorViewController* strongSelf = weakSelf;
	  if(!strongSelf) return;
	  [strongSelf dismissViewControllerAnimated:YES
	                                 completion:^{
		                                 [strongSelf handlePauseAction:action slot:slot];
	                                 }];
	});
	[self presentViewController:menu animated:YES completion:nil];
}

- (void)handlePauseAction:(PlayPauseAction)action slot:(NSInteger)slot
{
	// Settings may have changed while the menu was open.
	[self setupSoundHandler];
	[self updateOnScreenWidgets];
	if(auto gsHandler = g_virtualMachine->GetGSHandler())
	{
		gsHandler->NotifyPreferencesChanged();
	}

	switch(action)
	{
	case PlayPauseActionSaveState:
		[self saveStateUsingPosition:static_cast<uint32_t>(slot)];
		[self showBanner:[NSString stringWithFormat:@"Estado salvo no slot %ld", (long)slot + 1]];
		g_virtualMachine->Resume();
		break;
	case PlayPauseActionLoadState:
		[self loadStateUsingPosition:static_cast<uint32_t>(slot)];
		[self showBanner:[NSString stringWithFormat:@"Slot %ld carregado", (long)slot + 1]];
		g_virtualMachine->Resume();
		break;
	case PlayPauseActionReset:
		[self bootGame];
		break;
	case PlayPauseActionExit:
		[self onExitButtonClick];
		break;
	case PlayPauseActionResume:
	default:
		g_virtualMachine->Resume();
		break;
	}
}

- (void)showBanner:(NSString*)text
{
	UILabel* label = [[UILabel alloc] init];
	label.text = [NSString stringWithFormat:@"  %@  ", text];
	label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
	label.textColor = [UIColor whiteColor];
	label.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.85];
	label.layer.cornerRadius = 16;
	label.layer.masksToBounds = YES;
	label.textAlignment = NSTextAlignmentCenter;
	[label sizeToFit];
	CGRect frame = label.frame;
	frame.size.height = 34;
	frame.size.width += 16;
	frame.origin.x = (self.view.bounds.size.width - frame.size.width) / 2;
	frame.origin.y = self.view.safeAreaInsets.top + 12;
	label.frame = frame;
	label.alpha = 0;
	[self.view addSubview:label];
	[UIView animateWithDuration:0.25
	    animations:^{
		  label.alpha = 1;
	    }
	    completion:^(BOOL) {
		  [UIView animateWithDuration:0.4
		                        delay:2.0
		                      options:0
		                   animations:^{
			                 label.alpha = 0;
		                   }
		                   completion:^(BOOL) {
			                 [label removeFromSuperview];
		                   }];
	    }];
}

- (void)showLegacyPauseMenu
{

	UIAlertControllerStyle style = UIAlertControllerStyleAlert;
	if([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPhone)
	{
		style = UIAlertControllerStyleActionSheet;
	}

	UIAlertController* alert = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:style];

	//Load State
	{
		UIAlertAction* action = [UIAlertAction
		    actionWithTitle:@"Load State"
		              style:UIAlertActionStyleDefault
		            handler:^(UIAlertAction*) {
			          [self onLoadStateButtonClick];
		            }];
		[alert addAction:action];
	}

	//Save State
	{
		UIAlertAction* action = [UIAlertAction
		    actionWithTitle:@"Save State"
		              style:UIAlertActionStyleDefault
		            handler:^(UIAlertAction*) {
			          [self onSaveStateButtonClick];
		            }];
		[alert addAction:action];
	}

	//Settings
	{
		UIAlertAction* action = [UIAlertAction
		    actionWithTitle:@"Settings"
		              style:UIAlertActionStyleDefault
		            handler:^(UIAlertAction*) {
			          [self performSegueWithIdentifier:@"showSettings" sender:self];
		            }];
		[alert addAction:action];
	}

	//Resume
	{
		UIAlertAction* action = [UIAlertAction
		    actionWithTitle:@"Resume"
		              style:UIAlertActionStyleCancel
		            handler:nil];
		[alert addAction:action];
	}

	//Exit
	{
		UIAlertAction* action = [UIAlertAction
		    actionWithTitle:@"Exit"
		              style:UIAlertActionStyleDestructive
		            handler:^(UIAlertAction*) {
			          [self onExitButtonClick];
		            }];
		[alert addAction:action];
	}

	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - TV mode (external display)

- (UIScreen*)externalScreen
{
	if(!CAppConfig::GetInstance().GetPreferenceBoolean(PREFERENCE_TV_MODE)) return nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
	for(UIScreen* screen in [UIScreen screens])
	{
		if(screen != [UIScreen mainScreen]) return screen;
	}
#pragma clang diagnostic pop
	return nil;
}

- (CALayer*)renderLayer
{
	return self.tvRenderView ? self.tvRenderView.layer : self.view.layer;
}

- (void)createGSHandler
{
	CALayer* layer = [self renderLayer];
	auto gsHandlerId = CAppConfig::GetInstance().GetPreferenceInteger(PREFERENCE_VIDEO_GS_HANDLER);
	switch(gsHandlerId)
	{
	default:
		[[fallthrough]];
	case PREFERENCE_VALUE_VIDEO_GS_HANDLER_OPENGL:
		g_virtualMachine->CreateGSHandler(CGSH_OpenGLiOS::GetFactoryFunction((CAEAGLLayer*)layer));
		break;
#ifdef HAS_GSH_VULKAN
	case PREFERENCE_VALUE_VIDEO_GS_HANDLER_VULKAN:
		g_virtualMachine->CreateGSHandler(CGSH_VulkaniOS::GetFactoryFunction((CAMetalLayer*)layer));
		break;
#endif
	}
}

// Builds (screen != nil) or removes (screen == nil) the full-screen game window on the TV.
- (void)attachExternalScreen:(UIScreen*)screen
{
	if(self.externalWindow)
	{
		self.externalWindow.hidden = YES;
		self.externalWindow = nil;
		self.tvRenderView = nil;
	}
	[self.tvStatusView removeFromSuperview];
	self.tvStatusView = nil;
	if(!screen) return;

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
	// Native resolution and refresh rate of the TV, with no extra black border.
	if(screen.preferredMode) screen.currentMode = screen.preferredMode;
	screen.overscanCompensation = UIScreenOverscanCompensationNone;
	UIWindow* window = [[UIWindow alloc] initWithFrame:screen.bounds];
	window.screen = screen;
#pragma clang diagnostic pop
	UIViewController* root = [[UIViewController alloc] init];
	root.view.backgroundColor = [UIColor blackColor];
	window.rootViewController = root;

	RenderView* renderView = [[RenderView alloc] initWithFrame:root.view.bounds];
	renderView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	renderView.contentScaleFactor = screen.scale;
	renderView.backgroundColor = [UIColor blackColor];
	[root.view addSubview:renderView];
	window.hidden = NO;
	[window layoutIfNeeded];
	if([renderView.layer isKindOfClass:[CAMetalLayer class]])
	{
		CGSize size = renderView.bounds.size;
		((CAMetalLayer*)renderView.layer).drawableSize = CGSizeMake(size.width * screen.scale, size.height * screen.scale);
	}

	self.externalWindow = window;
	self.tvRenderView = renderView;

	// On the phone: a calm status card; the touch pad (if shown) turns the phone into the controller.
	UILabel* label = [[UILabel alloc] init];
	label.text = @"📺  Jogando na TV\nO iPhone virou controle. Botão Xbox ou ☰ abre o menu.";
	label.numberOfLines = 0;
	label.textAlignment = NSTextAlignmentCenter;
	label.textColor = [UIColor colorWithWhite:1 alpha:0.7];
	label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
	label.translatesAutoresizingMaskIntoConstraints = NO;
	[self.view addSubview:label];
	[self.view sendSubviewToBack:label];
	[[label.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor] setActive:YES];
	[[label.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16] setActive:YES];
	[[label.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor multiplier:0.8] setActive:YES];
	self.tvStatusView = label;
}

// Moves a running game between the iPhone and the TV without losing progress:
// the GS state is saved, the renderer is rebuilt on the new screen, then the state is restored.
- (void)moveGameToScreen:(UIScreen*)screen
{
	if(!g_virtualMachine) return;
	if(screen && !CAppConfig::GetInstance().GetPreferenceBoolean(PREFERENCE_TV_MODE)) return;
	if(screen == self.externalWindow.screen) return;

	auto swapPath = Framework::PathUtils::GetCachePath() / "nimbus_screen_swap.st";
	g_virtualMachine->Pause();
	bool saved = false;
	try
	{
		saved = g_virtualMachine->SaveState(swapPath).get();
	}
	catch(...)
	{
		saved = false;
	}
	g_gsNewFrameConnection.reset();
	g_virtualMachine->DestroyGSHandler();
	[self attachExternalScreen:screen];
	[self createGSHandler];
	if(saved)
	{
		try
		{
			g_virtualMachine->LoadState(swapPath).get();
		}
		catch(...)
		{
		}
	}
	if(auto gsHandler = g_virtualMachine->GetGSHandler())
	{
		gsHandler->NotifyPreferencesChanged();
	}
	[self updateOnScreenWidgets];
	if(!self.presentedViewController)
	{
		g_virtualMachine->Resume();
	}
	[self showBanner:screen ? @"Modo TV ligado" : @"Voltando para a tela do iPhone"];
}

- (BOOL)prefersHomeIndicatorAutoHidden
{
	return YES;
}

- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures
{
	return UIRectEdgeAll;
}

- (BOOL)prefersStatusBarHidden
{
	return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
	return UIInterfaceOrientationMaskLandscape;
}

- (void)prepareForSegue:(UIStoryboardSegue*)segue sender:(id)sender
{
	if([segue.identifier isEqualToString:@"showSettings"])
	{
		UINavigationController* navViewController = segue.destinationViewController;
		SettingsViewController* settingsViewController = (SettingsViewController*)navViewController.visibleViewController;
		settingsViewController.completionHandler = ^(bool) {
		  [self setupSoundHandler];
		  [self updateOnScreenWidgets];
		  auto gsHandler = g_virtualMachine->GetGSHandler();
		  if(gsHandler)
		  {
			  gsHandler->NotifyPreferencesChanged();
		  }
		};
	}
}

#pragma mark -
#pragma mark SaveStateDelegate
- (void)saveStateUsingPosition:(uint32_t)position
{
	auto statePath = g_virtualMachine->GenerateStatePath(position);
	g_virtualMachine->SaveState(statePath);
	NSLog(@"Saved state to '%s'.", statePath.string().c_str());
}

- (void)loadStateUsingPosition:(uint32_t)position
{
	auto statePath = g_virtualMachine->GenerateStatePath(position);
	g_virtualMachine->LoadState(statePath);
	NSLog(@"Loaded state from '%s'.", statePath.string().c_str());
}

@end
