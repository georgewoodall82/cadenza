#import "TPControllers.h"
#import "TPLibrary.h"
#import "TPArtwork.h"
#import "TPArtistImages.h"
#import "TPPlayer.h"
#import "TPTheme.h"
#import "TPHistory.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - helpers

static void TPBucket(NSArray *items, NSString *keyPath, NSArray **outLetters, NSArray **outSections) {
    NSMutableDictionary *buckets = [NSMutableDictionary dictionary];
    for (id it in items) {
        NSString *k = [it valueForKey:keyPath];
        unichar ch = TPSectionLetter(k);
        NSString *L = [NSString stringWithCharacters:&ch length:1];
        NSMutableArray *a = [buckets objectForKey:L];
        if (!a) {
            a = [NSMutableArray array];
            [buckets setObject:a forKey:L];
        }
        [a addObject:it];
    }
    NSMutableArray *lets = [NSMutableArray array];
    NSMutableArray *secs = [NSMutableArray array];
    for (unichar c = 'A'; c <= 'Z' + 1; c++) {
        unichar ch = (c == 'Z' + 1) ? '#' : c;
        NSString *L = [NSString stringWithCharacters:&ch length:1];
        NSArray *a = [buckets objectForKey:L];
        if (a) { [lets addObject:L]; [secs addObject:a]; }
    }
    *outLetters = lets;
    *outSections = secs;
}

static TPListCell *TPDequeueListCell(UITableView *tv, NSString *cid) {
    TPListCell *cell = (TPListCell *)[tv dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[[TPListCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid] autorelease];
    return cell;
}

static TPSectionHeader *TPHeaderFor(NSMutableDictionary *cache, NSString *text, CGFloat w) {
    TPSectionHeader *h = [cache objectForKey:text];
    if (!h) {
        h = [[[TPSectionHeader alloc] initWithFrame:CGRectMake(0, 0, w, 28)] autorelease];
        h.text = text;
        [cache setObject:h forKey:text];
    }
    return h;
}

static void TPPushAlbum(UIViewController *from, TPAlbum *a, NSString *backTitle) {
    TPAlbumDetailController *vc = [[TPAlbumDetailController alloc] initWithAlbum:a backTitle:backTitle];
    [from.navigationController pushViewController:vc animated:YES];
    [vc release];
}

#pragma mark - A..Z index strip

@protocol TPIndexBarDelegate <NSObject>
- (void)indexBar:(id)bar didSelectIndex:(int)idx;
@end

@interface TPIndexBar : UIView {
    NSArray *letters;
    id<TPIndexBarDelegate> delegate;
}
@property (nonatomic, retain) NSArray *letters;
@property (nonatomic, assign) id<TPIndexBarDelegate> delegate;
@end

@implementation TPIndexBar
@synthesize letters, delegate;
- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) self.backgroundColor = [UIColor clearColor];
    return self;
}
- (void)dealloc { [letters release]; [super dealloc]; }
- (void)setLetters:(NSArray *)l {
    if (l != letters) { [letters release]; letters = [l retain]; }
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)r {
    int n = (int)[letters count];
    if (n == 0) return;
    CGFloat slot = self.bounds.size.height / n;
    UIFont *f = [TPTheme boldFont:10];
    [[TPTheme accent] set];
    for (int i = 0; i < n; i++)
        [[letters objectAtIndex:i] drawInRect:CGRectMake(0, i * slot + (slot - 12) / 2, self.bounds.size.width, 12)
                                     withFont:f lineBreakMode:UILineBreakModeClip alignment:UITextAlignmentCenter];
}
- (void)notify:(NSSet *)touches {
    int n = (int)[letters count];
    if (n == 0) return;
    CGFloat y = [[touches anyObject] locationInView:self].y;
    int i = (int)(y / (self.bounds.size.height / n));
    if (i < 0) i = 0;
    if (i >= n) i = n - 1;
    [delegate indexBar:self didSelectIndex:i];
}
- (void)touchesBegan:(NSSet *)t withEvent:(UIEvent *)e { [self notify:t]; }
- (void)touchesMoved:(NSSet *)t withEvent:(UIEvent *)e { [self notify:t]; }
@end

#pragma mark - base controller

@implementation TPBaseController

- (NSString *)screenTitle { return @""; }
- (BOOL)isEmpty { return NO; }

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [super dealloc];
}

- (void)loadView {
    CGRect f = [[UIScreen mainScreen] applicationFrame];
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = [TPTheme background];
    self.view = v;
    [v release];
    CGRect b = v.bounds;
    table = [[TPTouchTableView alloc] initWithFrame:b style:UITableViewStylePlain];
    table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    table.backgroundColor = [TPTheme background];
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.indicatorStyle = [TPTheme indicatorStyle];
    table.dataSource = self;
    table.delegate = self;
    [v addSubview:table];
    [table release];
    emptyView = [[TPEmptyView alloc] initWithFrame:CGRectMake(0, 100, b.size.width, b.size.height - 100)];
    emptyView.hidden = YES;
    [v addSubview:emptyView];
    [emptyView release];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(libraryChanged) name:TPLibraryDidUpdateNotification object:nil];
    [nc addObserver:self selector:@selector(scanProgress:) name:TPLibraryScanProgressNotification object:nil];
    [nc addObserver:self selector:@selector(playerChanged) name:TPPlayerTrackChangedNotification object:nil];
    [self libraryChanged];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (needsReload) [table reloadData];
    needsReload = NO;
    NSIndexPath *sel = [table indexPathForSelectedRow];
    if (sel) [table deselectRowAtIndexPath:sel animated:NO];
}

- (void)reloadIfVisible {
    if (self.view.window) {
        [table reloadData];
        needsReload = NO;
    } else {
        needsReload = YES;
    }
}

- (void)libraryChanged {
    [self updateEmptyState];
    [self reloadIfVisible];
}

- (void)scanProgress:(NSNotification *)n {
    [self updateEmptyState];
    [self scanProgressChanged];
}
- (void)scanProgressChanged {}

- (void)playerChanged { [self reloadIfVisible]; }

- (void)updateEmptyState {
    BOOL empty = [self isEmpty];
    emptyView.hidden = !empty;
    [emptyView setProgress:-1];
    if (!empty) return;
    TPLibrary *lib = [TPLibrary shared];
    CGFloat top = table.tableHeaderView ? table.tableHeaderView.frame.size.height + 10 : 100;
    CGRect b = self.view.bounds;
    emptyView.frame = CGRectMake(0, top, b.size.width, b.size.height - top);
    if (lib.scanning) {
        if (lib.scanTotal > 0) {
            [emptyView setHeadline:@"Scanning…"
                              body:[NSString stringWithFormat:@"%d of %d files", lib.scanCount, lib.scanTotal]];
            [emptyView setProgress:(float)lib.scanCount / (float)lib.scanTotal];
        } else {
            [emptyView setHeadline:@"Scanning…" body:@"Looking for music files"];
            [emptyView setProgress:0];
        }
    } else {
        [emptyView setHeadline:@"No Music"
                          body:@"Copy music files to\n/var/mobile/Media/Music\nwith SSH or SFTP, then open Settings and tap Rescan Library."];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 1; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return 0; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    return [[[UITableViewCell alloc] init] autorelease];
}
@end

#pragma mark - Songs

@implementation TPSongsController

- (NSString *)screenTitle { return @"Songs"; }

- (void)dealloc {
    [letters release]; [sections release]; [filtered release]; [headerCache release];
    [super dealloc];
}

- (BOOL)isEmpty { return [[TPLibrary shared].tracks count] == 0; }

- (void)loadView {
    [super loadView];
    CGFloat w = self.view.bounds.size.width;
    headerCache = [[NSMutableDictionary alloc] init];
    UIView *hv = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 110)];
    hv.backgroundColor = [TPTheme background];
    TPTitleHeader *th = [[TPTitleHeader alloc] initWithTitle:@"Songs" width:w];
    header = th;
    th.actionButton.hidden = NO;
    [th.actionButton setTitle:@"Shuffle" forState:UIControlStateNormal];
    [th.actionButton addTarget:self action:@selector(shuffleAll) forControlEvents:UIControlEventTouchUpInside];
    [hv addSubview:th];
    [th release];
    search = [[TPSearchField alloc] initWithWidth:w];
    search.frame = CGRectMake(0, 62, w, 48);
    search.field.delegate = self;
    [hv addSubview:search];
    [search release];
    table.tableHeaderView = hv;
    [hv release];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(searchChanged:)
                                                 name:UITextFieldTextDidChangeNotification object:search.field];

    TPIndexBar *ib = [[TPIndexBar alloc] initWithFrame:CGRectMake(w - 20, 70, 20, self.view.bounds.size.height - 80)];
    ib.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleHeight;
    ib.delegate = (id<TPIndexBarDelegate>)self;
    ib.tag = 77;
    [self.view addSubview:ib];
    [ib release];
}

