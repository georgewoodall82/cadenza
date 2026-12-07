#import "TPID3.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

// ------------------------------------------------------------------ byte source
// Either a FILE* (offsets are file offsets) or an in-memory copy of the whole tag.
typedef struct {
    FILE *f;
    const uint8_t *mem;
    size_t memLen;
} TPSource;

static size_t src_read(TPSource *s, size_t off, void *buf, size_t len) {
    if (s->mem) {
        if (off >= s->memLen) return 0;
        if (off + len > s->memLen) len = s->memLen - off;
        memcpy(buf, s->mem + off, len);
        return len;
    }
    if (fseek(s->f, (long)off, SEEK_SET) != 0) return 0;
    return fread(buf, 1, len, s->f);
}

static uint32_t be32(const uint8_t *p) { return ((uint32_t)p[0] << 24) | (p[1] << 16) | (p[2] << 8) | p[3]; }
static uint32_t be24(const uint8_t *p) { return ((uint32_t)p[0] << 16) | (p[1] << 8) | p[2]; }
static uint32_t synchsafe(const uint8_t *p) {
    return ((uint32_t)(p[0] & 0x7F) << 21) | ((p[1] & 0x7F) << 14) | ((p[2] & 0x7F) << 7) | (p[3] & 0x7F);
}

// Undo unsynchronisation (FF 00 -> FF) in place, returns new length.
static size_t undo_unsync(uint8_t *p, size_t len) {
    size_t w = 0;
    for (size_t r = 0; r < len; r++) {
        p[w++] = p[r];
        if (p[r] == 0xFF && r + 1 < len && p[r + 1] == 0x00) r++;
    }
    return w;
}

// ------------------------------------------------------------------ text decoding
static NSString *TPDecodeString(const uint8_t *p, size_t len, int enc) {
    if (len == 0) return nil;
    NSString *s = nil;
    switch (enc) {
        case 1:
        case 2: {
            // find the terminator (aligned 00 00) and drop it
            size_t n = 0;
            while (n + 1 < len && !(p[n] == 0 && p[n + 1] == 0)) n += 2;
            if (n + 1 >= len && (len & 1)) n = len - 1;
            else if (n > len) n = len;
            NSStringEncoding e = NSUTF16LittleEndianStringEncoding;
            const uint8_t *q = p;
            if (enc == 2) {
                e = NSUTF16BigEndianStringEncoding;
            } else if (n >= 2 && q[0] == 0xFF && q[1] == 0xFE) {
                q += 2; n -= 2;
            } else if (n >= 2 && q[0] == 0xFE && q[1] == 0xFF) {
                e = NSUTF16BigEndianStringEncoding; q += 2; n -= 2;
            }
            if (n == 0) return nil;
            s = [[NSString alloc] initWithBytes:q length:n encoding:e];
            break;
        }
        default: {
            size_t n = 0;
            while (n < len && p[n] != 0) n++;
            if (n == 0) return nil;
            if (enc == 3) s = [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding];
            if (s == nil) {
                // ID3v1 style tags are commonly UTF-8 even when flagged latin-1
                if (enc == 0) s = [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding];
                if (s == nil) s = [[NSString alloc] initWithBytes:p length:n encoding:NSISOLatin1StringEncoding];
            }
            break;
        }
    }
    if (s == nil) return nil;
    NSString *t = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [s release];
    return [t length] ? t : nil;
}

static NSString *TPDecodeTextFrame(const uint8_t *p, size_t len) {
    if (len < 2) return nil;
    return TPDecodeString(p + 1, len - 1, p[0]);
}

static int TPLeadingInt(NSString *s) {
    if (s == nil) return 0;
    return [s intValue];   // "3/12" -> 3
}

// ------------------------------------------------------------------ frames
typedef struct {
    int major;           // 2, 3, 4
    uint8_t flags;
    size_t tagEnd;       // offset one past the last tag byte
    size_t firstFrame;
} TPTagHeader;

static int read_tag_header(FILE *f, TPTagHeader *h) {
    uint8_t b[10];
    fseek(f, 0, SEEK_SET);
    if (fread(b, 1, 10, f) != 10) return 0;
    if (memcmp(b, "ID3", 3) != 0) return 0;
    if (b[3] < 2 || b[3] > 4) return 0;
    h->major = b[3];
    h->flags = b[5];
    uint32_t size = synchsafe(b + 6);
    h->tagEnd = 10 + size;
    h->firstFrame = 10;
    return 1;
}

