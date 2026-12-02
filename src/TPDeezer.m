#import "TPDeezer.h"
#import "TPArtistImages.h"

static BOOL gHTTPSBroken = NO;       // benign race between the two worker threads: both only ever set it to YES

static NSData *TPGetWithFallback(NSString *httpsURL, int *status) {
    *status = 0;
    if (![httpsURL hasPrefix:@"https://"]) return TPHTTPGet(httpsURL, status);
    NSData *d = nil;
    if (!gHTTPSBroken) {
        d = TPHTTPGet(httpsURL, status);
        if (d || *status != 0) return d;
    }
    d = TPHTTPGet([@"http://" stringByAppendingString:[httpsURL substringFromIndex:8]], status);
    if (*status != 0) gHTTPSBroken = YES;       // plain http answered where https did not
    return d;
}

NSData *TPDeezerGet(NSString *path, int *status) {
    NSData *d = TPGetWithFallback([@"https://api.deezer.com" stringByAppendingString:path], status);
    if (d && [d length] >= 8 && memcmp([d bytes], "{\"error\"", 8) == 0) { *status = 0; return nil; }
    return d;
}

NSData *TPDeezerGetURL(NSString *url, int *status) { return TPGetWithFallback(url, status); }

#pragma mark - artist lookup

static NSLock *gLock = nil;
static NSMutableDictionary *gFound = nil;     // loose name -> NSDictionary, or NSNull for "no such artist"
static NSString *const kPickedKey = @"TPDeezerArtistIDs";   // NSUserDefaults: loose name -> NSNumber, the artist the user chose

static void TPInitLookup(void) {
    @synchronized (@"TPDeezerFind") {
        if (!gLock) {
            gLock = [[NSLock alloc] init];
            gFound = [[NSMutableDictionary alloc] init];
        }
    }
}

long long TPDeezerPickedID(NSString *name) {
    if (![name length]) return 0;
    NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kPickedKey];
    return [[d objectForKey:TPLooseNameKey(name)] longLongValue];
}

void TPDeezerSetPickedID(NSString *name, long long aid) {
    if (![name length]) return;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:[ud dictionaryForKey:kPickedKey]];
    if (aid > 0) [d setObject:[NSNumber numberWithLongLong:aid] forKey:TPLooseNameKey(name)];
    else [d removeObjectForKey:TPLooseNameKey(name)];
    [ud setObject:d forKey:kPickedKey];
    TPInitLookup();
    [gLock lock];
    [gFound removeObjectForKey:TPLooseNameKey(name)];
    [gLock unlock];
}

// Search results / artist objects: {"id":N,"name":"..","nb_fan":N,"picture_medium":"..","picture_big":"..",..} (flat, one after another).
static NSArray *TPParseArtists(NSString *body) {
    NSMutableArray *out = [NSMutableArray array];
    NSArray *segs = [body componentsSeparatedByString:@"{\"id\":"];
    for (NSUInteger i = 1; i < [segs count]; i++) {
        NSString *seg = [segs objectAtIndex:i];
        long long aid = [seg longLongValue];
        NSString *nm = TPJSONField(seg, @"name");
        if (aid <= 0 || !nm) continue;
        NSMutableDictionary *m = [NSMutableDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithLongLong:aid], @"id", nm, @"name", nil];
        NSRange r = [seg rangeOfString:@"\"nb_fan\":"];
        long long fans = r.location == NSNotFound ? 0 : [[seg substringFromIndex:NSMaxRange(r)] longLongValue];
        [m setObject:[NSNumber numberWithLongLong:fans] forKey:@"fans"];
        NSArray *keys = [NSArray arrayWithObjects:@"picture_medium", @"picture_big", nil];
        for (NSString *k in keys) {
            NSString *u = TPJSONField(seg, k);
            if ([u length]) [m setObject:u forKey:k];
        }
        [out addObject:m];
    }
    return out;
}

// Lower-cased, accents / width folded, apostrophes dropped.
static NSString *TPFoldName(NSString *s) {
    NSMutableString *m = [NSMutableString stringWithString:[TPFoldQuotes(s) stringByReplacingOccurrencesOfString:@"'" withString:@""]];
    CFStringFold((CFMutableStringRef)m, kCFCompareCaseInsensitive | kCFCompareDiacriticInsensitive | kCFCompareWidthInsensitive, NULL);
    return m;
}

