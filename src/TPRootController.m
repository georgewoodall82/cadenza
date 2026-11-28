#import "TPRootController.h"
#import "TPControllers.h"
#import "TPPlayer.h"
#import "TPTheme.h"
#import "TPLibrary.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kTabH = 49;
static const CGFloat kMiniH = 58;

@implementation TPRootController

- (void)dealloc {
    [miniTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [tabControllers release];
    [nowPlaying release];
    [super dealloc];
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)o {
    return o == UIInterfaceOrientationPortrait;
}

- (void)loadView {
    CGRect f = [[UIScreen mainScreen] applicationFrame];
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = [TPTheme background];
    self.view = v;
    [v release];
    CGFloat W = f.size.width, H = f.size.height;

    container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, H - kTabH)];
    container.backgroundColor = [TPTheme background];
    container.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [v addSubview:container];
    [container release];

    mini = [[TPMiniPlayer alloc] initWithFrame:CGRectMake(0, H - kTabH - kMiniH, W, kMiniH)];
    mini.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    mini.hidden = YES;
    [mini setOpenTarget:self action:@selector(showNowPlaying)];
    [v addSubview:mini];
    [mini release];

    NSArray *titles = [NSArray arrayWithObjects:@"Albums", @"Artists", @"Songs", @"Settings", nil];
    NSArray *icons = [NSArray arrayWithObjects:
                      [NSNumber numberWithInt:TPIconTabAlbums],
                      [NSNumber numberWithInt:TPIconTabArtists],
                      [NSNumber numberWithInt:TPIconTabSongs],
                      [NSNumber numberWithInt:TPIconTabSettings], nil];
    tabBar = [[TPTabBar alloc] initWithFrame:CGRectMake(0, H - kTabH, W, kTabH) titles:titles icons:icons];
    tabBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    tabBar.delegate = self;
    [v addSubview:tabBar];
    [tabBar release];

    // thin scan progress strip along the top edge, only while the library is being scanned
    scanBar = [[TPProgressBar alloc] initWithFrame:CGRectMake(0, 0, W, 3)];
    scanBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    scanBar.layer.cornerRadius = 0;
    scanBar.hidden = YES;
    [v addSubview:scanBar];
    [scanBar release];

    tabControllers = [[NSMutableArray alloc] initWithObjects:[NSNull null], [NSNull null], [NSNull null], [NSNull null], nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(trackChanged) name:TPPlayerTrackChangedNotification object:nil];
    [nc addObserver:self selector:@selector(stateChanged) name:TPPlayerStateChangedNotification object:nil];
    [nc addObserver:self selector:@selector(scanProgress:) name:TPLibraryScanProgressNotification object:nil];

    // Open on Albums, or on Songs if the user was there last time.
    int last = (int)[[NSUserDefaults standardUserDefaults] integerForKey:@"TPLastTab"];
    if (last < 0 || last > 3) last = 0;
    [self selectTab:last];
    tabBar.selected = last;
    [self updateMiniVisibility];
}

- (BOOL)canBecomeFirstResponder { return YES; }

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [[UIApplication sharedApplication] beginReceivingRemoteControlEvents];
    [self becomeFirstResponder];
}

- (void)remoteControlReceivedWithEvent:(UIEvent *)event {
    [[TPPlayer shared] handleRemoteEvent:event];
}

#pragma mark - tabs

- (UIViewController *)controllerForTab:(int)i {
    id c = [tabControllers objectAtIndex:i];
    if (c != [NSNull null]) return c;
    UIViewController *root = nil;
    switch (i) {
        case 0: root = [[TPAlbumsController alloc] init]; break;
        case 1: root = [[TPArtistsController alloc] init]; break;
        case 2: root = [[TPSongsController alloc] init]; break;
        default: root = [[TPSettingsController alloc] init]; break;
    }
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:root];
    [root release];
    nav.navigationBarHidden = YES;
    nav.view.backgroundColor = [TPTheme background];
    [tabControllers replaceObjectAtIndex:i withObject:nav];
    [nav release];
    return nav;
}

