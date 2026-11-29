#import "TPArtistImages.h"
#import "TPArtwork.h"
#import "TPTheme.h"
#import <ImageIO/ImageIO.h>
#import <CommonCrypto/CommonDigest.h>

NSString *const TPArtistImageDidChangeNotification = @"TPArtistImageDidChange";
NSString *const TPArtistListImageDidLoadNotification = @"TPArtistListImageDidLoad";

// Pictures are shown at most ~160 pt wide (320 px on a retina iPod); 320 px squares look sharp there and are ~25 KB.
// "TheAudioDB had nothing" marker. Renamed from ".none" so the misses recorded before curly quotes were handled
// (Guns N' Roses) are not trusted any more; old ".none" files are deleted at start.
static NSString *const kNoneExt = @"nf2";
static const int kPicPx = 320;
static const int kListPx = 128;      // the small copy list rows read (44 pt = 88 px on a retina iPod)
// TheAudioDB's public test key (the free tier, rate limited to 30 requests a minute).
static NSString *const kSearchURL = @"https://www.theaudiodb.com/api/v1/json/123/search.php?s=";
static NSString *const kDownloadsKey = @"TPArtistDownloads";
static const NSTimeInterval kNoneMaxAge = 30.0 * 86400.0;   // re-ask for an artist TheAudioDB did not know after a month
static const NSTimeInterval kRetryAfter = 600.0;            // after a network failure
static const NSTimeInterval kMinGap = 2.5;                  // between API calls

#pragma mark - helpers

static NSString *TPKey(NSString *name) { return [name lowercaseString]; }

static NSString *TPMD5Hex(NSString *s) {
    const char *c = [s UTF8String];
    unsigned char d[CC_MD5_DIGEST_LENGTH];
    CC_MD5(c, (CC_LONG)strlen(c), d);
    char out[33];
    for (int i = 0; i < 16; i++) sprintf(out + 2 * i, "%02x", d[i]);
    return [NSString stringWithUTF8String:out];
}

// Value of a JSON string field ("key":"...") inside `seg`, escapes decoded. nil when absent or null.
static NSString *TPJSONField(NSString *seg, NSString *key) {
    NSRange r = [seg rangeOfString:[NSString stringWithFormat:@"\"%@\":\"", key]];
    if (r.location == NSNotFound) return nil;
    NSUInteger i = NSMaxRange(r), n = [seg length], o = 0;
    unichar *buf = (unichar *)malloc(sizeof(unichar) * (n - i + 1));   // decoded text is never longer than the source
    if (!buf) return nil;
    BOOL closed = NO;
    while (i < n) {
        unichar c = [seg characterAtIndex:i++];
        if (c == '"') { closed = YES; break; }
        if (c != '\\') { buf[o++] = c; continue; }
        if (i >= n) break;
        c = [seg characterAtIndex:i++];
        if (c == 'n') buf[o++] = '\n';
        else if (c == 't') buf[o++] = '\t';
        else if (c == 'r') buf[o++] = '\r';
        else if (c == 'u' && i + 4 <= n) {
            unsigned v = 0;
            for (int k = 0; k < 4; k++) {
                unichar h = [seg characterAtIndex:i++];
                v <<= 4;
                if (h >= '0' && h <= '9') v |= h - '0';
                else if (h >= 'a' && h <= 'f') v |= h - 'a' + 10;
                else if (h >= 'A' && h <= 'F') v |= h - 'A' + 10;
            }
            buf[o++] = (unichar)v;
        } else buf[o++] = c;                 // \" \\ \/ and anything else: the character itself
    }
    NSString *out = closed ? [NSString stringWithCharacters:buf length:o] : nil;
    free(buf);
    return [out length] ? out : nil;
}