- (void)indexBar:(id)bar didSelectIndex:(int)idx {
    if (filtered || idx >= (int)[sections count]) return;
    [table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:idx]
                 atScrollPosition:UITableViewScrollPositionTop animated:NO];
}

- (void)libraryChanged {
    NSArray *all = [TPLibrary shared].tracks;
    NSArray *l = nil, *s = nil;
    TPBucket(all, @"sortTitle", &l, &s);
    [letters release]; letters = [l retain];
    [sections release]; sections = [s retain];
    [filtered release]; filtered = nil;
    search.field.text = @"";
    header.subtitleLabel.text = [all count] ? [NSString stringWithFormat:@"%d songs", (int)[all count]] : @"";
    TPIndexBar *ib = (TPIndexBar *)[self.view viewWithTag:77];
    ib.letters = letters;
    ib.hidden = ([letters count] < 2);
    [super libraryChanged];
}

- (void)searchChanged:(NSNotification *)n {
    NSString *q = [[search.field.text lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    [filtered release];
    filtered = nil;
    if ([q length]) {
        NSMutableArray *r = [NSMutableArray array];
        for (TPTrack *t in [TPLibrary shared].tracks)
            if ([[t searchKey] rangeOfString:q].location != NSNotFound) [r addObject:t];
        filtered = [r retain];
        header.subtitleLabel.text = [NSString stringWithFormat:@"%d results", (int)[r count]];
    } else {
        header.subtitleLabel.text = [NSString stringWithFormat:@"%d songs", (int)[[TPLibrary shared].tracks count]];
    }
    [self view];
    ((TPIndexBar *)[self.view viewWithTag:77]).hidden = (filtered != nil || [letters count] < 2);
    [table reloadData];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [tf resignFirstResponder]; return YES; }
- (void)scrollViewWillBeginDragging:(UIScrollView *)sv { [search.field resignFirstResponder]; }

- (void)shuffleAll {
    NSArray *list = filtered ? filtered : [TPLibrary shared].tracks;
    [[TPPlayer shared] playTracksShuffled:list];
}

- (TPTrack *)trackAtIndexPath:(NSIndexPath *)ip {
    if (filtered) return [filtered objectAtIndex:ip.row];
    return [[sections objectAtIndex:ip.section] objectAtIndex:ip.row];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return filtered ? 1 : (NSInteger)[sections count]; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    if (filtered) return (NSInteger)[filtered count];
    return (NSInteger)[[sections objectAtIndex:s] count];
}
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip { return 56; }
- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)s { return filtered ? 0 : 28; }
- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)s {
    if (filtered) return nil;
    return TPHeaderFor(headerCache, [letters objectAtIndex:s], tv.bounds.size.width);
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    TPListCell *cell = TPDequeueListCell(tv, @"song");
    TPTrack *t = [self trackAtIndexPath:ip];
    cell.rowView.titleColor = nil;
    [cell.rowView configureTitle:t.title
                        subtitle:[NSString stringWithFormat:@"%@ — %@", t.artist, t.album]
                           right:(t.duration > 0 ? TPFormatTime(t.duration) : nil)
                            left:nil album:t.albumRef showArt:YES circle:NO artSize:44
                         playing:(t == [[TPPlayer shared] currentTrack]) disclosure:NO];
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [search.field resignFirstResponder];
    TPTrack *t = [self trackAtIndexPath:ip];
    NSArray *list = filtered ? filtered : [TPLibrary shared].tracks;
    NSUInteger found = [list indexOfObjectIdenticalTo:t];       // NSNotFound is not an int on 64-bit
    int idx = found == NSNotFound ? 0 : (int)found;
    [[TPPlayer shared] playTracks:list startIndex:idx];
    [tv deselectRowAtIndexPath:ip animated:YES];
}
@end

#pragma mark - Albums

@implementation TPAlbumsController

enum { TPSortTitle = 0, TPSortArtist = 1, TPSortRecent = 2, TPSortYear = 3 };
static NSString *const kAlbumSortKey = @"TPAlbumSort";
static NSString *const kAlbumViewKey = @"TPAlbumView";
static const int kAlbumTag = 79;
static const int kShelfCount = 12;          // covers per shelf
static const CGFloat kShelfSide = 104;
static const CGFloat kShelfHeight = 34 + 104 + 39 + 14;   // title row + cover + caption + gap

static NSInteger TPCmpAlbumsByArtist(id a, id b, void *ctx) {
    NSComparisonResult r = [[a sortArtist] compare:[b sortArtist]];
    if (r != NSOrderedSame) return r;
    int ya = [a year], yb = [b year];
    if (ya != yb) return ya < yb ? NSOrderedAscending : NSOrderedDescending;
    return [[a sortTitle] compare:[b sortTitle]];
}
static NSInteger TPCmpAlbumsByRecent(id a, id b, void *ctx) {
    double ta = [a added], tb = [b added];
    if (ta != tb) return ta > tb ? NSOrderedAscending : NSOrderedDescending;
    return [[a sortTitle] compare:[b sortTitle]];
}
static NSInteger TPCmpAlbumsByYear(id a, id b, void *ctx) {
    int ya = [a year] ? [a year] : -1, yb = [b year] ? [b year] : -1;      // newest first, undated last
    if (ya != yb) return ya > yb ? NSOrderedAscending : NSOrderedDescending;
    return [[a sortTitle] compare:[b sortTitle]];
}
static NSInteger TPCmpAlbumsByPlays(id a, id b, void *ctx) {
    NSDictionary *c = (NSDictionary *)ctx;
    int ca = [[c objectForKey:[a key]] intValue], cb = [[c objectForKey:[b key]] intValue];
    if (ca != cb) return ca > cb ? NSOrderedAscending : NSOrderedDescending;
    return [[a sortTitle] compare:[b sortTitle]];
}

// n random elements of `src` (partial Fisher-Yates)
static NSArray *TPRandomPick(NSArray *src, int n) {
    NSMutableArray *m = [NSMutableArray arrayWithArray:src];
    int count = (int)[m count];
    if (n > count) n = count;
    for (int i = 0; i < n; i++) {
        int j = i + (int)(arc4random() % (unsigned)(count - i));
        [m exchangeObjectAtIndex:i withObjectAtIndex:j];
    }
    return [m subarrayWithRange:NSMakeRange(0, n)];
}

- (NSString *)screenTitle { return @"Albums"; }

- (void)dealloc {
    [ordered release]; [sectionTitles release]; [sections release]; [indexTitles release]; [indexTargets release];
    [filtered release]; [albumByKey release]; [shelfSpecs release]; [discoverPick release]; [throwbackPick release];
    [throwbackTitle release]; [headerCache release]; [shelvesView release]; [controlsView release]; [shelfSig release];
    [super dealloc];
}

- (BOOL)isEmpty { return [[TPLibrary shared].albums count] == 0; }