// Reads a frame's payload (handles v2.4 data-length-indicator and per-frame unsync).
// Caller frees. maxLen caps how much is read.
static uint8_t *read_frame_payload(TPSource *s, int major, size_t off, size_t size, uint8_t fflags2, size_t maxLen, size_t *outLen) {
    size_t want = size < maxLen ? size : maxLen;
    uint8_t *buf = (uint8_t *)malloc(want + 4);
    if (!buf) return NULL;
    size_t n = src_read(s, off, buf, want);
    if (major == 4) {
        if ((fflags2 & 0x01) && n >= 4) {       // data length indicator
            memmove(buf, buf + 4, n - 4);
            n -= 4;
        }
        if (fflags2 & 0x02) n = undo_unsync(buf, n);
    }
    *outLen = n;
    return buf;
}

typedef struct {
    int found;
    size_t off, size;
    uint8_t fflags2;
    int pictureType;
    int isPIC;           // ID3v2.2 "PIC"
} TPPicLoc;

// Walks all frames. If info != NULL fills text fields. If pic != NULL records the best picture, if lyr != NULL the first lyrics frame
// (USLT, ID3v2.2 ULT).
static void walk_frames(TPSource *s, TPTagHeader *h, TPID3Info *info, TPPicLoc *pic, TPPicLoc *lyr) {
    size_t pos = h->firstFrame;
    int major = h->major;
    size_t hdrLen = (major == 2) ? 6 : 10;

    if ((h->flags & 0x40) && major >= 3) {       // extended header
        uint8_t eb[4];
        if (src_read(s, pos, eb, 4) == 4) {
            size_t esz = (major == 4) ? synchsafe(eb) : (be32(eb) + 4);
            if (esz > 0 && pos + esz < h->tagEnd) pos += esz;
        }
    }

    NSString *year4 = nil;
    while (pos + hdrLen <= h->tagEnd) {
        uint8_t fh[10];
        if (src_read(s, pos, fh, hdrLen) != hdrLen) break;
        if (fh[0] == 0) break;                    // padding
        char id[5] = {0};
        size_t size;
        uint8_t ff2 = 0;
        if (major == 2) {
            memcpy(id, fh, 3);
            size = be24(fh + 3);
        } else {
            memcpy(id, fh, 4);
            size = (major == 4) ? synchsafe(fh + 4) : be32(fh + 4);
            ff2 = fh[9];
        }
        size_t dataOff = pos + hdrLen;
        if (size == 0 || dataOff + size > h->tagEnd + 1) {
            if (size == 0) { pos = dataOff; continue; }
            break;
        }

        if (lyr && !lyr->found && (major == 2 ? strcmp(id, "ULT") == 0 : strcmp(id, "USLT") == 0)) {
            lyr->found = 1; lyr->off = dataOff; lyr->size = size; lyr->fflags2 = ff2; lyr->isPIC = (major == 2);
            pos = dataOff + size;
            continue;
        }

        int isPic = (major == 2) ? (strcmp(id, "PIC") == 0) : (strcmp(id, "APIC") == 0);
        if (isPic) {
            if (info) info.hasArtwork = YES;
            if (pic) {
                // read just enough to learn the picture type
                size_t plen = 0;
                uint8_t *pl = read_frame_payload(s, major, dataOff, size, ff2, 512, &plen);
                int ptype = 0;
                if (pl && plen > 8) {
                    int enc = pl[0];
                    size_t i = 1;
                    if (major == 2) {
                        i += 3;
                    } else {
                        while (i < plen && pl[i] != 0) i++;
                        i++;
                    }
                    if (i < plen) ptype = pl[i];
                    (void)enc;
                }
                free(pl);
                if (!pic->found || (ptype == 3 && pic->pictureType != 3)) {
                    pic->found = 1; pic->off = dataOff; pic->size = size; pic->fflags2 = ff2;
                    pic->pictureType = ptype; pic->isPIC = (major == 2);
                }
            }
            pos = dataOff + size;
            continue;
        }

        if (info && id[0] == 'T') {
            enum { F_NONE, F_TITLE, F_ARTIST, F_ALBUMARTIST, F_ALBUM, F_TRACK, F_DISC, F_YEAR, F_DATE } which = F_NONE;
            if (major == 2) {
                if (!strcmp(id, "TT2")) which = F_TITLE;
                else if (!strcmp(id, "TP1")) which = F_ARTIST;
                else if (!strcmp(id, "TP2")) which = F_ALBUMARTIST;
                else if (!strcmp(id, "TAL")) which = F_ALBUM;
                else if (!strcmp(id, "TRK")) which = F_TRACK;
                else if (!strcmp(id, "TPA")) which = F_DISC;
                else if (!strcmp(id, "TYE")) which = F_YEAR;
            } else {
                if (!strcmp(id, "TIT2")) which = F_TITLE;
                else if (!strcmp(id, "TPE1")) which = F_ARTIST;
                else if (!strcmp(id, "TPE2")) which = F_ALBUMARTIST;
                else if (!strcmp(id, "TALB")) which = F_ALBUM;
                else if (!strcmp(id, "TRCK")) which = F_TRACK;
                else if (!strcmp(id, "TPOS")) which = F_DISC;
                else if (!strcmp(id, "TYER")) which = F_YEAR;
                else if (!strcmp(id, "TDRC")) which = F_DATE;
            }
            if (which != F_NONE) {
                size_t plen = 0;
                uint8_t *pl = read_frame_payload(s, major, dataOff, size, ff2, 2048, &plen);
                NSString *v = pl ? TPDecodeTextFrame(pl, plen) : nil;
                free(pl);
                if (v) {
                    switch (which) {
                        case F_TITLE: if (!info.title) info.title = v; break;
                        case F_ARTIST: if (!info.artist) info.artist = v; break;
                        case F_ALBUMARTIST: if (!info.albumArtist) info.albumArtist = v; break;
                        case F_ALBUM: if (!info.album) info.album = v; break;
                        case F_TRACK: info.trackNumber = TPLeadingInt(v); break;
                        case F_DISC: info.discNumber = TPLeadingInt(v); break;
                        case F_YEAR:
                        case F_DATE:
                            if ([v length] >= 4) year4 = [v substringToIndex:4];
                            if (year4) info.year = [year4 intValue];
                            break;
                        default: break;
                    }
                }
            }
        }
        pos = dataOff + size;
    }
}

