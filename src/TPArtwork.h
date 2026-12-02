#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import "TPModels.h"

extern NSString *const TPArtworkDidLoadNotification;   // userInfo: key (album key)

// Image helpers shared with the artist pictures. Both return a +1 CGImage (or NULL).
// TPCreateSquareImage: aspect-fills `src` into an opaque px x px bitmap (also forces the decode).
// TPCreateThumbFromSource: ImageIO thumbnail of at most px, then squared as above.
CGImageRef TPCreateSquareImage(CGImageRef src, int px);
CGImageRef TPCreateThumbFromSource(CGImageSourceRef src, int px);

// Loads, downsizes, decodes and caches album artwork off the main thread.
// Memory use is bounded (NSCache) and decoded images are small bitmaps so
// scrolling never has to decode a JPEG.
@interface TPArtworkStore : NSObject {
    NSCache *thumbCache;
    NSCache *largeCache;
    NSCache *smallCache;          // list-row art baked at display size (rounded or circular)
    NSCache *cardCache;           // finished album-grid cards (cover + text), see cardForAlbum:
    NSMutableArray *stack;        // pending requests, newest last (LIFO keeps scrolling snappy)
    NSMutableArray *lowStack;     // requests for covers that are not on screen yet: only served when `stack` is empty
    NSMutableSet *pending;
    NSMutableSet *dropped;        // albums whose request was thrown away because the queue was full (guarded by cond)
    NSMutableSet *missing;
    NSCondition *cond;
    NSString *dir;
    CGFloat scale;
    BOOL started;
    BOOL bgPaused;                // the background lane is not served (a page is being scrolled); guarded by cond
}
+ (TPArtworkStore *)shared;

// Return the cached image or nil; on a miss the load is scheduled and
// TPArtworkDidLoadNotification fires when it is ready.
- (UIImage *)thumbForAlbum:(TPAlbum *)album;
- (UIImage *)largeForAlbum:(TPAlbum *)album;
// Album-grid card: rounded cover plus title and artist, pre-rendered at exactly the size it is shown
// (side = cover edge in points). Same miss behaviour as above; albums without cover get a placeholder card.
- (UIImage *)cardForAlbum:(TPAlbum *)album side:(CGFloat)side;
// The same with `caption` printed where the artist's name goes (the artist page prints the year). Cached apart from the plain card.
- (UIImage *)cardForAlbum:(TPAlbum *)album side:(CGFloat)side caption:(NSString *)caption;
// background = nobody is looking at it yet (loaded ahead of time): served only when nothing on screen is waiting, newest request first.
// A later call without it moves a card that is still waiting to the front. Cards are cached per size and caption.
- (UIImage *)cardForAlbum:(TPAlbum *)album side:(CGFloat)side caption:(NSString *)caption background:(BOOL)background;
// Cover for list rows, pre-rendered at exactly `size` points (circle = artist style). Same miss behaviour.
- (UIImage *)smallForAlbum:(TPAlbum *)album size:(CGFloat)size circle:(BOOL)circle;
// background = the view is not visible right now (a shelf tile scrolled out of sight): the cover is still loaded, but only
// after everything on screen, so the first screen does not wait behind covers nobody can see.
- (UIImage *)smallForAlbum:(TPAlbum *)album size:(CGFloat)size circle:(BOOL)circle background:(BOOL)background;
- (BOOL)albumHasNoArtwork:(TPAlbum *)album;

// While YES the background lane (covers loaded ahead of time) is not served and the worker drops to a lower priority for it; requests
// for what is on screen still are. A page sets it while the user is scrolling it, so on a single-core 2G the worker's decoding and
// rendering does not compete with the scroll for the CPU. Pass NO to let the queued work continue.
- (void)setBackgroundPaused:(BOOL)paused;

- (void)purgeMemory;
// After a theme switch: drops the derived images (album cards carry the theme's colours, list art may carry its
// placeholder). Covers still in the thumbnail cache are not reloaded from disk.
- (void)themeChanged;
- (void)clearDiskCache;
- (unsigned long long)diskCacheSize;

+ (UIColor *)averageColorOfImage:(UIImage *)img;
@end
