// Format dispatch for tag reading: MP3 (ID3), Ogg Opus and FLAC (Vorbis comments), M4A (MP4 atoms).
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
// YES for .m4a / .m4b (AAC, Apple Lossless)
BOOL TPPathIsMp4(NSString *path);
