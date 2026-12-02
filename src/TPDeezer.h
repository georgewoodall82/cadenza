#import <Foundation/Foundation.h>

// Deezer's public API (no key): artist lookup, top tracks and the artist pictures all come from api.deezer.com / dzcdn.net.
// Worker threads only (every call blocks). HTTPS first; when TLS cannot be negotiated (iOS 4 - 6 only speak TLS 1.0) the same
// request goes out over plain http, and that is remembered for the session.

// GET https://api.deezer.com<path>. nil on failure; *status 0 = unreachable. Deezer reports errors (quota, ...) as a
// 200 with {"error":...}: that is returned as nil with *status 0 too.
NSData *TPDeezerGet(NSString *path, int *status);
// GET of a picture on Deezer's CDN (an https URL taken from the API), http fallback as above.
NSData *TPDeezerGetURL(NSString *url, int *status);

// The Deezer artist `name` most likely is, from one search: the same name (case, accents, apostrophes ignored) with the most fans,
// or a stylised spelling of it (KoЯn for Korn) that has 20 times the fans of the plain one. Related artists, which Deezer mixes
// into its results, never match. An artist the user picked by hand (TPDeezerSetPickedID) is used instead.
// Keys: "id" (NSNumber), "name", "fans" (NSNumber), "picture_medium" (250 px), "picture_big" (500 px); a picture is absent when
// Deezer has none. nil with *status 0 = could not ask, nil with *status 200 = Deezer has no such artist. Results are kept in
// memory for a while, so the picture and the top tracks of one artist cost one search.
NSDictionary *TPDeezerFindArtist(NSString *name, int *status);

// All search results for `name` in Deezer's order (up to 15), for picking by hand. Same keys as above. nil when unreachable.
NSArray *TPDeezerSearchArtists(NSString *name, int *status);

// The artist the user chose for this name (0 = none), kept in NSUserDefaults so pictures and top songs use it every time.
// Setting it forgets what was looked up for the name; pass 0 to go back to the automatic choice.
long long TPDeezerPickedID(NSString *name);
void TPDeezerSetPickedID(NSString *name, long long aid);
