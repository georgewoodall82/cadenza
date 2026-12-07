#import <Foundation/Foundation.h>
#import "TPModels.h"

// Lyrics of one song: either synchronised (every line has a start time, from an LRC file) or plain text.
@interface TPLyrics : NSObject {
    NSArray *lines;         // NSString per line; an empty string is a gap between verses (plain lyrics only)
    double *times;          // synchronised: start time of each line in seconds, ascending; NULL for plain lyrics
    BOOL synced;
}
@property (nonatomic, readonly) NSArray *lines;
@property (nonatomic, readonly) BOOL synced;
// Parses LRC text ("[mm:ss.xx]words", several stamps per line, [offset:ms], <word> stamps ignored, [ar:] style tags skipped).
// Text without any time stamp becomes plain lyrics. nil when nothing readable is in it.
+ (TPLyrics *)lyricsFromString:(NSString *)text;
// Bytes of a text file in whatever encoding it was saved in (UTF-8 with or without BOM, UTF-16, else Latin-1) -> string, or nil.
+ (NSString *)stringFromFileData:(NSData *)data;
- (NSTimeInterval)timeOfLine:(NSInteger)i;          // synchronised only
// Index of the line being sung at `t`, -1 before the first line. Plain lyrics: always -1.
- (NSInteger)lineIndexAtTime:(double)t;
@end

typedef enum {
    TPLyricsLoading,        // being looked up (files, then the network if allowed)
    TPLyricsReady,
    TPLyricsMissing,        // nothing found (and nothing could be asked, or lrclib has none)
    TPLyricsOffline,        // the network lookup failed; tried again later
    TPLyricsInstrumental    // lrclib says there is nothing to sing
} TPLyricsState;

extern NSString *const TPLyricsDidLoadNotification;   // userInfo: path (of the track)

// Finds lyrics for a track, in this order, and the first hit wins:
//   1. a file next to the song with the same name and ".lrc" (synchronised; any letter case),
//   2. lyrics inside the file (MP3: ID3 USLT, Opus / FLAC: LYRICS or UNSYNCEDLYRICS comment, M4A: the lyrics atom; any of them
//      may itself hold LRC text),
//   3. the same name with ".txt" (plain),
//   4. one downloaded earlier (Caches/Tempo/lyrics),
//   5. lrclib.net, when Settings > Download Metadata is on: the synchronised lyrics if lrclib has them for this song (matched on
//      title, artist and length), else the plain ones. The result is kept in Caches/Tempo/lyrics.
// Everything slow runs on one worker thread; the main thread asks and gets a notification when the answer is ready.
@interface TPLyricsStore : NSObject {
    NSMutableDictionary *memory;    // path -> result dictionary (main thread only)
    NSMutableSet *pending;
    NSOperationQueue *queue;
    NSString *dir;
}
+ (TPLyricsStore *)shared;
// The answer for `t` right now. Not known yet -> *state is TPLyricsLoading, nil is returned and the lookup is scheduled
// (TPLyricsDidLoadNotification follows). Main thread.
- (TPLyrics *)lyricsForTrack:(TPTrack *)t state:(TPLyricsState *)state;
- (void)purgeMemory;
- (void)clearDownloaded;
- (unsigned long long)downloadedSize;
@end
