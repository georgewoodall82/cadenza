#import "TPNowPlaying.h"
#import "TPPlayer.h"
#import "TPTheme.h"
#import "TPArtwork.h"
#import "TPModels.h"
#import <QuartzCore/QuartzCore.h>

@implementation TPNowPlayingController
@synthesize delegate, sheetSize, bottomInset;

- (void)dealloc {
    [queueRows release];
    [timer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [shownKey release];
    [artShownKey release];
    [super dealloc];
}

static UILabel *TPLabel(CGRect f, UIFont *font, UIColor *color, UITextAlignment al) {
    UILabel *l = [[[UILabel alloc] initWithFrame:f] autorelease];
    l.font = font;
    l.textColor = color;
    l.textAlignment = al;
    l.backgroundColor = [UIColor clearColor];
    return l;
}

static UIButton *TPIconButton(CGRect f, SEL sel, id target) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = f;
    b.showsTouchWhenHighlighted = YES;
    [b addTarget:target action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)loadView {
    CGSize sz = sheetSize;
    if (sz.width < 1 || sz.height < 1) sz = [[UIScreen mainScreen] applicationFrame].size;
    CGFloat W = sz.width, H = sz.height;
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, H)];
    v.backgroundColor = [TPTheme background];
    v.clipsToBounds = YES;
    self.view = v;
    [v release];

    backdrop = [[UIImageView alloc] initWithFrame:v.bounds];
    backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [v addSubview:backdrop];
    [backdrop release];

    // ---- layout, anchored from the bottom so taller screens just get more air
    CGFloat playCY = H - 40 - bottomInset;
    CGFloat timesY = playCY - 58;
    CGFloat scrubY = timesY - 22;
    CGFloat artistY = scrubY - 46;
    CGFloat albumY = artistY + 22;
    CGFloat titleY = artistY - 28;
    CGFloat topPad = 44;
    artSize = titleY - 10 - topPad;
    if (artSize > W - 56) artSize = W - 56;
    if (artSize < 120) artSize = 120;
    CGFloat artY = topPad + (titleY - 10 - topPad - artSize) / 2;

    closeButton = TPIconButton(CGRectMake((W - 80) / 2, 4, 80, 38), @selector(close), self);
    [closeButton setImage:[TPTheme icon:TPIconChevronDown size:28 color:[TPTheme ink75]]
                 forState:UIControlStateNormal];
    closeButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [v addSubview:closeButton];

    queueButton = TPIconButton(CGRectMake(W - 64, 4, 56, 38), @selector(toggleQueue), self);
    queueButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [queueButton setImage:[TPTheme icon:TPIconQueue size:24 color:[TPTheme ink75]] forState:UIControlStateNormal];
    [v addSubview:queueButton];

    queueTable = [[TPTouchTableView alloc] initWithFrame:CGRectMake(0, topPad - 2, W, titleY - 8 - (topPad - 2)) style:UITableViewStylePlain];
    queueTable.backgroundColor = [UIColor clearColor];
    queueTable.separatorStyle = UITableViewCellSeparatorStyleNone;
    queueTable.indicatorStyle = [TPTheme indicatorStyle];
    queueTable.dataSource = self;
    queueTable.delegate = self;
    queueTable.hidden = YES;
    [v addSubview:queueTable];
    [queueTable release];

    artView = [[UIImageView alloc] initWithFrame:CGRectMake((W - artSize) / 2, artY, artSize, artSize)];
    artView.layer.cornerRadius = 8;
    artView.layer.masksToBounds = YES;
    artView.layer.shouldRasterize = YES;
    artView.layer.rasterizationScale = [[UIScreen mainScreen] scale];
    artView.userInteractionEnabled = YES;
    UITapGestureRecognizer *artTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(artTapped)];
    [artView addGestureRecognizer:artTap];
    [artTap release];
    [v addSubview:artView];
    [artView release];
    if ([TPTheme glossCovers]) {
        artGloss = [[UIImageView alloc] initWithImage:[TPTheme coverGlossSize:CGSizeMake(artSize, artSize) radius:8]];
        artGloss.frame = artView.frame;
        [v addSubview:artGloss];
        [artGloss release];
    }

    titleLabel = TPLabel(CGRectMake(24, titleY, W - 48, 26), [TPTheme boldFont:21], [TPTheme ink], UITextAlignmentCenter);
    [v addSubview:titleLabel];
    artistLabel = TPLabel(CGRectMake(24, artistY, W - 48, 22), [TPTheme font:17], [TPTheme accent], UITextAlignmentCenter);
    artistLabel.userInteractionEnabled = YES;
    UITapGestureRecognizer *artistTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(artistTapped)];
    [artistLabel addGestureRecognizer:artistTap];
    [artistTap release];
    [v addSubview:artistLabel];
    albumLabel = TPLabel(CGRectMake(24, albumY, W - 48, 18), [TPTheme font:13], [TPTheme ink50], UITextAlignmentCenter);
    [v addSubview:albumLabel];

    scrubber = [[TPScrubber alloc] initWithFrame:CGRectMake(14, scrubY, W - 28, 30)];
    [scrubber addTarget:self action:@selector(scrubMoved) forControlEvents:UIControlEventValueChanged];
    [scrubber addTarget:self action:@selector(scrubEnded)
       forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [v addSubview:scrubber];
    [scrubber release];

    UIFont *tf = [TPTheme font:11];
    UIColor *tc = [TPTheme ink55];
    elapsedLabel = TPLabel(CGRectMake(24, timesY, 80, 14), tf, tc, UITextAlignmentLeft);
    elapsedLabel.text = @"0:00";
    [v addSubview:elapsedLabel];
    remainingLabel = TPLabel(CGRectMake(W - 24 - 80, timesY, 80, 14), tf, tc, UITextAlignmentRight);
    remainingLabel.text = @"-0:00";
    [v addSubview:remainingLabel];

    playButton = TPIconButton(CGRectMake((W - 72) / 2, playCY - 36, 72, 72), @selector(togglePlay), self);
    [v addSubview:playButton];
    prevButton = TPIconButton(CGRectMake(W / 2 - 36 - 74, playCY - 26, 68, 52), @selector(prevTapped), self);
    if ([TPTheme glossOrbs])
        [prevButton setImage:[TPTheme orbIcon:TPIconPrev diameter:50 iconSize:28 silver:YES] forState:UIControlStateNormal];
    else
        [prevButton setImage:[TPTheme icon:TPIconPrev size:34 color:[TPTheme ink]] forState:UIControlStateNormal];
    [v addSubview:prevButton];
    nextButton = TPIconButton(CGRectMake(W / 2 + 36 + 6, playCY - 26, 68, 52), @selector(nextTapped), self);
    if ([TPTheme glossOrbs])
        [nextButton setImage:[TPTheme orbIcon:TPIconNext diameter:50 iconSize:28 silver:YES] forState:UIControlStateNormal];
    else
        [nextButton setImage:[TPTheme icon:TPIconNext size:34 color:[TPTheme ink]] forState:UIControlStateNormal];
    [v addSubview:nextButton];
    shuffleButton = TPIconButton(CGRectMake(6, playCY - 22, 48, 44), @selector(shuffleTapped), self);
    [v addSubview:shuffleButton];
    repeatButton = TPIconButton(CGRectMake(W - 54, playCY - 22, 48, 44), @selector(repeatTapped), self);
    [v addSubview:repeatButton];

    UISwipeGestureRecognizer *sw = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(close)];
    sw.direction = UISwipeGestureRecognizerDirectionDown;
    [v addGestureRecognizer:sw];
    [sw release];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(trackChanged) name:TPPlayerTrackChangedNotification object:nil];
    [nc addObserver:self selector:@selector(stateChanged) name:TPPlayerStateChangedNotification object:nil];
    [nc addObserver:self selector:@selector(artLoaded:) name:TPArtworkDidLoadNotification object:nil];
    [nc addObserver:self selector:@selector(queueChanged) name:TPPlayerQueueChangedNotification object:nil];
    [self trackChanged];
    [self stateChanged];
}

