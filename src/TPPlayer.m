#import "TPPlayer.h"
#import "TPLibrary.h"
#import "TPIPC.h"

NSString *const TPPlayerTrackChangedNotification = @"TPPlayerTrackChanged";
NSString *const TPPlayerStateChangedNotification = @"TPPlayerStateChanged";
NSString *const TPPlayerQueueChangedNotification = @"TPPlayerQueueChanged";

static NSString *const kDaemonPlist = @"/Library/LaunchDaemons/com.ios4music.tempod.plist";

@interface TPPlayer ()
- (NSDictionary *)run:(NSDictionary *)cmd;
- (void)applyState:(NSDictionary *)s;
- (void)pollTick;
@end

@implementation TPPlayer
@synthesize usingBackgroundService = remote;

+ (TPPlayer *)shared {
    static TPPlayer *p = nil;
    if (!p) p = [[TPPlayer alloc] init];
    return p;
}

+ (BOOL)serviceInstalled {
    return [[NSFileManager defaultManager] fileExistsAtPath:kDaemonPlist];
}

+ (BOOL)backgroundPlaybackEnabled {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    return [ud objectForKey:@"TPBackground"] ? [ud boolForKey:@"TPBackground"] : YES;
}
+ (void)setBackgroundPlaybackEnabled:(BOOL)on {
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"TPBackground"];
}

- (id)init {
    if ((self = [super init])) {
        queue = [[NSMutableArray alloc] init];
        lastTrackRev = lastQueueRev = lastStateRev = -1;

        NSDictionary *probe = nil;
        if ([TPPlayer backgroundPlaybackEnabled]) {
            BOOL expected = [[NSFileManager defaultManager] fileExistsAtPath:kDaemonPlist];
            for (int i = 0; i < (expected ? 4 : 1) && !probe; i++) {
                probe = TPIPCRequest([NSDictionary dictionaryWithObject:@"ping" forKey:@"cmd"], 0.6);
                if (!probe && expected) [NSThread sleepForTimeInterval:0.4];
            }
        }
        if (probe) {
            remote = YES;
            NSDictionary *s = [probe objectForKey:@"state"];
            [self applyState:s];
            if ([[s objectForKey:@"qcount"] intValue] > 0) [self syncMirrorFromService];   // adopt what is playing
            poll = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(pollTick) userInfo:nil repeats:YES];
        } else {
            local = [[TPPlayerCore alloc] init];
            local.delegate = self;
            // the user switched the service off: make sure it is not still playing in the background
            TPIPCRequest([NSDictionary dictionaryWithObject:@"pause" forKey:@"cmd"], 0.3);
        }
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(libraryUpdated)
                                                     name:TPLibraryDidUpdateNotification object:nil];
        [self applyEqualizer];
    }
    return self;
}

// The equalizer is global state of the engines (tp_eq.c): in the app's own process when it plays itself, in tempod when
// the service does. Settings live in NSUserDefaults (TPEQOn / TPEQBands / TPEQGains), written by the equalizer page.
- (void)applyEqualizer {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    int bands = (int)[ud integerForKey:@"TPEQBands"] == 10 ? 10 : 5;
    [self applyEqualizerOn:[ud boolForKey:@"TPEQOn"] bands:bands gains:[ud arrayForKey:@"TPEQGains"]];
}

- (void)applyEqualizerOn:(BOOL)on bands:(int)bands gains:(NSArray *)g {
    bands = (bands == 10) ? 10 : 5;
    NSMutableArray *gains = [NSMutableArray arrayWithCapacity:(NSUInteger)bands];
    for (int i = 0; i < bands; i++)
        [gains addObject:(i < (int)[g count] && [[g objectAtIndex:(NSUInteger)i] isKindOfClass:[NSNumber class]])
                         ? [g objectAtIndex:(NSUInteger)i] : [NSNumber numberWithFloat:0]];
    if (local) {                                   // this process plays: the setting is just a lock and a counter
        TPEQConfig cfg;
        memset(&cfg, 0, sizeof(cfg));
        cfg.enabled = on;
        cfg.bands = bands;
        for (int i = 0; i < bands; i++) cfg.gains[i] = [[gains objectAtIndex:(NSUInteger)i] floatValue];
        TPEQSetConfig(&cfg);
        return;
    }
    // The service answers on ITS main thread, which on a 2G is busy decoding: never wait for it here (that made dragging a
    // slider lag by most of a second). A sender thread posts the newest command; commands that pile up meanwhile are dropped.
    NSDictionary *cmd = [NSDictionary dictionaryWithObjectsAndKeys:@"setEQ", @"cmd", [NSNumber numberWithBool:on], @"on",
                         [NSNumber numberWithInt:bands], @"bands", gains, @"gains", nil];
    if (!eqLock) eqLock = [[NSLock alloc] init];
    [eqLock lock];
    [eqPending release];
    eqPending = [cmd retain];
    BOOL start = !eqSending;
    eqSending = YES;
    [eqLock unlock];
    if (start) [NSThread detachNewThreadSelector:@selector(eqSendLoop) toTarget:self withObject:nil];
}