// Typographic quotes / apostrophes -> the plain ' that TheAudioDB uses (tags often carry U+2019: Guns N' Roses).
static NSString *TPFoldQuotes(NSString *s) {
    NSString *quotes = @"\u2018\u2019\u201B\u02BC\u2032\u00B4`";
    NSMutableString *m = nil;
    for (NSUInteger i = 0; i < [s length]; i++) {
        if ([quotes rangeOfString:[s substringWithRange:NSMakeRange(i, 1)]].location != NSNotFound) {
            if (!m) m = [NSMutableString stringWithString:s];
            [m replaceCharactersInRange:NSMakeRange(i, 1) withString:@"'"];
        }
    }
    return m ? m : s;
}

// Names compare ignoring case, accents, width and apostrophes ("Guns N' Roses" == "Guns N Roses").
static NSString *TPLooseName(NSString *s) {
    return [TPFoldQuotes(s) stringByReplacingOccurrencesOfString:@"'" withString:@""];
}

static BOOL TPNamesMatch(NSString *a, NSString *b) {
    if (![a length] || ![b length]) return NO;
    return [TPLooseName(a) compare:TPLooseName(b)
                           options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch]
           == NSOrderedSame;
}

static BOOL TPTrustedImageURL(NSString *u) {
    if (![u hasPrefix:@"https://"] && ![u hasPrefix:@"http://"]) return NO;
    NSString *host = [[[NSURL URLWithString:u] host] lowercaseString];
    return host && ([host isEqualToString:@"theaudiodb.com"] || [host hasSuffix:@".theaudiodb.com"]);
}

// The picture URL of the search result that is `name` (or goes by it): portrait thumb, else wide thumb, else fanart.
static NSString *TPPickImageURL(NSString *body, NSString *name) {
    NSArray *segs = [body componentsSeparatedByString:@"{\"idArtist\":"];
    for (NSUInteger i = 1; i < [segs count]; i++) {
        NSString *seg = [segs objectAtIndex:i];
        if (!TPNamesMatch(TPJSONField(seg, @"strArtist"), name) && !TPNamesMatch(TPJSONField(seg, @"strArtistAlternate"), name))
            continue;
        NSArray *keys = [NSArray arrayWithObjects:@"strArtistThumb", @"strArtistWideThumb", @"strArtistFanart", nil];
        for (NSString *k in keys) {
            NSString *u = TPJSONField(seg, k);
            if (u && TPTrustedImageURL(u)) return u;
        }
    }
    return nil;
}

// Synchronous GET (worker thread only). *status is 0 when the request itself failed (offline, TLS, timeout).
static NSData *TPHTTPGet(NSString *urlStr, int *status) {
    *status = 0;
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) return nil;
    NSMutableURLRequest *rq = [NSMutableURLRequest requestWithURL:url
                                                      cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                  timeoutInterval:20];
    [rq setValue:@"Cadenza" forHTTPHeaderField:@"User-Agent"];
    NSURLResponse *resp = nil;
    NSData *d = [NSURLConnection sendSynchronousRequest:rq returningResponse:&resp error:NULL];
    if (!d || ![resp isKindOfClass:[NSHTTPURLResponse class]]) return nil;
    *status = (int)[(NSHTTPURLResponse *)resp statusCode];
    if (*status != 200 || [d length] > 4 * 1024 * 1024) return nil;
    return d;
}

static BOOL TPWriteJPEG(CGImageRef cg, NSString *path) {
    NSMutableData *out = [NSMutableData data];
    CGImageDestinationRef dst = CGImageDestinationCreateWithData((CFMutableDataRef)out, CFSTR("public.jpeg"), 1, NULL);
    if (!dst) return NO;
    NSDictionary *props = [NSDictionary dictionaryWithObject:[NSNumber numberWithFloat:0.85f]
                                                      forKey:(id)kCGImageDestinationLossyCompressionQuality];
    CGImageDestinationAddImage(dst, cg, (CFDictionaryRef)props);
    BOOL ok = CGImageDestinationFinalize(dst) && [out writeToFile:path atomically:YES];
    CFRelease(dst);
    return ok;
}

static UIImage *TPLoadSquare(NSString *path, int px) {
    CGImageSourceRef src = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return nil;
    CGImageRef raw = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    CFRelease(src);
    if (!raw) return nil;
    CGImageRef sq = TPCreateSquareImage(raw, px);           // also forces the decode
    CGImageRelease(raw);
    if (!sq) return nil;
    UIImage *img = [UIImage imageWithCGImage:sq];
    CGImageRelease(sq);
    return img;
}

