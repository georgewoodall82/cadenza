#import "TPViews.h"
#import "TPTheme.h"
#import "TPArtwork.h"
#import "TPPlayer.h"
#import "TPArtistImages.h"
#import <QuartzCore/QuartzCore.h>

UIEdgeInsets TPWindowSafeInsets(UIWindow *window) {
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 110000
    if (window && [window respondsToSelector:@selector(safeAreaInsets)]) return window.safeAreaInsets;
#endif
    return UIEdgeInsetsZero;
}

static UIFont *sFTitle, *sFSub, *sFRight, *sFNum, *sFGridTitle, *sFGridSub;

static void TPInitFonts(void) {
    if (sFTitle) return;
    sFTitle = [[TPTheme font:16] retain];
    sFSub = [[TPTheme font:13] retain];
    sFRight = [[TPTheme font:14] retain];
    sFNum = [[TPTheme font:15] retain];
    sFGridTitle = [[TPTheme boldFont:13] retain];
    sFGridSub = [[TPTheme font:12] retain];
}

void TPSetDimButtonImage(UIButton *b, UIImage *img) {
    b.adjustsImageWhenHighlighted = NO;
    b.showsTouchWhenHighlighted = NO;
    UIImage *dim = nil;
    if (img) {
        UIGraphicsBeginImageContextWithOptions(img.size, NO, img.scale);
        [img drawAtPoint:CGPointZero blendMode:kCGBlendModeNormal alpha:0.4f];
        dim = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    }
    [b setImage:img forState:UIControlStateNormal];
    [b setImage:dim forState:UIControlStateHighlighted];
}

void TPDimTitleOnPress(UIButton *b) {
    b.showsTouchWhenHighlighted = NO;
    [b setTitleColor:[[b titleColorForState:UIControlStateNormal] colorWithAlphaComponent:0.35f] forState:UIControlStateHighlighted];
}

// A flat colour as a stretchable picture (pressed backgrounds).
static UIImage *TPFlatImage(UIColor *color) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(2, 2), YES, 1.0f);
    [color setFill];
    UIRectFill(CGRectMake(0, 0, 2, 2));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img stretchableImageWithLeftCapWidth:1 topCapHeight:1];
}

// A flat accent capsule, pressed = darker.
static UIImage *TPFlatCapsule(CGSize sz, BOOL pressed) {
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    TPAddRoundedRect(c, CGRectMake(0, 0, sz.width, sz.height), sz.height / 2);
    [[TPTheme accent] setFill];
    CGContextFillPath(c);
    if (pressed) {
        TPAddRoundedRect(c, CGRectMake(0, 0, sz.width, sz.height), sz.height / 2);
        [[UIColor colorWithWhite:0 alpha:0.35f] setFill];
        CGContextFillPath(c);
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

// Header buttons (accent fill, capsule): pre-rendered pictures, darker while pressed. Glass themes use the glossy ones,
// flat themes a plain accent capsule.
static void TPStyleAccentButton(UIButton *b) {
    CGSize sz = b.frame.size;
    b.showsTouchWhenHighlighted = NO;
    b.backgroundColor = [UIColor clearColor];
    b.layer.cornerRadius = 0;
    if ([TPTheme glossButtons]) {
        [b setBackgroundImage:[TPTheme glossImageSize:sz radius:sz.height / 2 color:[TPTheme accent] pressed:NO] forState:UIControlStateNormal];
        [b setBackgroundImage:[TPTheme glossImageSize:sz radius:sz.height / 2 color:[TPTheme accent] pressed:YES] forState:UIControlStateHighlighted];
        [b setTitleShadowColor:[UIColor colorWithWhite:0 alpha:0.35f] forState:UIControlStateNormal];
        b.titleLabel.shadowOffset = CGSizeMake(0, -1);
    } else {
        [b setBackgroundImage:TPFlatCapsule(sz, NO) forState:UIControlStateNormal];
        [b setBackgroundImage:TPFlatCapsule(sz, YES) forState:UIControlStateHighlighted];
    }
}

#pragma mark - TPListRowView

@implementation TPListRowView
@synthesize artAlbum, artistName, title, subtitle, rightText, leftText, showArt, circleArt, playing, disclosure, checked, highlighted, artSize, titleColor, translucent;

- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        TPInitFonts();
        self.backgroundColor = [TPTheme background];
        self.opaque = YES;
        self.clearsContextBeforeDrawing = NO;
        artSize = 44;
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [artAlbum release]; [artistName release]; [title release]; [subtitle release]; [rightText release]; [leftText release]; [titleColor release];
    [super dealloc];
}

- (void)configureTitle:(NSString *)t subtitle:(NSString *)sub right:(NSString *)r left:(NSString *)l
                 album:(TPAlbum *)album showArt:(BOOL)sa circle:(BOOL)ci artSize:(CGFloat)as
               playing:(BOOL)p disclosure:(BOOL)d {
    self.title = t; self.subtitle = sub; self.rightText = r; self.leftText = l;
    self.artAlbum = album;
    self.artistName = nil;
    showArt = sa; circleArt = ci; artSize = as; playing = p; disclosure = d;
    checked = NO;
    [self setNeedsDisplay];
}

- (void)setTranslucent:(BOOL)t {
    translucent = t;
    self.opaque = !t;
    self.backgroundColor = t ? [UIColor clearColor] : [TPTheme background];
    [self setNeedsDisplay];
}

- (void)setHighlighted:(BOOL)h {
    if (h == highlighted) return;
    highlighted = h;
    [self setNeedsDisplay];
}

- (void)didMoveToWindow {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc removeObserver:self name:TPArtworkDidLoadNotification object:nil];
    [nc removeObserver:self name:TPArtistListImageDidLoadNotification object:nil];
    if (self.window) {
        [nc addObserver:self selector:@selector(artLoaded:) name:TPArtworkDidLoadNotification object:nil];
        [nc addObserver:self selector:@selector(artistPictureLoaded:) name:TPArtistListImageDidLoadNotification object:nil];
        // a cover / picture may have finished loading while this row was off screen (another page on top): the
        // notification was missed and the row still shows its empty placeholder, so draw it again now
        if (showArt && (artistName || artAlbum)) [self setNeedsDisplay];
    }
}

- (void)artistPictureLoaded:(NSNotification *)n {
    NSString *name = [[n userInfo] objectForKey:@"name"];
    if (showArt && artistName && name && [name caseInsensitiveCompare:artistName] == NSOrderedSame) [self setNeedsDisplay];
}

