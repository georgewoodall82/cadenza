#import <UIKit/UIKit.h>
#import "TPLyrics.h"

@class TPLyricsView;
@protocol TPLyricsViewDelegate <NSObject>
// A synchronised line was tapped: play from there.
- (void)lyricsView:(TPLyricsView *)view didSelectTime:(NSTimeInterval)time;
@end

// The lyrics page of Now Playing, in the manner of Apple Music: big bold lines, the line being sung bright and full size,
// the others dim and a little smaller, the page following the song and a tap on a line jumping to it. Plain lyrics are
// a static scrolling text. Colours come from the theme (TPTheme ink), nothing is hard coded.
// The lines are one UILabel each (~40 at most on screen-height content); moving between lines only changes alpha and
// a transform on two of them, which the GPU does on its own, so it stays smooth on an iPod touch 2G.
@interface TPLyricsView : UIView <UIScrollViewDelegate> {
    UIScrollView *scroll;
    UILabel *message;
    TPLyrics *lyrics;
    NSMutableArray *labels;         // UILabel per line (NSNull for a gap)
    CGFloat *tops;                  // y of each line in the scroll view
    CGFloat *heights;
    NSInteger current;              // line being sung, -1 = none yet
    CFAbsoluteTime followResume;    // auto-scroll waits until then (the finger is on the page, or was a moment ago)
    BOOL followPending;
    CGSize laidOut;
    id<TPLyricsViewDelegate> delegate;
}
@property (nonatomic, assign) id<TPLyricsViewDelegate> delegate;
@property (nonatomic, readonly) TPLyrics *lyrics;
- (void)showMessage:(NSString *)text;        // a centred note instead of lyrics ("No lyrics", "Searching...")
- (void)showLyrics:(TPLyrics *)l;
// Highlights the line sung at `t` and scrolls to it. Cheap when the line has not changed. Synchronised lyrics only.
- (void)updateTime:(double)t animated:(BOOL)animated;
@end
