#import <Foundation/Foundation.h>
@class TPArtist;

extern NSString *const TPTopTracksDidLoadNotification;   // userInfo: name (the artist name as asked for)

// "Top Songs" for the artist page. Deezer's public API (no key) ranks an artist's tracks by popularity; the first
// 100 titles are cached on disk (Caches/Tempo/toptracks/<md5 of the lower-case name>.plist, with the keys of the artist's
// albums at that time) and matched against the library, so the page lists the ten most popular songs the user actually has:
// when one of the top ten is missing the next title on the list takes its place.
// The ranking is asked for again only when the library gains an album by that artist (a never-asked artist is asked once;
// one Deezer knew nothing about, again after a week). Network and parsing run on one background queue.
// Follows the "Download Artist Info" setting (TPArtistImages +downloadsEnabled); a saved ranking is used either way.
// Without a ranking (offline, setting off, not downloaded yet) the page falls back to the artist's most played local tracks
// (+mostPlayedTracksOfArtist:limit:, counted by TPHistory).
@interface TPTopTracks : NSObject {
    NSMutableDictionary *memory;     // lower-case name -> the saved entry (titles, date, albums); main thread
    NSMutableSet *pending;           // names queued or in flight; main thread
    NSMutableDictionary *failed;     // name -> NSDate of a network failure; main thread
    NSMutableDictionary *epoch;      // name -> NSNumber, bumped by -forgetArtist: so a fetch that was running is ignored; main thread
    NSOperationQueue *queue;
    NSString *dir;
}
+ (TPTopTracks *)shared;

// The ranked titles (most popular first), or nil if none are known. Starts a background fetch when the artist was never asked
// or has an album the saved ranking predates; TPTopTracksDidLoadNotification fires when the new ranking is in. Main thread.
- (NSArray *)titlesForArtist:(TPArtist *)artist;

// The library tracks of `artist` that match `titles`, in ranking order, at most `limit`. Empty when the artist is
// "Various Artists" / "Unknown Artist", has too few tracks for a list to be useful, or fewer than 3 titles match. Main thread.
+ (NSArray *)matchTracksOfArtist:(TPArtist *)artist titles:(NSArray *)titles limit:(int)limit;

// The artist's library tracks that were played at least once, most played first, at most `limit` (empty for an artist with
// few tracks). When none was played yet: the first `limit` songs A-Z, as a placeholder (check -[TPHistory playsForPath:]). Main thread.
+ (NSArray *)mostPlayedTracksOfArtist:(TPArtist *)artist limit:(int)limit;

- (void)forgetArtist:(NSString *)name;   // after the user picked another Deezer artist
- (void)clearCache;
@end
