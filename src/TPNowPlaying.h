#import <UIKit/UIKit.h>
#import "TPViews.h"
#import "TPModels.h"
#import "TPLyricsView.h"

@protocol TPNowPlayingDelegate <NSObject>
- (void)nowPlayingRequestsDismiss;
// Tapping the cover / the artist name: close the sheet and open that page.
- (void)nowPlayingRequestsAlbum:(TPAlbum *)album;
- (void)nowPlayingRequestsArtistNamed:(NSString *)name;
@end

// Full-screen player: big artwork, scrubber, transport controls.
@interface TPNowPlayingController : UIViewController <UITableViewDataSource, UITableViewDelegate, TPLyricsViewDelegate, UIGestureRecognizerDelegate> {
    UIImageView *backdrop;
    UIImageView *artView;
    UIImageView *artGloss;      // glass shine over the cover (themes with glossy covers)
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
    UIButton *lyricsButton;
    TPLyricsView *lyricsView;   // replaces the cover while the lyrics are on (Apple Music style: small cover + title above)
    UIImageView *miniArt;
    UILabel *miniTitle;
    UILabel *miniArtist;
    BOOL showingLyrics;         // remembered between launches (TPLyricsShown)
    BOOL shown;                 // between willShow and didHide: lyrics are only looked up while the sheet is (about to be) up
    BOOL updating;              // between beginUpdates and didHide: the sheet is up and still
    NSTimer *lyricsTimer;       // 0.15 s, only while the lyrics are showing; the half-second `timer` is too coarse for line changes
    NSString *lyricsPath;       // the track the lyrics view was asked about
    double seekTarget;          // a tapped line: the player reports the new position a moment later, meanwhile this one is used
    CFAbsoluteTime seekTargetAt;
    UITableView *queueTable;
    NSArray *queueRows;
    BOOL showingQueue;
    NSTimer *timer;
    id<TPNowPlayingDelegate> delegate;
    NSString *shownKey;
    NSString *artShownKey;      // which cover the art / backdrop currently show, so an unchanged one is not rebuilt
    BOOL artShownLarge;
    CGFloat artSize;
    CGSize sheetSize;           // the size the sheet will have (the root controller's content area); zero = application frame
    CGFloat bottomInset;        // home indicator strip the controls must stay clear of
}
@property (nonatomic, assign) id<TPNowPlayingDelegate> delegate;
@property (nonatomic, assign) CGSize sheetSize;           // set both before the view is loaded
@property (nonatomic, assign) CGFloat bottomInset;
- (void)willShow;       // bring the content up to date (no timers: the sheet is about to slide in)
- (void)beginUpdates;   // start the once-per-half-second scrubber timer; call when the slide-in has finished
- (void)didHide;        // stop timers
@end
