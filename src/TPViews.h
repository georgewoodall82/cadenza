#import <UIKit/UIKit.h>
#import "TPModels.h"

// ---------------------------------------------------------------------------
// Generic list row (songs, artists, album tracks). One flat view that draws all
// its content itself - far cheaper than a stack of UILabels on an ARM11.
// ---------------------------------------------------------------------------
@interface TPListRowView : UIView {
    TPAlbum *artAlbum;
    NSString *title;
    NSString *subtitle;
    NSString *rightText;
    NSString *leftText;
    BOOL showArt;
    BOOL circleArt;
    BOOL playing;
    BOOL disclosure;
    BOOL highlighted;
    CGFloat artSize;
    UIColor *titleColor;
    BOOL translucent;
}
@property (nonatomic, assign) BOOL translucent;      // no background fill (rows over a gradient)
@property (nonatomic, retain) UIColor *titleColor;   // nil = default
@property (nonatomic, retain) TPAlbum *artAlbum;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *rightText;
@property (nonatomic, copy) NSString *leftText;
@property (nonatomic, assign) BOOL showArt;
@property (nonatomic, assign) BOOL circleArt;
@property (nonatomic, assign) BOOL playing;
@property (nonatomic, assign) BOOL disclosure;
@property (nonatomic, assign) BOOL highlighted;
@property (nonatomic, assign) CGFloat artSize;
// Sets every field at once and redraws.
- (void)configureTitle:(NSString *)t subtitle:(NSString *)sub right:(NSString *)r left:(NSString *)l
                 album:(TPAlbum *)album showArt:(BOOL)sa circle:(BOOL)ci artSize:(CGFloat)as
               playing:(BOOL)p disclosure:(BOOL)d;
@end

@interface TPListCell : UITableViewCell {
    TPListRowView *rowView;
}
@property (nonatomic, readonly) TPListRowView *rowView;
@end

// ---------------------------------------------------------------------------
// Album grid row: two album tiles per table row.
// ---------------------------------------------------------------------------
@protocol TPAlbumGridDelegate <NSObject>
- (void)albumGridDidSelectAlbum:(TPAlbum *)album;
@end

@interface TPAlbumGridRowView : UIView {
    NSArray *albums;
    int pressed;
    id<TPAlbumGridDelegate> delegate;
}
@property (nonatomic, retain) NSArray *albums;
@property (nonatomic, assign) id<TPAlbumGridDelegate> delegate;
+ (CGFloat)rowHeightForWidth:(CGFloat)w;
+ (CGFloat)tileWidthForWidth:(CGFloat)w;
// Height of a pre-rendered card (cover + title + artist) for a tile of this width.
+ (CGFloat)cardHeightForSide:(CGFloat)side;
// Renders cover (nil = placeholder) with rounded corners plus title / artist into one opaque bitmap.
// Safe to call from a worker thread (UIKit drawing into a bitmap context is thread-safe since iOS 4).
+ (UIImage *)renderCardWithArt:(UIImage *)art title:(NSString *)title artist:(NSString *)artist
                          side:(CGFloat)side scale:(CGFloat)scale;
@end

@interface TPAlbumGridCell : UITableViewCell {
    TPAlbumGridRowView *gridView;
}
@property (nonatomic, readonly) TPAlbumGridRowView *gridView;
@end

// ---------------------------------------------------------------------------
// Section letter header
// ---------------------------------------------------------------------------
@interface TPSectionHeader : UIView {
    NSString *text;
}
@property (nonatomic, copy) NSString *text;
@end

// ---------------------------------------------------------------------------
// Large title header with an optional action button on the right.
// ---------------------------------------------------------------------------
@interface TPTitleHeader : UIView {
    UILabel *titleLabel;
    UILabel *subtitleLabel;
    UIButton *actionButton;
}
@property (nonatomic, readonly) UILabel *titleLabel;
@property (nonatomic, readonly) UILabel *subtitleLabel;
@property (nonatomic, readonly) UIButton *actionButton;
- (id)initWithTitle:(NSString *)title width:(CGFloat)w;
@end

