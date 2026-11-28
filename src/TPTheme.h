#import <UIKit/UIKit.h>

typedef enum {
    TPIconPlay = 0,
    TPIconPause,
    TPIconNext,
    TPIconPrev,
    TPIconShuffle,
    TPIconRepeat,
    TPIconRepeatOne,
    TPIconChevronDown,
    TPIconChevronLeft,
    TPIconChevronRight,
    TPIconNote,
    TPIconTabAlbums,
    TPIconTabArtists,
    TPIconTabSongs,
    TPIconTabSettings,
    TPIconSearch,
    TPIconQueue
} TPIcon;

// Colours, fonts and pre-rendered vector icons. Everything is cached so the
// drawing code on the scrolling path never allocates.
@interface TPTheme : NSObject
+ (UIColor *)background;
+ (UIColor *)surface;
+ (UIColor *)surfaceHighlight;
+ (UIColor *)separator;
+ (UIColor *)textPrimary;
+ (UIColor *)textSecondary;
+ (UIColor *)textTertiary;
+ (UIColor *)accent;

+ (UIFont *)font:(CGFloat)size;
+ (UIFont *)boldFont:(CGFloat)size;
+ (UIFont *)lightFont:(CGFloat)size;

+ (UIImage *)icon:(TPIcon)icon size:(CGFloat)size color:(UIColor *)color;
+ (UIImage *)placeholderArtOfSize:(CGFloat)size;      // dark tile with a note
+ (UIImage *)backgroundGradientWithColor:(UIColor *)tint size:(CGSize)size;

// Cover scaled once into a transparent-cornered bitmap (circle or rounded rect) so lists only have to blit it.
// Safe on a worker thread.
+ (UIImage *)bakedArt:(UIImage *)art size:(CGFloat)pt circle:(BOOL)circle radius:(CGFloat)radius scale:(CGFloat)scale;

// Draws the rounded-rect artwork used by lists and grids.
+ (void)drawArt:(UIImage *)img inRect:(CGRect)r radius:(CGFloat)radius;
@end

// Fills a rect with a rounded-rect path.
void TPAddRoundedRect(CGContextRef ctx, CGRect r, CGFloat radius);