// Downloaded bytes -> 320 px square, or NULL if it is not an image.
static CGImageRef TPCreateSquareFromData(NSData *data) {
    CGImageSourceRef src = CGImageSourceCreateWithData((CFDataRef)data, NULL);
    if (!src) return NULL;
    CGImageRef cg = TPCreateThumbFromSource(src, kPicPx);
    CFRelease(src);
    return cg;
}

#pragma mark - store

@implementation TPArtistImages

+ (TPArtistImages *)shared {
    static TPArtistImages *s = nil;
    if (!s) s = [[TPArtistImages alloc] init];
    return s;
}

+ (BOOL)downloadsEnabled {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    return [ud objectForKey:kDownloadsKey] ? [ud boolForKey:kDownloadsKey] : YES;
}
+ (void)setDownloadsEnabled:(BOOL)on {
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kDownloadsKey];
    [[TPArtistImages shared] forgetLookups];
}

- (id)init {
    if ((self = [super init])) {
        cache = [[NSCache alloc] init];
        [cache setCountLimit:6];
        listCache = [[NSCache alloc] init];
        [listCache setCountLimit:140];
        listStack = [[NSMutableArray alloc] init];
        scale = [[UIScreen mainScreen] scale];
        if (scale < 1.0f) scale = 1.0f;
        stack = [[NSMutableArray alloc] init];
        pending = [[NSMutableSet alloc] init];
        settled = [[NSMutableSet alloc] init];
        failed = [[NSMutableDictionary alloc] init];
        cond = [[NSCondition alloc] init];
        NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
        NSString *base = [dirs count] ? [dirs objectAtIndex:0] : NSTemporaryDirectory();
        dir = [[[base stringByAppendingPathComponent:@"Tempo"] stringByAppendingPathComponent:@"artists"] retain];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        for (NSString *n in [fm contentsOfDirectoryAtPath:dir error:NULL])
            if ([[n pathExtension] isEqualToString:@"none"]) [fm removeItemAtPath:[dir stringByAppendingPathComponent:n] error:NULL];
    }
    return self;
}

- (void)dealloc {
    [cache release]; [listCache release]; [listStack release]; [onDisk release]; [stack release]; [pending release]; [settled release]; [failed release]; [cond release]; [dir release];
    [super dealloc];
}

- (NSString *)pathFor:(NSString *)lk ext:(NSString *)ext {
    return [dir stringByAppendingPathComponent:[TPMD5Hex(lk) stringByAppendingPathExtension:ext]];
}

// Marker files next to the picture: .user (chosen by the user, never auto-replaced or cleared),
// .hide (removed by the user: do not download again), .none (TheAudioDB had nothing; asked again after a month).
- (BOOL)exists:(NSString *)p { return [[NSFileManager defaultManager] fileExistsAtPath:p]; }
- (void)touch:(NSString *)p { [@"" writeToFile:p atomically:NO encoding:NSUTF8StringEncoding error:NULL]; }
- (void)drop:(NSString *)p { [[NSFileManager defaultManager] removeItemAtPath:p error:NULL]; }

#pragma mark - public

- (void)enqueueLocked:(NSDictionary *)req {
    [pending addObject:TPKey([req objectForKey:@"name"])];
    [stack addObject:req];
    while ([stack count] > 12) {
        [pending removeObject:TPKey([[stack objectAtIndex:0] objectForKey:@"name"])];
        [stack removeObjectAtIndex:0];
    }
    if (!started) {
        started = YES;
        [NSThread detachNewThreadSelector:@selector(workerMain) toTarget:self withObject:nil];
    }
    [cond signal];
}

