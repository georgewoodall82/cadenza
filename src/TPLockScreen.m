#import "TPLockScreen.h"
#import "TPPlayer.h"
#import "TPArtwork.h"
#import "TPModels.h"
#import <UIKit/UIKit.h>
#include <dlfcn.h>

static NSString *TPMPKey(void *handle, const char *symbol, NSString *fallback) {
    NSString **p = handle ? (NSString **)dlsym(handle, symbol) : NULL;
    return (p && *p) ? *p : fallback;
}

@implementation TPLockScreen

static TPLockScreen *sShared = nil;

+ (void)start {
    if (sShared) return;
    if ([[[UIDevice currentDevice] systemVersion] floatValue] < 5.0f) return;
    TPLockScreen *l = [[TPLockScreen alloc] init];
    if (!l->center) { [l release]; return; }
    sShared = l;
}

- (id)init {
    if ((self = [super init])) {
        void *h = dlopen("/System/Library/Frameworks/MediaPlayer.framework/MediaPlayer", RTLD_LAZY);
        Class c = NSClassFromString(@"MPNowPlayingInfoCenter");
        artworkClass = NSClassFromString(@"MPMediaItemArtwork");
        if (c && [c respondsToSelector:@selector(defaultCenter)]) center = [[c performSelector:@selector(defaultCenter)] retain];
        // the real constants if we can find them, their documented values otherwise
        kTitle = [TPMPKey(h, "MPMediaItemPropertyTitle", @"title") retain];
        kArtist = [TPMPKey(h, "MPMediaItemPropertyArtist", @"artist") retain];
        kAlbum = [TPMPKey(h, "MPMediaItemPropertyAlbumTitle", @"albumTitle") retain];
        kDuration = [TPMPKey(h, "MPMediaItemPropertyPlaybackDuration", @"playbackDuration") retain];
        kArtwork = [TPMPKey(h, "MPMediaItemPropertyArtwork", @"artwork") retain];
        kTrackNumber = [TPMPKey(h, "MPMediaItemPropertyAlbumTrackNumber", @"albumTrackNumber") retain];
        kElapsed = [TPMPKey(h, "MPNowPlayingInfoPropertyElapsedPlaybackTime", @"MPNowPlayingInfoPropertyElapsedPlaybackTime") retain];
        kRate = [TPMPKey(h, "MPNowPlayingInfoPropertyPlaybackRate", @"MPNowPlayingInfoPropertyPlaybackRate") retain];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(schedule) name:TPPlayerTrackChangedNotification object:nil];
        [nc addObserver:self selector:@selector(schedule) name:TPPlayerStateChangedNotification object:nil];
        [nc addObserver:self selector:@selector(artworkLoaded:) name:TPArtworkDidLoadNotification object:nil];
        [self schedule];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [center release];
    [kTitle release]; [kArtist release]; [kAlbum release]; [kDuration release];
    [kArtwork release]; [kElapsed release]; [kRate release]; [kTrackNumber release];
    [super dealloc];
}

// Several notifications usually arrive together (track + state + queue): publish once.
- (void)schedule {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(publish) object:nil];
    [self performSelector:@selector(publish) withObject:nil afterDelay:0.05];
}

- (void)artworkLoaded:(NSNotification *)n {
    TPTrack *t = [[TPPlayer shared] currentTrack];
    NSString *key = [[n userInfo] objectForKey:@"key"];
    if (t && t.albumRef && [key isEqualToString:t.albumRef.key]) [self schedule];
}

- (void)publish {
    TPPlayer *p = [TPPlayer shared];
    TPTrack *t = [p currentTrack];
    if (!t) {
        [center performSelector:@selector(setNowPlayingInfo:) withObject:nil];
        return;
    }
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if ([t.title length]) [d setObject:t.title forKey:kTitle];
    if ([t.artist length]) [d setObject:t.artist forKey:kArtist];
    if ([t.album length]) [d setObject:t.album forKey:kAlbum];
    if (t.trackNumber > 0) [d setObject:[NSNumber numberWithInt:t.trackNumber] forKey:kTrackNumber];
    NSTimeInterval dur = [p duration];
    if (dur > 0) [d setObject:[NSNumber numberWithDouble:dur] forKey:kDuration];
    [d setObject:[NSNumber numberWithDouble:[p currentTime]] forKey:kElapsed];
    [d setObject:[NSNumber numberWithDouble:[p isPlaying] ? 1.0 : 0.0] forKey:kRate];
    if (artworkClass && t.albumRef) {
        UIImage *img = [[TPArtworkStore shared] largeForAlbum:t.albumRef];   // cached, or loads and notifies
        if (img) {
            id art = [(id)[artworkClass alloc] initWithImage:img];
            if (art) { [d setObject:art forKey:kArtwork]; [art release]; }
        }
    }
    [center performSelector:@selector(setNowPlayingInfo:) withObject:d];
}

@end
