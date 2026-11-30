#include "tp_eq.h"
#include <math.h>
#include <string.h>
#include <stdlib.h>
#include <pthread.h>

// Centre frequencies. The 10 band layout is the usual octave one; the 5 band layout is spaced two octaves apart.
static const float kFreq10[10] = { 31.25f, 62.5f, 125.f, 250.f, 500.f, 1000.f, 2000.f, 4000.f, 8000.f, 16000.f };
static const float kFreq5[5]   = { 60.f, 230.f, 910.f, 3600.f, 14000.f };

const float *TPEQFrequencies(int n) { return n == 10 ? kFreq10 : kFreq5; }

void TPEQResample(const float *src, int srcN, float *dst, int dstN) {
    const float *sf = TPEQFrequencies(srcN), *df = TPEQFrequencies(dstN);
    if (srcN != 5 && srcN != 10) srcN = 5;
    if (dstN != 5 && dstN != 10) dstN = 5;
    if (srcN == dstN) {
        for (int i = 0; i < dstN; i++) dst[i] = src[i];
        return;
    }
    for (int i = 0; i < dstN; i++) {
        float x = log2f(df[i]);
        if (x <= log2f(sf[0])) { dst[i] = src[0]; continue; }
        if (x >= log2f(sf[srcN - 1])) { dst[i] = src[srcN - 1]; continue; }
        int k = 0;
        while (k < srcN - 2 && log2f(sf[k + 1]) < x) k++;
        float x0 = log2f(sf[k]), x1 = log2f(sf[k + 1]);
        float t = (x - x0) / (x1 - x0);
        dst[i] = src[k] + (src[k + 1] - src[k]) * t;
    }
}

// ---- global configuration

static pthread_mutex_t sLock = PTHREAD_MUTEX_INITIALIZER;
static TPEQConfig sCfg = { 0, 5, { 0 } };
static volatile int sGen = 0;

void TPEQSetConfig(const TPEQConfig *c) {
    TPEQConfig n;
    n.enabled = c->enabled ? 1 : 0;
    n.bands = c->bands == 10 ? 10 : 5;
    memset(n.gains, 0, sizeof(n.gains));
    for (int i = 0; i < n.bands; i++) {
        float g = c->gains[i];
        if (!(g == g)) g = 0;                                   // NaN
        if (g > TP_EQ_MAX_GAIN) g = TP_EQ_MAX_GAIN;
        if (g < -TP_EQ_MAX_GAIN) g = -TP_EQ_MAX_GAIN;
        n.gains[i] = g;
    }
    pthread_mutex_lock(&sLock);
    sCfg = n;
    sGen++;
    pthread_mutex_unlock(&sLock);
}

void TPEQGetConfig(TPEQConfig *out) {
    pthread_mutex_lock(&sLock);
    *out = sCfg;
    pthread_mutex_unlock(&sLock);
}

// ---- filter design (RBJ audio EQ cookbook)

enum { kPeak = 0, kLowShelf, kHighShelf };

static void Design(float *out, int kind, double f0, double dB, double Q, double fs) {
    double A = pow(10.0, dB / 40.0);
    double w0 = 2.0 * 3.14159265358979323846 * f0 / fs;
    double cw = cos(w0), sw = sin(w0);
    double b0, b1, b2, a0, a1, a2;
    if (kind == kPeak) {
        double al = sw / (2.0 * Q);
        b0 = 1 + al * A;  b1 = -2 * cw;  b2 = 1 - al * A;
        a0 = 1 + al / A;  a1 = -2 * cw;  a2 = 1 - al / A;
    } else {
        double al = sw / 2.0 * sqrt(2.0);                       // shelf slope S = 1
        double tsa = 2.0 * sqrt(A) * al;
        if (kind == kLowShelf) {
            b0 = A * ((A + 1) - (A - 1) * cw + tsa);
            b1 = 2 * A * ((A - 1) - (A + 1) * cw);
            b2 = A * ((A + 1) - (A - 1) * cw - tsa);
            a0 = (A + 1) + (A - 1) * cw + tsa;
            a1 = -2 * ((A - 1) + (A + 1) * cw);
            a2 = (A + 1) + (A - 1) * cw - tsa;
        } else {
            b0 = A * ((A + 1) + (A - 1) * cw + tsa);
            b1 = -2 * A * ((A - 1) + (A + 1) * cw);
            b2 = A * ((A + 1) + (A - 1) * cw - tsa);
            a0 = (A + 1) - (A - 1) * cw + tsa;
            a1 = 2 * ((A - 1) - (A + 1) * cw);
            a2 = (A + 1) - (A - 1) * cw - tsa;
        }
    }
    out[0] = (float)(b0 / a0);
    out[1] = (float)(b1 / a0);
    out[2] = (float)(b2 / a0);
    out[3] = (float)(a1 / a0);
    out[4] = (float)(a2 / a0);
}

// ---- per-engine filter

void TPEQFilterInit(TPEQFilter *f) {
    memset(f, 0, sizeof(*f));
    f->gen = -1;
    f->headroom = 1.0f;
}

void TPEQFilterFree(TPEQFilter *f) {
    free(f->tmp);
    f->tmp = NULL;
    f->tmpCap = 0;
}

void TPEQFilterReset(TPEQFilter *f) { memset(f->s, 0, sizeof(f->s)); }