- (void)loadView {
    [super loadView];
    CGFloat w = self.view.bounds.size.width;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    sortMode = (int)[ud integerForKey:kAlbumSortKey];
    if (sortMode < 0 || sortMode > TPSortYear) sortMode = TPSortTitle;
    gridMode = [ud objectForKey:kAlbumViewKey] ? [ud boolForKey:kAlbumViewKey] : YES;     // covers first
    headerCache = [[NSMutableDictionary alloc] init];

    headerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 110)];
    headerView.backgroundColor = [TPTheme background];
    TPTitleHeader *th = [[TPTitleHeader alloc] initWithTitle:@"Albums" width:w];
    header = th;
    th.actionButton.hidden = NO;
    [th.actionButton setTitle:@"Random" forState:UIControlStateNormal];
    [th.actionButton addTarget:self action:@selector(playRandomAlbum) forControlEvents:UIControlEventTouchUpInside];
    [headerView addSubview:th];
    [th release];
    search = [[TPSearchField alloc] initWithWidth:w];
    search.frame = CGRectMake(0, 62, w, 48);
    search.field.delegate = self;
    [headerView addSubview:search];
    [search release];
    table.tableHeaderView = headerView;
    [headerView release];

    controlsView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 82)];
    controlsView.backgroundColor = [TPTheme background];
    libLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 4, w - 170, 28)];
    libLabel.text = @"All Albums";
    libLabel.font = [TPTheme boldFont:20];
    libLabel.textColor = [TPTheme textPrimary];
    libLabel.backgroundColor = [TPTheme background];
    [controlsView addSubview:libLabel];
    [libLabel release];
    viewToggle = [UIButton buttonWithType:UIButtonTypeCustom];
    viewToggle.frame = CGRectMake(w - 170, 4, 156, 28);
    viewToggle.titleLabel.font = [TPTheme font:14];
    viewToggle.showsTouchWhenHighlighted = YES;
    viewToggle.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
    [viewToggle setTitle:gridMode ? @"Show as List" : @"Show as Grid" forState:UIControlStateNormal];
    [viewToggle setTitleColor:[TPTheme accent] forState:UIControlStateNormal];
    [viewToggle addTarget:self action:@selector(toggleView) forControlEvents:UIControlEventTouchUpInside];
    [controlsView addSubview:viewToggle];
    sortBar = [[TPSegmentBar alloc] initWithFrame:CGRectMake(0, 36, w, 42)
                                           titles:[NSArray arrayWithObjects:@"Title", @"Artist", @"Recent", @"Year", nil]];
    sortBar.selectedIndex = sortMode;
    [sortBar addTarget:self action:@selector(sortChanged:) forControlEvents:UIControlEventValueChanged];
    [controlsView addSubview:sortBar];
    [sortBar release];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(searchChanged:)
                                                 name:UITextFieldTextDidChangeNotification object:search.field];

    TPIndexBar *ib = [[TPIndexBar alloc] initWithFrame:CGRectMake(w - 20, 70, 20, self.view.bounds.size.height - 80)];
    ib.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleHeight;
    ib.delegate = (id<TPIndexBarDelegate>)self;
    ib.tag = kAlbumTag;
    [self.view addSubview:ib];
    [ib release];
}

#pragma mark - shelves

static NSString *TPDecadeLabel(int year) {
    if (year <= 0) return @"?";
    return [NSString stringWithFormat:@"%02ds", (year / 10 * 10) % 100];
}

- (void)pickDiscover {
    NSArray *all = [TPLibrary shared].albums;
    NSDictionary *counts = [[TPHistory shared] counts];
    NSMutableArray *fresh = [NSMutableArray array];            // prefer what you have never played
    for (TPAlbum *al in all) if ([[counts objectForKey:al.key] intValue] == 0) [fresh addObject:al];
    [discoverPick release];
    discoverPick = [TPRandomPick([fresh count] >= kShelfCount ? fresh : all, kShelfCount) retain];
}

- (void)pickThrowback {
    NSMutableDictionary *byDecade = [NSMutableDictionary dictionary];
    for (TPAlbum *al in [TPLibrary shared].albums) {
        if (al.year < 1900) continue;
        NSNumber *d = [NSNumber numberWithInt:al.year / 10 * 10];
        NSMutableArray *a = [byDecade objectForKey:d];
        if (!a) { a = [NSMutableArray array]; [byDecade setObject:a forKey:d]; }
        [a addObject:al];
    }
    NSMutableArray *candidates = [NSMutableArray array];
    for (NSNumber *d in [byDecade allKeys]) if ([[byDecade objectForKey:d] count] >= 4) [candidates addObject:d];
    [throwbackPick release]; throwbackPick = nil;
    [throwbackTitle release]; throwbackTitle = nil;
    if ([candidates count] == 0) return;
    NSNumber *d = [candidates objectAtIndex:arc4random() % (unsigned)[candidates count]];
    throwbackPick = [TPRandomPick([byDecade objectForKey:d], kShelfCount) retain];
    throwbackTitle = [[NSString stringWithFormat:@"From the %ds", [d intValue]] retain];
}

// Returns YES when the shelves now show different albums than before.
- (BOOL)rebuildShelves {
    NSArray *all = [TPLibrary shared].albums;
    NSMutableArray *specs = [NSMutableArray array];
    if ([all count] >= 4) {
        TPHistory *hist = [TPHistory shared];
        NSMutableArray *played = [NSMutableArray array];
        for (NSString *k in [hist recentKeys]) {
            TPAlbum *al = [albumByKey objectForKey:k];
            if (al && [played count] < kShelfCount) [played addObject:al];
        }
        if ([played count]) [specs addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Recently Played", @"title", played, @"albums", nil]];

        NSArray *byAdded = [all sortedArrayUsingFunction:TPCmpAlbumsByRecent context:NULL];
        [specs addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Recently Added", @"title",
                          [byAdded subarrayWithRange:NSMakeRange(0, MIN(kShelfCount, (int)[byAdded count]))], @"albums", nil]];

        if (!discoverPick) [self pickDiscover];
        [specs addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Discover", @"title", discoverPick, @"albums",
                          [NSNumber numberWithBool:YES], @"reroll", nil]];

        NSDictionary *counts = [hist counts];
        NSMutableArray *playedAlbums = [NSMutableArray array];
        for (TPAlbum *al in all) if ([[counts objectForKey:al.key] intValue] > 0) [playedAlbums addObject:al];
        if ([playedAlbums count] >= 3) {
            NSArray *sorted = [playedAlbums sortedArrayUsingFunction:TPCmpAlbumsByPlays context:counts];
            [specs addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"Heavy Rotation", @"title",
                              [sorted subarrayWithRange:NSMakeRange(0, MIN(kShelfCount, (int)[sorted count]))], @"albums", nil]];
        }

        if (!throwbackPick && !throwbackTitle) [self pickThrowback];
        if (throwbackPick) [specs addObject:[NSDictionary dictionaryWithObjectsAndKeys:throwbackTitle, @"title", throwbackPick, @"albums", nil]];
    }
    NSMutableString *sig = [NSMutableString string];
    for (NSDictionary *sp in specs) {
        [sig appendString:[sp objectForKey:@"title"]];
        for (TPAlbum *al in [sp objectForKey:@"albums"]) [sig appendString:al.key];
    }
    BOOL changed = ![sig isEqualToString:shelfSig ? shelfSig : @""];
    [shelfSig release]; shelfSig = [sig retain];
    [shelfSpecs release];
    shelfSpecs = [specs retain];
    return changed;
}

// (Re)creates the one view that holds every shelf. Kept between reloads so horizontal scroll positions survive.
- (void)refreshShelvesView {
    CGFloat w = self.view.bounds.size.width;
    [shelvesView removeFromSuperview];
    [shelvesView release];
    shelvesView = nil;
    if ([shelfSpecs count] == 0) return;
    shelvesView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, kShelfHeight * [shelfSpecs count])];
    shelvesView.backgroundColor = [TPTheme background];
    for (int i = 0; i < (int)[shelfSpecs count]; i++) {
        UIView *sv = [self shelfViewForSpec:[shelfSpecs objectAtIndex:i] index:i width:w];
        sv.frame = CGRectMake(0, i * kShelfHeight, w, kShelfHeight);
        [shelvesView addSubview:sv];
    }
}

