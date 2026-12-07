#import <UIKit/UIKit.h>
#import <GameController/GameController.h>
#import "iCadeReaderView.h"
#import "VirtualPadView.h"

@interface EmulatorViewController : UIViewController <iCadeEventDelegate>

+ (void)registerPreferences;

@property(nonatomic) iCadeReaderView* iCadeReader;
@property(nonatomic) GCController* gController __attribute__((weak_import));
@property(nonatomic, strong) id connectObserver;
@property(nonatomic, strong) id disconnectObserver;
@property(nonatomic, strong) id currentObserver;
@property(nonatomic, strong) id screenConnectObserver;
@property(nonatomic, strong) id screenDisconnectObserver;
@property(nonatomic, strong) UIWindow* externalWindow;
@property(nonatomic, strong) UIView* tvRenderView;
@property(nonatomic, strong) UIView* tvStatusView;

@property VirtualPadView* virtualPadView;
@property NSString* bootablePath;

@property NSTimer* fpsCounterTimer;
@property UILabel* fpsCounterLabel;
#ifdef PROFILE
@property UILabel* profilerStatsLabel;
#endif

@end