static BOOL TPPlainAlnum(unichar c) { return (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'); }

// A stylised spelling of the same name: same length, and where the letters differ one side is a glyph that is not a plain
// a-z / 0-9 (KoЯn / Korn, Ke$ha / Kesha, P!nk / Pink, MØ / Mo). Two plain letters differing (Kron / Korn) is another artist.
static BOOL TPStylizedMatch(NSString *a, NSString *b) {
    NSString *fa = TPFoldName(a), *fb = TPFoldName(b);
    NSUInteger n = [fa length];
    if (n < 4 || n != [fb length]) return NO;
    NSUInteger diff = 0;
    for (NSUInteger i = 0; i < n; i++) {
        unichar ca = [fa characterAtIndex:i], cb = [fb characterAtIndex:i];
        if (ca == cb) continue;
        if (TPPlainAlnum(ca) && TPPlainAlnum(cb)) return NO;
        diff++;
    }
    return diff > 0 && diff * 3 <= n;
}

// The artist the name most likely means, from one search's results: same name (the one with the most fans: Deezer lists
// look-alikes such as a K-pop "Korn" with 100 fans), or a stylised spelling (KoЯn) which wins over a same-named artist only with
// 20 times the fans. Results that are merely related artists (Deezer returns those too) never match.
static NSDictionary *TPChooseArtist(NSArray *cands, NSString *name) {
    NSDictionary *exact = nil, *styl = nil;
    for (NSDictionary *c in cands) {
        NSString *cn = [c objectForKey:@"name"];
        long long fans = [[c objectForKey:@"fans"] longLongValue];
        if (TPNamesMatch(cn, name)) {
            if (!exact || fans > [[exact objectForKey:@"fans"] longLongValue]) exact = c;
        } else if (TPStylizedMatch(cn, name)) {
            if (!styl || fans > [[styl objectForKey:@"fans"] longLongValue]) styl = c;
        }
    }
    if (styl && (!exact || [[styl objectForKey:@"fans"] longLongValue] >= 20 * MAX(1LL, [[exact objectForKey:@"fans"] longLongValue])))
        return styl;
    return exact;
}

static NSString *TPSearchPath(NSString *name, int limit) {
    CFStringRef esc = CFURLCreateStringByAddingPercentEscapes(NULL, (CFStringRef)TPFoldQuotes(name), NULL,
                                                              CFSTR("!*'();:@&=+$,/?#[]%"), kCFStringEncodingUTF8);
    NSString *path = [NSString stringWithFormat:@"/search/artist?limit=%d&q=%@", limit, (NSString *)esc];
    if (esc) CFRelease(esc);
    return path;
}

static NSString *TPString(NSData *d) { return d ? [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease] : nil; }

NSArray *TPDeezerSearchArtists(NSString *name, int *status) {
    *status = 0;
    if (![name length]) { *status = 200; return [NSArray array]; }
    NSString *body = TPString(TPDeezerGet(TPSearchPath(name, 15), status));
    if (!body) { *status = 0; return nil; }
    return TPParseArtists(body);
}

NSDictionary *TPDeezerFindArtist(NSString *name, int *status) {
    *status = 0;
    if (![name length]) { *status = 200; return nil; }
    TPInitLookup();
    NSString *key = TPLooseNameKey(name);
    [gLock lock];
    id hit = [[[gFound objectForKey:key] retain] autorelease];
    [gLock unlock];
    if (hit) { *status = 200; return hit == (id)[NSNull null] ? nil : hit; }

    NSDictionary *found = nil;
    long long picked = TPDeezerPickedID(name);               // the user's own choice wins
    if (picked > 0) {
        NSString *body = TPString(TPDeezerGet([NSString stringWithFormat:@"/artist/%lld", picked], status));
        NSArray *one = body ? TPParseArtists(body) : nil;
        found = [one count] ? [one objectAtIndex:0] : nil;
    }
    if (!found) {
        NSString *body = TPString(TPDeezerGet(TPSearchPath(name, 15), status));
        if (!body) { *status = 0; return nil; }
        found = TPChooseArtist(TPParseArtists(body), name);
    }
    if (TPDeezerPickedID(name) == picked) {                  // not if the user picked another artist while this ran
        [gLock lock];
        if ([gFound count] > 40) [gFound removeAllObjects];
        [gFound setObject:found ? (id)found : (id)[NSNull null] forKey:key];
        [gLock unlock];
    }
    *status = 200;
    return found;
}