- (UIView *)shelfViewForSpec:(NSDictionary *)spec index:(int)index width:(CGFloat)w {
    UIView *v = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, w, kShelfHeight)] autorelease];
    v.backgroundColor = [TPTheme background];
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, 4, w - 120, 26)];
    l.text = [spec objectForKey:@"title"];
    l.font = [TPTheme boldFont:20];
    l.textColor = [TPTheme textPrimary];
    l.backgroundColor = [TPTheme background];
    [v addSubview:l];
    [l release];
    if ([[spec objectForKey:@"reroll"] boolValue]) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(w - 100, 4, 90, 26);
        b.titleLabel.font = [TPTheme font:14];
        b.showsTouchWhenHighlighted = YES;
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
        [b setTitle:@"Shuffle" forState:UIControlStateNormal];
        [b setTitleColor:[TPTheme accent] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(rerollDiscover) forControlEvents:UIControlEventTouchUpInside];
        [v addSubview:b];
    }
    NSArray *albums = [spec objectForKey:@"albums"];
    UIScrollView *sv = [[TPTouchScrollView alloc] initWithFrame:CGRectMake(0, 34, w, [TPShelfTile heightForSide:kShelfSide])];
    sv.backgroundColor = [TPTheme background];
    sv.opaque = YES;
    sv.showsHorizontalScrollIndicator = NO;
    sv.showsVerticalScrollIndicator = NO;
    sv.directionalLockEnabled = YES;
    sv.alwaysBounceHorizontal = YES;
    sv.delaysContentTouches = NO;          // shelf tiles darken the moment they are touched
    for (int i = 0; i < (int)[albums count]; i++) {
        TPShelfTile *t = [[TPShelfTile alloc] initWithAlbum:[albums objectAtIndex:i] x:14 + i * (kShelfSide + 12) side:kShelfSide];
        [t addTarget:self action:@selector(shelfTileTapped:) forControlEvents:UIControlEventTouchUpInside];
        [sv addSubview:t];
        [t release];
    }
    sv.contentSize = CGSizeMake(14 + [albums count] * (kShelfSide + 12) + 2, sv.frame.size.height);
    [v addSubview:sv];
    [sv release];
    return v;
}

- (void)shelfTileTapped:(TPShelfTile *)tile {
    [search.field resignFirstResponder];
    TPPushAlbum(self, tile.album, @"Albums");
}

- (void)rerollDiscover {
    [self pickDiscover];
    [self rebuildShelves];
    [self refreshShelvesView];
    [table reloadData];
}

- (void)playRandomAlbum {
    NSArray *all = [TPLibrary shared].albums;
    if ([all count] == 0) return;
    TPAlbum *al = [all objectAtIndex:arc4random() % (unsigned)[all count]];
    [[TPPlayer shared] playTracks:al.tracks startIndex:0];
}

#pragma mark - model

// Sorts the library in the current mode and cuts it into sections (+ the strip on the right).
- (void)rebuild {
    NSArray *all = [TPLibrary shared].albums;
    NSArray *l = nil, *s = nil;
    NSArray *idxTitles = nil, *idxTargets = nil;
    [ordered release]; ordered = nil;

    NSMutableDictionary *byKey = [NSMutableDictionary dictionaryWithCapacity:[all count]];
    for (TPAlbum *al in all) [byKey setObject:al forKey:al.key];
    [albumByKey release]; albumByKey = [byKey retain];

    if (sortMode == TPSortTitle) {
        ordered = [all retain];                                    // the library keeps it sorted by title
        TPBucket(all, @"sortTitle", &l, &s);
    } else if (sortMode == TPSortArtist) {
        ordered = [[all sortedArrayUsingFunction:TPCmpAlbumsByArtist context:NULL] retain];
        TPBucket(ordered, @"sortArtist", &l, &s);
    } else if (sortMode == TPSortRecent) {
        ordered = [[all sortedArrayUsingFunction:TPCmpAlbumsByRecent context:NULL] retain];
        static const double kDay = 86400.0;
        NSArray *names = [NSArray arrayWithObjects:@"Past Week", @"Past Month", @"Past 3 Months", @"Past Year", @"Older", nil];
        double limits[5] = {7 * kDay, 30 * kDay, 90 * kDay, 365 * kDay, 1e18};
        NSMutableArray *bucket[5];
        for (int i = 0; i < 5; i++) bucket[i] = [NSMutableArray array];
        double now = [[NSDate date] timeIntervalSince1970];
        for (TPAlbum *al in ordered) {
            double age = now - al.added;
            int i = 0;
            while (i < 4 && age > limits[i]) i++;
            [bucket[i] addObject:al];
        }
        NSMutableArray *ln = [NSMutableArray array], *sn = [NSMutableArray array];
        for (int i = 0; i < 5; i++)
            if ([bucket[i] count]) { [ln addObject:[names objectAtIndex:i]]; [sn addObject:bucket[i]]; }
        l = ln; s = sn;
    } else {
        ordered = [[all sortedArrayUsingFunction:TPCmpAlbumsByYear context:NULL] retain];
        NSMutableArray *ln = [NSMutableArray array], *sn = [NSMutableArray array];
        int lastYear = -2;
        for (TPAlbum *al in ordered) {
            int y = al.year ? al.year : -1;
            if (y != lastYear || [sn count] == 0) {
                [ln addObject:y > 0 ? [NSString stringWithFormat:@"%d", y] : @"Unknown"];
                [sn addObject:[NSMutableArray array]];
                lastYear = y;
            }
            [[sn lastObject] addObject:al];
        }
        l = ln; s = sn;
        // strip: one entry per decade, jumping to that decade's newest year
        NSMutableArray *it = [NSMutableArray array], *tg = [NSMutableArray array];
        NSString *lastLabel = nil;
        for (int i = 0; i < (int)[s count]; i++) {
            NSString *lab = TPDecadeLabel([[[s objectAtIndex:i] objectAtIndex:0] year]);
            if (![lab isEqualToString:lastLabel]) {
                [it addObject:lab]; [tg addObject:[NSNumber numberWithInt:i]];
                lastLabel = lab;
            }
        }
        idxTitles = it; idxTargets = tg;
    }
    if (sortMode == TPSortTitle || sortMode == TPSortArtist) {
        idxTitles = l;
        NSMutableArray *tg = [NSMutableArray array];
        for (int i = 0; i < (int)[l count]; i++) [tg addObject:[NSNumber numberWithInt:i]];
        idxTargets = tg;
    }
    [sectionTitles release]; sectionTitles = [l retain];
    [sections release]; sections = [s retain];
    [indexTitles release]; indexTitles = [idxTitles retain];
    [indexTargets release]; indexTargets = [idxTargets retain];
    [self applySearch];
    [self updateIndexBar];
}

- (void)applySearch {
    NSString *q = [[search.field.text lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    [filtered release];
    filtered = nil;
    if ([q length]) {
        NSMutableArray *r = [NSMutableArray array];
        for (TPAlbum *al in ordered)
            if ([al.searchKey rangeOfString:q].location != NSNotFound) [r addObject:al];
        filtered = [r retain];
    }
    [self updateSubtitle];
}

- (void)updateSubtitle {
    int n = (int)[ordered count];
    if (filtered) header.subtitleLabel.text = [NSString stringWithFormat:@"%d result%@", (int)[filtered count], [filtered count] == 1 ? @"" : @"s"];
    else header.subtitleLabel.text = n ? [NSString stringWithFormat:@"%d albums", n] : @"";
}

- (void)updateIndexBar {
    if (![self isViewLoaded]) return;
    TPIndexBar *ib = (TPIndexBar *)[self.view viewWithTag:kAlbumTag];
    ib.letters = indexTitles;
    ib.hidden = (filtered != nil || [indexTitles count] < 2);
}

- (void)libraryChanged {
    [discoverPick release]; discoverPick = nil;               // new library, new random picks
    [throwbackPick release]; throwbackPick = nil;
    [throwbackTitle release]; throwbackTitle = nil;
    [self rebuild];
    [self rebuildShelves];
    [self refreshShelvesView];
    [super libraryChanged];
}

// What you played since last time shows up in the shelves.
- (void)viewWillAppear:(BOOL)animated {
    if ([ordered count] && !filtered && [self rebuildShelves]) {
        [self refreshShelvesView];
        needsReload = YES;
    }
    [super viewWillAppear:animated];
}

#pragma mark - actions

- (void)reloadAtTop {
    [table reloadData];
    [table setContentOffset:CGPointZero animated:NO];
}

- (void)sortChanged:(TPSegmentBar *)bar {
    sortMode = bar.selectedIndex;
    [[NSUserDefaults standardUserDefaults] setInteger:sortMode forKey:kAlbumSortKey];
    [search.field resignFirstResponder];
    [self rebuild];
    [table reloadData];
    // stay at the start of the library (the "All Albums" row), not back at the shelves
    [table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1] atScrollPosition:UITableViewScrollPositionTop animated:NO];
}

- (void)toggleView {
    gridMode = !gridMode;
    [[NSUserDefaults standardUserDefaults] setBool:gridMode forKey:kAlbumViewKey];
    [viewToggle setTitle:gridMode ? @"Show as List" : @"Show as Grid" forState:UIControlStateNormal];
    [search.field resignFirstResponder];
    [table reloadData];
}

- (void)searchChanged:(NSNotification *)n {
    [self applySearch];
    [self updateIndexBar];
    if (filtered && [filtered count] == 0) {
        CGFloat top = table.tableHeaderView.frame.size.height + 10;
        CGRect b = self.view.bounds;
        emptyView.frame = CGRectMake(0, top, b.size.width, b.size.height - top);
        [emptyView setHeadline:@"No Results" body:@"No album matches your search."];
        emptyView.hidden = NO;
    } else {
        [self updateEmptyState];
    }
    [table reloadData];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [tf resignFirstResponder]; return YES; }
- (void)scrollViewWillBeginDragging:(UIScrollView *)sv { [search.field resignFirstResponder]; }

- (void)indexBar:(id)bar didSelectIndex:(int)idx {
    if (filtered || idx >= (int)[indexTargets count]) return;
    int sec = [[indexTargets objectAtIndex:idx] intValue];
    if (sec >= (int)[sections count]) return;
    [table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:sec + 2]
                 atScrollPosition:UITableViewScrollPositionTop animated:NO];
}