#pragma mark - updates

- (void)close { [delegate nowPlayingRequestsDismiss]; }

- (void)willShow {
    [self view];
    [self trackChanged];
    [self stateChanged];
    [self tick];
}

// Nothing may change on screen while the sheet slides (it is drawn as one flat bitmap then), so the timer waits.
- (void)beginUpdates {
    [timer invalidate];
    timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [self tick];
}

- (void)didHide {
    [timer invalidate];
    timer = nil;
}

- (void)tick {
    TPPlayer *p = [TPPlayer shared];
    double d = [p duration];
    double t = [p currentTime];
    scrubber.duration = d;
    scrubber.elapsed = t;
    if (!scrubber.dragging) {
        elapsedLabel.text = TPFormatTime(t);
        remainingLabel.text = [@"-" stringByAppendingString:TPFormatTime(d > t ? d - t : 0)];
    }
}

- (void)scrubMoved {
    double t = scrubber.dragTime, d = scrubber.duration;
    elapsedLabel.text = TPFormatTime(t);
    remainingLabel.text = [@"-" stringByAppendingString:TPFormatTime(d > t ? d - t : 0)];
}
- (void)scrubEnded {
    [[TPPlayer shared] seekToTime:scrubber.dragTime];
}

- (void)updateArtForTrack:(TPTrack *)t {
    TPAlbum *al = t.albumRef;
    UIImage *img = al ? [[TPArtworkStore shared] largeForAlbum:al] : nil;
    UIImage *thumb = al ? [[TPArtworkStore shared] thumbForAlbum:al] : nil;
    UIImage *show = img ? img : thumb;
    // Same cover as already shown (and no better picture has arrived since): nothing to rebuild. The backdrop gradient
    // is a bitmap the GPU would have to upload again, which is exactly what we do not want at the moment of the slide.
    NSString *k = al.key ? al.key : @"";
    if (artShownKey && [artShownKey isEqualToString:k] && artShownLarge == (img != nil) && artView.image) return;
    [artShownKey release];
    artShownKey = [k copy];
    artShownLarge = (img != nil);
    if (!show) show = [TPTheme placeholderArtOfSize:artSize];
    artView.image = show;
    UIColor *tint = [TPArtworkStore averageColorOfImage:(thumb ? thumb : img)];
    backdrop.image = [TPTheme backgroundGradientWithColor:tint size:CGSizeMake(64, 480)];
}