- (void)eqSendLoop {
    for (;;) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        [eqLock lock];
        NSDictionary *c = eqPending;                  // ownership moves to us
        eqPending = nil;
        if (!c) eqSending = NO;
        [eqLock unlock];
        if (!c) { [pool drain]; return; }
        TPIPCRequest(c, 2.0);
        [c release];
        [pool drain];
    }
}

- (NSArray *)queue { return queue; }

#pragma mark - helpers

static TPTrack *TPTrackForPath(NSString *path) {
    TPTrack *t = [[TPLibrary shared] trackForPath:path];
    if (t) return t;
    t = [[[TPTrack alloc] init] autorelease];     // file the library does not know (yet)
    t.path = path;
    [t finalizeTags];
    return t;
}

- (NSArray *)pathsOf:(NSArray *)tracks {
    NSMutableArray *p = [NSMutableArray arrayWithCapacity:[tracks count]];
    for (TPTrack *t in tracks) [p addObject:t.path];
    return p;
}

- (NSDictionary *)snap { return local ? [local state] : state; }

- (double)num:(NSString *)key {
    return [[[self snap] objectForKey:key] doubleValue];
}

#pragma mark - service plumbing

- (NSDictionary *)run:(NSDictionary *)cmd {
    NSDictionary *r;
    if (local) {
        r = [local handleCommand:cmd];               // same dispatcher, no socket
    } else {
        r = TPIPCRequest(cmd, 2.0);
        if (!r) {
            failures++;
            if (failures >= 2) [self fallBackToLocal];
            return nil;
        }
        failures = 0;
        [self applyState:[r objectForKey:@"state"]];
    }
    return r;
}

// The service stopped answering: carry on in-process from where we were.
- (void)fallBackToLocal {
    if (local) return;
    double t = [self currentTime];
    int qi = [self currentQueueIndex];
    remote = NO;
    [poll invalidate];
    poll = nil;
    local = [[TPPlayerCore alloc] init];
    local.delegate = self;
    if ([queue count]) {
        [local setQueuePaths:[self pathsOf:queue] index:qi < 0 ? 0 : qi play:NO time:t shuffled:NO];
        [local setShuffle:[[NSUserDefaults standardUserDefaults] boolForKey:@"TPShuffle"]];
        [local setRepeat:(int)[[NSUserDefaults standardUserDefaults] integerForKey:@"TPRepeat"]];
    }
    [self applyState:[local state]];
    [self applyEqualizer];                 // the global filter settings of this process
}

- (void)syncMirrorFromService {
    NSDictionary *r = TPIPCRequest([NSDictionary dictionaryWithObject:@"queue" forKey:@"cmd"], 3.0);
    NSArray *paths = [r objectForKey:@"paths"];
    if (!paths) return;
    [queue removeAllObjects];
    for (NSString *p in paths) [queue addObject:TPTrackForPath(p)];
    restoredOnce = YES;
    [[NSNotificationCenter defaultCenter] postNotificationName:TPPlayerQueueChangedNotification object:self];
}

- (void)coreDidChange {        // local mode: the core changed something on its own (auto-advance, interruptions)
    [self applyState:[local state]];
}

- (void)pollTick {
    if (!remote) return;
    NSDictionary *r = TPIPCRequest([NSDictionary dictionaryWithObject:@"state" forKey:@"cmd"], 1.5);
    if (!r) {
        if (++failures >= 3) [self fallBackToLocal];
        return;
    }
    failures = 0;
    NSDictionary *s = [r objectForKey:@"state"];
    // the queue changed behind our back (another client): re-sync
    if ([[s objectForKey:@"qcount"] intValue] != (int)[queue count]) [self syncMirrorFromService];
    [self applyState:s];
}