- (UIImage *)imageForArtist:(NSString *)name {
    if (![name length]) return nil;
    NSString *lk = TPKey(name);
    UIImage *img = [cache objectForKey:lk];
    if (img) return img;
    [cond lock];
    BOOL skip = [pending containsObject:lk] || [settled containsObject:lk];
    NSDate *f = [failed objectForKey:lk];
    if (f && -[f timeIntervalSinceNow] < kRetryAfter) skip = YES;
    if (!skip) [self enqueueLocked:[NSDictionary dictionaryWithObject:name forKey:@"name"]];
    [cond unlock];
    return nil;
}

- (void)rebuildOnDisk {
    [onDisk release];
    onDisk = [[NSMutableSet alloc] init];
    for (NSString *n in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL])
        if ([[n pathExtension] isEqualToString:@"jpg"]) [onDisk addObject:[n stringByDeletingPathExtension]];
}

- (UIImage *)listImageForArtist:(NSString *)name size:(CGFloat)size {
    if (![name length]) return nil;
    NSString *lk = TPKey(name);
    NSString *key = [NSString stringWithFormat:@"%@|%d", lk, (int)size];
    UIImage *img = [listCache objectForKey:key];
    if (img) return img;
    if (!onDisk) [self rebuildOnDisk];
    if (![onDisk containsObject:TPMD5Hex(lk)]) return nil;          // nothing downloaded: no work at all
    [cond lock];
    if (![pending containsObject:key]) {
        [pending addObject:key];
        [listStack addObject:[NSDictionary dictionaryWithObjectsAndKeys:name, @"name", key, @"pkey",
                              [NSNumber numberWithFloat:(float)size], @"listSize", nil]];
        while ([listStack count] > 24) {                              // a fast flick: forget what scrolled away
            [pending removeObject:[[listStack objectAtIndex:0] objectForKey:@"pkey"]];
            [listStack removeObjectAtIndex:0];
        }
        if (!started) {
            started = YES;
            [NSThread detachNewThreadSelector:@selector(workerMain) toTarget:self withObject:nil];
        }
        [cond signal];
    }
    [cond unlock];
    return nil;
}

- (BOOL)hasDiskPictureForArtist:(NSString *)name {
    if (![name length]) return NO;
    if (!onDisk) [self rebuildOnDisk];
    return [onDisk containsObject:TPMD5Hex(TPKey(name))];
}

// main thread: the set of pictures changed, so rows must be rebuilt
- (void)picturesChanged:(NSString *)name found:(BOOL)found {
    [listCache removeAllObjects];
    if (found && onDisk && [name length]) [onDisk addObject:TPMD5Hex(TPKey(name))];
}

- (BOOL)hasPictureForArtist:(NSString *)name {
    if (![name length]) return NO;
    NSString *lk = TPKey(name);
    return [cache objectForKey:lk] != nil || [self exists:[self pathFor:lk ext:@"jpg"]];
}

- (UIImage *)imageForArtistNow:(NSString *)name {
    if (![name length]) return nil;
    NSString *lk = TPKey(name);
    UIImage *img = [cache objectForKey:lk];
    if (img) return img;
    if (![self hasDiskPictureForArtist:name]) return nil;
    img = TPLoadSquare([self pathFor:lk ext:@"jpg"], kPicPx);
    if (img) [cache setObject:img forKey:lk];
    return img;
}

- (void)setUserImage:(UIImage *)image forArtist:(NSString *)name {
    if (!image || ![name length]) return;
    [cond lock];
    [settled removeObject:TPKey(name)];
    [self enqueueLocked:[NSDictionary dictionaryWithObjectsAndKeys:name, @"name", image, @"image", nil]];
    [cond unlock];
}

- (void)redownloadPictureForArtist:(NSString *)name {
    if (![name length]) return;
    NSString *lk = TPKey(name);
    [cond lock];
    [settled removeObject:lk];
    [failed removeObjectForKey:lk];
    [self enqueueLocked:[NSDictionary dictionaryWithObjectsAndKeys:name, @"name", [NSNumber numberWithBool:YES], @"force", nil]];
    [cond unlock];
}

