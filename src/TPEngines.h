// Audio engine abstraction shared by the app and the background player service (tempod).
// Only Foundation + AudioToolbox are needed, so the daemon stays small.
#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <pthread.h>
#include "tp_eq.h"

typedef enum {
    TPRepeatOff = 0,
    TPRepeatAll,
    TPRepeatOne
} TPRepeatMode;

@protocol TPAudioEngine <NSObject>
- (BOOL)loadPath:(NSString *)path error:(NSError **)err;
- (void)play;
- (void)pause;
- (void)stop;                    // idempotent; must be called before the engine is released
- (BOOL)isPlaying;
- (NSTimeInterval)currentTime;
- (void)setCurrentTime:(NSTimeInterval)t;
- (NSTimeInterval)duration;
- (void)setFinishTarget:(id)target action:(SEL)action;   // fired (main thread) when playback ends naturally

// Gapless hand-over. The core pre-opens the track that follows in an in-order album; when the decoder runs out of the
// current track it carries straight on into the prepared one, in the same audio queue. -prepareNextPath: returns NO
// when that is not possible (other format, other channel count, a hand-over already under way): the core then just
// loads the next track the ordinary way when this one finishes.
- (BOOL)prepareNextPath:(NSString *)path;
- (void)cancelNext;
- (NSString *)nextPath;          // the track prepared and not yet started, or nil
- (NSString *)path;              // the track being heard right now
- (void)setAdvanceTarget:(id)target action:(SEL)action;   // fired (main thread) when playback crosses into the prepared track
@end

// A decoder. All methods except -openPath: run on the engine's decode thread.
@protocol TPPCMSource <NSObject>
- (BOOL)openPath:(NSString *)path;
- (int)channels;                  // 1 or 2
- (double)sampleRate;
- (long long)totalFrames;         // 0 if unknown
- (int)readFrames:(int16_t *)dst max:(int)maxFrames;   // interleaved s16; 0 = end of stream
- (void)seekToFrame:(long long)frame;
@optional
- (BOOL)supportsGapless;          // YES: another instance of this class may be opened ahead of time and chained
@end

// Decode thread -> ring buffer -> AudioQueue. Format specifics live in the source.
@interface TPPCMEngine : NSObject <TPAudioEngine> {
    id<TPPCMSource> source;
    int channels;
    double rate;
    long long totalFrames;

    int16_t *ring;
    int ringCap, ringRd, ringWr, ringCount;
    pthread_mutex_t mu;
    pthread_cond_t cv;
    pthread_cond_t doneCV;

    BOOL quit, threadRunning, decEOF, seekPending, userPlaying, finishSent, loaded;
    long long seekTarget;
    int seekGen;
    long long consumed;           // frames handed to the AudioQueue (a seek rebases it to the seek position)
    long long queued;             // ... of which not yet played
    int outstanding;

    // gapless: next track decoded straight after this one
    Class sourceClass;
    BOOL gaplessOK;               // the source supports chaining
    id<TPPCMSource> nextSource;   // opened ahead of time, not yet decoding
    NSString *curPath, *nextPathStr, *swapPath;
    BOOL gaplessLive;             // the decoder has moved on to the next track but its first frame is not playing yet
    BOOL bndAbsSet;
    int bndInRing;                // frames of the old track still in the ring (ahead of the boundary)
    long long bndAbs;             // `consumed` value at which the new track starts
    long long trackBase;          // `consumed` value at which the track being heard started
    long long swapTotal;          // length of the track after the boundary

    AudioQueueRef queue;
    AudioQueueBufferRef bufs[4];
    TPEQFilter eq;                // equalizer, applied to what goes into the AudioQueue (only touched with `mu` held)

    id finishTarget, advanceTarget;
    SEL finishAction, advanceAction;
}
- (id)initWithSource:(id<TPPCMSource>)src;
@end

// Picks and builds the right engine for a file (Opus decoder or ExtAudioFile for MP3 and friends).
id<TPAudioEngine> TPNewEngineForPath(NSString *path);     // autoreleased