- (void)applyState:(NSDictionary *)s {
    if (!s) return;
    BOOL oldPlaying = [[state objectForKey:@"playing"] boolValue];
    if (local) { [state release]; state = nil; }
    else if (state != s) { [state release]; state = [s retain]; }
    stateAt = CFAbsoluteTimeGetCurrent();
    int tr = [[s objectForKey:@"trackRev"] intValue];
    int qr = [[s objectForKey:@"queueRev"] intValue];
    int sr = [[s objectForKey:@"stateRev"] intValue];
    BOOL playing = [[s objectForKey:@"playing"] boolValue];
    BOOL tChanged = (tr != lastTrackRev), qChanged = (qr != lastQueueRev);
    BOOL sChanged = (sr != lastStateRev) || (playing != lastPlaying) || (playing != oldPlaying && !local);
    lastTrackRev = tr; lastQueueRev = qr; lastStateRev = sr; lastPlaying = playing;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (tChanged) [nc postNotificationName:TPPlayerTrackChangedNotification object:self];
    if (qChanged) [nc postNotificationName:TPPlayerQueueChangedNotification object:self];
    if (sChanged || tChanged) [nc postNotificationName:TPPlayerStateChangedNotification object:self];
}

#pragma mark - state accessors

- (TPTrack *)currentTrack {
    int qi = [self currentQueueIndex];
    return (qi >= 0 && qi < (int)[queue count]) ? [queue objectAtIndex:qi] : nil;
}

- (int)currentQueueIndex {
    NSNumber *n = [[self snap] objectForKey:@"qindex"];
    return n ? [n intValue] : -1;
}

- (BOOL)isPlaying { return [[[self snap] objectForKey:@"playing"] boolValue]; }

- (NSTimeInterval)currentTime {
    double t = [self num:@"time"];
    if (!local && [self isPlaying]) {
        t += CFAbsoluteTimeGetCurrent() - stateAt;
        double d = [self num:@"duration"];
        if (d > 0 && t > d) t = d;
    }
    return t;
}

- (NSTimeInterval)duration {
    double d = [self num:@"duration"];
    if (d <= 0) d = [[self currentTrack] duration];
    return d;
}

- (BOOL)shuffle { return [[[self snap] objectForKey:@"shuffle"] boolValue]; }
- (TPRepeatMode)repeatMode { return (TPRepeatMode)[[[self snap] objectForKey:@"repeat"] intValue]; }

- (void)setShuffle:(BOOL)on {
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"TPShuffle"];
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"setShuffle", @"cmd", [NSNumber numberWithBool:on], @"value", nil]];
}
- (void)setRepeatMode:(TPRepeatMode)m {
    [[NSUserDefaults standardUserDefaults] setInteger:m forKey:@"TPRepeat"];
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"setRepeat", @"cmd", [NSNumber numberWithInt:m], @"value", nil]];
}
- (void)toggleShuffle { [self setShuffle:![self shuffle]]; }
- (void)cycleRepeatMode { [self setRepeatMode:(TPRepeatMode)((self.repeatMode + 1) % 3)]; }

- (NSArray *)upcomingTracks {
    NSDictionary *r = [self run:[NSDictionary dictionaryWithObject:@"upcoming" forKey:@"cmd"]];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *p in [r objectForKey:@"paths"]) [out addObject:TPTrackForPath(p)];
    return out;
}

#pragma mark - commands

- (void)simple:(NSString *)cmd { [self run:[NSDictionary dictionaryWithObject:cmd forKey:@"cmd"]]; }

- (void)playTracks:(NSArray *)tracks startIndex:(int)index {
    if ([tracks count] == 0) return;
    if (index < 0 || index >= (int)[tracks count]) index = 0;
    [queue setArray:tracks];
    restoredOnce = YES;
    // Tapping a song/album plays it in order: a Shuffle button only shuffles the queue it started.
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"TPShuffle"];
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"setQueue", @"cmd", [self pathsOf:tracks], @"paths",
               [NSNumber numberWithInt:index], @"index", [NSNumber numberWithBool:YES], @"play",
               [NSNumber numberWithDouble:0], @"time", [NSNumber numberWithBool:NO], @"shuffle", nil]];
    [self saveState];
}

- (void)playTracksShuffled:(NSArray *)tracks {
    if ([tracks count] == 0) return;
    [queue setArray:tracks];
    restoredOnce = YES;
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"TPShuffle"];
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"setQueue", @"cmd", [self pathsOf:tracks], @"paths",
               [NSNumber numberWithInt:0], @"index", [NSNumber numberWithBool:YES], @"play",
               [NSNumber numberWithBool:YES], @"shuffled", [NSNumber numberWithDouble:0], @"time", nil]];
    [self saveState];
}

- (void)togglePlayPause { [self simple:@"toggle"]; [self saveState]; }
- (void)play { [self simple:@"play"]; }
- (void)pause { [self simple:@"pause"]; [self saveState]; }
- (void)next { [self simple:@"next"]; [self saveState]; }
- (void)previous { [self simple:@"prev"]; [self saveState]; }

- (void)seekToTime:(NSTimeInterval)t {
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"seek", @"cmd", [NSNumber numberWithDouble:t], @"time", nil]];
}

