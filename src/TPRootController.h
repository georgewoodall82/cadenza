#import <UIKit/UIKit.h>
#import "TPViews.h"
#import "TPNowPlaying.h"

// Owns the tab bar, the mini player, the library tabs and the Now Playing sheet.
@interface TPRootController : UIViewController <TPTabBarDelegate, TPNowPlayingDelegate> {
    UIView *content;                  // everything below the status bar (the root view itself may extend under it)
    CGFloat topInset;                 // status bar / notch covering the top of the root view
    CGFloat bottomInset;              // home indicator covering the bottom
    UIView *container;
    TPTabBar *tabBar;
    TPMiniPlayer *mini;
    TPProgressBar *scanBar;
    NSMutableArray *tabControllers;   // lazily created UINavigationControllers
    int selectedTab;
    BOOL miniVisible;
    BOOL nowPlayingVisible;
    TPNowPlayingController *nowPlaying;
    NSTimer *miniTimer;
}
- (void)buildInterface;
- (void)showSavedTab;
- (void)showNowPlaying;
- (void)hideNowPlaying;
@end