- (void)removePictureForArtist:(NSString *)name {
    if (![name length]) return;
    NSString *lk = TPKey(name);
    [self drop:[self pathFor:lk ext:@"jpg"]];
    [self drop:[self pathFor:lk ext:@"thm"]];
    [self drop:[self pathFor:lk ext:@"user"]];
    [self drop:[self pathFor:lk ext:kNoneExt]];
    [self touch:[self pathFor:lk ext:@"hide"]];
    [cache removeObjectForKey:lk];
    [listCache removeAllObjects];
    [onDisk removeObject:TPMD5Hex(lk)];
    [cond lock];
    [settled addObject:lk];
    [cond unlock];
    [self postChange:name];
}

- (void)forgetLookups {
    [cond lock];
    [settled removeAllObjects];
    [failed removeAllObjects];
    [cond unlock];
}

- (void)purgeMemory { [cache removeAllObjects]; [listCache removeAllObjects]; }
- (void)themeChanged { [listCache removeAllObjects]; }

- (void)clearDownloaded {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *n in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
        NSString *ext = [n pathExtension];
        NSString *p = [dir stringByAppendingPathComponent:n];
        if ([ext isEqualToString:kNoneExt] || [ext isEqualToString:@"none"]) {
            [fm removeItemAtPath:p error:NULL];
        } else if ([ext isEqualToString:@"jpg"] || [ext isEqualToString:@"thm"]) {   // thm = small copy for list rows
            NSString *user = [[p stringByDeletingPathExtension] stringByAppendingPathExtension:@"user"];
            if (![fm fileExistsAtPath:user]) [fm removeItemAtPath:p error:NULL];
        }
    }
    [cache removeAllObjects];
    [listCache removeAllObjects];
    [onDisk release]; onDisk = nil;                  // listed again on demand
    [self forgetLookups];
    [[NSNotificationCenter defaultCenter] postNotificationName:TPArtistImageDidChangeNotification object:self userInfo:nil];
}

- (unsigned long long)downloadedSize {
    unsigned long long total = 0;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *n in [fm contentsOfDirectoryAtPath:dir error:NULL]) {
        if (![[n pathExtension] isEqualToString:@"jpg"]) continue;
        NSString *p = [dir stringByAppendingPathComponent:n];
        if ([fm fileExistsAtPath:[[p stringByDeletingPathExtension] stringByAppendingPathExtension:@"user"]]) continue;
        total += [[[fm attributesOfItemAtPath:p error:NULL] objectForKey:NSFileSize] unsignedLongLongValue];
    }
    return total;
}

#pragma mark - worker

- (void)workerMain {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSThread setThreadPriority:0.3];
    for (;;) {
        NSAutoreleasePool *p2 = [[NSAutoreleasePool alloc] init];
        [cond lock];
        while ([stack count] == 0 && [listStack count] == 0) [cond wait];
        NSMutableArray *from = [stack count] ? stack : listStack;       // explicit requests first, then list pictures
        NSDictionary *req = [[from lastObject] retain];
        [from removeLastObject];
        [cond unlock];
        if ([req objectForKey:@"listSize"]) [self processList:req]; else [self process:req];
        [req release];
        [p2 drain];
    }
    [pool drain];
}

typedef enum { TPLookupFound, TPLookupNothing, TPLookupSkipped, TPLookupNetworkFailed } TPLookupResult;

- (void)finish:(NSString *)name result:(TPLookupResult)res {
    [self finish:name result:res forced:NO];
}

- (void)finish:(NSString *)name result:(TPLookupResult)res forced:(BOOL)forced {
    NSString *lk = TPKey(name);
    [cond lock];
    [pending removeObject:lk];
    if (res == TPLookupNothing) [settled addObject:lk];
    if (res == TPLookupNetworkFailed) [failed setObject:[NSDate date] forKey:lk];
    else [failed removeObjectForKey:lk];
    [cond unlock];
    if (res == TPLookupFound || forced) {
        NSString *r = res == TPLookupFound ? @"found" : (res == TPLookupNetworkFailed ? @"network" : @"nothing");
        [self performSelectorOnMainThread:@selector(postChangeInfo:)
                               withObject:[NSDictionary dictionaryWithObjectsAndKeys:name, @"name", r, @"result", nil]
                            waitUntilDone:NO];
    }
}