- (void)jumpToQueueIndex:(int)index {
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"jump", @"cmd", [NSNumber numberWithInt:index], @"index", nil]];
    [self saveState];
}

- (void)appendTrack:(TPTrack *)t {
    if (!t) return;
    [queue addObject:t];
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"append", @"cmd", t.path, @"path", nil]];
}

- (void)insertNext:(TPTrack *)t {
    if (!t) return;
    int at = [self currentQueueIndex] + 1;
    if (at < 0 || at > (int)[queue count]) at = (int)[queue count];
    [queue insertObject:t atIndex:at];
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"insertNext", @"cmd", t.path, @"path", nil]];
}

- (void)handleRemoteEvent:(UIEvent *)event {
    if (event.type != UIEventTypeRemoteControl) return;
    switch (event.subtype) {
        case UIEventSubtypeRemoteControlTogglePlayPause: [self togglePlayPause]; break;
        case UIEventSubtypeRemoteControlPlay: [self play]; break;
        case UIEventSubtypeRemoteControlPause: [self pause]; break;
        case UIEventSubtypeRemoteControlStop: [self pause]; break;
        case UIEventSubtypeRemoteControlNextTrack: [self next]; break;
        case UIEventSubtypeRemoteControlPreviousTrack: [self previous]; break;
        default: break;
    }
}

#pragma mark - persistence

- (void)saveState {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    TPTrack *cur = [self currentTrack];
    if (!cur || [queue count] == 0) return;
    int qi = [self currentQueueIndex];
    int limit = (int)[queue count] < 1000 ? (int)[queue count] : 1000;
    int start = 0;
    if ((int)[queue count] > limit) start = qi > limit / 2 ? qi - limit / 2 : 0;
    NSMutableArray *paths = [NSMutableArray array];
    int curIndex = 0;
    for (int i = start; i < start + limit && i < (int)[queue count]; i++) {
        [paths addObject:((TPTrack *)[queue objectAtIndex:i]).path];
        if (i == qi) curIndex = (int)[paths count] - 1;
    }
    NSDictionary *st = [NSDictionary dictionaryWithObjectsAndKeys:
                        paths, @"paths", [NSNumber numberWithInt:curIndex], @"index",
                        [NSNumber numberWithDouble:[self currentTime]], @"time", nil];
    [ud setObject:st forKey:@"TPState"];
    [ud synchronize];
}

// Replace placeholder / stale TPTrack objects with the library's current ones.
- (void)remapMirror {
    TPLibrary *lib = [TPLibrary shared];
    BOOL changed = NO;
    for (int i = 0; i < (int)[queue count]; i++) {
        TPTrack *old = [queue objectAtIndex:i];
        TPTrack *t = [lib trackForPath:old.path];
        if (t && t != old) { [queue replaceObjectAtIndex:i withObject:t]; changed = YES; }
    }
    if (changed) {
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc postNotificationName:TPPlayerTrackChangedNotification object:self];
        [nc postNotificationName:TPPlayerQueueChangedNotification object:self];
    }
}

- (void)libraryUpdated {
    [self restoreStateFromLibrary];
}

- (void)restoreStateFromLibrary {
    if ([[TPLibrary shared].tracks count] == 0) return;
    if ([queue count] > 0 || restoredOnce) {      // something is already loaded / playing: just refresh the objects
        [self remapMirror];
        return;
    }
    restoredOnce = YES;
    NSDictionary *st = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"TPState"];
    if (!st) return;
    NSArray *paths = [st objectForKey:@"paths"];
    int idx = [[st objectForKey:@"index"] intValue];
    NSString *curPath = (idx >= 0 && idx < (int)[paths count]) ? [paths objectAtIndex:idx] : nil;
    NSMutableArray *tracks = [NSMutableArray array];
    int newIdx = 0;
    for (NSString *p in paths) {
        TPTrack *t = [[TPLibrary shared] trackForPath:p];
        if (!t) continue;
        if ([p isEqualToString:curPath]) newIdx = (int)[tracks count];
        [tracks addObject:t];
    }
    if ([tracks count] == 0) return;
    [queue setArray:tracks];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"setQueue", @"cmd", [self pathsOf:tracks], @"paths",
               [NSNumber numberWithInt:newIdx], @"index", [NSNumber numberWithBool:NO], @"play",
               [NSNumber numberWithDouble:[[st objectForKey:@"time"] doubleValue]], @"time",
               [NSNumber numberWithBool:[ud boolForKey:@"TPShuffle"]], @"shuffle", nil]];
    [self run:[NSDictionary dictionaryWithObjectsAndKeys:@"setRepeat", @"cmd",
               [NSNumber numberWithInt:(int)[ud integerForKey:@"TPRepeat"]], @"value", nil]];
}
@end
