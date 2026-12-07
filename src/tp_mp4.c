#include "tp_mp4.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define FOURCC(a, b, c, d) (((uint32_t)(a) << 24) | ((uint32_t)(b) << 16) | ((uint32_t)(c) << 8) | (uint32_t)(d))

static uint32_t be32(const uint8_t *p) { return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3]; }
static uint64_t be64(const uint8_t *p) { return ((uint64_t)be32(p) << 32) | be32(p + 4); }

typedef struct { int64_t pos, payload, end; uint32_t type; } Box;

// Reads the box header at `pos`; a box that claims to run past `limit` is cut there (truncated files).
static int ReadBox(FILE *f, int64_t pos, int64_t limit, Box *b) {
    uint8_t h[16];
    if (pos + 8 > limit) return 0;
    if (fseeko(f, (off_t)pos, SEEK_SET) != 0 || fread(h, 1, 8, f) != 8) return 0;
    uint64_t size = be32(h);
    int64_t hl = 8;
    b->type = be32(h + 4);
    if (size == 1) {
        if (pos + 16 > limit || fread(h + 8, 1, 8, f) != 8) return 0;
        size = be64(h + 8);
        hl = 16;
    } else if (size == 0) {
        size = (uint64_t)(limit - pos);
    }
    if (size < (uint64_t)hl) return 0;
    b->pos = pos;
    b->payload = pos + hl;
    b->end = (size > (uint64_t)(limit - pos)) ? limit : pos + (int64_t)size;
    return 1;
}

static char *StrDup(const uint8_t *s, size_t n) {
    while (n && (s[n - 1] == 0 || s[n - 1] == ' ' || s[n - 1] == '\n')) n--;
    if (!n) return NULL;
    char *r = (char *)malloc(n + 1);
    if (!r) return NULL;
    memcpy(r, s, n);
    r[n] = 0;
    return r;
}

static void SetStr(char **dst, char *v) {
    if (!v) return;
    free(*dst);
    *dst = v;
}

// One ilst item: its first 'data' box carries the value.
static void ReadItem(FILE *f, const Box *item, TPMp4Info *t) {
    Box d;
    int64_t p = item->payload;
    int found = 0;
    while (ReadBox(f, p, item->end, &d)) {
        if (d.type == FOURCC('d', 'a', 't', 'a')) { found = 1; break; }
        p = d.end;
    }
    if (!found || d.end - d.payload < 8) return;
    int64_t vlen = d.end - d.payload - 8;
    if (item->type == FOURCC('c', 'o', 'v', 'r')) {
        if (vlen > 0 && !t->hasPicture) { t->hasPicture = 1; t->coverOff = d.payload + 8; t->coverLen = vlen; }
        return;
    }
    if (item->type == FOURCC(0xA9, 'l', 'y', 'r')) {
        if (vlen > 0 && !t->lyricsLen) { t->lyricsOff = d.payload + 8; t->lyricsLen = vlen; }
        return;
    }
    if (vlen <= 0 || vlen > 4096) return;
    uint8_t buf[4096];
    if (fseeko(f, (off_t)(d.payload + 8), SEEK_SET) != 0 || fread(buf, 1, (size_t)vlen, f) != (size_t)vlen) return;

    switch (item->type) {
    case FOURCC(0xA9, 'n', 'a', 'm'): SetStr(&t->title, StrDup(buf, (size_t)vlen)); break;
    case FOURCC(0xA9, 'A', 'R', 'T'): SetStr(&t->artist, StrDup(buf, (size_t)vlen)); break;
    case FOURCC('a', 'A', 'R', 'T'):  SetStr(&t->albumArtist, StrDup(buf, (size_t)vlen)); break;
    case FOURCC(0xA9, 'a', 'l', 'b'): SetStr(&t->album, StrDup(buf, (size_t)vlen)); break;
    case FOURCC(0xA9, 'd', 'a', 'y'):
        if (vlen >= 4 && buf[0] >= '0' && buf[0] <= '9')
            t->year = (buf[0] - '0') * 1000 + (buf[1] - '0') * 100 + (buf[2] - '0') * 10 + (buf[3] - '0');
        break;
    case FOURCC('t', 'r', 'k', 'n'):
        if (vlen >= 4) t->track = (buf[2] << 8) | buf[3];
        break;
    case FOURCC('d', 'i', 's', 'k'):
        if (vlen >= 4) t->disc = (buf[2] << 8) | buf[3];
        break;
    default: break;
    }
}

static void ReadIlst(FILE *f, const Box *ilst, TPMp4Info *t) {
    Box it;
    int64_t p = ilst->payload;
    int n = 0;
    while (n++ < 400 && ReadBox(f, p, ilst->end, &it)) {
        ReadItem(f, &it, t);
        p = it.end;
    }
}