#pragma mark - table

// Sections: 0 = shelves, 1 = "All Albums" controls, 2... = the library (letters / years / ages).
// While searching there is only one section: the results.
- (NSArray *)albumsInSection:(NSInteger)s { return filtered ? filtered : [sections objectAtIndex:s - 2]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return filtered ? 1 : 2 + (NSInteger)[sections count]; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    if (!filtered) {
        if (s == 0) return shelvesView ? 1 : 0;
        if (s == 1) return [ordered count] ? 1 : 0;
    }
    NSInteger n = (NSInteger)[[self albumsInSection:s] count];
    return gridMode ? (n + 1) / 2 : n;
}
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    if (!filtered) {
        if (ip.section == 0) return kShelfHeight * [shelfSpecs count];
        if (ip.section == 1) return 82;
    }
    return gridMode ? [TPAlbumGridRowView rowHeightForWidth:tv.bounds.size.width] : 64;
}
- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)s { return (filtered || s < 2) ? 0 : 28; }
- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)s {
    if (filtered || s < 2) return nil;
    return TPHeaderFor(headerCache, [sectionTitles objectAtIndex:s - 2], tv.bounds.size.width);
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (!filtered && ip.section < 2) {
        static NSString *hid = @"holder";
        UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:hid];
        if (!cell) {
            cell = [[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:hid] autorelease];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.backgroundColor = [TPTheme background];
        }
        UIView *v = (ip.section == 0) ? shelvesView : controlsView;
        for (UIView *old in [NSArray arrayWithArray:[cell.contentView subviews]]) if (old != v) [old removeFromSuperview];
        if (v.superview != cell.contentView) {
            v.frame = CGRectMake(0, 0, tv.bounds.size.width, v.frame.size.height);
            [cell.contentView addSubview:v];
        }
        return cell;
    }
    NSArray *list = [self albumsInSection:ip.section];
    if (gridMode) {
        static NSString *cid = @"grid";
        TPAlbumGridCell *cell = (TPAlbumGridCell *)[tv dequeueReusableCellWithIdentifier:cid];
        if (!cell) {
            cell = [[[TPAlbumGridCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid] autorelease];
            cell.gridView.delegate = self;
        }
        int i = (int)ip.row * 2;
        NSMutableArray *pair = [NSMutableArray arrayWithCapacity:2];
        [pair addObject:[list objectAtIndex:i]];
        if (i + 1 < (int)[list count]) [pair addObject:[list objectAtIndex:i + 1]];
        cell.gridView.albums = pair;
        return cell;
    }
    TPListCell *cell = TPDequeueListCell(tv, @"album");
    TPAlbum *al = [list objectAtIndex:ip.row];
    TPTrack *cur = [[TPPlayer shared] currentTrack];
    int n = (int)[al.tracks count];
    cell.rowView.titleColor = nil;
    [cell.rowView configureTitle:al.title
                        subtitle:[NSString stringWithFormat:@"%@ · %d song%@", al.artist, n, n == 1 ? @"" : @"s"]
                           right:al.year > 0 ? [NSString stringWithFormat:@"%d", al.year] : nil
                            left:nil album:al showArt:YES circle:NO artSize:52
                         playing:(cur != nil && cur.albumRef == al) disclosure:YES];
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    if (!gridMode && (filtered || ip.section >= 2)) {
        [search.field resignFirstResponder];
        [self albumGridDidSelectAlbum:[[self albumsInSection:ip.section] objectAtIndex:ip.row]];
    }
    [tv deselectRowAtIndexPath:ip animated:YES];
}

- (void)albumGridDidSelectAlbum:(TPAlbum *)a {
    [search.field resignFirstResponder];
    TPPushAlbum(self, a, @"Albums");
}
@end

#pragma mark - Artists

@implementation TPArtistsController

- (NSString *)screenTitle { return @"Artists"; }
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [letters release]; [sections release]; [headerCache release];
    [super dealloc];
}
- (BOOL)isEmpty { return [[TPLibrary shared].artists count] == 0; }

- (void)viewDidLoad {
    [super viewDidLoad];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(artistPicturesChanged)
                                                 name:TPArtistImageDidChangeNotification object:nil];
}
// a picture was downloaded, chosen, removed or cleared on an artist page: rows pick up the new set
- (void)artistPicturesChanged { [table reloadData]; }

- (void)loadView {
    [super loadView];
    CGFloat w = self.view.bounds.size.width;
    headerCache = [[NSMutableDictionary alloc] init];
    header = [[TPTitleHeader alloc] initWithTitle:@"Artists" width:w];
    table.tableHeaderView = header;
    [header release];
    TPIndexBar *ib = [[TPIndexBar alloc] initWithFrame:CGRectMake(w - 20, 70, 20, self.view.bounds.size.height - 80)];
    ib.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleHeight;
    ib.delegate = (id<TPIndexBarDelegate>)self;
    ib.tag = 78;
    [self.view addSubview:ib];
    [ib release];
}

- (void)indexBar:(id)bar didSelectIndex:(int)idx {
    if (idx >= (int)[sections count]) return;
    [table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:idx]
                 atScrollPosition:UITableViewScrollPositionTop animated:NO];
}

- (void)libraryChanged {
    NSArray *all = [TPLibrary shared].artists;
    NSArray *l = nil, *s = nil;
    TPBucket(all, @"sortName", &l, &s);
    [letters release]; letters = [l retain];
    [sections release]; sections = [s retain];
    header.subtitleLabel.text = [all count] ? [NSString stringWithFormat:@"%d artists", (int)[all count]] : @"";
    TPIndexBar *ib = (TPIndexBar *)[self.view viewWithTag:78];
    ib.letters = letters;
    ib.hidden = ([letters count] < 2);
    [super libraryChanged];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return (NSInteger)[sections count]; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)[[sections objectAtIndex:s] count]; }
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip { return 60; }
- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)s { return 28; }
- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)s {
    return TPHeaderFor(headerCache, [letters objectAtIndex:s], tv.bounds.size.width);
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    TPListCell *cell = TPDequeueListCell(tv, @"artist");
    TPArtist *a = [[sections objectAtIndex:ip.section] objectAtIndex:ip.row];
    int na = (int)[a.albums count];
    NSString *sub = [NSString stringWithFormat:@"%d album%@, %d song%@", na, na == 1 ? @"" : @"s",
                     a.trackCount, a.trackCount == 1 ? @"" : @"s"];
    cell.rowView.titleColor = nil;
    [cell.rowView configureTitle:a.name subtitle:sub right:nil left:nil
                           album:[a.albums count] ? [a.albums objectAtIndex:0] : nil
                         showArt:YES circle:YES artSize:44 playing:NO disclosure:YES];
    cell.rowView.artistName = a.name;       // its own picture if one was downloaded, else the album cover
    return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    TPArtist *a = [[sections objectAtIndex:ip.section] objectAtIndex:ip.row];
    TPArtistDetailController *vc = [[TPArtistDetailController alloc] initWithArtist:a backTitle:@"Artists"];
    [self.navigationController pushViewController:vc animated:YES];
    [vc release];
}
@end

#pragma mark - Album detail

@implementation TPAlbumDetailController

