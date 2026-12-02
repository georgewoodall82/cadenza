#import <UIKit/UIKit.h>
#import "TPModels.h"

// The notch / Dynamic Island (top) and home indicator (bottom) of a window, in points; all zero on iOS < 11 and on
// devices without them. Only the 64-bit slice can ask (the 32-bit devices end at iOS 10).
UIEdgeInsets TPWindowSafeInsets(UIWindow *window);

// ---------------------------------------------------------------------------
// Generic list row (songs, artists, album tracks). One flat view that draws all
// its content itself - far cheaper than a stack of UILabels on an ARM11.
// ---------------------------------------------------------------------------
@interface TPListRowView : UIView {
    TPAlbum *artAlbum;
    NSString *artistName;        // artist rows: show the artist's own picture when there is one, else the album cover
    NSString *title;
    NSString *subtitle;
    NSString *rightText;
    NSString *leftText;
    BOOL showArt;
    BOOL circleArt;
    BOOL playing;
    BOOL disclosure;
    BOOL checked;
    BOOL highlighted;
    CGFloat artSize;
    UIColor *titleColor;
    BOOL translucent;
}
@property (nonatomic, assign) BOOL translucent;      // no background fill (rows over a gradient)
@property (nonatomic, retain) UIColor *titleColor;   // nil = default
@property (nonatomic, retain) TPAlbum *artAlbum;
@property (nonatomic, copy) NSString *artistName;   // cleared by configureTitle:, set afterwards by artist lists
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *rightText;
@property (nonatomic, copy) NSString *leftText;
@property (nonatomic, assign) BOOL showArt;
@property (nonatomic, assign) BOOL circleArt;
@property (nonatomic, assign) BOOL playing;
@property (nonatomic, assign) BOOL disclosure;
@property (nonatomic, assign) BOOL checked;        // accent check mark at the right edge (theme picker)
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

// What the artist page prints under an album instead of the artist's name (that page is all one artist): the year, else the song count.
NSString *TPAlbumYearCaption(TPAlbum *album);

@interface TPAlbumGridRowView : UIView {
    NSArray *albums;
    int pressed;
    id<TPAlbumGridDelegate> delegate;
    BOOL yearCaptions;
    BOOL centered;
}
@property (nonatomic, retain) NSArray *albums;
@property (nonatomic, assign) BOOL yearCaptions;     // cards show TPAlbumYearCaption instead of the artist
@property (nonatomic, assign) id<TPAlbumGridDelegate> delegate;
@property (nonatomic, assign) BOOL centered;         // no A-Z index strip on this page: the two tiles are centred (else 12 pt are left free on the right)
+ (CGFloat)rowHeightForWidth:(CGFloat)w;
+ (CGFloat)tileWidthForWidth:(CGFloat)w;
+ (CGFloat)rowHeightForWidth:(CGFloat)w centered:(BOOL)centered;
+ (CGFloat)tileWidthForWidth:(CGFloat)w centered:(BOOL)centered;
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
    UIView *capsule;             // the rounded background and the magnifier: dimmed while the bar is pressed
    UIImageView *glass;
    id target;
    SEL action;
    BOOL pressed;
}
@property (nonatomic, readonly) UITextField *field;
- (id)initWithWidth:(CGFloat)w;
// Button mode (the bars on the tab pages): the field cannot be edited, a tap calls target/action at once with no text-field
// machinery in between, and the bar dims while it is touched.
- (void)setTarget:(id)t action:(SEL)a;
@end

// ---------------------------------------------------------------------------
// Empty / scanning placeholder
// ---------------------------------------------------------------------------
// Scroll views that may take a touch back from a control inside them (shelf tiles are UIControls, which UIScrollView
// otherwise never cancels) - needed now that touches are delivered without the usual delay, so that pressing a tile
// and then dragging still scrolls.
// Both also switch off the scroll view's usual ~150 ms hold-back of every touch, so buttons and tiles inside a scrolling
// page react the moment they are touched. Every list / page in the app uses them.
@interface TPTouchTableView : UITableView
@end
@interface TPTouchScrollView : UIScrollView
@end
// Turns the hold-back off on a scroll view and, for iOS 7+, on the scroll view UIKit hides inside a table.
void TPMakeResponsive(UIScrollView *sv);