- (void)postChange:(NSString *)name {
    [self picturesChanged:name found:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:TPArtistImageDidChangeNotification object:self
                                                      userInfo:[NSDictionary dictionaryWithObject:name forKey:@"name"]];
}
- (void)postListLoaded:(NSString *)name {
    [[NSNotificationCenter defaultCenter] postNotificationName:TPArtistListImageDidLoadNotification object:self
                                                      userInfo:[NSDictionary dictionaryWithObject:name forKey:@"name"]];
}
- (void)postChangeInfo:(NSDictionary *)info {
    [self picturesChanged:[info objectForKey:@"name"] found:[[info objectForKey:@"result"] isEqualToString:@"found"]];
    [[NSNotificationCenter defaultCenter] postNotificationName:TPArtistImageDidChangeNotification object:self userInfo:info];
}

// A list-row picture: read the saved JPEG and bake the circle. Never touches the network.
- (void)processList:(NSDictionary *)req {
    NSString *name = [req objectForKey:@"name"];
    NSString *key = [req objectForKey:@"pkey"];
    NSString *lk = TPKey(name);
    UIImage *sq = [cache objectForKey:lk];                  // the full picture is already decoded: use it
    if (!sq) {
        // The small copy (~5x less to decode on a 2G) is used when it is at least as new as the full picture; otherwise
        // (older pictures, or a replaced one) it is made now, from the full one, for next time.
        NSString *jpg = [self pathFor:lk ext:@"jpg"], *thm = [self pathFor:lk ext:@"thm"];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSDate *tj = [[fm attributesOfItemAtPath:jpg error:NULL] objectForKey:NSFileModificationDate];
        NSDate *tt = [[fm attributesOfItemAtPath:thm error:NULL] objectForKey:NSFileModificationDate];
        if (tj && tt && [tt compare:tj] != NSOrderedAscending) sq = TPLoadSquare(thm, kListPx);
        if (!sq) {
            UIImage *full = TPLoadSquare(jpg, kPicPx);
            if (full && full.CGImage) {
                CGImageRef small = TPCreateSquareImage(full.CGImage, kListPx);
                if (small) { TPWriteJPEG(small, thm); CGImageRelease(small); }
            }
            sq = full;
        }
    }
    NSInteger gen = [TPTheme generation];                 // a theme switch while baking: drop the result (old gloss)
    UIImage *baked = sq ? [TPTheme bakedArt:sq size:[[req objectForKey:@"listSize"] floatValue] circle:YES radius:0 scale:scale] : nil;
    if (baked && gen == [TPTheme generation]) [listCache setObject:baked forKey:key];
    [cond lock];
    [pending removeObject:key];
    [cond unlock];
    if (baked) [self performSelectorOnMainThread:@selector(postListLoaded:) withObject:name waitUntilDone:NO];
}