// 'meta' is a full box (4 version/flags bytes) in iTunes files and a plain box in old QuickTime ones: tell them apart by
// where its first child ('hdlr') starts.
static void ReadMeta(FILE *f, const Box *meta, TPMp4Info *t) {
    uint8_t h[12];
    int64_t start = meta->payload;
    if (meta->end - start < 12 || fseeko(f, (off_t)start, SEEK_SET) != 0 || fread(h, 1, 12, f) != 12) return;
    if (be32(h + 4) != FOURCC('h', 'd', 'l', 'r')) start += 4;
    Box c;
    int64_t p = start;
    while (ReadBox(f, p, meta->end, &c)) {
        if (c.type == FOURCC('i', 'l', 's', 't')) ReadIlst(f, &c, t);
        p = c.end;
    }
}

static void ReadMvhd(FILE *f, const Box *b, TPMp4Info *t) {
    uint8_t h[32];
    if (fseeko(f, (off_t)b->payload, SEEK_SET) != 0) return;
    size_t want = (size_t)(b->end - b->payload);
    if (want > sizeof(h)) want = sizeof(h);
    if (fread(h, 1, want, f) != want || want < 20) return;
    uint32_t scale;
    uint64_t dur;
    if (h[0] == 1) {
        if (want < 32) return;
        scale = be32(h + 20);
        dur = be64(h + 24);
    } else {
        scale = be32(h + 12);
        dur = be32(h + 16);
    }
    if (scale) t->duration = (double)dur / (double)scale;
}

static void ReadMoov(FILE *f, const Box *moov, TPMp4Info *t) {
    Box c;
    int64_t p = moov->payload;
    while (ReadBox(f, p, moov->end, &c)) {
        if (c.type == FOURCC('m', 'v', 'h', 'd')) {
            ReadMvhd(f, &c, t);
        } else if (c.type == FOURCC('u', 'd', 't', 'a')) {
            Box u;
            int64_t q = c.payload;
            while (ReadBox(f, q, c.end, &u)) {
                if (u.type == FOURCC('m', 'e', 't', 'a')) ReadMeta(f, &u, t);
                q = u.end;
            }
        } else if (c.type == FOURCC('m', 'e', 't', 'a')) {
            ReadMeta(f, &c, t);
        }
        p = c.end;
    }
}

int tp_mp4_read(const char *path, TPMp4Info *t) {
    memset(t, 0, sizeof(*t));
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    if (fseeko(f, 0, SEEK_END) != 0) { fclose(f); return 0; }
    int64_t size = (int64_t)ftello(f);
    Box b;
    int64_t p = 0;
    int ok = 0, n = 0;
    while (n++ < 64 && ReadBox(f, p, size, &b)) {
        if (n == 1 && b.type != FOURCC('f', 't', 'y', 'p') && b.type != FOURCC('m', 'o', 'o', 'v')) break;
        if (b.type == FOURCC('m', 'o', 'o', 'v')) {
            ReadMoov(f, &b, t);
            ok = 1;
            break;
        }
        p = b.end;
    }
    fclose(f);
    if (!ok) tp_mp4_free(t);
    return ok;
}

void tp_mp4_free(TPMp4Info *t) {
    free(t->title); free(t->artist); free(t->albumArtist); free(t->album);
    memset(t, 0, sizeof(*t));
}

uint8_t *tp_mp4_read_cover(const char *path, size_t *len) {
    TPMp4Info t;
    if (!tp_mp4_read(path, &t)) return NULL;
    int64_t off = t.coverOff, n = t.coverLen;
    int has = t.hasPicture;
    tp_mp4_free(&t);
    if (!has || n <= 0 || n > 32 * 1024 * 1024) return NULL;
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    uint8_t *buf = (uint8_t *)malloc((size_t)n);
    if (buf && (fseeko(f, (off_t)off, SEEK_SET) != 0 || fread(buf, 1, (size_t)n, f) != (size_t)n)) {
        free(buf);
        buf = NULL;
    }
    fclose(f);
    if (buf) *len = (size_t)n;
    return buf;
}

char *tp_mp4_read_lyrics(const char *path) {
    TPMp4Info t;
    if (!tp_mp4_read(path, &t)) return NULL;
    int64_t off = t.lyricsOff, n = t.lyricsLen;
    tp_mp4_free(&t);
    if (n <= 0 || n > 256 * 1024) return NULL;
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    char *buf = (char *)malloc((size_t)n + 1);
    if (buf && (fseeko(f, (off_t)off, SEEK_SET) != 0 || fread(buf, 1, (size_t)n, f) != (size_t)n)) {
        free(buf);
        buf = NULL;
    }
    fclose(f);
    if (buf) buf[n] = 0;
    return buf;
}
