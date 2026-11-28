// Tempo - local music player for iPhoneOS 4.x (armv6)
// Data model: tracks, albums, artists.
#import <Foundation/Foundation.h>

@class TPAlbum;

@interface TPTrack : NSObject {
    NSString *path;
    NSString *title;
    NSString *artist;
    NSString *albumArtist;
    NSString *album;
    NSString *albumKey;
    NSString *sortTitle;
    NSString *sortArtist;
    int trackNumber;
    int discNumber;
    int year;
    double duration;
    unsigned long long fileSize;
    double mtime;
    BOOL hasArtwork;
    TPAlbum *albumRef;   // not retained; set when indexes are built
    NSString *searchKey; // lazily built lower-case "title artist album"
}
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *albumArtist;
@property (nonatomic, copy) NSString *album;
@property (nonatomic, copy) NSString *albumKey;
@property (nonatomic, copy) NSString *sortTitle;
@property (nonatomic, copy) NSString *sortArtist;
@property (nonatomic, assign) int trackNumber;
@property (nonatomic, assign) int discNumber;
@property (nonatomic, assign) int year;
@property (nonatomic, assign) double duration;
@property (nonatomic, assign) unsigned long long fileSize;
@property (nonatomic, assign) double mtime;
@property (nonatomic, assign) BOOL hasArtwork;
@property (nonatomic, assign) TPAlbum *albumRef;

- (NSDictionary *)plistRepresentation;
+ (TPTrack *)trackFromPlist:(NSDictionary *)d;
// Fills in the derived fields (sort keys, album key) after the tags are set.
- (void)finalizeTags;
- (NSString *)searchKey;
@end

@interface TPAlbum : NSObject {
    NSString *key;
    NSString *title;
    NSString *artist;
    NSMutableArray *tracks;
    int year;
    double duration;
    NSString *sortTitle;
    NSString *sortArtist;
    NSString *searchKey;     // lower-case "title artist"
    double added;            // newest file modification time among the tracks (for "Recent")
}
@property (nonatomic, copy) NSString *sortArtist;
@property (nonatomic, copy) NSString *searchKey;
@property (nonatomic, assign) double added;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, retain) NSMutableArray *tracks;
@property (nonatomic, assign) int year;
@property (nonatomic, assign) double duration;
@property (nonatomic, copy) NSString *sortTitle;
- (TPTrack *)artworkTrack;   // first track that has embedded artwork, else the first track
@end

@interface TPArtist : NSObject {
    NSString *name;
    NSString *sortName;
    NSMutableArray *albums;
    int trackCount;
}
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *sortName;
@property (nonatomic, retain) NSMutableArray *albums;
@property (nonatomic, assign) int trackCount;
@end

// ---- helpers -----------------------------------------------------------
// Lower-cased sort key without a leading "the ".
NSString *TPSortKey(NSString *s);
// First letter bucket for section indexes: 'A'..'Z' or '#'.
unichar TPSectionLetter(NSString *sortKey);
NSString *TPFormatTime(double seconds);
NSString *TPFormatDuration(double seconds);   // "1 hr 12 min" style for albums
