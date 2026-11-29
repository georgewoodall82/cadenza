#import <UIKit/UIKit.h>
#import "TPModels.h"
#import "TPViews.h"

// Shared base for the library tabs: a dark plain table, empty/scanning state,
// and the observers that keep it in sync with the library and the player.
@interface TPBaseController : UIViewController <UITableViewDataSource, UITableViewDelegate> {
    UITableView *table;
    TPEmptyView *emptyView;
    TPTitleHeader *header;
    BOOL needsReload;
}
- (NSString *)screenTitle;
- (BOOL)isEmpty;
- (void)libraryChanged;          // override: rebuild model, then call [super]
- (void)playerChanged;
- (void)updateEmptyState;
- (void)reloadIfVisible;
- (void)scanProgressChanged;
@end

@interface TPSongsController : TPBaseController <UITextFieldDelegate> {
    NSArray *letters;
    NSArray *sections;
    NSArray *filtered;
    TPSearchField *search;
    NSMutableDictionary *headerCache;
}
@end

// Albums: discovery shelves (recently played / added, discover, heavy rotation, throwback) on top, then the
// whole library as a cover grid (default) or indexed list; sort by title / artist / recently added / year; search.
@interface TPAlbumsController : TPBaseController <TPAlbumGridDelegate, UITextFieldDelegate> {
    NSArray *ordered;            // every album, in the current sort order
    NSArray *sectionTitles;      // one per section
    NSArray *sections;           // arrays of TPAlbum
    NSArray *indexTitles;        // right-hand strip: letters (A-Z) or decades (Year); nil = no strip
    NSArray *indexTargets;       // section number behind each strip entry
    NSArray *filtered;           // search results (flat), nil when not searching
    NSDictionary *albumByKey;
    NSArray *shelfSpecs;         // dictionaries: title, albums, reroll
    NSArray *discoverPick;       // random picks, kept until the library changes or the user rerolls
    NSArray *throwbackPick;
    NSString *throwbackTitle;
    int sortMode;
    BOOL gridMode;
    UIView *headerView;          // title + search only (fixed height, so the keyboard never drops)
    UIView *shelvesView;         // all discovery shelves, shown as table section 0
    UIView *controlsView;        // "All Albums", Grid/List toggle, sort bar: table section 1
    NSString *shelfSig;          // which albums the shelves show (rebuild views only when it changes)
    TPSearchField *search;
    TPSegmentBar *sortBar;
    UILabel *libLabel;
    UIButton *viewToggle;
    NSMutableDictionary *headerCache;
}
@end

@interface TPArtistsController : TPBaseController {
    NSArray *letters;
    NSArray *sections;
    NSMutableDictionary *headerCache;
}
@end

@interface TPAlbumDetailController : UIViewController <UITableViewDataSource, UITableViewDelegate> {
    TPAlbum *album;
    NSString *backTitle;
    UITableView *table;
    TPAlbumHeaderView *headerView;   // cover + texts + Play/Shuffle, one flat view (owned by the table)
    TPTopBar *topBar;                // takes the colour at the top of the cover glow (owned by the view)
    BOOL needsReload;
    NSArray *discGroups;        // array of track arrays, one per disc (nil for single-disc albums)
    NSArray *discTitles;
    NSMutableDictionary *headerCache;
}
- (id)initWithAlbum:(TPAlbum *)a backTitle:(NSString *)bt;
@end

// Artist page: picture (TheAudioDB or the user's own, tap to change) over a coloured blur, then the albums.
@interface TPArtistDetailController : UIViewController <UITableViewDataSource, UITableViewDelegate,
                                                         TPChoiceSheetDelegate, UIImagePickerControllerDelegate,
                                                         UINavigationControllerDelegate> {
    TPArtist *artist;
    NSString *backTitle;
    UITableView *table;
    TPArtistHeaderView *headerView;   // owned by the table
}
- (id)initWithArtist:(TPArtist *)a backTitle:(NSString *)bt;
@end

// Settings -> Theme: one row per built-in theme (the list is TPThemeData.h), the current one ticked.
@interface TPThemeController : UIViewController <UITableViewDataSource, UITableViewDelegate> {
    NSString *backTitle;
    UITableView *table;
}
- (id)initWithBackTitle:(NSString *)bt;
@end

@interface TPSettingsController : TPBaseController {
    NSMutableArray *rows;
    NSMutableDictionary *headerCache;
}
@end