// Recomputes the coefficients for the current global configuration. Called from the audio thread whenever the generation
// changed (a slider drag can do that 30 times a second), so it is kept cheap, and it keeps the filter memory of sections
// that stay in use: clearing it on every step would crackle.
static void Refresh(TPEQFilter *f, int rate) {
    TPEQConfig cfg;
    int gen;
    pthread_mutex_lock(&sLock);
    cfg = sCfg;
    gen = sGen;
    pthread_mutex_unlock(&sLock);

    f->gen = gen;
    f->rate = rate;
    f->nsec = 0;
    f->headroom = 1.0f;

    const float *fr = TPEQFrequencies(cfg.bands);
    double q = cfg.bands == 10 ? 1.41 : 0.7;
    for (int k = 0; k < TP_EQ_MAX_BANDS; k++) {
        int used = 0;
        if (cfg.enabled && rate >= 8000 && k < cfg.bands) {
            float g = cfg.gains[k];
            if (!(g > -0.05f && g < 0.05f) && fr[k] <= 0.45 * rate) {          // flat or above Nyquist: no section at all
                int kind = (k == 0) ? kLowShelf : (k == cfg.bands - 1 ? kHighShelf : kPeak);
                Design(f->c[k], kind, fr[k], g, q, rate);
                used = 1;
            }
        }
        if (used) {
            f->nsec++;
        } else {
            memset(f->c[k], 0, sizeof(f->c[k]));
            f->s[0][k][0] = f->s[0][k][1] = f->s[1][k][0] = f->s[1][k][1] = 0;
        }
    }
    if (f->nsec == 0) return;

    // Headroom: the highest point of the combined response (neighbouring boosts add up), so a loud track is not pushed
    // into clipping. 40 frequencies x a few sections; their sines and cosines are worked out once per sample rate.
    double fmax = 0.45 * rate < 20000.0 ? 0.45 * rate : 20000.0;
    if (f->gridRate != rate) {
        for (int j = 0; j < TP_EQ_GRID; j++) {
            double fq = 20.0 * pow(fmax / 20.0, j / (double)(TP_EQ_GRID - 1));
            double w = 2.0 * 3.14159265358979323846 * fq / rate;
            f->grid[j][0] = cos(w);  f->grid[j][1] = sin(w);
            f->grid[j][2] = cos(2 * w);  f->grid[j][3] = sin(2 * w);
        }
        f->gridRate = rate;
    }
    double best = 1.0;
    for (int j = 0; j < TP_EQ_GRID; j++) {
        double c1 = f->grid[j][0], s1 = f->grid[j][1], c2 = f->grid[j][2], s2 = f->grid[j][3];
        double mag2 = 1.0;
        for (int k = 0; k < TP_EQ_MAX_BANDS; k++) {
            const float *c = f->c[k];
            if (c[0] == 0.0f) continue;
            double nr = c[0] + c[1] * c1 + c[2] * c2, ni = -(c[1] * s1 + c[2] * s2);
            double dr = 1.0 + c[3] * c1 + c[4] * c2, di = -(c[3] * s1 + c[4] * s2);
            mag2 *= (nr * nr + ni * ni) / (dr * dr + di * di);
        }
        if (mag2 > best) best = mag2;
    }
    f->headroom = (float)pow(best, -0.5);          // 1 / the highest gain
}

#define DN 1e-20f       // keeps the filter memory out of the denormal range (very slow on the VFP of the iPod touch 2G)

void TPEQProcess(TPEQFilter *f, int16_t *buf, int frames, int channels, int rate) {
    if (frames <= 0 || channels < 1 || channels > 2) return;
    if (f->gen != sGen || f->rate != rate) Refresh(f, rate);
    if (f->nsec == 0) return;

    int n = frames * channels;
    if (n > f->tmpCap) {
        float *t = (float *)realloc(f->tmp, (size_t)n * sizeof(float));
        if (!t) return;
        f->tmp = t;
        f->tmpCap = n;
    }
    float *t = f->tmp;
    float g = f->headroom;
    for (int i = 0; i < n; i++) t[i] = (float)buf[i] * g;

    for (int k = 0; k < TP_EQ_MAX_BANDS; k++) {
        const float *c = f->c[k];
        if (c[0] == 0.0f) continue;                             // unused section (a real b0 is never exactly zero)
        float b0 = c[0], b1 = c[1], b2 = c[2], a1 = c[3], a2 = c[4];
        if (channels == 2) {
            float l1 = f->s[0][k][0], l2 = f->s[0][k][1], r1 = f->s[1][k][0], r2 = f->s[1][k][1];
            float *p = t;
            for (int i = 0; i < frames; i++, p += 2) {
                float xl = p[0], xr = p[1];
                float yl = b0 * xl + l1;
                float yr = b0 * xr + r1;
                l1 = b1 * xl - a1 * yl + l2 + DN;
                r1 = b1 * xr - a1 * yr + r2 + DN;
                l2 = b2 * xl - a2 * yl;
                r2 = b2 * xr - a2 * yr;
                p[0] = yl;
                p[1] = yr;
            }
            f->s[0][k][0] = l1; f->s[0][k][1] = l2; f->s[1][k][0] = r1; f->s[1][k][1] = r2;
        } else {
            float s1 = f->s[0][k][0], s2 = f->s[0][k][1];
            for (int i = 0; i < frames; i++) {
                float x = t[i];
                float y = b0 * x + s1;
                s1 = b1 * x - a1 * y + s2 + DN;
                s2 = b2 * x - a2 * y;
                t[i] = y;
            }
            f->s[0][k][0] = s1; f->s[0][k][1] = s2;
        }
    }

    for (int i = 0; i < n; i++) {
        float v = t[i];
        if (v > 32767.0f) v = 32767.0f;
        else if (v < -32768.0f) v = -32768.0f;
        buf[i] = (int16_t)(v >= 0 ? v + 0.5f : v - 0.5f);
    }
}
