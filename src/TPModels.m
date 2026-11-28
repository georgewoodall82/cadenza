#import "TPModels.h"

NSString *TPSortKey(NSString *s) {
    if (s == nil) return @"";
    NSString *k = [s lowercaseString];
    if ([k hasPrefix:@"the "] && [k length] > 4) k = [k substringFromIndex:4];
    // skip leading punctuation / spaces so "(Foo)" sorts under F
    NSUInteger i = 0, n = [k length];
    while (i < n) {
        unichar c = [k characterAtIndex:i];
        if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c > 127) break;
        i++;
    }
    if (i > 0 && i < n) k = [k substringFromIndex:i];
    return k;
}

unichar TPSectionLetter(NSString *sortKey) {
    if ([sortKey length] == 0) return '#';
    unichar c = [sortKey characterAtIndex:0];
    if (c >= 'a' && c <= 'z') return c - 'a' + 'A';
    return '#';
}

NSString *TPFormatTime(double seconds) {
    if (seconds < 0 || seconds != seconds) seconds = 0;
    int s = (int)(seconds + 0.5);
    int h = s / 3600;
    int m = (s % 3600) / 60;
    s = s % 60;
    if (h > 0) return [NSString stringWithFormat:@"%d:%02d:%02d", h, m, s];
    return [NSString stringWithFormat:@"%d:%02d", m, s];
}

NSString *TPFormatDuration(double seconds) {
    int m = (int)(seconds / 60.0 + 0.5);
    if (m >= 60) return [NSString stringWithFormat:@"%d hr %d min", m / 60, m % 60];
    return [NSString stringWithFormat:@"%d min", m];
}

@implementation TPTrack
@synthesize path, title, artist, albumArtist, album, albumKey, sortTitle, sortArtist;
@synthesize trackNumber, discNumber, year, duration, fileSize, mtime, hasArtwork, albumRef;

- (void)dealloc {
    [path release]; [title release]; [artist release]; [albumArtist release];
    [album release]; [albumKey release]; [sortTitle release]; [sortArtist release]; [searchKey release];
    [super dealloc];
}

- (void)finalizeTags {
    if ([title length] == 0) {
        NSString *f = [[path lastPathComponent] stringByDeletingPathExtension];
        self.title = f;
    }
    if ([artist length] == 0) self.artist = @"Unknown Artist";
    if ([album length] == 0) self.album = @"Unknown Album";
    NSString *aa = [albumArtist length] ? albumArtist : artist;
    self.albumKey = [NSString stringWithFormat:@"%@\n%@", [aa lowercaseString], [album lowercaseString]];
    self.sortTitle = TPSortKey(title);
    self.sortArtist = TPSortKey(artist);
}

- (NSString *)searchKey {
    if (!searchKey)
        searchKey = [[[NSString stringWithFormat:@"%@ %@ %@", title, artist, album] lowercaseString] retain];
    return searchKey;
}

- (NSDictionary *)plistRepresentation {
    return [NSDictionary dictionaryWithObjectsAndKeys:
            path ? path : @"", @"p",
            title ? title : @"", @"t",
            artist ? artist : @"", @"a",
            albumArtist ? albumArtist : @"", @"aa",
            album ? album : @"", @"al",
            [NSNumber numberWithInt:trackNumber], @"tn",
            [NSNumber numberWithInt:discNumber], @"dn",
            [NSNumber numberWithInt:year], @"y",
            [NSNumber numberWithDouble:duration], @"d",
            [NSNumber numberWithUnsignedLongLong:fileSize], @"fs",
            [NSNumber numberWithDouble:mtime], @"mt",
            [NSNumber numberWithBool:hasArtwork], @"art",
            nil];
}

+ (TPTrack *)trackFromPlist:(NSDictionary *)d {
    TPTrack *t = [[[TPTrack alloc] init] autorelease];
    t.path = [d objectForKey:@"p"];
    t.title = [d objectForKey:@"t"];
    t.artist = [d objectForKey:@"a"];
    t.albumArtist = [d objectForKey:@"aa"];
    t.album = [d objectForKey:@"al"];
    t.trackNumber = [[d objectForKey:@"tn"] intValue];
    t.discNumber = [[d objectForKey:@"dn"] intValue];
    t.year = [[d objectForKey:@"y"] intValue];
    t.duration = [[d objectForKey:@"d"] doubleValue];
    t.fileSize = [[d objectForKey:@"fs"] unsignedLongLongValue];
    t.mtime = [[d objectForKey:@"mt"] doubleValue];
    t.hasArtwork = [[d objectForKey:@"art"] boolValue];
    if (t.path == nil) return nil;
    [t finalizeTags];
    return t;
}
@end

@implementation TPAlbum
@synthesize key, title, artist, tracks, year, duration, sortTitle, sortArtist, searchKey, added;
- (id)init {
    if ((self = [super init])) tracks = [[NSMutableArray alloc] init];
    return self;
}
- (void)dealloc {
    [key release]; [title release]; [artist release]; [tracks release]; [sortTitle release]; [sortArtist release]; [searchKey release];
    [super dealloc];
}
- (TPTrack *)artworkTrack {
    for (TPTrack *t in tracks) if (t.hasArtwork) return t;
    return [tracks count] ? [tracks objectAtIndex:0] : nil;
}
@end

@implementation TPArtist
@synthesize name, sortName, albums, trackCount;
- (id)init {
    if ((self = [super init])) albums = [[NSMutableArray alloc] init];
    return self;
}
- (void)dealloc {
    [name release]; [sortName release]; [albums release];
    [super dealloc];
}
@end