// ------------------------------------------------------------------ MPEG audio header
static const int kBitrates[3][16] = {
    {0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448, 0},   // MPEG1 L1
    {0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 0},      // MPEG1 L2
    {0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0},       // MPEG1 L3
};
static const int kBitratesV2[2][16] = {
    {0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256, 0},      // MPEG2 L1
    {0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0},           // MPEG2 L2/L3
};

static double TPMP3Duration(FILE *f, size_t audioStart, unsigned long long fileSize, int hasV1) {
    uint8_t buf[8192];
    if (fseek(f, (long)audioStart, SEEK_SET) != 0) return 0;
    size_t n = fread(buf, 1, sizeof(buf), f);
    for (size_t i = 0; i + 4 < n; i++) {
        if (buf[i] != 0xFF || (buf[i + 1] & 0xE0) != 0xE0) continue;
        int ver = (buf[i + 1] >> 3) & 3;      // 0=2.5 1=reserved 2=MPEG2 3=MPEG1
        int layer = (buf[i + 1] >> 1) & 3;    // 1=L3 2=L2 3=L1
        int crc = !(buf[i + 1] & 1);
        int bri = (buf[i + 2] >> 4) & 15;
        int sri = (buf[i + 2] >> 2) & 3;
        int mode = (buf[i + 3] >> 6) & 3;
        if (ver == 1 || layer == 0 || bri == 15 || sri == 3) continue;
        int mpeg1 = (ver == 3);
        static const int sr1[3] = {44100, 48000, 32000};
        int sr = sr1[sri] >> (mpeg1 ? 0 : (ver == 2 ? 1 : 2));
        int spf;
        if (layer == 3) spf = 384; else if (layer == 2) spf = 1152; else spf = mpeg1 ? 1152 : 576;
        int kbps;
        if (mpeg1) kbps = kBitrates[3 - layer][bri];
        else kbps = kBitratesV2[layer == 3 ? 0 : 1][bri];
        int side = mpeg1 ? (mode == 3 ? 17 : 32) : (mode == 3 ? 9 : 17);
        size_t xo = i + 4 + (crc ? 2 : 0) + side;
        if (xo + 12 <= n && (!memcmp(buf + xo, "Xing", 4) || !memcmp(buf + xo, "Info", 4))) {
            uint32_t fl = be32(buf + xo + 4);
            if ((fl & 1) && sr > 0) {
                uint32_t frames = be32(buf + xo + 8);
                if (frames > 0) return (double)frames * spf / sr;
            }
        }
        size_t vo = i + 4 + 32;
        if (vo + 18 <= n && !memcmp(buf + vo, "VBRI", 4)) {
            uint32_t frames = be32(buf + vo + 14);
            if (frames > 0 && sr > 0) return (double)frames * spf / sr;
        }
        if (kbps <= 0) return 0;
        unsigned long long bytes = fileSize > audioStart + i ? fileSize - audioStart - i : 0;
        if (hasV1 && bytes > 128) bytes -= 128;
        return (double)bytes * 8.0 / (kbps * 1000.0);
    }
    return 0;
}