- (void)artLoaded:(NSNotification *)n {
    if (showArt && artAlbum && [[[n userInfo] objectForKey:@"key"] isEqualToString:artAlbum.key])
        [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGRect b = self.bounds;
    CGFloat w = b.size.width, h = b.size.height;
    if (translucent) {
        CGContextClearRect(c, b);
        if (highlighted) {
            [[TPTheme pressedFill] setFill];
            CGContextFillRect(c, b);
        }
    } else {
        if (highlighted && [TPTheme glossHeaders]) {
            [[TPTheme selectionSize:b.size] drawAtPoint:CGPointZero];
        } else {
            [(highlighted ? [TPTheme surfaceHighlight] : [TPTheme background]) setFill];
            CGContextFillRect(c, b);
        }
    }

    CGFloat x = 14;
    if ([leftText length] || (playing && !showArt)) {
        if (playing) {
            UIImage *pi = [TPTheme icon:TPIconPlay size:14 color:[TPTheme accent]];
            [pi drawAtPoint:CGPointMake(16, (h - 14) / 2)];
        } else {
            [[TPTheme textSecondary] set];
            [leftText drawInRect:CGRectMake(10, (h - 18) / 2, 34, 18) withFont:sFNum
                   lineBreakMode:UILineBreakModeClip alignment:UITextAlignmentCenter];
        }
        x = 52;
    } else if (showArt) {
        CGRect ar = CGRectMake(14, floorf((h - artSize) / 2), artSize, artSize);
        // artist rows: the downloaded / chosen picture if one is on disk (never fetched from here). While it is being
        // prepared the row shows the neutral empty circle, never the album cover (that would flash and then swap)
        UIColor *sEmpty = [TPTheme emptyArt];
        UIImage *artistImg = nil;
        BOOL artistPending = NO;
        if (artistName && circleArt) {
            artistImg = [[TPArtistImages shared] listImageForArtist:artistName size:artSize];
            artistPending = !artistImg && [[TPArtistImages shared] hasDiskPictureForArtist:artistName];
        }
        if (artistImg) {
            [artistImg drawAtPoint:ar.origin];
        } else if (artistPending) {
            CGContextAddEllipseInRect(c, ar);
            [sEmpty setFill];
            CGContextFillPath(c);
        } else if (artAlbum) {
            // pre-rendered at display size on the worker thread: scrolling only blits it
            UIImage *img = [[TPArtworkStore shared] smallForAlbum:artAlbum size:artSize circle:circleArt];
            if (img) {
                [img drawAtPoint:ar.origin];
            } else {
                if (circleArt) CGContextAddEllipseInRect(c, ar); else TPAddRoundedRect(c, ar, 4);
                [sEmpty setFill];
                CGContextFillPath(c);
            }
        } else {
            UIImage *img = [TPTheme placeholderArtOfSize:artSize];
            if (circleArt) {
                CGContextSaveGState(c);
                CGContextAddEllipseInRect(c, ar);
                CGContextClip(c);
                [img drawInRect:ar];
                CGContextRestoreGState(c);
            } else {
                [TPTheme drawArt:img inRect:ar radius:4];
            }
        }
        x = 14 + artSize + 12;
    }

    CGFloat rightEdge = w - 14;
    if (disclosure) {
        UIImage *ch = [TPTheme icon:TPIconChevronRight size:14 color:[TPTheme textTertiary]];
        [ch drawAtPoint:CGPointMake(w - 14 - 12, (h - 14) / 2)];
        rightEdge -= 20;
    }
    if (checked) {
        UIImage *ck = [TPTheme icon:TPIconCheck size:18 color:[TPTheme accent]];
        [ck drawAtPoint:CGPointMake(w - 14 - 18, (h - 18) / 2)];
        rightEdge -= 26;
    }
    if ([rightText length]) {
        [[TPTheme textSecondary] set];
        // as wide as the text needs (at least 52 so list columns line up), never more than 60% of the row
        CGFloat rw = ceilf([rightText sizeWithFont:sFRight].width) + 2;
        if (rw < 52) rw = 52;
        if (rw > w * 0.6f) rw = floorf(w * 0.6f);
        CGRect rr = CGRectMake(rightEdge - rw, (h - 18) / 2, rw, 18);
        [rightText drawInRect:rr withFont:sFRight lineBreakMode:UILineBreakModeTailTruncation alignment:UITextAlignmentRight];
        rightEdge -= rw + 6;
    }
    CGFloat tw = rightEdge - x;
    if (tw < 10) tw = 10;

    UIColor *tc = titleColor ? titleColor : (playing ? [TPTheme accent] : [TPTheme textPrimary]);
    if ([subtitle length]) {
        CGFloat y0 = floorf((h - 36) / 2);
        [tc set];
        [title drawInRect:CGRectMake(x, y0 - 1, tw, 20) withFont:sFTitle lineBreakMode:UILineBreakModeTailTruncation];
        [[TPTheme textSecondary] set];
        [subtitle drawInRect:CGRectMake(x, y0 + 20, tw, 16) withFont:sFSub lineBreakMode:UILineBreakModeTailTruncation];
    } else {
        [tc set];
        [title drawInRect:CGRectMake(x, floorf((h - 20) / 2), tw, 20) withFont:sFTitle lineBreakMode:UILineBreakModeTailTruncation];
    }

    // hairline separator
    [translucent ? [TPTheme hairline] : [TPTheme separator] setFill];
    CGContextFillRect(c, CGRectMake(x, h - 1, w - x, 1));
}
@end

@implementation TPListCell
@synthesize rowView;

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
    if ((self = [super initWithStyle:style reuseIdentifier:reuse])) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [TPTheme background];
        self.opaque = YES;
        rowView = [[TPListRowView alloc] initWithFrame:self.contentView.bounds];
        rowView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.contentView addSubview:rowView];
        [rowView release];
    }
    return self;
}

- (void)setHighlighted:(BOOL)h animated:(BOOL)a {
    [super setHighlighted:h animated:NO];
    rowView.highlighted = h || self.selected;
}

- (void)setSelected:(BOOL)s animated:(BOOL)a {
    [super setSelected:s animated:NO];
    rowView.highlighted = s || self.highlighted;
}
@end

#pragma mark - Album grid

NSString *TPAlbumYearCaption(TPAlbum *album) {
    if (album.year > 0) return [NSString stringWithFormat:@"%d", album.year];
    int n = (int)[album.tracks count];
    return [NSString stringWithFormat:@"%d song%@", n, n == 1 ? @"" : @"s"];
}

@implementation TPAlbumGridRowView
@synthesize albums, delegate, yearCaptions, centered;

+ (CGFloat)tileWidthForWidth:(CGFloat)w centered:(BOOL)c { return floorf((w - 14 * 3 - (c ? 0 : 12)) / 2); }    // else 12 pt spare on the right for the index strip
+ (CGFloat)tileWidthForWidth:(CGFloat)w { return [self tileWidthForWidth:w centered:NO]; }
+ (CGFloat)rowHeightForWidth:(CGFloat)w centered:(BOOL)c { return [self tileWidthForWidth:w centered:c] + 12 + 6 + 17 + 16 + 12; }
+ (CGFloat)rowHeightForWidth:(CGFloat)w { return [self rowHeightForWidth:w centered:NO]; }
// x of the first tile: the plain 14 pt margin, or half of what is left over once both tiles and the gap are placed.
+ (CGFloat)leftMarginForWidth:(CGFloat)w tile:(CGFloat)tw centered:(BOOL)c { return c ? floorf((w - 2 * tw - 14) / 2) : 14; }
+ (CGFloat)cardHeightForSide:(CGFloat)side { return side + 6 + 17 + 16; }

+ (UIImage *)renderCardWithArt:(UIImage *)art title:(NSString *)title artist:(NSString *)artist
                          side:(CGFloat)side scale:(CGFloat)scale {
    if (!art) art = [TPTheme placeholderArtOfSize:side];      // before our own context is opened
    CGFloat h = [self cardHeightForSide:side];
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, h), YES, scale);
    CGContextRef c = UIGraphicsGetCurrentContext();
    [[TPTheme background] setFill];
    CGContextFillRect(c, CGRectMake(0, 0, side, h));
    CGRect ar = CGRectMake(0, 0, side, side);
    CGContextSaveGState(c);
    TPAddRoundedRect(c, ar, 6);
    CGContextClip(c);
    CGContextSetInterpolationQuality(c, kCGInterpolationHigh);   // one good downscale here, none while scrolling
    [art drawInRect:ar];
    CGContextRestoreGState(c);
    if ([TPTheme glossCovers]) [TPTheme drawCoverGlossInRect:ar radius:6 circle:NO];
    [[TPTheme textPrimary] set];
    [title drawInRect:CGRectMake(0, side + 6, side, 17) withFont:sFGridTitle lineBreakMode:UILineBreakModeTailTruncation];
    [[TPTheme textSecondary] set];
    [artist drawInRect:CGRectMake(0, side + 23, side, 16) withFont:sFGridSub lineBreakMode:UILineBreakModeTailTruncation];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        TPInitFonts();
        self.backgroundColor = [TPTheme background];
        self.opaque = YES;
        self.clearsContextBeforeDrawing = NO;
        pressed = -1;
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [albums release];
    [super dealloc];
}

- (void)setAlbums:(NSArray *)a {
    if (a != albums) { [albums release]; albums = [a retain]; }
    pressed = -1;
    [self setNeedsDisplay];
}

- (void)didMoveToWindow {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:TPArtworkDidLoadNotification object:nil];
    if (self.window) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(artLoaded:)
                                                     name:TPArtworkDidLoadNotification object:nil];
        [self setNeedsDisplay];      // covers that loaded while this row was off screen were missed
    }
}

