#import "TPLyricsView.h"
#import "TPTheme.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

static const CGFloat kActiveAlpha = 1.0f;
static const CGFloat kDimAlpha = 0.34f;
static const CGFloat kDimScale = 0.9f;
static const CGFloat kSidePad = 22.0f;
static const NSTimeInterval kFollowPause = 3.0;      // after the user let go of the page

@implementation TPLyricsView
@synthesize delegate, lyrics;

- (id)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        current = -1;
        scroll = [[UIScrollView alloc] initWithFrame:self.bounds];
        scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        scroll.backgroundColor = [UIColor clearColor];
        scroll.delegate = self;
        scroll.alwaysBounceVertical = YES;
        scroll.indicatorStyle = [TPTheme indicatorStyle];
        scroll.showsHorizontalScrollIndicator = NO;
        [self addSubview:scroll];
        [scroll release];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)];
        [scroll addGestureRecognizer:tap];
        [tap release];
        message = [[UILabel alloc] initWithFrame:CGRectZero];
        message.backgroundColor = [UIColor clearColor];
        message.textColor = [TPTheme ink55];
        message.font = [TPTheme boldFont:17];
        message.textAlignment = UITextAlignmentCenter;
        message.numberOfLines = 0;
        message.hidden = YES;
        [self addSubview:message];
        [message release];
        labels = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)dealloc {
    free(tops);
    free(heights);
    [lyrics release];
    [labels release];
    [super dealloc];
}

#pragma mark - content

- (void)clearLines {
    for (id l in labels) if ([l isKindOfClass:[UIView class]]) [l removeFromSuperview];
    [labels removeAllObjects];
    free(tops); tops = NULL;
    free(heights); heights = NULL;
    current = -1;
    scroll.contentSize = CGSizeZero;
    scroll.contentOffset = CGPointZero;
}

- (void)showMessage:(NSString *)text {
    [lyrics release];
    lyrics = nil;
    [self clearLines];
    CGRect b = self.bounds;
    message.frame = CGRectMake(28, 0, b.size.width - 56, b.size.height * 0.8f);
    message.text = text;
    message.hidden = NO;
    scroll.hidden = YES;
}

- (void)showLyrics:(TPLyrics *)l {
    [lyrics release];
    lyrics = [l retain];
    message.hidden = YES;
    scroll.hidden = (l == nil);
    [self rebuild];
    if (l && l.synced) [self updateTime:-1 animated:NO];
}

- (void)rebuild {
    [self clearLines];
    laidOut = self.bounds.size;
    if (!lyrics) return;
    CGFloat W = laidOut.width, H = laidOut.height;
    BOOL synced = lyrics.synced;
    UIFont *font = synced ? [TPTheme boldFont:(W >= 360 ? 27 : 23)] : [TPTheme boldFont:(W >= 360 ? 20 : 18)];
    CGFloat gap = synced ? 17 : 6;
    CGFloat spacer = 20;
    CGFloat textW = W - 2 * kSidePad;
    NSUInteger n = [lyrics.lines count];
    tops = (CGFloat *)malloc(sizeof(CGFloat) * (n + 1));
    heights = (CGFloat *)malloc(sizeof(CGFloat) * (n + 1));
    if (!tops || !heights) { free(tops); free(heights); tops = heights = NULL; return; }

    CGFloat y = synced ? [self focusY] : 12;
    UIColor *ink = [TPTheme ink];
    for (NSUInteger i = 0; i < n; i++) {
        NSString *s = [lyrics.lines objectAtIndex:i];
        tops[i] = y;
        if (![s length]) {
            heights[i] = spacer;
            [labels addObject:[NSNull null]];
            y += spacer;
            continue;
        }
        CGSize sz = [s sizeWithFont:font constrainedToSize:CGSizeMake(textW, 4000) lineBreakMode:UILineBreakModeWordWrap];
        CGFloat h = ceilf(sz.height) + 2;
        UILabel *lb = [[UILabel alloc] initWithFrame:CGRectZero];
        lb.backgroundColor = [UIColor clearColor];
        lb.textColor = ink;
        lb.font = font;
        lb.numberOfLines = 0;
        lb.lineBreakMode = UILineBreakModeWordWrap;
        lb.text = s;
        lb.layer.anchorPoint = CGPointMake(0, 0.5f);        // dim lines shrink towards their left edge, like Apple Music
        lb.frame = CGRectMake(kSidePad, y, textW, h);
        if (synced) {
            lb.alpha = kDimAlpha;
            lb.transform = CGAffineTransformMakeScale(kDimScale, kDimScale);
        } else {
            lb.alpha = 0.92f;
        }
        [scroll addSubview:lb];
        [labels addObject:lb];
        [lb release];
        heights[i] = h;
        y += h + gap;
    }
    scroll.contentSize = CGSizeMake(W, y + (synced ? H * 0.7f : 24));
    scroll.showsVerticalScrollIndicator = !synced;
    scroll.contentOffset = CGPointZero;
}

