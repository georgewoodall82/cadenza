#import <Foundation/Foundation.h>

// What the user has played: per-album play counts and a most-recent-first list of albums.
// Feeds the discovery shelves on the Albums page. Stored in NSUserDefaults (tiny).
@interface TPHistory : NSObject {
    NSMutableDictionary *counts;     // album key -> NSNumber (tracks started)
    NSMutableArray *recent;          // album keys, newest first, max 30
    NSString *lastPath;
    NSMutableDictionary *trackPlays; // track path -> NSNumber (times started); own plist file, saved a few seconds after a change
}
+ (TPHistory *)shared;
- (void)start;                       // begin observing the player
- (NSDictionary *)counts;
- (NSArray *)recentKeys;
- (int)playsForPath:(NSString *)path;     // how often this track was started (0 = never); feeds the artist page's Most Played list
@end