- (id)initWithAlbum:(TPAlbum *)a backTitle:(NSString *)bt {
    if ((self = [super init])) {
        album = [a retain];
        backTitle = [bt copy];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [album release]; [backTitle release]; [discGroups release]; [discTitles release]; [headerCache release];
    [super dealloc];
}

// Splits the (already disc-sorted) tracks into one group per disc. Single-disc albums keep nil groups.
- (void)buildDiscGroups {
    NSMutableArray *groups = [NSMutableArray array];
    NSMutableArray *titles = [NSMutableArray array];
    int lastDisc = -1;
    for (TPTrack *t in album.tracks) {
        if ([groups count] == 0 || t.discNumber != lastDisc) {
            [groups addObject:[NSMutableArray array]];
            [titles addObject:(t.discNumber > 0 ? [NSString stringWithFormat:@"Disc %d", t.discNumber] : @"Other")];
            lastDisc = t.discNumber;
        }
        [[groups lastObject] addObject:t];
    }
    [discGroups release]; discGroups = nil;
    [discTitles release]; discTitles = nil;
    if ([groups count] > 1) {
        discGroups = [groups retain];
        discTitles = [titles retain];
    }
}

- (void)loadView {
    CGRect f = [[UIScreen mainScreen] applicationFrame];
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = [TPTheme background];
    self.view = v;
    [v release];
    CGFloat w = f.size.width;
    [self buildDiscGroups];
    headerCache = [[NSMutableDictionary alloc] init];
    TPTopBar *bar = [[TPTopBar alloc] initWithWidth:w backTitle:backTitle];
    [bar.backButton addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:bar];
    topBar = bar;
    [bar release];

    table = [[TPTouchTableView alloc] initWithFrame:CGRectMake(0, 44, w, f.size.height - 44) style:UITableViewStylePlain];
    table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    table.backgroundColor = [TPTheme background];
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.indicatorStyle = [TPTheme indicatorStyle];
    table.dataSource = self;
    table.delegate = self;
    [v addSubview:table];
    [table release];

    NSMutableArray *bits = [NSMutableArray array];
    if (album.year) [bits addObject:[NSString stringWithFormat:@"%d", album.year]];
    int n = (int)[album.tracks count];
    [bits addObject:[NSString stringWithFormat:@"%d song%@", n, n == 1 ? @"" : @"s"]];
    if (album.duration > 0) [bits addObject:TPFormatDuration(album.duration)];

    headerView = [[TPAlbumHeaderView alloc] initWithWidth:w];
    headerView.title = album.title;
    headerView.artist = album.artist;
    headerView.meta = [bits componentsJoinedByString:@" · "];
    [headerView setTarget:self playAction:@selector(playAll) shuffleAction:@selector(shuffleAll)];
    table.tableHeaderView = headerView;
    [headerView release];
    [self updateArt];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(artLoaded:) name:TPArtworkDidLoadNotification object:nil];
    [nc addObserver:self selector:@selector(playerChanged) name:TPPlayerTrackChangedNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (needsReload) [table reloadData];
    needsReload = NO;
}

- (void)updateArt {
    UIImage *img = [[TPArtworkStore shared] largeForAlbum:album];
    if (!img) img = [[TPArtworkStore shared] thumbForAlbum:album];
    UIImage *real = img;                       // a real cover gives the page its colour glow, the placeholder does not
    if (!img) img = [TPTheme placeholderArtOfSize:190];
    [headerView setCover:img tintImage:real];
    topBar.backgroundColor = headerView.topColor ? headerView.topColor : [TPTheme background];
}
- (void)artLoaded:(NSNotification *)n {
    if ([[[n userInfo] objectForKey:@"key"] isEqualToString:album.key]) [self updateArt];
}
- (void)playerChanged {
    if (self.view.window) [table reloadData]; else needsReload = YES;
}
- (void)back { [self.navigationController popViewControllerAnimated:YES]; }
- (void)playAll { [[TPPlayer shared] playTracks:album.tracks startIndex:0]; }
- (void)shuffleAll { [[TPPlayer shared] playTracksShuffled:album.tracks]; }

- (TPTrack *)trackAtIndexPath:(NSIndexPath *)ip {
    if (discGroups) return [[discGroups objectAtIndex:ip.section] objectAtIndex:ip.row];
    return [album.tracks objectAtIndex:ip.row];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return discGroups ? (NSInteger)[discGroups count] : 1; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return discGroups ? (NSInteger)[[discGroups objectAtIndex:s] count] : (NSInteger)[album.tracks count];
}
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip { return 48; }
- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)s { return discGroups ? 28 : 0; }
- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)s {
    if (!discGroups) return nil;
    return TPHeaderFor(headerCache, [discTitles objectAtIndex:s], tv.bounds.size.width);
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    TPListCell *cell = TPDequeueListCell(tv, @"atrack");
    TPTrack *t = [self trackAtIndexPath:ip];
    BOOL multiArtist = ![t.artist isEqualToString:album.artist];
    cell.rowView.titleColor = nil;
    [cell.rowView configureTitle:t.title
                        subtitle:multiArtist ? t.artist : nil
                           right:(t.duration > 0 ? TPFormatTime(t.duration) : nil)
                            left:[NSString stringWithFormat:@"%d", t.trackNumber > 0 ? t.trackNumber : (int)ip.row + 1]
                           album:nil showArt:NO circle:NO artSize:0
                         playing:(t == [[TPPlayer shared] currentTrack]) disclosure:NO];
    return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    TPTrack *t = [self trackAtIndexPath:ip];
    NSUInteger found = [album.tracks indexOfObjectIdenticalTo:t];
    int idx = found == NSNotFound ? 0 : (int)found;
    [[TPPlayer shared] playTracks:album.tracks startIndex:idx];
    [tv deselectRowAtIndexPath:ip animated:YES];
}
@end

#pragma mark - Artist detail

@implementation TPArtistDetailController

- (id)initWithArtist:(TPArtist *)a backTitle:(NSString *)bt {
    if ((self = [super init])) {
        artist = [a retain];
        backTitle = [bt copy];
    }
    return self;
}
- (void)dealloc {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[NSNotificationCenter defaultCenter] removeObserver:table];
    [artist release]; [backTitle release];
    [super dealloc];
}

- (void)loadView {
    CGRect f = [[UIScreen mainScreen] applicationFrame];
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = [TPTheme background];
    self.view = v;
    [v release];
    CGFloat w = f.size.width;
    TPTopBar *bar = [[TPTopBar alloc] initWithWidth:w backTitle:backTitle];
    [bar.backButton addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:bar];
    [bar release];

    table = [[TPTouchTableView alloc] initWithFrame:CGRectMake(0, 44, w, f.size.height - 44) style:UITableViewStylePlain];
    table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    table.backgroundColor = [TPTheme background];
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.indicatorStyle = [TPTheme indicatorStyle];
    table.dataSource = self;
    table.delegate = self;
    [v addSubview:table];
    [table release];

    headerView = [[TPArtistHeaderView alloc] initWithName:artist.name width:w];
    int na = (int)[artist.albums count];
    headerView.subtitleLabel.text = [NSString stringWithFormat:@"%d album%@, %d song%@", na, na == 1 ? @"" : @"s",
                                     artist.trackCount, artist.trackCount == 1 ? @"" : @"s"];
    [headerView.shuffleButton addTarget:self action:@selector(shuffleAll) forControlEvents:UIControlEventTouchUpInside];
    [headerView.photoButton addTarget:self action:@selector(photoTapped) forControlEvents:UIControlEventTouchUpInside];
    table.tableHeaderView = headerView;
    [headerView release];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:table selector:@selector(reloadData) name:TPArtworkDidLoadNotification object:nil];
    [nc addObserver:self selector:@selector(artistImageChanged:) name:TPArtistImageDidChangeNotification object:nil];
    // on disk: shown at once (no blank placeholder first); otherwise looked up / downloaded in the background
    UIImage *pic = [[TPArtistImages shared] imageForArtistNow:artist.name];
    if (!pic) pic = [[TPArtistImages shared] imageForArtist:artist.name];
    [headerView setPicture:pic];
}
- (void)viewDidUnload {
    [[NSNotificationCenter defaultCenter] removeObserver:table];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    headerView = nil;
    [super viewDidUnload];
}

#pragma mark artist picture

