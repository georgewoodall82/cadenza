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

// Every library track of `artist` that matches one of `titles`, in ranking order (no minimum), at most `limit`: the front of the
// Songs page when sorted by popularity.
+ (NSArray *)rankedTracksOfArtist:(TPArtist *)artist titles:(NSArray *)titles limit:(int)limit;
// `tracks` most played first (never-played ones, and ties, A-Z) / A-Z.
+ (NSArray *)sortedByPlays:(NSArray *)tracks;
+ (NSArray *)sortedByTitle:(NSArray *)tracks;

// The artist's Shuffle: up to `limit` (100) of the artist's tracks ordered from most to least popular, then played in a random order that
// favours the front. The list is Deezer's ranking (`titles`, may be nil) and the most played tracks, taken alternately (Deezer's first,
// a track already taken is skipped), then filled up with random tracks of the artist if that is not enough. The playing order is a
// weighted shuffle of it: every track plays once, but the one at position i is drawn with weight 1/(i+10)^2, so the top of the list
// tends to come first without being fixed (simulated: about 3 in 4 of the first ten songs come from the top 25 of 100; the top song
// plays 7th on average, the 100th around 75th).
+ (NSArray *)popularityOrderOfArtist:(TPArtist *)artist titles:(NSArray *)titles limit:(int)limit;
+ (NSArray *)weightedShuffle:(NSArray *)ranked;
+ (NSArray *)smartShuffleOfArtist:(TPArtist *)artist titles:(NSArray *)titles limit:(int)limit;

- (void)forgetArtist:(NSString *)name;   // after the user picked another Deezer artist
- (void)clearCache;
@end
