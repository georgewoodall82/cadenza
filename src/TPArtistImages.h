#import <UIKit/UIKit.h>

extern NSString *const TPArtistImageDidChangeNotification;   // userInfo: name (the artist name as asked for)
// Small helpers shared with TPTopTracks (worker threads only for the HTTP one).
NSString *TPMD5Hex(NSString *s);
NSString *TPFoldQuotes(NSString *s);                  // typographic apostrophes -> '
NSString *TPLooseNameKey(NSString *name);              // lower-case name without apostrophes: a dictionary key for "the same artist"
NSString *TPJSONField(NSString *seg, NSString *key);   // value of a JSON string field ("key":"..."), escapes decoded, or nil
BOOL TPNamesMatch(NSString *a, NSString *b);           // artist names compare ignoring case, accents, apostrophes
NSData *TPHTTPGet(NSString *urlStr, int *status);      // synchronous GET; *status 0 = the request itself failed

extern NSString *const TPArtistListImageDidLoadNotification; // userInfo: name; a list picture (see listImageForArtist:) is ready

// Artist pictures for the artist page. Two sources end up in the same place on disk
// (Caches/Tempo/artists/<md5 of the lower-case name>.jpg, a 320 px square JPEG, never bigger than needed):
//   1. Deezer (api.deezer.com, the picture of the artist search result: 250 px, or 500 px on retina screens), downloaded in the
//      background when the setting is on (default),
//   2. a picture the user chose from the photo library (kept when the downloaded ones are cleared).
// Everything slow (network, decode, scaling, JPEG) runs on one worker thread; the UI gets a notification.
@interface TPArtistImages : NSObject {
    NSCache *cache;               // decoded 320 px squares
    NSCache *listCache;           // circles baked at list-row size (name|size)
    NSMutableArray *listStack;    // pending list-row loads (disk only, never the network), newest last
    NSMutableSet *onDisk;         // md5 names of the pictures on disk, main thread only (nil = not listed yet)
    NSMutableDictionary *hashCache;   // lower-case name -> md5, main thread only (rows ask on every draw)
    NSString *listSuffix;         // "|44": the list size part of a listCache key, for the size asked last
    int listSuffixSize;
    int listSizes[8];             // the list sizes asked for so far (to drop one artist's baked circles), main thread only
    int listSizeCount;
    BOOL listPaused;              // guarded by cond: the worker leaves list pictures alone (a list is being scrolled)
    CGFloat scale;
    NSMutableArray *stack;        // pending requests (dictionaries), newest last
    NSMutableSet *pending;        // lower-case names queued or in flight
    NSMutableSet *settled;        // names already looked up this session without a result
    NSMutableDictionary *failed;  // name -> NSDate of a network failure (retried after a few minutes)
    NSCondition *cond;
    NSString *dir;
    NSTimeInterval lastNet;       // worker thread only: keeps us under the free API's rate limit
    BOOL started;
}
+ (TPArtistImages *)shared;

+ (BOOL)downloadsEnabled;
+ (void)setDownloadsEnabled:(BOOL)on;

// The square picture, or nil. On a miss the lookup (disk, then download if enabled) is scheduled and
// TPArtistImageDidChangeNotification fires if something turned up. Main thread.
- (UIImage *)imageForArtist:(NSString *)name;
- (BOOL)hasPictureForArtist:(NSString *)name;
// For the artist page: the picture right now if it is cached or already on disk (one 320 px decode on the calling thread,
// the same work the worker would do, no extra memory), nil otherwise. Never downloads; use imageForArtist: for that. Main thread.
- (UIImage *)imageForArtistNow:(NSString *)name;
// For list rows: the picture baked as a circle of `size` points, only if one is already on disk; nil otherwise (the row then
// shows an album cover). This never downloads anything: it loads from disk on the worker thread and posts
// TPArtistListImageDidLoadNotification. Pictures arrive when the artist's own page has been opened. Main thread.
- (UIImage *)listImageForArtist:(NSString *)name size:(CGFloat)size;
// YES if a picture for this artist is on disk (so listImageForArtist: will deliver it shortly): rows then wait for it
// instead of flashing an album cover first. Cheap (a set lookup). Main thread.
- (BOOL)hasDiskPictureForArtist:(NSString *)name;
// A list is being dragged or is gliding: the worker stops loading list pictures (it shares the 2G's one core with the scroll, and
// every finished picture repaints a row mid-scroll). Rows show the empty circle meanwhile; the queue is worked off, newest first,
// after setListLoadingPaused:NO. Always switch it off again (the list's viewWillDisappear does).
- (void)setListLoadingPaused:(BOOL)paused;

// The user's own pick. Scaled and stored on the worker thread; the notification fires when it is ready.
- (void)setUserImage:(UIImage *)image forArtist:(NSString *)name;
// Explicit "download from Deezer": ignores the auto-download setting, a removed picture and an earlier miss, and replaces
// whatever is there (the user's own picture included) if something is found. Always posts the notification, with
// userInfo "result" = "found" / "nothing" / "network" (so the UI can say what happened).
- (void)redownloadPictureForArtist:(NSString *)name;
// Drops the picture (downloaded or chosen) and stops downloading one for this artist.
- (void)removePictureForArtist:(NSString *)name;

- (void)purgeMemory;
- (void)themeChanged;      // drops the baked list circles (they carry the theme's cover gloss)
- (void)clearDownloaded;                    // keeps the user's own pictures
- (unsigned long long)downloadedSize;
@end