- (void)artLoaded:(NSNotification *)n {
    NSString *k = [[n userInfo] objectForKey:@"key"];
    for (TPAlbum *a in albums) if ([a.key isEqualToString:k]) { [self setNeedsDisplay]; return; }
}

// Scrolling only copies two ready-made bitmaps per row: the rounded cover, the title and the artist are all
// rendered once, off the main thread (TPArtworkStore). Until a card is ready the tile is an empty rounded square.
- (void)drawRect:(CGRect)rect {
    UIColor *sEmpty = [TPTheme emptyArt];
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGRect b = self.bounds;
    [[TPTheme background] setFill];
    CGContextFillRect(c, b);
    CGFloat tw = [TPAlbumGridRowView tileWidthForWidth:b.size.width centered:centered];
    CGFloat x0 = [TPAlbumGridRowView leftMarginForWidth:b.size.width tile:tw centered:centered];
    for (int i = 0; i < (int)[albums count] && i < 2; i++) {
        TPAlbum *al = [albums objectAtIndex:i];
        CGFloat x = x0 + i * (tw + 14);
        CGRect ar = CGRectMake(x, 12, tw, tw);
        UIImage *card = [[TPArtworkStore shared] cardForAlbum:al side:tw caption:yearCaptions ? TPAlbumYearCaption(al) : nil];
        if (card) {
            [card drawAtPoint:CGPointMake(x, 12)];
        } else {
            TPAddRoundedRect(c, ar, 6);
            [sEmpty setFill];
            CGContextFillPath(c);
        }
        if (pressed == i) {
            [[UIColor colorWithWhite:0 alpha:0.4f] setFill];
            CGContextSaveGState(c);
            TPAddRoundedRect(c, ar, 6);
            CGContextClip(c);
            CGContextFillRect(c, ar);
            CGContextRestoreGState(c);
        }
    }
}

- (int)tileAtPoint:(CGPoint)p {
    CGFloat tw = [TPAlbumGridRowView tileWidthForWidth:self.bounds.size.width centered:centered];
    CGFloat x0 = [TPAlbumGridRowView leftMarginForWidth:self.bounds.size.width tile:tw centered:centered];
    for (int i = 0; i < (int)[albums count] && i < 2; i++) {
        CGFloat x = x0 + i * (tw + 14);
        if (p.x >= x && p.x <= x + tw && p.y >= 12 && p.y <= 12 + tw + 40) return i;
    }
    return -1;
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    pressed = [self tileAtPoint:[[touches anyObject] locationInView:self]];
    if (pressed >= 0) [self setNeedsDisplay];
}
- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    int t = [self tileAtPoint:[[touches anyObject] locationInView:self]];
    if (t != pressed) { pressed = -1; [self setNeedsDisplay]; }
}
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    int p = pressed;
    pressed = -1;
    [self setNeedsDisplay];
    if (p >= 0 && p < (int)[albums count]) [delegate albumGridDidSelectAlbum:[albums objectAtIndex:p]];
}
- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    pressed = -1;
    [self setNeedsDisplay];
}
@end

@implementation TPAlbumGridCell
@synthesize gridView;
- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
    if ((self = [super initWithStyle:style reuseIdentifier:reuse])) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [TPTheme background];
        gridView = [[TPAlbumGridRowView alloc] initWithFrame:self.contentView.bounds];
        gridView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.contentView addSubview:gridView];
        [gridView release];
    }
    return self;
}
@end

#pragma mark - Section header

@implementation TPSectionHeader
@synthesize text;
- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = [TPTheme sectionHeader];
        self.opaque = YES;
    }
    return self;
}
- (void)dealloc { [text release]; [super dealloc]; }
- (void)setText:(NSString *)t {
    if (t != text) { [text release]; text = [t copy]; }
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)r {
    if ([TPTheme glossBars]) [[TPTheme glassBarSize:self.bounds.size color:[TPTheme sectionHeader]] drawAtPoint:CGPointZero];
    [[TPTheme textPrimary] set];
    [text drawInRect:CGRectMake(14, 4, 200, 20) withFont:[TPTheme boldFont:15] lineBreakMode:UILineBreakModeClip];
}
@end

#pragma mark - Title header

@implementation TPTitleHeader
@synthesize titleLabel, subtitleLabel, actionButton;

- (id)initWithTitle:(NSString *)t width:(CGFloat)w {
    if ((self = [super initWithFrame:CGRectMake(0, 0, w, 62)])) {
        BOOL band = [TPTheme glossHeaders];      // sky-blue glass behind the title: labels must be see-through then
        UIColor *lbg = band ? [UIColor clearColor] : [TPTheme background];
        self.backgroundColor = band ? [UIColor colorWithPatternImage:[TPTheme bandHeight:62]] : [TPTheme background];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 8, w - 28, 38)];
        titleLabel.font = [TPTheme boldFont:32];
        titleLabel.textColor = [TPTheme textPrimary];
        titleLabel.backgroundColor = lbg;
        titleLabel.text = t;
        titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [self addSubview:titleLabel];
        [titleLabel release];

        subtitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(15, 44, w - 30, 16)];
        subtitleLabel.font = [TPTheme font:13];
        subtitleLabel.textColor = [TPTheme textSecondary];
        subtitleLabel.backgroundColor = lbg;
        subtitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [self addSubview:subtitleLabel];
        [subtitleLabel release];

        actionButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
        actionButton.frame = CGRectMake(w - 14 - 98, 14, 98, 30);
        actionButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        actionButton.backgroundColor = [TPTheme accent];
        actionButton.layer.cornerRadius = 15;
        actionButton.titleLabel.font = [TPTheme boldFont:14];
        [actionButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [actionButton setImage:[TPTheme icon:TPIconShuffle size:16 color:[UIColor whiteColor]] forState:UIControlStateNormal];
        actionButton.imageEdgeInsets = UIEdgeInsetsMake(0, -6, 0, 0);
        TPStyleAccentButton(actionButton);
        actionButton.hidden = YES;
        [self addSubview:actionButton];
        [actionButton release];
    }
    return self;
}
@end

#pragma mark - Search field

@interface TPPlaceholderField : UITextField
@end
@implementation TPPlaceholderField
- (void)drawPlaceholderInRect:(CGRect)rect {
    [[TPTheme textTertiary] set];
    [[self placeholder] drawInRect:rect withFont:self.font lineBreakMode:UILineBreakModeTailTruncation];
}
@end

@implementation TPSearchField
@synthesize field;
- (id)initWithWidth:(CGFloat)w {
    if ((self = [super initWithFrame:CGRectMake(0, 0, w, 48)])) {
        self.backgroundColor = [TPTheme background];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        UIView *bg;
        if ([TPTheme glossHeaders]) {
            // capsule: inset glass with a thin blue outline, one stretchable picture (no layer corner clipping)
            bg = [[UIImageView alloc] initWithImage:[TPTheme fieldCapsuleHeight:34]];
            bg.frame = CGRectMake(12, 6, w - 24, 34);
        } else {
            bg = [[UIView alloc] initWithFrame:CGRectMake(12, 6, w - 24, 34)];
            bg.backgroundColor = [TPTheme surface];
            bg.layer.cornerRadius = 10;
        }
        bg.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        bg.userInteractionEnabled = NO;
        [self addSubview:bg];
        capsule = bg;                       // owned by this view
        [bg release];
        UIImageView *iv = [[UIImageView alloc] initWithImage:[TPTheme icon:TPIconSearch size:16 color:[TPTheme textSecondary]]];
        iv.frame = CGRectMake(22, 15, 16, 16);
        [self addSubview:iv];
        glass = iv;
        [iv release];
        field = [[TPPlaceholderField alloc] initWithFrame:CGRectMake(44, 6, w - 44 - 20, 34)];
        field.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        field.font = [TPTheme font:15];
        field.textColor = [TPTheme textPrimary];
        field.placeholder = @"Search";
        field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.returnKeyType = UIReturnKeyDone;
        field.keyboardAppearance = [TPTheme keyboardAppearance];
        [self addSubview:field];
        [field release];
    }
    return self;
}

- (void)setTarget:(id)t action:(SEL)a {
    target = t; action = a;
    field.userInteractionEnabled = (a == NULL);
}