- (void)reloadQueue {
    TPPlayer *p = [TPPlayer shared];
    NSMutableArray *rows = [NSMutableArray array];
    if ([p currentTrack]) [rows addObject:[p currentTrack]];
    [rows addObjectsFromArray:[p upcomingTracks]];
    [queueRows release];
    queueRows = [rows retain];
    [queueTable reloadData];
}

- (void)queueChanged { if (showingQueue) [self reloadQueue]; }

- (void)toggleQueue {
    showingQueue = !showingQueue;
    artView.hidden = showingQueue;
    artGloss.hidden = showingQueue;
    queueTable.hidden = !showingQueue;
    if (showingQueue) {
        [self reloadQueue];
        [queueTable setContentOffset:CGPointZero animated:NO];
    }
    UIColor *c = showingQueue ? [TPTheme accent] : [TPTheme ink75];
    [queueButton setImage:[TPTheme icon:TPIconQueue size:24 color:c] forState:UIControlStateNormal];
}

#pragma mark - queue table

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)[queueRows count]; }
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip { return 50; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    TPListCell *cell = (TPListCell *)[tv dequeueReusableCellWithIdentifier:@"qrow"];
    if (!cell) {
        cell = [[[TPListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"qrow"] autorelease];
        cell.backgroundColor = [UIColor clearColor];
        cell.contentView.backgroundColor = [UIColor clearColor];
        cell.rowView.translucent = YES;
    }
    TPTrack *t = [queueRows objectAtIndex:ip.row];
    cell.rowView.titleColor = nil;
    [cell.rowView configureTitle:t.title subtitle:t.artist
                           right:(t.duration > 0 ? TPFormatTime(t.duration) : nil)
                            left:nil album:t.albumRef showArt:YES circle:NO artSize:38
                         playing:(ip.row == 0) disclosure:NO];
    return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    TPTrack *t = [queueRows objectAtIndex:ip.row];
    NSUInteger qi = [[[TPPlayer shared] queue] indexOfObjectIdenticalTo:t];
    if (qi != NSNotFound && ip.row > 0) [[TPPlayer shared] jumpToQueueIndex:(int)qi];
    [tv deselectRowAtIndexPath:ip animated:YES];
}

- (void)trackChanged {
    if (showingQueue) [self reloadQueue];
    TPTrack *t = [[TPPlayer shared] currentTrack];
    titleLabel.text = t ? t.title : @"Not Playing";
    artistLabel.text = t ? t.artist : @"";
    albumLabel.text = t ? t.album : @"";
    [self updateArtForTrack:t];
    if (t) {
        [shownKey release];
        shownKey = [t.albumKey copy];
    }
    [self tick];
}

- (void)artLoaded:(NSNotification *)n {
    TPTrack *t = [[TPPlayer shared] currentTrack];
    if (t && [[[n userInfo] objectForKey:@"key"] isEqualToString:t.albumKey]) [self updateArtForTrack:t];
}

- (void)stateChanged {
    TPPlayer *p = [TPPlayer shared];
    TPIcon pi = [p isPlaying] ? TPIconPause : TPIconPlay;
    if ([TPTheme glossOrbs])
        [playButton setImage:[TPTheme orbIcon:pi diameter:66 iconSize:36] forState:UIControlStateNormal];
    else
        [playButton setImage:[TPTheme icon:pi size:48 color:[TPTheme ink]] forState:UIControlStateNormal];
    UIColor *on = [TPTheme accent];
    UIColor *off = [TPTheme ink55];
    [shuffleButton setImage:[TPTheme icon:TPIconShuffle size:26 color:p.shuffle ? on : off] forState:UIControlStateNormal];
    TPIcon ri = (p.repeatMode == TPRepeatOne) ? TPIconRepeatOne : TPIconRepeat;
    [repeatButton setImage:[TPTheme icon:ri size:26 color:(p.repeatMode == TPRepeatOff) ? off : on] forState:UIControlStateNormal];
}

#pragma mark - actions

- (void)artTapped {
    TPTrack *t = [[TPPlayer shared] currentTrack];
    if (t && t.albumRef) [delegate nowPlayingRequestsAlbum:t.albumRef];
}
- (void)artistTapped {
    TPTrack *t = [[TPPlayer shared] currentTrack];
    NSString *name = [t.albumRef.artist length] ? t.albumRef.artist : t.artist;     // the name the Artists tab groups by
    if ([name length]) [delegate nowPlayingRequestsArtistNamed:name];
}
- (void)togglePlay { [[TPPlayer shared] togglePlayPause]; }
- (void)prevTapped { [[TPPlayer shared] previous]; }
- (void)nextTapped { [[TPPlayer shared] next]; }
- (void)shuffleTapped { [[TPPlayer shared] toggleShuffle]; }
- (void)repeatTapped { [[TPPlayer shared] cycleRepeatMode]; }

@end