// ------------------------------------------------------------------ public API
@implementation TPID3Info
@synthesize title, artist, albumArtist, album, trackNumber, discNumber, year, duration, hasArtwork;
- (void)dealloc {
    [title release]; [artist release]; [albumArtist release]; [album release];
    [super dealloc];
}

+ (TPID3Info *)readFileAtPath:(NSString *)path fileSize:(unsigned long long)fileSize {
    FILE *f = fopen([path fileSystemRepresentation], "rb");
    if (!f) return nil;
    setvbuf(f, NULL, _IOFBF, 4096);
    TPID3Info *info = [[[TPID3Info alloc] init] autorelease];
    size_t audioStart = 0;

    TPTagHeader h;
    if (read_tag_header(f, &h)) {
        audioStart = h.tagEnd + ((h.major == 4 && (h.flags & 0x10)) ? 10 : 0);
        TPSource src = {f, NULL, 0};
        if ((h.flags & 0x80) && h.major <= 3 && h.tagEnd < 8 * 1024 * 1024) {
            // whole-tag unsynchronisation: need an in-memory, de-unsynced copy
            uint8_t *mem = (uint8_t *)malloc(h.tagEnd);
            if (mem) {
                fseek(f, 0, SEEK_SET);
                size_t got = fread(mem, 1, h.tagEnd, f);
                size_t newLen = 10 + undo_unsync(mem + 10, got > 10 ? got - 10 : 0);
                TPSource ms = {NULL, mem, newLen};
                TPTagHeader h2 = h;
                h2.tagEnd = newLen;
                walk_frames(&ms, &h2, info, NULL, NULL);
                free(mem);
            }
        } else {
            walk_frames(&src, &h, info, NULL, NULL);
        }
    }

    // ID3v1 at the end
    int hasV1 = 0;
    if (fileSize > 128 && fseek(f, (long)(fileSize - 128), SEEK_SET) == 0) {
        uint8_t t[128];
        if (fread(t, 1, 128, f) == 128 && memcmp(t, "TAG", 3) == 0) {
            hasV1 = 1;
            if (!info.title) info.title = TPDecodeString(t + 3, 30, 0);
            if (!info.artist) info.artist = TPDecodeString(t + 33, 30, 0);
            if (!info.album) info.album = TPDecodeString(t + 63, 30, 0);
            if (!info.year) {
                NSString *y = TPDecodeString(t + 93, 4, 0);
                info.year = [y intValue];
            }
            if (!info.trackNumber && t[125] == 0 && t[126] != 0) info.trackNumber = t[126];
        }
    }

    info.duration = TPMP3Duration(f, audioStart, fileSize, hasV1);
    fclose(f);
    return info;
}