- (void)setPressed:(BOOL)p {
    if (p == pressed) return;
    pressed = p;
    CGFloat al = p ? 0.4f : 1.0f;           // fades towards the page colour, like the other buttons
    capsule.alpha = al; glass.alpha = al; field.alpha = al;
}
- (BOOL)touchInside:(UITouch *)t { return CGRectContainsPoint(CGRectInset(self.bounds, -10, -10), [t locationInView:self]); }
- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    if (action) [self setPressed:YES]; else [super touchesBegan:touches withEvent:event];
}
- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    if (action) { if (pressed && ![self touchInside:[touches anyObject]]) [self setPressed:NO]; }
    else [super touchesMoved:touches withEvent:event];
}
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    if (!action) { [super touchesEnded:touches withEvent:event]; return; }
    BOOL hit = pressed;
    [self setPressed:NO];
    if (hit && target) [target performSelector:action];
}
- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    if (action) [self setPressed:NO]; else [super touchesCancelled:touches withEvent:event];
}
@end

#pragma mark - Scroll views

void TPMakeResponsive(UIScrollView *sv) {
    sv.delaysContentTouches = NO;
    for (UIView *sub in sv.subviews)
        if ([sub isKindOfClass:[UIScrollView class]]) ((UIScrollView *)sub).delaysContentTouches = NO;
}

@implementation TPTouchTableView
- (id)initWithFrame:(CGRect)f style:(UITableViewStyle)st {
    if ((self = [super initWithFrame:f style:st])) TPMakeResponsive(self);
    return self;
}
- (void)didMoveToWindow { [super didMoveToWindow]; TPMakeResponsive(self); }       // iOS 7+ adds its inner scroll view late
- (BOOL)touchesShouldCancelInContentView:(UIView *)view { return YES; }            // a drag starting on a button still scrolls
@end
@implementation TPTouchScrollView
- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) self.delaysContentTouches = NO;
    return self;
}
- (BOOL)touchesShouldCancelInContentView:(UIView *)view { return YES; }
@end

#pragma mark - Progress bar

@implementation TPProgressBar
@synthesize progress;
- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        BOOL glass = [TPTheme glossTracks];
        self.backgroundColor = glass ? [UIColor colorWithPatternImage:[TPTheme tubeWidth:4 height:f.size.height fill:NO]]
                                     : [TPTheme trackFill];
        self.layer.cornerRadius = f.size.height / 2;
        self.clipsToBounds = YES;
        fill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, f.size.height)];
        fill.backgroundColor = glass ? [UIColor colorWithPatternImage:[TPTheme tubeWidth:4 height:f.size.height fill:YES]]
                                     : [TPTheme accent];
        [self addSubview:fill];
        [fill release];
    }
    return self;
}
- (void)layoutSubviews {
    CGRect b = self.bounds;
    self.layer.cornerRadius = b.size.height / 2;
    fill.frame = CGRectMake(0, 0, floorf(b.size.width * progress), b.size.height);
}
- (void)setProgress:(float)p {
    if (p < 0) p = 0;
    if (p > 1) p = 1;
    if (p == progress) return;
    progress = p;
    [UIView beginAnimations:nil context:NULL];
    [UIView setAnimationDuration:0.25];
    [UIView setAnimationBeginsFromCurrentState:YES];
    [self layoutSubviews];
    [UIView commitAnimations];
}
@end

#pragma mark - Empty view

@implementation TPEmptyView
- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = [TPTheme background];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        headline = [[UILabel alloc] initWithFrame:CGRectZero];
        headline.font = [TPTheme boldFont:22];
        headline.textColor = [TPTheme textPrimary];
        headline.textAlignment = UITextAlignmentCenter;
        headline.backgroundColor = [TPTheme background];
        [self addSubview:headline];
        [headline release];
        body = [[UILabel alloc] initWithFrame:CGRectZero];
        body.font = [TPTheme font:14];
        body.textColor = [TPTheme textSecondary];
        body.textAlignment = UITextAlignmentCenter;
        body.numberOfLines = 0;
        body.backgroundColor = [TPTheme background];
        [self addSubview:body];
        [body release];
        bar = [[TPProgressBar alloc] initWithFrame:CGRectMake(0, 0, 200, 4)];
        bar.hidden = YES;
        [self addSubview:bar];
        [bar release];
    }
    return self;
}
- (void)layoutSubviews {
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    headline.frame = CGRectMake(20, h * 0.30f, w - 40, 30);
    CGSize s = [body.text sizeWithFont:body.font constrainedToSize:CGSizeMake(w - 60, 400) lineBreakMode:UILineBreakModeWordWrap];
    body.frame = CGRectMake(30, h * 0.30f + 38, w - 60, s.height + 4);
    bar.frame = CGRectMake(floorf((w - 200) / 2), h * 0.30f + 38 + s.height + 20, 200, 4);
}
- (void)setProgress:(float)p {
    bar.hidden = (p < 0);
    if (p >= 0) bar.progress = p;
}
- (void)setHeadline:(NSString *)h body:(NSString *)b {
    headline.text = h;
    body.text = b;
    [self setNeedsLayout];
}
@end

#pragma mark - Top bar

@implementation TPTopBar
@synthesize backButton, titleLabel;
- (id)initWithWidth:(CGFloat)w backTitle:(NSString *)bt {
    if ((self = [super initWithFrame:CGRectMake(0, 0, w, 44)])) {
        BOOL glass = [TPTheme glossHeaders];
        self.backgroundColor = glass ? [UIColor colorWithPatternImage:[TPTheme glassBarSize:CGSizeMake(4, 44) color:[TPTheme tabBar]]]
                                     : [TPTheme background];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        backButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
        backButton.frame = CGRectMake(0, 0, 200, 44);
        backButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        // pressed look: the whole button (chevron + title) fades, instead of the white touch glow
        UIColor *dim = [[TPTheme accent] colorWithAlphaComponent:0.35f];
        [backButton setImage:[TPTheme icon:TPIconChevronLeft size:24 color:[TPTheme accent]] forState:UIControlStateNormal];
        [backButton setImage:[TPTheme icon:TPIconChevronLeft size:24 color:dim] forState:UIControlStateHighlighted];
        backButton.adjustsImageWhenHighlighted = NO;
        [backButton setTitle:bt forState:UIControlStateNormal];
        [backButton setTitleColor:[TPTheme accent] forState:UIControlStateNormal];
        [backButton setTitleColor:dim forState:UIControlStateHighlighted];
        backButton.titleLabel.font = [TPTheme font:17];
        backButton.imageEdgeInsets = UIEdgeInsetsMake(0, 6, 0, 0);
        backButton.titleEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 0);
        [self addSubview:backButton];
        [backButton release];
        titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(90, 0, w - 180, 44)];
        titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        titleLabel.textAlignment = UITextAlignmentCenter;
        titleLabel.font = [TPTheme boldFont:17];
        titleLabel.textColor = [TPTheme textPrimary];
        titleLabel.backgroundColor = glass ? [UIColor clearColor] : [TPTheme background];
        titleLabel.hidden = YES;
        [self addSubview:titleLabel];
        [titleLabel release];
    }
    return self;
}
@end

#pragma mark - Scrubber

@implementation TPScrubber
@synthesize duration, elapsed, dragging, dragTime;

- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
    }
    return self;
}

- (void)setDuration:(double)d { if (d != duration) { duration = d; [self setNeedsDisplay]; } }
- (void)setElapsed:(double)e {
    if (dragging) return;
    if (e != elapsed) { elapsed = e; [self setNeedsDisplay]; }
}