- (void)selectTab:(int)i {
    UIViewController *vc = [self controllerForTab:i];
    UIViewController *old = (selectedTab >= 0 && selectedTab < 4) ? [tabControllers objectAtIndex:selectedTab] : nil;
    if ((id)old == [NSNull null]) old = nil;
    if (old && old != vc && [old isViewLoaded]) [old.view removeFromSuperview];
    vc.view.frame = container.bounds;
    vc.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if (vc.view.superview != container) {
        [vc viewWillAppear:NO];
        [container addSubview:vc.view];
        [vc viewDidAppear:NO];
    }
    selectedTab = i;
    [[NSUserDefaults standardUserDefaults] setInteger:i forKey:@"TPLastTab"];
}

- (void)tabBar:(TPTabBar *)bar didSelectIndex:(int)index {
    if (index == selectedTab) {
        // tapping the active tab pops to its root
        UINavigationController *nav = (UINavigationController *)[self controllerForTab:index];
        [nav popToRootViewControllerAnimated:YES];
        return;
    }
    [self selectTab:index];
}

#pragma mark - mini player

- (void)updateMiniVisibility {
    BOOL want = ([[TPPlayer shared] currentTrack] != nil);
    if (want == miniVisible) return;
    miniVisible = want;
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    mini.hidden = !want;
    container.frame = CGRectMake(0, 0, W, H - kTabH - (want ? kMiniH : 0));
}

- (void)trackChanged {
    [self updateMiniVisibility];
    [mini refresh];
}

- (void)stateChanged {
    [mini refresh];
    BOOL playing = [[TPPlayer shared] isPlaying];
    if (playing && !miniTimer && !nowPlayingVisible) {
        miniTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(miniTick) userInfo:nil repeats:YES];
    } else if (!playing && miniTimer) {
        [miniTimer invalidate];
        miniTimer = nil;
    }
}

- (void)miniTick { [mini updateProgress]; }

- (void)scanProgress:(NSNotification *)n {
    TPLibrary *lib = [TPLibrary shared];
    BOOL show = lib.scanning && lib.scanTotal > 0;
    scanBar.hidden = !show;
    if (show) {
        scanBar.progress = (float)lib.scanCount / (float)lib.scanTotal;
    }
}

#pragma mark - now playing sheet

- (void)showNowPlaying {
    if (nowPlayingVisible || ![[TPPlayer shared] currentTrack]) return;
    if (!nowPlaying) {
        nowPlaying = [[TPNowPlayingController alloc] init];
        nowPlaying.delegate = self;
    }
    nowPlayingVisible = YES;
    UIView *v = nowPlaying.view;
    CGRect b = self.view.bounds;
    v.frame = CGRectMake(0, b.size.height, b.size.width, b.size.height);
    [self.view addSubview:v];
    [nowPlaying willShow];
    [miniTimer invalidate];
    miniTimer = nil;
    [UIView beginAnimations:@"np" context:NULL];
    [UIView setAnimationDuration:0.32];
    [UIView setAnimationCurve:UIViewAnimationCurveEaseOut];
    v.frame = b;
    [UIView commitAnimations];
}

- (void)hideNowPlaying {
    if (!nowPlayingVisible) return;
    nowPlayingVisible = NO;
    CGRect b = self.view.bounds;
    [UIView beginAnimations:@"npHide" context:NULL];
    [UIView setAnimationDuration:0.28];
    [UIView setAnimationCurve:UIViewAnimationCurveEaseIn];
    [UIView setAnimationDelegate:self];
    [UIView setAnimationDidStopSelector:@selector(hideFinished:finished:context:)];
    nowPlaying.view.frame = CGRectMake(0, b.size.height, b.size.width, b.size.height);
    [UIView commitAnimations];
}

- (void)hideFinished:(NSString *)anim finished:(NSNumber *)f context:(void *)ctx {
    if (nowPlayingVisible) return;       // reopened mid-animation
    [nowPlaying.view removeFromSuperview];
    [nowPlaying didHide];
    [self stateChanged];                 // restart the mini timer if still playing
    [mini refresh];
}

- (void)nowPlayingRequestsDismiss { [self hideNowPlaying]; }

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
}
@end