- (CGFloat)focusY { return self.bounds.size.height * 0.26f; }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = self.bounds.size;
    if (lyrics && (fabsf((float)(s.width - laidOut.width)) > 0.5f || fabsf((float)(s.height - laidOut.height)) > 0.5f)) {
        [self rebuild];
        if (lyrics.synced) [self updateTime:-1 animated:NO];
    }
}

#pragma mark - following the song

- (void)styleLine:(NSInteger)i active:(BOOL)on {
    if (i < 0 || i >= (NSInteger)[labels count]) return;
    id l = [labels objectAtIndex:(NSUInteger)i];
    if (![l isKindOfClass:[UILabel class]]) return;
    UILabel *lb = (UILabel *)l;
    lb.alpha = on ? kActiveAlpha : kDimAlpha;
    CGFloat sc = on ? 1.0f : kDimScale;
    lb.transform = CGAffineTransformMakeScale(sc, sc);
}

- (void)scrollToLine:(NSInteger)i animated:(BOOL)animated {
    CGFloat y = 0;
    if (i >= 0 && i < (NSInteger)[lyrics.lines count] && tops) y = tops[i] - [self focusY];
    CGFloat maxY = scroll.contentSize.height - scroll.bounds.size.height;
    if (y > maxY) y = maxY;
    if (y < 0) y = 0;
    [scroll setContentOffset:CGPointMake(0, y) animated:animated];
}

- (void)updateTime:(double)t animated:(BOOL)animated {
    if (!lyrics || !lyrics.synced) return;
    // t < 0 = "show where we are": the caller has no time (a rebuild); use the line already chosen
    NSInteger idx = t < 0 ? current : [lyrics lineIndexAtTime:t + 0.12];
    BOOL changed = (idx != current) || t < 0;
    BOOL follow = CFAbsoluteTimeGetCurrent() >= followResume;
    if (!changed && !(follow && followPending)) return;
    if (changed) {
        NSInteger old = (t < 0) ? -2 : current;
        current = idx;
        if (animated) {
            [UIView beginAnimations:nil context:NULL];
            [UIView setAnimationDuration:0.32];
            [UIView setAnimationBeginsFromCurrentState:YES];
        }
        if (t < 0) {
            for (NSUInteger i = 0; i < [labels count]; i++) [self styleLine:(NSInteger)i active:((NSInteger)i == idx)];
        } else {
            [self styleLine:old active:NO];
            [self styleLine:idx active:YES];
        }
        if (animated) [UIView commitAnimations];
    }
    if (follow) {
        [self scrollToLine:idx animated:animated];
        followPending = NO;
    } else {
        followPending = YES;
    }
}

#pragma mark - touches

- (void)tapped:(UITapGestureRecognizer *)g {
    if (!lyrics || !lyrics.synced || !tops) return;
    CGFloat y = [g locationInView:scroll].y;
    NSInteger hit = -1;
    NSInteger n = (NSInteger)[lyrics.lines count];
    for (NSInteger i = 0; i < n; i++) {
        if (y >= tops[i] - 9 && y <= tops[i] + heights[i] + 9) { hit = i; break; }
    }
    if (hit < 0) return;
    followResume = 0;
    followPending = YES;
    [delegate lyricsView:self didSelectTime:[lyrics timeOfLine:hit]];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)sv { followResume = HUGE_VAL; }
- (void)scrollViewDidEndDragging:(UIScrollView *)sv willDecelerate:(BOOL)decelerate {
    if (!decelerate) { followResume = CFAbsoluteTimeGetCurrent() + kFollowPause; followPending = YES; }
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)sv {
    followResume = CFAbsoluteTimeGetCurrent() + kFollowPause;
    followPending = YES;
}

@end