- (double)timeForPoint:(CGPoint)p {
    CGFloat inset = 10;
    CGFloat f = (p.x - inset) / (self.bounds.size.width - 2 * inset);
    if (f < 0) f = 0;
    if (f > 1) f = 1;
    return f * duration;
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (duration <= 0) return NO;
    dragging = YES;
    dragTime = [self timeForPoint:[touch locationInView:self]];
    [self setNeedsDisplay];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    return YES;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    dragTime = [self timeForPoint:[touch locationInView:self]];
    [self setNeedsDisplay];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    return YES;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    dragTime = [self timeForPoint:[touch locationInView:self]];
    elapsed = dragTime;
    dragging = NO;
    [self setNeedsDisplay];
}
- (void)cancelTrackingWithEvent:(UIEvent *)event {
    dragging = NO;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    CGFloat inset = 10;
    CGFloat tw = w - 2 * inset;
    double pos = dragging ? dragTime : elapsed;
    CGFloat f = duration > 0 ? (CGFloat)(pos / duration) : 0;
    if (f < 0) f = 0;
    if (f > 1) f = 1;
    CGFloat th = dragging ? 6 : 4;
    CGRect track = CGRectMake(inset, (h - th) / 2, tw, th);
    BOOL glass = [TPTheme glossTracks];
    CGRect fill = track;
    fill.size.width = tw * f;
    if (glass) {
        // glossy tube + orb knob: pre-rendered, so a drag only blits
        CGContextSaveGState(c);
        TPAddRoundedRect(c, track, th / 2);
        CGContextClip(c);
        [[TPTheme tubeWidth:tw height:th fill:NO] drawAtPoint:track.origin];
        if (fill.size.width > 0) {
            CGContextClipToRect(c, fill);
            [[TPTheme tubeWidth:tw height:th fill:YES] drawAtPoint:track.origin];
        }
        CGContextRestoreGState(c);
        CGFloat kd = dragging ? 22 : 14;
        [[TPTheme glossImageSize:CGSizeMake(kd, kd) radius:kd / 2 color:[TPTheme accent] pressed:NO]
            drawAtPoint:CGPointMake(floorf(inset + tw * f - kd / 2), floorf((h - kd) / 2))];
        return;
    }
    [[TPTheme scrubTrack] setFill];
    TPAddRoundedRect(c, track, th / 2);
    CGContextFillPath(c);
    if (fill.size.width > 0) {
        [[TPTheme ink] setFill];
        CGContextSaveGState(c);
        TPAddRoundedRect(c, track, th / 2);
        CGContextClip(c);
        CGContextFillRect(c, fill);
        CGContextRestoreGState(c);
    }
    CGFloat kd = dragging ? 18 : 10;
    [[TPTheme ink] setFill];
    CGContextFillEllipseInRect(c, CGRectMake(inset + tw * f - kd / 2, (h - kd) / 2, kd, kd));
}
@end

#pragma mark - Tab bar

@implementation TPTabBar
@synthesize selected, delegate;

- (id)initWithFrame:(CGRect)f titles:(NSArray *)t icons:(NSArray *)i {
    if ((self = [super initWithFrame:f])) {
        titles = [t retain];
        icons = [i retain];
        pressed = -1;
        self.backgroundColor = [TPTheme tabBar];
        self.opaque = YES;
        self.clearsContextBeforeDrawing = NO;
    }
    return self;
}
- (void)dealloc { [titles release]; [icons release]; [super dealloc]; }

- (void)setSelected:(int)s {
    if (s == selected) return;
    selected = s;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGRect b = self.bounds;
    BOOL glass = [TPTheme glossBars];
    if (glass) {
        [[TPTheme glassBarSize:b.size color:[TPTheme tabBar]] drawAtPoint:CGPointZero];
    } else {
        [self.backgroundColor setFill];
        CGContextFillRect(c, b);
        [[TPTheme separator] setFill];
        CGContextFillRect(c, CGRectMake(0, 0, b.size.width, 1));
    }
    int n = (int)[titles count];
    CGFloat tw = b.size.width / n;
    if (glass && selected >= 0 && selected < n) {
        // the selected tab glows: a faint accent glass pill behind it
        CGSize gs = CGSizeMake(floorf(tw - 14), 41);
        [[TPTheme glossImageSize:gs radius:10 color:[TPTheme accent] pressed:NO]
            drawAtPoint:CGPointMake(floorf(tw * selected + 7), 5) blendMode:kCGBlendModeNormal alpha:0.28f];
    }
    UIFont *font = [TPTheme font:10];
    for (int i = 0; i < n; i++) {
        BOOL sel = (i == selected);
        UIColor *col = sel ? [TPTheme accent] : [TPTheme textSecondary];
        UIImage *ic = [TPTheme icon:(TPIcon)[[icons objectAtIndex:i] intValue] size:26 color:col];
        [ic drawAtPoint:CGPointMake(floorf(tw * i + (tw - 26) / 2), 6)];
        [col set];
        [[titles objectAtIndex:i] drawInRect:CGRectMake(tw * i, 33, tw, 13) withFont:font
                               lineBreakMode:UILineBreakModeClip alignment:UITextAlignmentCenter];
    }
}

- (int)indexAtPoint:(CGPoint)p {
    int n = (int)[titles count];
    int i = (int)(p.x / (self.bounds.size.width / n));
    if (i < 0) i = 0;
    if (i >= n) i = n - 1;
    return i;
}
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    CGPoint p = [[touches anyObject] locationInView:self];
    if (p.y < 0 || p.y > self.bounds.size.height) return;
    int i = [self indexAtPoint:p];
    self.selected = i;
    [delegate tabBar:self didSelectIndex:i];
}
@end

#pragma mark - Mini player

@implementation TPMiniPlayer

- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        TPInitFonts();
        self.backgroundColor = [TPTheme surface];
        self.opaque = YES;
        self.clearsContextBeforeDrawing = NO;
        CGFloat w = f.size.width;
        playButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
        playButton.frame = CGRectMake(w - 100, 8, 44, 42);
        playButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        [playButton addTarget:self action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:playButton];
        [playButton release];
        nextButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
        nextButton.frame = CGRectMake(w - 52, 8, 44, 42);
        nextButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        if ([TPTheme glossOrbs])
            TPSetDimButtonImage(nextButton, [TPTheme orbIcon:TPIconNext diameter:32 iconSize:18 silver:YES]);
        else
            TPSetDimButtonImage(nextButton, [TPTheme icon:TPIconNext size:26 color:[TPTheme textPrimary]]);
        [nextButton addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:nextButton];
        [nextButton release];
        [self refresh];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [super dealloc];
}

- (void)setOpenTarget:(id)t action:(SEL)a { target = t; openAction = a; }

- (void)didMoveToWindow {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:TPArtworkDidLoadNotification object:nil];
    if (self.window)
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(artLoaded:)
                                                     name:TPArtworkDidLoadNotification object:nil];
}
- (void)artLoaded:(NSNotification *)n { [self setNeedsDisplay]; }

- (void)playTapped { [[TPPlayer shared] togglePlayPause]; }
- (void)nextTapped { [[TPPlayer shared] next]; }

- (void)refresh {
    BOOL playing = [[TPPlayer shared] isPlaying];
    if ([TPTheme glossOrbs])
        TPSetDimButtonImage(playButton, [TPTheme orbIcon:(playing ? TPIconPause : TPIconPlay) diameter:38 iconSize:22]);
    else
        TPSetDimButtonImage(playButton, [TPTheme icon:(playing ? TPIconPause : TPIconPlay) size:26 color:[TPTheme textPrimary]]);
    [self setNeedsDisplay];
    [self updateProgress];
}

- (void)updateProgress {
    double d = [[TPPlayer shared] duration];
    double t = [[TPPlayer shared] currentTime];
    float p = d > 0 ? (float)(t / d) : 0;
    if (p < 0) p = 0;
    if (p > 1) p = 1;
    if (fabsf(p - progress) > 0.001f) {
        progress = p;
        [self setNeedsDisplayInRect:CGRectMake(0, 0, self.bounds.size.width, 3)];
    }
}

- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGRect b = self.bounds;
    if (pressed && [TPTheme glossHeaders]) {
        [[TPTheme selectionSize:b.size] drawAtPoint:CGPointZero];          // blue glass, like a pressed row
    } else {
        if ([TPTheme glossBars]) {
            [[TPTheme glassBarSize:b.size color:[TPTheme surface]] drawAtPoint:CGPointZero];
        } else {
            [[TPTheme surface] setFill];
            CGContextFillRect(c, b);
        }
        if (pressed) {
            [[TPTheme pressedFill] setFill];
            CGContextFillRect(c, b);
        }
    }
    // progress strip
    [[TPTheme hairline] setFill];
    CGContextFillRect(c, CGRectMake(0, 0, b.size.width, 2));
    [[TPTheme accent] setFill];
    CGContextFillRect(c, CGRectMake(0, 0, b.size.width * progress, 2));

    TPTrack *t = [[TPPlayer shared] currentTrack];
    if (!t) return;
    CGRect ar = CGRectMake(10, 9, 42, 42);
    UIImage *img = t.albumRef ? [[TPArtworkStore shared] thumbForAlbum:t.albumRef] : nil;
    if (!img) img = [TPTheme placeholderArtOfSize:42];
    [TPTheme drawArt:img inRect:ar radius:4];
    if ([TPTheme glossCovers]) [[TPTheme coverGlossSize:ar.size radius:4] drawAtPoint:ar.origin];
    CGFloat tw = b.size.width - 62 - 108;
    [[TPTheme textPrimary] set];
    [t.title drawInRect:CGRectMake(62, 11, tw, 20) withFont:sFTitle lineBreakMode:UILineBreakModeTailTruncation];
    [[TPTheme textSecondary] set];
    [t.artist drawInRect:CGRectMake(62, 31, tw, 16) withFont:sFSub lineBreakMode:UILineBreakModeTailTruncation];
}

// The bar answers the moment a finger lands (the bar is not inside a scroll view, so nothing delays the touch); sliding
// the finger off it, or the system taking the touch away, un-presses it.
- (void)setPressed:(BOOL)p {
    if (p == pressed) return;
    pressed = p;
    [self setNeedsDisplay];
}
- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event { [self setPressed:YES]; }
- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    CGPoint p = [[touches anyObject] locationInView:self];
    [self setPressed:CGRectContainsPoint(CGRectInset(self.bounds, -10, -10), p)];
}
- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event { [self setPressed:NO]; }
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    CGPoint p = [[touches anyObject] locationInView:self];
    BOOL hit = pressed && CGRectContainsPoint(self.bounds, p);
    [self setPressed:NO];
    if (hit && target && openAction) [target performSelector:openAction];
}
@end


#pragma mark - Segment bar

@implementation TPSegmentBar
@synthesize titles, selectedIndex;

- (id)initWithFrame:(CGRect)f titles:(NSArray *)t {
    if ((self = [super initWithFrame:f])) {
        titles = [t retain];
        self.backgroundColor = [TPTheme background];
        self.opaque = YES;
        self.clearsContextBeforeDrawing = NO;
    }
    return self;
}

- (void)dealloc { [titles release]; [super dealloc]; }

- (void)setSelectedIndex:(int)i {
    if (i == selectedIndex) return;
    selectedIndex = i;
    [self setNeedsDisplay];
}

- (CGRect)trackRect { return CGRectMake(14, 6, self.bounds.size.width - 28, 30); }

- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGRect b = self.bounds;
    [[TPTheme background] setFill];
    CGContextFillRect(c, b);
    CGRect tr = [self trackRect];
    BOOL glass = [TPTheme glossHeaders];
    if (glass) {
        [[TPTheme glossImageSize:tr.size radius:tr.size.height / 2 color:[TPTheme surface] pressed:NO] drawAtPoint:tr.origin];
    } else {
        TPAddRoundedRect(c, tr, 8);
        [[TPTheme surface] setFill];
        CGContextFillPath(c);
    }
    int n = (int)[titles count];
    if (n == 0) return;
    CGFloat sw = tr.size.width / n;
    UIFont *f = [TPTheme boldFont:13];
    for (int i = 0; i < n; i++) {
        CGRect sr = CGRectMake(tr.origin.x + i * sw, tr.origin.y, sw, tr.size.height);
        if (i == selectedIndex) {
            if (glass) {
                CGRect ir = CGRectInset(sr, 2, 2);
                [[TPTheme glossImageSize:ir.size radius:ir.size.height / 2 color:[TPTheme accent] pressed:NO]
                    drawAtPoint:CGPointMake(floorf(ir.origin.x), floorf(ir.origin.y))];
            } else {
                TPAddRoundedRect(c, CGRectInset(sr, 2, 2), 6);
                [[TPTheme accent] setFill];
                CGContextFillPath(c);
            }
            [[UIColor whiteColor] set];
        } else {
            [[TPTheme textSecondary] set];
        }
        [[titles objectAtIndex:i] drawInRect:CGRectMake(sr.origin.x, sr.origin.y + 7, sr.size.width, 18)
                                    withFont:f lineBreakMode:UILineBreakModeClip alignment:UITextAlignmentCenter];
    }
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    CGPoint p = [[touches anyObject] locationInView:self];
    CGRect tr = [self trackRect];
    int n = (int)[titles count];
    if (n == 0 || p.x < tr.origin.x || p.x > tr.origin.x + tr.size.width) return;
    int i = (int)((p.x - tr.origin.x) / (tr.size.width / n));
    if (i < 0) i = 0;
    if (i >= n) i = n - 1;
    if (i != selectedIndex) {
        selectedIndex = i;
        [self setNeedsDisplay];
        [self sendActionsForControlEvents:UIControlEventValueChanged];
    }
}
@end


#pragma mark - Shelf tile

@implementation TPShelfTile
@synthesize album, caption, prerendered;

+ (CGFloat)heightForSide:(CGFloat)side { return side + 6 + 17 + 16; }

- (id)initWithAlbum:(TPAlbum *)a x:(CGFloat)x side:(CGFloat)s {
    if ((self = [super initWithFrame:CGRectMake(x, 0, s, [TPShelfTile heightForSide:s])])) {
        TPInitFonts();
        album = [a retain];
        side = s;
        self.backgroundColor = [TPTheme background];
        self.opaque = YES;
        self.clearsContextBeforeDrawing = NO;
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [album release]; [caption release];
    [super dealloc];
}

- (void)didMoveToWindow {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:TPArtworkDidLoadNotification object:nil];
    if (self.window) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(artLoaded:)
                                                     name:TPArtworkDidLoadNotification object:nil];
        // The cover may have loaded while this tile was off screen. A tile that already shows it keeps its bitmap: the
        // shelves leave the window whenever the table scrolls past them, and redrawing all ~60 tiles when they came back
        // (cover + two strings each) froze the 2G for half a second.
        if (!drewCover) [self setNeedsDisplay];
    }
}

- (void)artLoaded:(NSNotification *)n {
    if ([[[n userInfo] objectForKey:@"key"] isEqualToString:album.key]) [self setNeedsDisplay];
}

- (void)setHighlighted:(BOOL)h {
    if (h == self.highlighted) return;
    [super setHighlighted:h];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    UIColor *sEmpty = [TPTheme emptyArt];
    CGContextRef c = UIGraphicsGetCurrentContext();
    [[TPTheme background] setFill];
    CGContextFillRect(c, self.bounds);
    CGRect ar = CGRectMake(0, 0, side, side);
    // Every tile of every shelf is drawn when the page is built, including those scrolled out of sight sideways or sitting
    // below the fold: those covers load after the visible ones instead of in front of them.
    BOOL visible = NO;
    if (self.window) visible = CGRectIntersectsRect([self convertRect:self.bounds toView:nil], self.window.bounds);
    if (prerendered) {
        UIImage *card = [[TPArtworkStore shared] cardForAlbum:album side:side caption:caption background:!visible];
        drewCover = (card != nil);
        if (card) {
            [card drawAtPoint:CGPointZero];
        } else {
            TPAddRoundedRect(c, ar, 6);
            [sEmpty setFill];
            CGContextFillPath(c);
        }
        if (self.highlighted) {
            [[UIColor colorWithWhite:0 alpha:0.4f] setFill];
            CGContextSaveGState(c);
            TPAddRoundedRect(c, ar, 6);
            CGContextClip(c);
            CGContextFillRect(c, ar);
            CGContextRestoreGState(c);
        }
        return;
    }
    UIImage *img = [[TPArtworkStore shared] smallForAlbum:album size:side circle:NO background:!visible];
    drewCover = (img != nil);
    if (img) {
        [img drawAtPoint:CGPointZero];
    } else {
        TPAddRoundedRect(c, ar, 6);
        [sEmpty setFill];
        CGContextFillPath(c);
    }
    if (self.highlighted) {
        [[UIColor colorWithWhite:0 alpha:0.4f] setFill];
        CGContextSaveGState(c);
        TPAddRoundedRect(c, ar, 6);
        CGContextClip(c);
        CGContextFillRect(c, ar);
        CGContextRestoreGState(c);
    }
    [[TPTheme textPrimary] set];
    [album.title drawInRect:CGRectMake(0, side + 6, side, 17) withFont:sFGridTitle lineBreakMode:UILineBreakModeTailTruncation];
    [[TPTheme textSecondary] set];
    [caption ? caption : album.artist drawInRect:CGRectMake(0, side + 23, side, 16) withFont:sFGridSub lineBreakMode:UILineBreakModeTailTruncation];
}
@end

