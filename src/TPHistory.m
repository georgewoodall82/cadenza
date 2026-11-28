#import "TPHistory.h"
#import "TPPlayer.h"
#import "TPModels.h"

static NSString *const kCountsKey = @"TPPlayCounts";
static NSString *const kRecentKey = @"TPRecentAlbums";
static const int kMaxRecent = 30;

@implementation TPHistory

+ (TPHistory *)shared {
    static TPHistory *h = nil;
    if (!h) h = [[TPHistory alloc] init];
    return h;
}

- (id)init {
    if ((self = [super init])) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSDictionary *c = [ud dictionaryForKey:kCountsKey];
        NSArray *r = [ud arrayForKey:kRecentKey];
        counts = c ? [c mutableCopy] : [[NSMutableDictionary alloc] init];
        recent = r ? [r mutableCopy] : [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)start {
    static BOOL started = NO;
    if (started) return;
    started = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(playerChanged) name:TPPlayerTrackChangedNotification object:nil];
    [nc addObserver:self selector:@selector(playerChanged) name:TPPlayerStateChangedNotification object:nil];
}

- (NSDictionary *)counts { return counts; }
- (NSArray *)recentKeys { return recent; }

// A track counts as played when it is actually playing (restoring the queue at launch does not count).
- (void)playerChanged {
    TPPlayer *p = [TPPlayer shared];
    TPTrack *t = [p currentTrack];
    if (!t || ![p isPlaying] || [t.albumKey length] == 0) return;
    if ([t.path isEqualToString:lastPath]) return;
    [lastPath release];
    lastPath = [t.path copy];
    NSString *key = t.albumKey;
    [counts setObject:[NSNumber numberWithInt:[[counts objectForKey:key] intValue] + 1] forKey:key];
    [recent removeObject:key];
    [recent insertObject:key atIndex:0];
    while ((int)[recent count] > kMaxRecent) [recent removeLastObject];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:counts forKey:kCountsKey];
    [ud setObject:recent forKey:kRecentKey];
}
@end