- (void)artistImageChanged:(NSNotification *)n {
    NSString *name = [[n userInfo] objectForKey:@"name"];
    if (name && ![name isEqualToString:artist.name] && [name caseInsensitiveCompare:artist.name] != NSOrderedSame) return;
    NSString *result = [[n userInfo] objectForKey:@"result"];
    if (result && ![result isEqualToString:@"found"])
        [self showStatus:[result isEqualToString:@"network"] ? @"Couldn't reach TheAudioDB"
                                                              : @"TheAudioDB has no picture for this artist"
             autoRestore:YES];
    else [self restoreSubtitle];
    [headerView setPicture:[[TPArtistImages shared] imageForArtist:artist.name]];
}

- (void)showStatus:(NSString *)text autoRestore:(BOOL)restore {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(restoreSubtitle) object:nil];
    headerView.subtitleLabel.text = text;
    if (restore) [self performSelector:@selector(restoreSubtitle) withObject:nil afterDelay:4.0];
}
- (void)restoreSubtitle {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(restoreSubtitle) object:nil];
    int na = (int)[artist.albums count];
    headerView.subtitleLabel.text = [NSString stringWithFormat:@"%d album%@, %d song%@", na, na == 1 ? @"" : @"s",
                                     artist.trackCount, artist.trackCount == 1 ? @"" : @"s"];
}

// The tab pages are plain subviews of TPRootController (not child controllers) with the tab bar and mini player drawn
// over their bottom edge, so a sheet shown in this page's view has its Cancel button covered, and a modal presented from
// this controller has no presenting parent. Use the window and the window's root controller instead.
- (UIWindow *)hostWindow {
    UIWindow *w = self.view.window;
    return w ? w : [[UIApplication sharedApplication] keyWindow];
}

- (void)photoTapped {
    UIWindow *w = [self hostWindow];
    if (!w || [w viewWithTag:7731]) return;
    BOOL has = [[TPArtistImages shared] hasPictureForArtist:artist.name];
    NSArray *titles = has ? [NSArray arrayWithObjects:@"Choose from Photos", @"Download from TheAudioDB", @"Remove Picture", nil]
                          : [NSArray arrayWithObjects:@"Choose from Photos", @"Download from TheAudioDB", nil];
    TPChoiceSheet *sheet = [[TPChoiceSheet alloc] initWithTitle:artist.name buttons:titles destructiveIndex:has ? 2 : -1];
    sheet.tag = 7731;
    sheet.delegate = self;
    [sheet showInView:w];
    [sheet release];
}

- (void)choiceSheet:(id)sheet didChoose:(NSInteger)i {
    if (i < 0) return;
    if (i == 1) {
        [self showStatus:@"Looking for a picture…" autoRestore:NO];
        [[TPArtistImages shared] redownloadPictureForArtist:artist.name];
        return;
    }
    if (i == 2) {
        [[TPArtistImages shared] removePictureForArtist:artist.name];
        return;
    }
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
        UIAlertView *av = [[UIAlertView alloc] initWithTitle:@"No Photos"
                                                     message:@"The photo library is not available on this device."
                                                    delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
        [av show];
        [av release];
        return;
    }
    UIViewController *host = [self hostWindow].rootViewController;
    if (!host) return;
    UIImagePickerController *p = [[UIImagePickerController alloc] init];
    p.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    p.allowsEditing = YES;                  // square crop
    p.delegate = self;
    [host presentModalViewController:p animated:YES];
    [p release];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *img = [info objectForKey:UIImagePickerControllerEditedImage];
    if (!img) img = [info objectForKey:UIImagePickerControllerOriginalImage];
    [[TPArtistImages shared] setUserImage:img forArtist:artist.name];   // scaled + saved off the main thread
    [[self hostWindow].rootViewController dismissModalViewControllerAnimated:YES];
}
- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [[self hostWindow].rootViewController dismissModalViewControllerAnimated:YES];
}

- (void)back { [self.navigationController popViewControllerAnimated:YES]; }
- (void)shuffleAll {
    NSMutableArray *all = [NSMutableArray array];
    for (TPAlbum *a in artist.albums) [all addObjectsFromArray:a.tracks];
    [[TPPlayer shared] playTracksShuffled:all];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)[artist.albums count]; }
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip { return 72; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    TPListCell *cell = TPDequeueListCell(tv, @"aalbum");
    TPAlbum *a = [artist.albums objectAtIndex:ip.row];
    int n = (int)[a.tracks count];
    NSString *sub = a.year ? [NSString stringWithFormat:@"%d · %d song%@", a.year, n, n == 1 ? @"" : @"s"]
                           : [NSString stringWithFormat:@"%d song%@", n, n == 1 ? @"" : @"s"];
    cell.rowView.titleColor = nil;
    [cell.rowView configureTitle:a.title subtitle:sub right:nil left:nil album:a
                         showArt:YES circle:NO artSize:56 playing:NO disclosure:YES];
    return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    TPPushAlbum(self, [artist.albums objectAtIndex:ip.row], artist.name);
}
@end

#pragma mark - Theme picker

@implementation TPThemeController

- (id)initWithBackTitle:(NSString *)bt {
    if ((self = [super init])) backTitle = [bt copy];
    return self;
}
- (void)dealloc {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [backTitle release];
    [super dealloc];
}

- (void)loadView {
    CGRect f = [[UIScreen mainScreen] applicationFrame];
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = [TPTheme background];
    self.view = v;
    [v release];
    CGFloat w = f.size.width;
    TPTopBar *bar = [[TPTopBar alloc] initWithWidth:w backTitle:backTitle];
    bar.titleLabel.text = @"Theme";
    bar.titleLabel.hidden = NO;
    [bar.backButton addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:bar];
    [bar release];

    table = [[TPTouchTableView alloc] initWithFrame:CGRectMake(0, 44, w, f.size.height - 44) style:UITableViewStylePlain];
    table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    table.backgroundColor = [TPTheme background];
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.indicatorStyle = [TPTheme indicatorStyle];
    table.dataSource = self;
    table.delegate = self;
    [v addSubview:table];
    [table release];
}

- (void)back { [self.navigationController popViewControllerAnimated:YES]; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)[TPTheme themeCount]; }
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip { return 52; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    TPListCell *cell = TPDequeueListCell(tv, @"theme");
    cell.rowView.titleColor = nil;
    [cell.rowView configureTitle:[TPTheme themeNameAtIndex:(NSUInteger)ip.row] subtitle:nil right:nil left:nil album:nil
                         showArt:NO circle:NO artSize:0 playing:NO disclosure:NO];
    cell.rowView.checked = ((NSUInteger)ip.row == [TPTheme currentThemeIndex]);
    return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:NO];
    if ((NSUInteger)ip.row == [TPTheme currentThemeIndex]) return;
    // The switch rebuilds the whole interface, this page included: do it after this callback has returned.
    [self performSelector:@selector(applyTheme:) withObject:[NSNumber numberWithInteger:ip.row] afterDelay:0];
}
- (void)applyTheme:(NSNumber *)index {
    [TPTheme selectThemeAtIndex:(NSUInteger)[index integerValue]];     // last: this controller is gone afterwards
}
@end

#pragma mark - Settings

@implementation TPSettingsController

- (NSString *)screenTitle { return @"Settings"; }
- (void)dealloc { [rows release]; [headerCache release]; [super dealloc]; }

- (void)loadView {
    [super loadView];
    headerCache = [[NSMutableDictionary alloc] init];
    header = [[TPTitleHeader alloc] initWithTitle:@"Settings" width:self.view.bounds.size.width];
    header.subtitleLabel.text = @"";
    table.tableHeaderView = header;
    [header release];
}

static NSString *TPSizeString(unsigned long long b) {
    if (b < 1024 * 1024) return [NSString stringWithFormat:@"%.0f KB", b / 1024.0];
    return [NSString stringWithFormat:@"%.1f MB", b / (1024.0 * 1024.0)];
}

- (NSDictionary *)row:(NSString *)type title:(NSString *)t sub:(NSString *)s right:(NSString *)r {
    return [NSDictionary dictionaryWithObjectsAndKeys:type, @"type", t ? t : @"", @"title",
            s ? s : @"", @"sub", r ? r : @"", @"right", nil];
}