#pragma mark - Artist page header

static const CGFloat kArtistPhoto = 150.0f;
static const CGFloat kArtistHeaderHeight = 274.0f;

@implementation TPArtistHeaderView
@synthesize photoButton, subtitleLabel, shuffleButton;

- (id)initWithName:(NSString *)name width:(CGFloat)w {
    if ((self = [super initWithFrame:CGRectMake(0, 0, w, kArtistHeaderHeight)])) {
        self.backgroundColor = [TPTheme background];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;

        backdrop = [[UIImageView alloc] initWithFrame:self.bounds];
        backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:backdrop];
        [backdrop release];

        photoButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
        photoButton.frame = CGRectMake((w - kArtistPhoto) / 2, 10, kArtistPhoto, kArtistPhoto);
        photoButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
        photoButton.adjustsImageWhenHighlighted = YES;
        [self addSubview:photoButton];
        [photoButton release];

        nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 168, w - 40, 34)];
        nameLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        nameLabel.font = [TPTheme boldFont:26];
        nameLabel.adjustsFontSizeToFitWidth = YES;
        nameLabel.minimumFontSize = 16;
        nameLabel.textAlignment = UITextAlignmentCenter;
        nameLabel.textColor = [TPTheme textPrimary];
        nameLabel.backgroundColor = [UIColor clearColor];
        nameLabel.text = name;
        [self addSubview:nameLabel];
        [nameLabel release];

        subtitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 204, w - 40, 16)];
        subtitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        subtitleLabel.font = [TPTheme font:13];
        subtitleLabel.textAlignment = UITextAlignmentCenter;
        subtitleLabel.textColor = [TPTheme ink60];
        subtitleLabel.backgroundColor = [UIColor clearColor];
        [self addSubview:subtitleLabel];
        [subtitleLabel release];

        shuffleButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
        shuffleButton.frame = CGRectMake((w - 110) / 2, 230, 110, 30);
        shuffleButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
        shuffleButton.backgroundColor = [TPTheme accent];
        shuffleButton.layer.cornerRadius = 15;
        shuffleButton.titleLabel.font = [TPTheme boldFont:14];
        TPStyleAccentButton(shuffleButton);
        [shuffleButton setTitle:@"Shuffle" forState:UIControlStateNormal];
        [shuffleButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [shuffleButton setImage:[TPTheme icon:TPIconShuffle size:16 color:[UIColor whiteColor]] forState:UIControlStateNormal];
        shuffleButton.imageEdgeInsets = UIEdgeInsetsMake(0, -6, 0, 0);
        [self addSubview:shuffleButton];
        [shuffleButton release];

        [self setPicture:nil];
    }
    return self;
}

- (void)dealloc { [shownPicture release]; [super dealloc]; }

- (void)setPicture:(UIImage *)square {
    if (built && square == shownPicture) return;
    built = YES;
    [shownPicture release];
    shownPicture = [square retain];
    CGFloat sc = [[UIScreen mainScreen] scale];
    if (sc < 1.0f) sc = 1.0f;
    UIImage *photo = square ? [TPTheme bakedArt:square size:kArtistPhoto circle:YES radius:0 scale:sc]
                            : [TPTheme placeholderArtistOfSize:kArtistPhoto scale:sc badge:YES];
    [photoButton setImage:photo forState:UIControlStateNormal];
    backdrop.image = [TPTheme blurredBackdropFromImage:square size:self.bounds.size];
}
@end

#pragma mark - Choice sheet

static const CGFloat kSheetRow = 52.0f;

@implementation TPChoiceSheet
@synthesize delegate;

- (id)initWithTitle:(NSString *)title buttons:(NSArray *)buttons destructiveIndex:(NSInteger)destructive {
    CGRect sb = [[UIScreen mainScreen] bounds];
    if ((self = [super initWithFrame:sb])) {
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.0f];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        CGFloat W = sb.size.width, H = sb.size.height;

        UIControl *dim = [[UIControl alloc] initWithFrame:self.bounds];   // tap outside = cancel
        dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [dim addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:dim];
        [dim release];

        BOOL hasTitle = [title length] > 0;
        CGFloat ph = (hasTitle ? 40 : 0) + kSheetRow * [buttons count] + 8 + kSheetRow;
        panel = [[UIView alloc] initWithFrame:CGRectMake(0, H, W, ph)];
        panel.backgroundColor = [TPTheme surface];
        panel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
        [self addSubview:panel];
        [panel release];

        CGFloat y = 0;
        if (hasTitle) {
            UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, W - 32, 40)];
            t.text = title;
            t.textAlignment = UITextAlignmentCenter;
            t.font = [TPTheme font:13];
            t.textColor = [TPTheme textSecondary];
            t.backgroundColor = [UIColor clearColor];
            t.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            [panel addSubview:t];
            [t release];
            y = 40;
        }
        for (NSUInteger i = 0; i < [buttons count]; i++) {
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, y, W, 0.5f)];
            line.backgroundColor = [TPTheme separator];
            line.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            [panel addSubview:line];
            [line release];
            UIButton *b = [self rowButtonAt:y title:[buttons objectAtIndex:i] width:W
                                      color:((NSInteger)i == destructive ? [TPTheme accent] : [TPTheme textPrimary]) bold:NO];
            b.tag = 100 + (NSInteger)i;
            [b addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
            [panel addSubview:b];
            y += kSheetRow;
        }
        y += 8;
        UIView *gap = [[UIView alloc] initWithFrame:CGRectMake(0, y - 8, W, 8)];
        gap.backgroundColor = [TPTheme background];
        gap.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [panel addSubview:gap];
        [gap release];
        UIButton *c = [self rowButtonAt:y title:@"Cancel" width:W color:[TPTheme textPrimary] bold:YES];
        [c addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
        [panel addSubview:c];
    }
    return self;
}

- (UIButton *)rowButtonAt:(CGFloat)y title:(NSString *)t width:(CGFloat)w color:(UIColor *)col bold:(BOOL)bold {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(0, y, w, kSheetRow);
    b.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    b.titleLabel.font = bold ? [TPTheme boldFont:18] : [TPTheme font:18];
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:col forState:UIControlStateNormal];
    if ([TPTheme glossHeaders]) {
        [b setBackgroundImage:[TPTheme glassBarSize:CGSizeMake(w, kSheetRow) color:[TPTheme surface]] forState:UIControlStateNormal];
        [b setBackgroundImage:[TPTheme glassBarSize:CGSizeMake(w, kSheetRow) color:[TPTheme surfaceHighlight]] forState:UIControlStateHighlighted];
    } else {
        [b setBackgroundImage:nil forState:UIControlStateNormal];
        [b setBackgroundImage:TPFlatImage([TPTheme surfaceHighlight]) forState:UIControlStateHighlighted];
    }
    return b;
}

- (void)showInView:(UIView *)host {
    self.frame = host.bounds;
    [host addSubview:self];
    CGFloat H = self.bounds.size.height;
    UIWindow *win = [host isKindOfClass:[UIWindow class]] ? (UIWindow *)host : host.window;
    CGFloat home = TPWindowSafeInsets(win).bottom;      // keeps Cancel above the home indicator
    CGRect pf = panel.frame;
    pf.size.height += home;                       // the panel colour fills the strip under Cancel
    panel.frame = pf;
    [UIView beginAnimations:nil context:NULL];
    [UIView setAnimationDuration:0.22];
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55f];
    pf.origin.y = H - pf.size.height;
    panel.frame = pf;
    [UIView commitAnimations];
}