// Pressed look shared by the buttons: the button dims (fades to ~40 %) while it is touched, like the Back button.
// Icon buttons: sets the normal image and a dimmed copy for the pressed state.
void TPSetDimButtonImage(UIButton *b, UIImage *img);
// Text buttons: after the normal title colour is set, makes the pressed colour a faded copy of it.
void TPDimTitleOnPress(UIButton *b);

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
    BOOL pressed;               // finger down on the bar itself (not on its buttons): drawn highlighted at once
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
    BOOL drewCover;              // the last draw had the real cover (nothing to redo when the tile comes back on screen)
    NSString *caption;
    BOOL prerendered;
}
@property (nonatomic, retain) TPAlbum *album;
// Cover, title and caption come as ONE bitmap rendered on the artwork worker (the same card the album grid uses), so drawing the tile
// is a single blit: no string drawing or clipping on the main thread when a shelf scrolls into view. The artist page uses this.
@property (nonatomic, assign) BOOL prerendered;
@property (nonatomic, copy) NSString *caption;       // printed under the title instead of the artist (nil = the artist)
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

// ---------------------------------------------------------------------------
// Top of the artist page: blurred, coloured glow, round artist picture (a button), name, counts, Shuffle.
// ---------------------------------------------------------------------------
@interface TPArtistHeaderView : UIView {
    UIImageView *backdrop;
    UIButton *photoButton;
    UILabel *nameLabel;
    UILabel *subtitleLabel;
    UIButton *shuffleButton;
    UIImage *shownPicture;       // what the current backdrop/photo were built from (nil = placeholder)
    BOOL built;
}
@property (nonatomic, readonly) UIButton *photoButton;
@property (nonatomic, readonly) UILabel *subtitleLabel;
@property (nonatomic, readonly) UIButton *shuffleButton;
- (id)initWithName:(NSString *)name width:(CGFloat)w;
// The artist's square picture, or nil for the blank placeholder (with the "+" marker).
- (void)setPicture:(UIImage *)square;
@end

// ---------------------------------------------------------------------------
// Bottom sheet with a few choices + Cancel, drawn with plain views (the system UIActionSheet is a shim around
// UIAlertController on iOS 8+ and hangs in this app). Add it to the window so nothing covers it.
// ---------------------------------------------------------------------------
@protocol TPChoiceSheetDelegate <NSObject>
- (void)choiceSheet:(id)sheet didChoose:(NSInteger)index;     // index into `buttons`; -1 = cancelled
@end

@interface TPChoiceSheet : UIView {
    id<TPChoiceSheetDelegate> delegate;
    UIView *panel;
    BOOL closing;
}
@property (nonatomic, assign) id<TPChoiceSheetDelegate> delegate;
- (id)initWithTitle:(NSString *)title buttons:(NSArray *)buttons destructiveIndex:(NSInteger)destructive;
- (void)showInView:(UIView *)host;
@end

// ---------------------------------------------------------------------------
// Top of the album page as ONE opaque, self-drawing view (cover, title, artist, details, Play / Shuffle pills).
// A stack of labels, buttons and a rounded-corner mask is what made scrolling the top of the page stutter on the 2G;
// this is drawn once and then only blitted while scrolling.
// ---------------------------------------------------------------------------
@interface TPAlbumHeaderView : UIView {
    UIImage *artBaked;           // cover with rounded corners, at display size
    UIImage *artSource;          // what artBaked was made from (skip rebuilding the same image)
    UIImage *glow;               // cover-coloured gradient behind the header (like the Now Playing page), nil = plain black
    UIColor *topColor;           // the gradient's first colour, for the bar above the page
    BOOL hasTint;
    NSString *title;
    NSString *artist;
    NSString *meta;
    id target;
    SEL playAction, shuffleAction, artistAction;
    int pressed;                 // 0 none, 1 Play, 2 Shuffle, 3 artist name
}
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *meta;
@property (nonatomic, readonly) UIColor *topColor;   // colour at the very top of the glow (black when there is none)
- (id)initWithWidth:(CGFloat)w;
- (void)setTarget:(id)t playAction:(SEL)play shuffleAction:(SEL)shuffle;
- (void)setArtistAction:(SEL)a;      // tapping the artist name (same target as the buttons)
- (void)setCover:(UIImage *)img;
// tintImage: the real cover the glow colour is taken from (nil = placeholder cover: no glow, plain black).
- (void)setCover:(UIImage *)img tintImage:(UIImage *)tintImage;
@end