// ---------------------------------------------------------------------------
// Dark search field
// ---------------------------------------------------------------------------
@interface TPSearchField : UIView {
    UITextField *field;
}
@property (nonatomic, readonly) UITextField *field;
- (id)initWithWidth:(CGFloat)w;
@end

// ---------------------------------------------------------------------------
// Empty / scanning placeholder
// ---------------------------------------------------------------------------
@interface TPProgressBar : UIView {
    UIView *fill;
    float progress;
}
@property (nonatomic) float progress;       // 0...1
@end

@interface TPEmptyView : UIView {
    UILabel *headline;
    UILabel *body;
    TPProgressBar *bar;
}
- (void)setHeadline:(NSString *)h body:(NSString *)b;
// 0...1 shows the progress bar under the text, a negative value hides it
- (void)setProgress:(float)p;
@end

// ---------------------------------------------------------------------------
// Top bar with a back button, used by pushed detail screens
// ---------------------------------------------------------------------------
@interface TPTopBar : UIView {
    UIButton *backButton;
    UILabel *titleLabel;
}
@property (nonatomic, readonly) UIButton *backButton;
@property (nonatomic, readonly) UILabel *titleLabel;
- (id)initWithWidth:(CGFloat)w backTitle:(NSString *)backTitle;
@end

// ---------------------------------------------------------------------------
// Scrubber
// ---------------------------------------------------------------------------
@interface TPScrubber : UIControl {
    double duration;
    double elapsed;
    BOOL dragging;
    double dragTime;
}
@property (nonatomic, assign) double duration;
@property (nonatomic, assign) double elapsed;
@property (nonatomic, readonly) BOOL dragging;
@property (nonatomic, readonly) double dragTime;
@end

// ---------------------------------------------------------------------------
// Tab bar
// ---------------------------------------------------------------------------
@class TPTabBar;
@protocol TPTabBarDelegate <NSObject>
- (void)tabBar:(TPTabBar *)bar didSelectIndex:(int)index;
@end

@interface TPTabBar : UIView {
    NSArray *titles;
    NSArray *icons;       // NSNumber(TPIcon)
    int selected;
    int pressed;
    id<TPTabBarDelegate> delegate;
}
@property (nonatomic, assign) int selected;
@property (nonatomic, assign) id<TPTabBarDelegate> delegate;
- (id)initWithFrame:(CGRect)f titles:(NSArray *)t icons:(NSArray *)i;
@end

// ---------------------------------------------------------------------------
// Mini player
// ---------------------------------------------------------------------------
@interface TPMiniPlayer : UIView {
    UIButton *playButton;
    UIButton *nextButton;
    float progress;
    id target;
    SEL openAction;
}
- (void)setOpenTarget:(id)t action:(SEL)a;
- (void)refresh;               // track / state changed
- (void)updateProgress;        // cheap, called by a timer
@end

// ---------------------------------------------------------------------------
// One album on a horizontal discovery shelf: rounded cover + title + artist. Tap = UIControlEventTouchUpInside.
// ---------------------------------------------------------------------------
@interface TPShelfTile : UIControl {
    TPAlbum *album;
    CGFloat side;
}
@property (nonatomic, retain) TPAlbum *album;
+ (CGFloat)heightForSide:(CGFloat)side;
- (id)initWithAlbum:(TPAlbum *)a x:(CGFloat)x side:(CGFloat)side;
@end

// ---------------------------------------------------------------------------
// Flat segmented control (sort modes). Sends UIControlEventValueChanged.
// ---------------------------------------------------------------------------
@interface TPSegmentBar : UIControl {
    NSArray *titles;
    int selectedIndex;
}
@property (nonatomic, readonly) NSArray *titles;
@property (nonatomic, assign) int selectedIndex;
- (id)initWithFrame:(CGRect)f titles:(NSArray *)titles;
@end