- (void)finishWith:(NSInteger)index {
    if (closing) return;
    closing = YES;
    id<TPChoiceSheetDelegate> d = delegate;
    delegate = nil;
    [self retain];                       // stay alive until the slide-out ends
    CGFloat H = self.bounds.size.height;
    [UIView beginAnimations:nil context:NULL];
    [UIView setAnimationDuration:0.18];
    [UIView setAnimationDelegate:self];
    [UIView setAnimationDidStopSelector:@selector(slideOutDone)];
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.0f];
    CGRect pf = panel.frame;
    pf.origin.y = H;
    panel.frame = pf;
    [UIView commitAnimations];
    [d choiceSheet:self didChoose:index];
}

- (void)slideOutDone {
    [self removeFromSuperview];
    [self release];
}

- (void)rowTapped:(UIButton *)b { [self finishWith:b.tag - 100]; }
- (void)cancelTapped { [self finishWith:-1]; }
@end

#pragma mark - Album page header

static const CGFloat kAlbumCover = 190.0f;

@implementation TPAlbumHeaderView
@synthesize title, artist, meta, topColor;

- (id)initWithWidth:(CGFloat)w {
    if ((self = [super initWithFrame:CGRectMake(0, 0, w, 338)])) {
        TPInitFonts();
        self.backgroundColor = [TPTheme background];
        self.opaque = YES;
        self.clearsContextBeforeDrawing = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    }
    return self;
}

- (void)dealloc {
    [artBaked release]; [artSource release]; [glow release]; [topColor release]; [title release]; [artist release]; [meta release];
    [super dealloc];
}

- (void)setTarget:(id)t playAction:(SEL)play shuffleAction:(SEL)shuffle {
    target = t; playAction = play; shuffleAction = shuffle;
}

- (void)setArtistAction:(SEL)a { artistAction = a; }

- (void)setTitle:(NSString *)t { [title release]; title = [t copy]; [self setNeedsDisplay]; }
- (void)setArtist:(NSString *)a { [artist release]; artist = [a copy]; [self setNeedsDisplay]; }
- (void)setMeta:(NSString *)m { [meta release]; meta = [m copy]; [self setNeedsDisplay]; }

- (void)setCover:(UIImage *)img { [self setCover:img tintImage:nil]; }

- (void)setCover:(UIImage *)img tintImage:(UIImage *)tintImage {
    if (!img) return;
    if (img == artSource && (tintImage != nil) == hasTint) return;
    // the glow: the cover's average colour, themed (darkened / pastel) and fading to the page colour down the header (same look as Now Playing)
    hasTint = (tintImage != nil);
    [glow release]; glow = nil;
    [topColor release]; topColor = nil;
    if (hasTint) {
        UIColor *tint = [TPArtworkStore averageColorOfImage:tintImage];
        glow = [[TPTheme backgroundGradientWithColor:tint size:CGSizeMake(8, self.bounds.size.height)] retain];
        topColor = [[TPTheme glowTopColorForTint:tint] retain];   // what the gradient starts with, for the bar above it
    }
    [artSource release];
    artSource = [img retain];
    CGFloat sc = [[UIScreen mainScreen] scale];
    if (sc < 1.0f) sc = 1.0f;
    [artBaked release];
    artBaked = [[TPTheme bakedArt:img size:kAlbumCover circle:NO radius:8 scale:sc] retain];   // scaled + rounded once
    [self setNeedsDisplay];
}

- (CGRect)pillRect:(int)which {
    CGFloat w = self.bounds.size.width;
    CGFloat bw = floorf((w - 14 * 3) / 2);
    return CGRectMake(which == 1 ? 14 : 28 + bw, 286, bw, 42);
}

- (void)drawPill:(CGRect)r title:(NSString *)t icon:(TPIcon)icon filled:(BOOL)filled pressed:(BOOL)down {
    CGContextRef c = UIGraphicsGetCurrentContext();
    UIColor *bg = filled ? [TPTheme accent] : [TPTheme surfaceHighlight];
    if ([TPTheme glossButtons]) {
        [[TPTheme glossImageSize:r.size radius:[TPTheme pillRadius] color:bg pressed:down] drawAtPoint:r.origin];
    } else {
        TPAddRoundedRect(c, r, [TPTheme pillRadius]);
        [down ? [bg colorWithAlphaComponent:0.6f] : bg setFill];
        CGContextFillPath(c);
    }
    UIColor *fg = filled ? [UIColor whiteColor] : [TPTheme accent];
    if (down) fg = [fg colorWithAlphaComponent:0.7f];
    UIFont *f = [TPTheme boldFont:15];
    CGSize ts = [t sizeWithFont:f];
    CGFloat x = r.origin.x + floorf((r.size.width - (18 + 8 + ts.width)) / 2);
    [[TPTheme icon:icon size:18 color:(filled ? [UIColor whiteColor] : [TPTheme accent])]
        drawAtPoint:CGPointMake(x, r.origin.y + floorf((r.size.height - 18) / 2))];
    [fg set];
    [t drawAtPoint:CGPointMake(x + 26, r.origin.y + floorf((r.size.height - ts.height) / 2)) withFont:f];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGFloat w = self.bounds.size.width;
    [[TPTheme background] setFill];
    CGContextFillRect(c, self.bounds);
    if (glow) [glow drawInRect:self.bounds];
    if (artBaked) [artBaked drawAtPoint:CGPointMake(floorf((w - kAlbumCover) / 2), 8)];
    UILineBreakMode lb = UILineBreakModeTailTruncation;
    [[TPTheme textPrimary] set];
    [title drawInRect:CGRectMake(14, 206, w - 28, 26) withFont:[TPTheme boldFont:20] lineBreakMode:lb alignment:UITextAlignmentCenter];
    [(pressed == 3 ? [[TPTheme accent] colorWithAlphaComponent:0.4f] : [TPTheme accent]) set];       // dims while touched
    [artist drawInRect:CGRectMake(14, 233, w - 28, 22) withFont:[TPTheme font:16] lineBreakMode:lb alignment:UITextAlignmentCenter];
    [[TPTheme textSecondary] set];
    [meta drawInRect:CGRectMake(14, 257, w - 28, 16) withFont:[TPTheme font:12] lineBreakMode:lb alignment:UITextAlignmentCenter];
    [self drawPill:[self pillRect:1] title:@"Play" icon:TPIconPlay filled:YES pressed:pressed == 1];
    [self drawPill:[self pillRect:2] title:@"Shuffle" icon:TPIconShuffle filled:NO pressed:pressed == 2];
}

// Touch handling for the two pills (the view is a plain UIView, so it does it itself).
- (int)pillAt:(CGPoint)p {
    if (CGRectContainsPoint(CGRectInset([self pillRect:1], -4, -4), p)) return 1;
    if (CGRectContainsPoint(CGRectInset([self pillRect:2], -4, -4), p)) return 2;
    if (artistAction && [artist length]) {
        // the name itself (centered), a bit padded so a thumb can hit it
        CGFloat w = self.bounds.size.width;
        CGFloat tw = [artist sizeWithFont:[TPTheme font:16]].width;
        if (tw > w - 28) tw = w - 28;
        CGRect r = CGRectMake(floorf((w - tw) / 2), 233, tw, 22);
        if (CGRectContainsPoint(CGRectInset(r, -12, -6), p)) return 3;
    }
    return 0;
}
- (void)setPressed:(int)p {
    if (p == pressed) return;
    pressed = p;
    [self setNeedsDisplayInRect:CGRectMake(0, 228, self.bounds.size.width, 106)];
}
- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    [self setPressed:[self pillAt:[[touches anyObject] locationInView:self]]];
}
- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    if (pressed && [self pillAt:[[touches anyObject] locationInView:self]] != pressed) [self setPressed:0];
}
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    int hit = [self pillAt:[[touches anyObject] locationInView:self]];
    int was = pressed;
    [self setPressed:0];
    if (hit && hit == was && target) {
        SEL a = (hit == 1) ? playAction : (hit == 2 ? shuffleAction : artistAction);
        if (a) [target performSelector:a];
    }
}
- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event { [self setPressed:0]; }
@end
