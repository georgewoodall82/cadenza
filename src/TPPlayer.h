#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "TPModels.h"
#import "TPEngines.h"
#import "TPPlayerCore.h"

extern NSString *const TPPlayerTrackChangedNotification;
extern NSString *const TPPlayerStateChangedNotification;
extern NSString *const TPPlayerQueueChangedNotification;

// What the UI talks to. Playback itself happens in TPPlayerCore: inside the background service
// (tempod) when it is running - so music survives closing the app - or in-process otherwise.
@interface TPPlayer : NSObject <TPCoreDelegate> {
    TPPlayerCore *local;          // in-process core (nil while the background service is used)
    BOOL remote;
    NSMutableArray *queue;        // TPTrack mirror of the play queue, in the user's order
    NSDictionary *state;          // last state from the service
    double stateAt;
    int lastTrackRev, lastQueueRev, lastStateRev;
    BOOL lastPlaying;
    int failures;
    BOOL restoredOnce;
    NSTimer *poll;
}
@property (nonatomic, readonly) NSArray *queue;
@property (nonatomic, assign) BOOL shuffle;
@property (nonatomic, assign) TPRepeatMode repeatMode;
@property (nonatomic, readonly) BOOL usingBackgroundService;

+ (TPPlayer *)shared;
+ (BOOL)backgroundPlaybackEnabled;
/* YES when the tempod background service is installed (only on devices that cannot multitask, i.e. iPod touch 2G). */
+ (BOOL)serviceInstalled;
+ (void)setBackgroundPlaybackEnabled:(BOOL)on;

- (TPTrack *)currentTrack;
- (BOOL)isPlaying;
- (NSTimeInterval)currentTime;
- (NSTimeInterval)duration;
- (int)currentQueueIndex;
- (NSArray *)upcomingTracks;

- (void)playTracks:(NSArray *)tracks startIndex:(int)index;
- (void)playTracksShuffled:(NSArray *)tracks;
- (void)togglePlayPause;
- (void)play;
- (void)pause;
- (void)next;
- (void)previous;
- (void)seekToTime:(NSTimeInterval)t;
- (void)cycleRepeatMode;
- (void)toggleShuffle;
- (void)jumpToQueueIndex:(int)index;
- (void)appendTrack:(TPTrack *)t;
- (void)insertNext:(TPTrack *)t;

- (void)saveState;
- (void)restoreStateFromLibrary;
- (void)handleRemoteEvent:(UIEvent *)event;
@end