- (void)process:(NSDictionary *)req {
    NSString *name = [req objectForKey:@"name"];
    NSString *lk = TPKey(name);
    NSString *jpg = [self pathFor:lk ext:@"jpg"];
    NSString *userMark = [self pathFor:lk ext:@"user"];
    NSString *hideMark = [self pathFor:lk ext:@"hide"];
    NSString *noneMark = [self pathFor:lk ext:kNoneExt];

    // 0. explicit "download again": a found picture replaces whatever is there (even the user's own)
    if ([[req objectForKey:@"force"] boolValue]) {
        TPLookupResult r = [self download:name];
        if (r == TPLookupFound) { [self drop:userMark]; [self drop:hideMark]; }
        [self finish:name result:r forced:YES];
        return;
    }

    // 1. the user picked a picture
    UIImage *picked = [req objectForKey:@"image"];
    if (picked) {
        CGSize sz = picked.size;
        if (sz.width < 1 || sz.height < 1) { [self finish:name result:TPLookupSkipped]; return; }
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(kPicPx, kPicPx), YES, 1.0f);
        CGContextSetInterpolationQuality(UIGraphicsGetCurrentContext(), kCGInterpolationHigh);
        CGFloat s = (CGFloat)kPicPx / (sz.width < sz.height ? sz.width : sz.height);
        [picked drawInRect:CGRectMake((kPicPx - sz.width * s) / 2, (kPicPx - sz.height * s) / 2, sz.width * s, sz.height * s)];
        UIImage *sq = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        if (!sq || !sq.CGImage || !TPWriteJPEG(sq.CGImage, jpg)) { [self finish:name result:TPLookupSkipped]; return; }
        [self touch:userMark];
        [self drop:hideMark];
        [self drop:noneMark];
        [cache setObject:sq forKey:lk];
        [self finish:name result:TPLookupFound];
        return;
    }

    // 2. already on disk (downloaded earlier, or the user's)
    if ([self exists:jpg]) {
        UIImage *img = TPLoadSquare(jpg, kPicPx);
        if (img) {
            [cache setObject:img forKey:lk];
            [self finish:name result:TPLookupFound];
            return;
        }
        [self drop:jpg];                           // unreadable: forget it and look again
    }

    // 3. no download wanted or needed
    if ([self exists:hideMark] || ![TPArtistImages downloadsEnabled]) { [self finish:name result:TPLookupSkipped]; return; }
    if ([self exists:noneMark]) {
        NSDate *m = [[[NSFileManager defaultManager] attributesOfItemAtPath:noneMark error:NULL] objectForKey:NSFileModificationDate];
        if (m && -[m timeIntervalSinceNow] < kNoneMaxAge) { [self finish:name result:TPLookupNothing]; return; }
    }

    // 4. ask TheAudioDB
    [self finish:name result:[self download:name] forced:NO];
}

// Asks TheAudioDB for `name`'s picture and stores it (at most one search per kMinGap). Worker thread.
- (TPLookupResult)download:(NSString *)name {
    NSString *lk = TPKey(name);
    NSString *jpg = [self pathFor:lk ext:@"jpg"];
    NSString *noneMark = [self pathFor:lk ext:kNoneExt];
    NSTimeInterval wait = lastNet + kMinGap - [NSDate timeIntervalSinceReferenceDate];
    if (wait > 0) [NSThread sleepForTimeInterval:wait];
    lastNet = [NSDate timeIntervalSinceReferenceDate];

    CFStringRef esc = CFURLCreateStringByAddingPercentEscapes(NULL, (CFStringRef)TPFoldQuotes(name), NULL,
                                                              CFSTR("!*'();:@&=+$,/?#[]%"), kCFStringEncodingUTF8);
    NSString *query = [NSString stringWithFormat:@"%@%@", kSearchURL, (NSString *)esc];
    if (esc) CFRelease(esc);
    int status = 0;
    NSData *json = TPHTTPGet(query, &status);
    if (!json) return TPLookupNetworkFailed;
    NSString *body = [[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] autorelease];
    NSString *imgURL = body ? TPPickImageURL(body, name) : nil;
    if (!imgURL) {
        [self touch:noneMark];
        return TPLookupNothing;
    }

    // 5. the picture: the ~360 px rendition is plenty, fall back to the original if the service has no such size
    CGImageRef cg = NULL;
    BOOL reached = NO;
    NSArray *urls = [NSArray arrayWithObjects:[imgURL stringByAppendingString:@"/medium"], imgURL, nil];
    for (NSString *u in urls) {
        NSData *d = TPHTTPGet(u, &status);
        if (status != 0) reached = YES;
        if (!d) continue;
        cg = TPCreateSquareFromData(d);
        if (cg) break;
    }
    if (!cg) {
        if (!reached) return TPLookupNetworkFailed;
        [self touch:noneMark];
        return TPLookupNothing;
    }
    BOOL wrote = TPWriteJPEG(cg, jpg);
    UIImage *img = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    if (!wrote) return TPLookupSkipped;
    [self drop:noneMark];
    [cache setObject:img forKey:lk];
    return TPLookupFound;
}

@end