- (void)rebuildRows {
    TPLibrary *lib = [TPLibrary shared];
    [rows release];
    rows = [[NSMutableArray alloc] init];
    [rows addObject:[self row:@"section" title:@"Library" sub:nil right:nil]];
    [rows addObject:[self row:@"info" title:@"Songs" sub:nil right:[NSString stringWithFormat:@"%d", (int)[lib.tracks count]]]];
    [rows addObject:[self row:@"info" title:@"Albums" sub:nil right:[NSString stringWithFormat:@"%d", (int)[lib.albums count]]]];
    [rows addObject:[self row:@"info" title:@"Artists" sub:nil right:[NSString stringWithFormat:@"%d", (int)[lib.artists count]]]];
    [rows addObject:[self row:@"info" title:@"Status" sub:nil
                        right:lib.scanning ? ((lib.scanTotal > 0)
                                              ? [NSString stringWithFormat:@"Scanning %d / %d", lib.scanCount, lib.scanTotal]
                                              : @"Scanning…") : @"Up to date"]];
    if (lib.scanning) [rows addObject:[self row:@"progress" title:@"" sub:nil right:nil]];
    [rows addObject:[self row:@"action" title:@"Rescan Library" sub:@"rescan" right:nil]];
    [rows addObject:[self row:@"section" title:@"Playback" sub:nil right:nil]];
    if ([TPPlayer serviceInstalled]) {
        // iPod touch 2G: no multitasking, so a launchd service keeps the music going after Home
        [rows addObject:[self row:@"action" title:@"Play in Background" sub:@"togglebg"
                            right:[TPPlayer backgroundPlaybackEnabled] ? @"On" : @"Off"]];
        [rows addObject:[self row:@"info" title:@"Currently playing via" sub:nil
                            right:[TPPlayer shared].usingBackgroundService ? @"Service" : @"This app"]];
    } else {
        BOOL multitasking = [[UIDevice currentDevice] respondsToSelector:@selector(isMultitaskingSupported)]
                            && [[UIDevice currentDevice] isMultitaskingSupported];
        [rows addObject:[self row:@"info" title:@"Background playback" sub:nil
                            right:multitasking ? @"Built in" : @"Not installed"]];
    }
    [rows addObject:[self row:@"section" title:@"Appearance" sub:nil right:nil]];
    [rows addObject:[self row:@"push" title:@"Theme" sub:@"theme" right:[TPTheme themeNameAtIndex:[TPTheme currentThemeIndex]]]];
    [rows addObject:[self row:@"section" title:@"Music Folders" sub:nil right:nil]];
    for (NSString *root in [TPLibrary scanRoots])
        [rows addObject:[self row:@"path" title:[root lastPathComponent] sub:root right:nil]];
    [rows addObject:[self row:@"section" title:@"Artist Pictures" sub:nil right:nil]];
    [rows addObject:[self row:@"action" title:@"Download Artist Pictures" sub:@"toggleartists"
                        right:[TPArtistImages downloadsEnabled] ? @"On" : @"Off"]];
    [rows addObject:[self row:@"info" title:@"Source" sub:nil right:@"TheAudioDB.com"]];
    [rows addObject:[self row:@"action" title:@"Clear Downloaded Pictures" sub:@"clearartists"
                        right:TPSizeString([[TPArtistImages shared] downloadedSize])]];
    [rows addObject:[self row:@"section" title:@"Storage" sub:nil right:nil]];
    [rows addObject:[self row:@"action" title:@"Clear Artwork Cache" sub:@"clearart"
                        right:TPSizeString([[TPArtworkStore shared] diskCacheSize])]];
    [rows addObject:[self row:@"section" title:@"About" sub:nil right:nil]];
    [rows addObject:[self row:@"info" title:@"Cadenza" sub:nil right:@"1.4.1"]];
    [rows addObject:[self row:@"info" title:@"Formats" sub:nil right:@"MP3, Opus, FLAC"]];
}

- (void)libraryChanged {
    [self rebuildRows];
    [super libraryChanged];
}
- (void)scanProgressChanged {
    [self rebuildRows];
    [self reloadIfVisible];
}
- (void)viewWillAppear:(BOOL)animated {
    [self rebuildRows];
    needsReload = YES;
    [super viewWillAppear:animated];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)[rows count]; }
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *r = [rows objectAtIndex:ip.row];
    NSString *type = [r objectForKey:@"type"];
    if ([type isEqualToString:@"section"]) return 34;
    if ([type isEqualToString:@"path"]) return 52;
    if ([type isEqualToString:@"progress"]) return 18;
    return 46;
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *r = [rows objectAtIndex:ip.row];
    NSString *type = [r objectForKey:@"type"];
    if ([type isEqualToString:@"progress"]) {
        UITableViewCell *pc = [tv dequeueReusableCellWithIdentifier:@"setprog"];
        if (!pc) {
            pc = [[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"setprog"] autorelease];
            pc.selectionStyle = UITableViewCellSelectionStyleNone;
            pc.backgroundColor = [TPTheme background];
            TPProgressBar *pb = [[TPProgressBar alloc] initWithFrame:CGRectMake(14, 4, tv.bounds.size.width - 28, 6)];
            pb.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            pb.tag = 77;
            [pc.contentView addSubview:pb];
            [pb release];
        }
        TPLibrary *lib = [TPLibrary shared];
        [(TPProgressBar *)[pc.contentView viewWithTag:77] setProgress:lib.scanTotal > 0 ? (float)lib.scanCount / (float)lib.scanTotal : 0];
        return pc;
    }
    TPListCell *cell = TPDequeueListCell(tv, @"setting");
    NSString *title = [r objectForKey:@"title"];
    NSString *sub = [r objectForKey:@"sub"];
    NSString *right = [r objectForKey:@"right"];
    if ([type isEqualToString:@"section"]) {
        cell.rowView.titleColor = [TPTheme textSecondary];
        [cell.rowView configureTitle:[title uppercaseString] subtitle:nil right:nil left:nil album:nil
                             showArt:NO circle:NO artSize:0 playing:NO disclosure:NO];
    } else if ([type isEqualToString:@"action"]) {
        cell.rowView.titleColor = [TPTheme accent];
        [cell.rowView configureTitle:title subtitle:nil right:[right length] ? right : nil left:nil album:nil
                             showArt:NO circle:NO artSize:0 playing:NO disclosure:NO];
    } else if ([type isEqualToString:@"push"]) {
        cell.rowView.titleColor = nil;
        [cell.rowView configureTitle:title subtitle:nil right:[right length] ? right : nil left:nil album:nil
                             showArt:NO circle:NO artSize:0 playing:NO disclosure:YES];
    } else if ([type isEqualToString:@"path"]) {
        cell.rowView.titleColor = nil;
        [cell.rowView configureTitle:title subtitle:sub right:nil left:nil album:nil
                             showArt:NO circle:NO artSize:0 playing:NO disclosure:NO];
    } else {
        cell.rowView.titleColor = nil;
        [cell.rowView configureTitle:title subtitle:nil right:right left:nil album:nil
                             showArt:NO circle:NO artSize:0 playing:NO disclosure:NO];
    }
    return cell;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *r = [rows objectAtIndex:ip.row];
    if ([[r objectForKey:@"type"] isEqualToString:@"push"]) {
        TPThemeController *tc = [[TPThemeController alloc] initWithBackTitle:@"Settings"];
        [self.navigationController pushViewController:tc animated:YES];
        [tc release];
    } else if ([[r objectForKey:@"type"] isEqualToString:@"action"]) {
        NSString *a = [r objectForKey:@"sub"];
        if ([a isEqualToString:@"rescan"]) {
            [[TPLibrary shared] rescan];
        } else if ([a isEqualToString:@"togglebg"]) {
            [TPPlayer setBackgroundPlaybackEnabled:![TPPlayer backgroundPlaybackEnabled]];
            UIAlertView *av = [[UIAlertView alloc] initWithTitle:@"Play in Background"
                                                         message:@"Takes effect the next time Cadenza starts. Quit it with the Home button and open it again."
                                                        delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
            [av show];
            [av release];
        } else if ([a isEqualToString:@"toggleartists"]) {
            [TPArtistImages setDownloadsEnabled:![TPArtistImages downloadsEnabled]];
        } else if ([a isEqualToString:@"clearartists"]) {
            [[TPArtistImages shared] clearDownloaded];
        } else if ([a isEqualToString:@"clearart"]) {
            [[TPArtworkStore shared] clearDiskCache];
            [[NSNotificationCenter defaultCenter] postNotificationName:TPArtworkDidLoadNotification object:nil
                                                              userInfo:[NSDictionary dictionaryWithObject:@"" forKey:@"key"]];
        }
        [self rebuildRows];
        [tv reloadData];
    }
    [tv deselectRowAtIndexPath:ip animated:YES];
}
@end
