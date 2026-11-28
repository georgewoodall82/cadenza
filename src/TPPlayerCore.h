// The actual player: queue, shuffle/repeat, engines, audio session, interruptions.
// Foundation + AudioToolbox only, so the same class runs inside the background service
// (tempod, which keeps playing after the app is closed) and, as a fallback, inside the app.
#import <Foundation/Foundation.h>
#import "TPEngines.h"
#import "TPIPC.h"

@protocol TPCoreDelegate <NSObject>
- (void)coreDidChange;      // track / queue / play state changed (local mode only)
@end

@interface TPPlayerCore : NSObject <TPIPCHandler> {
    NSMutableArray *queue;        // file paths, in the user's order
    NSMutableArray *order;        // NSNumber indexes into queue (play order)
    int orderPos;
    id<TPAudioEngine> engine;
    BOOL shuffle;
    int repeatMode;
    BOOL wasPlayingBeforeInterruption;
    int consecutiveFailures;
    double pendingSeek;
    int trackRev, queueRev, stateRev;
    NSString *lastError;
    id<TPCoreDelegate> delegate;
}
@property (nonatomic, assign) id<TPCoreDelegate> delegate;

- (void)setQueuePaths:(NSArray *)paths index:(int)index play:(BOOL)play time:(double)time shuffled:(BOOL)shuffled;
- (NSDictionary *)state;
- (NSArray *)queuePaths;
- (NSArray *)upcomingPaths;
- (void)play;
- (void)pause;
- (void)togglePlayPause;
- (void)next;
- (void)previous;
- (void)seekToTime:(double)t;
- (void)jumpToQueueIndex:(int)qi;
- (void)appendPath:(NSString *)p;
- (void)insertNextPath:(NSString *)p;
- (void)setShuffle:(BOOL)on;
- (void)setRepeat:(int)mode;

// IPC / local dispatcher: {cmd: ..., args} -> {ok, state, ...}
- (NSDictionary *)handleCommand:(NSDictionary *)command;
@end
