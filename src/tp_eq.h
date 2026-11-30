// Graphic equalizer: a chain of biquad filters (low shelf, peaking filters, high shelf) run over interleaved s16 PCM.
// Plain C (no Foundation), shared by the app and the background service, and host-testable.
//
// One global configuration (set from the UI / the IPC command) and one TPEQFilter per audio engine. The engine calls
// TPEQProcess() on every buffer it hands to the AudioQueue; the filter notices a changed configuration by its
// generation number and recomputes its coefficients. A flat or switched-off equalizer costs one integer compare.
#ifndef TP_EQ_H
#define TP_EQ_H

#include <stdint.h>

#define TP_EQ_MAX_BANDS 10
#define TP_EQ_MAX_GAIN  12.0f     // dB, both ways
#define TP_EQ_GRID      40        // frequencies the headroom is measured at

typedef struct {
    int enabled;
    int bands;                          // 5 or 10
    float gains[TP_EQ_MAX_BANDS];       // dB per band, the first `bands` entries are used
} TPEQConfig;

// Centre frequencies (Hz) of the 5 / 10 band layouts; n is 5 or 10 (anything else gives the 5 band layout).
const float *TPEQFrequencies(int n);

// Gains of one layout read off another one: the response curve is interpolated linearly against log(frequency) and
// sampled at the new centres (used when switching 5 <-> 10 bands and to show the presets, which are written for 10).
void TPEQResample(const float *src, int srcN, float *dst, int dstN);

// The global configuration. Thread safe. Values are clamped (gain +-TP_EQ_MAX_GAIN, bands 5 or 10).
void TPEQSetConfig(const TPEQConfig *c);
void TPEQGetConfig(TPEQConfig *out);

typedef struct {
    int gen;                    // configuration generation the coefficients belong to (-1 = none yet)
    int rate;                   // sample rate they were computed for
    int nsec;                   // active sections (bands that are not flat); 0 = bypass
    float headroom;             // linear gain that makes room for the boosts (applied when the samples become floats)
    float c[TP_EQ_MAX_BANDS][5];            // b0 b1 b2 a1 a2 (a0 = 1)
    float s[2][TP_EQ_MAX_BANDS][2];         // per channel, per section: the two state values
    double grid[TP_EQ_GRID][4]; // cos / sin of w and 2w at the headroom frequencies, for `gridRate`
    int gridRate;
    float *tmp;                 // scratch, one buffer of floats
    int tmpCap;
} TPEQFilter;

void TPEQFilterInit(TPEQFilter *f);
void TPEQFilterFree(TPEQFilter *f);
void TPEQFilterReset(TPEQFilter *f);        // clears the filter memory (seek, new track)

// Filters `frames` interleaved s16 frames in place (channels 1 or 2). Does nothing when the equalizer is off or flat.
void TPEQProcess(TPEQFilter *f, int16_t *buf, int frames, int channels, int sampleRate);

#endif
