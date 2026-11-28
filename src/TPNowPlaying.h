#import <UIKit/UIKit.h>
#import "TPViews.h"

@protocol TPNowPlayingDelegate <NSObject>
- (void)nowPlayingRequestsDismiss;
@end

// Full-screen player: big artwork, scrubber, transport controls.
@interface TPNowPlayingController : UIViewController <UITableViewDataSource, UITableViewDelegate> {
    UIImageView *backdrop;
    UIImageView *artView;
    UILabel *titleLabel;
    UILabel *artistLabel;
    UILabel *albumLabel;
    UILabel *elapsedLabel;
    UILabel *remainingLabel;
    TPScrubber *scrubber;
    UIButton *playButton;
    UIButton *prevButton;
    UIButton *nextButton;
    UIButton *shuffleButton;
    UIButton *repeatButton;
    UIButton *closeButton;
    UIButton *queueButton;
    UITableView *queueTable;
    NSArray *queueRows;
    BOOL showingQueue;
    NSTimer *timer;
    id<TPNowPlayingDelegate> delegate;
    NSString *shownKey;
    CGFloat artSize;
}
@property (nonatomic, assign) id<TPNowPlayingDelegate> delegate;
- (void)willShow;    // start updating
- (void)didHide;     // stop timers
@end
