// Format dispatch for tag reading: MP3 (ID3), Ogg Opus and FLAC (Vorbis comments).
#import <Foundation/Foundation.h>
#import "TPID3.h"

// Returns nil if the file cannot be opened or is not a playable file of its type.
TPID3Info *TPReadTagsForPath(NSString *path, unsigned long long fileSize);
// Raw JPEG/PNG bytes of the embedded cover, or nil.
NSData *TPReadArtworkForPath(NSString *path);
// YES for .opus / .ogg
BOOL TPPathIsOpus(NSString *path);
// YES for .flac
BOOL TPPathIsFlac(NSString *path);