+ (NSData *)artworkDataForFileAtPath:(NSString *)path {
    FILE *f = fopen([path fileSystemRepresentation], "rb");
    if (!f) return nil;
    NSData *result = nil;
    TPTagHeader h;
    if (read_tag_header(f, &h) && h.tagEnd < 64 * 1024 * 1024) {
        uint8_t *mem = NULL;
        TPSource src = {f, NULL, 0};
        TPTagHeader hh = h;
        if ((h.flags & 0x80) && h.major <= 3 && h.tagEnd < 8 * 1024 * 1024) {
            mem = (uint8_t *)malloc(h.tagEnd);
            if (mem) {
                fseek(f, 0, SEEK_SET);
                size_t got = fread(mem, 1, h.tagEnd, f);
                size_t newLen = 10 + undo_unsync(mem + 10, got > 10 ? got - 10 : 0);
                src.f = NULL; src.mem = mem; src.memLen = newLen;
                hh.tagEnd = newLen;
            }
        }
        TPPicLoc pic;
        memset(&pic, 0, sizeof(pic));
        walk_frames(&src, &hh, NULL, &pic, NULL);
        if (pic.found && pic.size < 32 * 1024 * 1024) {
            size_t plen = 0;
            uint8_t *pl = read_frame_payload(&src, hh.major, pic.off, pic.size, pic.fflags2, pic.size, &plen);
            if (pl && plen > 8) {
                int enc = pl[0];
                size_t i = 1;
                if (pic.isPIC) {
                    i += 3;                        // image format "JPG"/"PNG"
                } else {
                    while (i < plen && pl[i] != 0) i++;   // mime type
                    i++;
                }
                i++;                               // picture type
                // description, terminated per encoding
                if (enc == 1 || enc == 2) {
                    while (i + 1 < plen && !(pl[i] == 0 && pl[i + 1] == 0)) i += 2;
                    i += 2;
                } else {
                    while (i < plen && pl[i] != 0) i++;
                    i++;
                }
                if (i < plen) {
                    // Some taggers botch the description; resync on a JPEG/PNG signature if needed.
                    size_t start = i;
                    int ok = (plen - i > 4) &&
                        ((pl[i] == 0xFF && pl[i + 1] == 0xD8) || (pl[i] == 0x89 && pl[i + 1] == 'P'));
                    if (!ok) {
                        for (size_t j = 1; j < plen - 4 && j < 256; j++) {
                            if ((pl[j] == 0xFF && pl[j + 1] == 0xD8 && pl[j + 2] == 0xFF) ||
                                (pl[j] == 0x89 && pl[j + 1] == 'P' && pl[j + 2] == 'N' && pl[j + 3] == 'G')) {
                                start = j; ok = 1; break;
                            }
                        }
                    }
                    if (ok) result = [NSData dataWithBytes:pl + start length:plen - start];
                }
            }
            free(pl);
        }
        free(mem);
    }
    fclose(f);
    return result;
}

// Unsynchronised lyrics (USLT). Some taggers put a whole LRC file in there, so the text is returned as it is.
+ (NSString *)lyricsForFileAtPath:(NSString *)path {
    FILE *f = fopen([path fileSystemRepresentation], "rb");
    if (!f) return nil;
    NSString *result = nil;
    TPTagHeader h;
    if (read_tag_header(f, &h) && h.tagEnd < 64 * 1024 * 1024) {
        uint8_t *mem = NULL;
        TPSource src = {f, NULL, 0};
        TPTagHeader hh = h;
        if ((h.flags & 0x80) && h.major <= 3 && h.tagEnd < 8 * 1024 * 1024) {
            mem = (uint8_t *)malloc(h.tagEnd);
            if (mem) {
                fseek(f, 0, SEEK_SET);
                size_t got = fread(mem, 1, h.tagEnd, f);
                size_t newLen = 10 + undo_unsync(mem + 10, got > 10 ? got - 10 : 0);
                src.f = NULL; src.mem = mem; src.memLen = newLen;
                hh.tagEnd = newLen;
            }
        }
        TPPicLoc lyr;
        memset(&lyr, 0, sizeof(lyr));
        walk_frames(&src, &hh, NULL, NULL, &lyr);
        if (lyr.found && lyr.size > 5) {
            size_t plen = 0;
            uint8_t *pl = read_frame_payload(&src, hh.major, lyr.off, lyr.size, lyr.fflags2, 256 * 1024, &plen);
            if (pl && plen > 5) {
                int enc = pl[0];
                size_t i = 4;                          // encoding byte + 3 letter language
                if (enc == 1 || enc == 2) {            // content descriptor, terminated per encoding
                    while (i + 1 < plen && !(pl[i] == 0 && pl[i + 1] == 0)) i += 2;
                    i += 2;
                } else {
                    while (i < plen && pl[i] != 0) i++;
                    i++;
                }
                if (i < plen) {
                    // TPDecodeString stops at the first terminator and handles the byte order mark; the text itself is
                    // not NUL terminated in practice, so hand it over as is
                    result = TPDecodeString(pl + i, plen - i, enc);
                }
            }
            free(pl);
        }
        free(mem);
    }
    fclose(f);
    return result;
}
@end
