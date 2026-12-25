/* Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md. */

// TandemDSP: see include/TandemDSP.h

#include "TandemDSP.h"

#include <Accelerate/Accelerate.h>
#include <errno.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define TS_MAX_FRAMES 8192
#define TS_MAX_DELAY_FRAMES (192000 / 2 + TS_MAX_FRAMES + 16)

static const double kBandFreqs[TS_EQ_BANDS] = {32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000};
#define TS_EQ_Q 1.224744871     // each band reaches a little into its neighbours
#define TS_EQ_RAMP_SECONDS 0.03 // coefficient glide on every change

#define TS_FADE_SECONDS 0.25    // beginning and end of the sound
#define TS_CEILING 0.966f       // -0.3 dBFS
#define TS_LEVEL_HOLD 4.0       // seconds without a peak before the level goes up again
#define TS_LEVEL_RISE 0.5       // dB per second

/// One complete set of equalizer coefficients (b0, b1, b2, a1, a2 per band, a0 normalised to 1).
typedef struct {
    double c[TS_EQ_BANDS][5];
    /// The same band at 0 dB (same poles, numerator = denominator): an exact identity whose internal state
    /// matches the signal. Bands glide to and from this form, never to a bare (1,0,0,0,0), because a linear
    /// path from a low-frequency filter to a bare identity passes through very different filters (transients).
    double f[TS_EQ_BANDS][5];
    bool bandFlat[TS_EQ_BANDS]; // band is at 0 dB (c == f)
    float floor;                // linear: what the highest point of the curve adds, taken back
} TSEQSet;

struct TSEngine {
    // ---- parameters written by the control thread ----
    _Atomic double sampleRate;
    _Atomic int inputCount;
    _Atomic float inputGain[TS_MAX_INPUTS];
    _Atomic bool nightEnabled;
    _Atomic float nightThresholdDb;
    _Atomic float nightRatio;
    _Atomic float nightMakeupDb;
    _Atomic float balance;
    _Atomic bool mono;
    _Atomic bool swapChannels;
    _Atomic float gain;
    _Atomic bool enabled;
    _Atomic bool limiter;
    _Atomic float delayMs;
    _Atomic int testTone;
    _Atomic bool discard;

    // ---- statistics written by the audio thread ----
    _Atomic uint64_t dropouts;
    _Atomic double ioSpan;

    // ---- audio workgroup ----
    os_workgroup_t wg;
    os_workgroup_join_token_s wgToken;
    _Atomic int wgState;
    _Atomic bool wgLeave;

    // ---- equalizer: control-thread side ----
    float ctlEqGains[TS_EQ_BANDS];
    double ctlSampleRate;
    // triple buffer: the control thread owns eqBack, the audio thread owns eqFront, eqMiddle is shared
    // (index | TS_EQ_DIRTY when it holds a set the audio thread has not picked up yet)
    TSEQSet eqSets[3];
    _Atomic int eqMiddle;
    int eqBack;

    // ---- audio-thread state ----
    int eqFront;
    double eqCur[TS_EQ_BANDS][5];
    double eqInc[TS_EQ_BANDS][5];
    uint32_t eqRampLeft;
    bool eqBandLive[TS_EQ_BANDS];
    double eqX[TS_EQ_BANDS][2][2];   // Direct Form I state per band and channel: x[n-1], x[n-2]
    double eqY[TS_EQ_BANDS][2][2];   // y[n-1], y[n-2]
    float curInputGain[TS_MAX_INPUTS];
    float curGain;
    float curBalance;
    float fade;
    double compEnv;
    float level;            // of the overload protection
    double levelHold;       // seconds
    float limGain;
    double tonePhase;
    float toneEnv;
    int toneChannel;
    double lastOutSampleTime;
    uint32_t lastOutFrames;
    bool haveLastTime;
    uint32_t delayWrite;
    uint32_t delayNow;      // in frames, as of the last block

    float mixL[TS_MAX_FRAMES];
    float mixR[TS_MAX_FRAMES];
    float delayL[TS_MAX_DELAY_FRAMES];
    float delayR[TS_MAX_DELAY_FRAMES];
};

// ------------------------------------------------------------------ equalizer math (any thread)

#define TS_EQ_DIRTY 4

static void ts_eq_set_flat(TSEQSet *s) {
    for (int i = 0; i < TS_EQ_BANDS; i++) {
        s->c[i][0] = s->f[i][0] = 1.0;
        s->c[i][1] = s->c[i][2] = s->c[i][3] = s->c[i][4] = 0.0;
        s->f[i][1] = s->f[i][2] = s->f[i][3] = s->f[i][4] = 0.0;
        s->bandFlat[i] = true;
    }
    s->floor = 1.0f;
}

static float ts_eq_clamp_db(float g) {
    if (!(g >= -12.0f)) g = -12.0f;
    if (g > 12.0f) g = 12.0f;
    return g;
}

/// A peaking filter of the RBJ "Audio EQ Cookbook". Returns false when the band is flat (out = its 0 dB form) or above the usable
/// range (out = a bare identity).
static bool ts_eq_design_band(int band, double db, double sr, double out[5]) {
    out[0] = 1.0; out[1] = out[2] = out[3] = out[4] = 0.0;
    double f0 = kBandFreqs[band];
    if (sr <= 0.0 || f0 >= sr * 0.45) return false;
    bool flat = fabs(db) < 0.01;
    double A = flat ? 1.0 : pow(10.0, db / 40.0);
    double w0 = 2.0 * M_PI * f0 / sr;
    double cw = cos(w0), alpha = sin(w0) / (2.0 * TS_EQ_Q);
    double a0 = 1.0 + alpha / A;
    out[3] = -2.0 * cw / a0;
    out[4] = (1.0 - alpha / A) / a0;
    out[0] = flat ? 1.0 : (1.0 + alpha * A) / a0;
    out[1] = out[3];
    out[2] = flat ? out[4] : (1.0 - alpha * A) / a0;
    return !flat;
}

/// |H(e^jw)|^2 of one biquad.
static double ts_biquad_mag2(const double c[5], double w) {
    double c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w);
    double nr = c[0] + c[1] * c1 + c[2] * c2, ni = -(c[1] * s1 + c[2] * s2);
    double dr = 1.0 + c[3] * c1 + c[4] * c2, di = -(c[3] * s1 + c[4] * s2);
    double den = dr * dr + di * di;
    return den > 1e-30 ? (nr * nr + ni * ni) / den : 1.0;
}

/// Response of a coefficient set in dB.
static double ts_eq_set_db(const double c[TS_EQ_BANDS][5], const bool *flat, double f, double sr) {
    double w = 2.0 * M_PI * f / sr;
    double m2 = 1.0;
    for (int i = 0; i < TS_EQ_BANDS; i++) if (!flat[i]) m2 *= ts_biquad_mag2(c[i], w);
    return 10.0 * log10(m2 > 1e-30 ? m2 : 1e-30);
}

/// Highest point of the curve between 20 Hz and min(20 kHz, Nyquist), dB.
static double ts_eq_peak_db(const double c[TS_EQ_BANDS][5], const bool *flat, double sr) {
    double top = sr * 0.49 < 20000.0 ? sr * 0.49 : 20000.0;
    double peak = -1e9;
    const int n = 192;
    for (int k = 0; k <= n; k++) {
        double f = 20.0 * pow(top / 20.0, (double)k / n);
        double db = ts_eq_set_db(c, flat, f, sr);
        if (db > peak) peak = db;
    }
    for (int i = 0; i < TS_EQ_BANDS; i++) {
        if (kBandFreqs[i] < top) {
            double db = ts_eq_set_db(c, flat, kBandFreqs[i], sr);
            if (db > peak) peak = db;
        }
    }
    return peak;
}

/// Full design: the coefficients, and how far the overload protection may go.
static void ts_eq_design(const float *gainsDb, double sr, TSEQSet *s) {
    bool anyBand = false;
    for (int i = 0; i < TS_EQ_BANDS; i++) {
        ts_eq_design_band(i, 0.0, sr, s->f[i]);
        s->bandFlat[i] = !ts_eq_design_band(i, (double)gainsDb[i], sr, s->c[i]);
        if (!s->bandFlat[i]) anyBand = true;
    }
    double peak = anyBand ? ts_eq_peak_db(s->c, s->bandFlat, sr) : 0.0;
    s->floor = peak > 0.0 ? (float)pow(10.0, -peak / 20.0) : 1.0f;
}

// ------------------------------------------------------------------ control API

TSEngine *ts_engine_create(void) {
    TSEngine *e = (TSEngine *)calloc(1, sizeof(TSEngine));
    atomic_store(&e->sampleRate, 48000.0);
    atomic_store(&e->inputCount, 0);
    for (int i = 0; i < TS_MAX_INPUTS; i++) {
        atomic_store(&e->inputGain[i], 1.0f);
        e->curInputGain[i] = 1.0f;
    }
    for (int s = 0; s < 3; s++) ts_eq_set_flat(&e->eqSets[s]);
    for (int i = 0; i < TS_EQ_BANDS; i++) {
        e->eqCur[i][0] = 1.0;
        e->eqCur[i][1] = e->eqCur[i][2] = e->eqCur[i][3] = e->eqCur[i][4] = 0.0;
    }
    e->eqFront = 0;
    atomic_store(&e->eqMiddle, 1);
    e->eqBack = 2;
    e->ctlSampleRate = 48000.0;
    atomic_store(&e->nightEnabled, false);
    atomic_store(&e->nightThresholdDb, -28.0f);
    atomic_store(&e->nightRatio, 3.0f);
    atomic_store(&e->nightMakeupDb, 6.0f);
    atomic_store(&e->balance, 0.0f);
    atomic_store(&e->mono, false);
    atomic_store(&e->swapChannels, false);
    atomic_store(&e->gain, 1.0f);
    atomic_store(&e->enabled, true);
    atomic_store(&e->limiter, true);
    atomic_store(&e->delayMs, 0.0f);
    atomic_store(&e->testTone, 0);
    atomic_store(&e->discard, false);
    e->curGain = 1.0f;
    e->fade = 0.0f;  // every route fades in when it starts
    e->level = 1.0f;
    e->limGain = 1.0f;
    e->compEnv = 0.0;
    return e;
}

void ts_engine_destroy(TSEngine *e) {
    if (e->wg) os_release(e->wg);
    free(e);
}

void ts_engine_attach_workgroup(TSEngine *e, AudioObjectID device) {
    if (e->wg) return;
    AudioObjectPropertyAddress a = { kAudioDevicePropertyIOThreadOSWorkgroup, kAudioObjectPropertyScopeGlobal,
                                     kAudioObjectPropertyElementMain };
    os_workgroup_t wg = NULL;
    UInt32 size = sizeof(wg);
    if (AudioObjectGetPropertyData(device, &a, 0, NULL, &size, &wg) == noErr && wg) {
        e->wg = wg;  // +1 reference, released in ts_engine_destroy
        atomic_store(&e->wgState, TSWorkgroupPending);
    }
}

int ts_engine_workgroup_state(TSEngine *e) { return atomic_load(&e->wgState); }
void ts_engine_workgroup_leave(TSEngine *e) { atomic_store(&e->wgLeave, true); }
void ts_engine_workgroup_again(TSEngine *e) {
    if (!e->wg) return;
    atomic_store(&e->wgLeave, false);
    atomic_store(&e->wgState, TSWorkgroupPending);
}
double ts_engine_io_span_frames(TSEngine *e) { return atomic_load_explicit(&e->ioSpan, memory_order_relaxed); }

#define RELAXED memory_order_relaxed

/// Designs the equalizer for the current control-side parameters and publishes it to the audio thread.
static void ts_engine_publish_eq(TSEngine *e) {
    TSEQSet *s = &e->eqSets[e->eqBack];
    ts_eq_design(e->ctlEqGains, e->ctlSampleRate, s);
    int prev = atomic_exchange_explicit(&e->eqMiddle, e->eqBack | TS_EQ_DIRTY, memory_order_acq_rel);
    e->eqBack = prev & 3;
}

void ts_engine_set_sample_rate(TSEngine *e, double sr) {
    if (sr < 8000.0 || sr > 384000.0) return;
    atomic_store_explicit(&e->sampleRate, sr, RELAXED);
    if (sr != e->ctlSampleRate) {
        e->ctlSampleRate = sr;
        ts_engine_publish_eq(e);   // coefficients depend on the sample rate
    }
}
void ts_engine_set_input_count(TSEngine *e, int n) {
    if (n < 0) n = 0;
    if (n > TS_MAX_INPUTS) n = TS_MAX_INPUTS;
    atomic_store_explicit(&e->inputCount, n, RELAXED);
}
void ts_engine_set_input_gain(TSEngine *e, int slot, float g) {
    if (slot < 0 || slot >= TS_MAX_INPUTS) return;
    if (!(g >= 0.0f)) g = 0.0f;
    if (g > 4.0f) g = 4.0f;
    atomic_store_explicit(&e->inputGain[slot], g, RELAXED);
}
void ts_engine_set_eq(TSEngine *e, const float *gainsDb) {
    for (int i = 0; i < TS_EQ_BANDS; i++) e->ctlEqGains[i] = ts_eq_clamp_db(gainsDb[i]);
    ts_engine_publish_eq(e);
}
void ts_engine_set_night(TSEngine *e, bool enabled, float thr, float ratio, float makeup) {
    atomic_store_explicit(&e->nightThresholdDb, thr, RELAXED);
    atomic_store_explicit(&e->nightRatio, ratio < 1.0f ? 1.0f : ratio, RELAXED);
    atomic_store_explicit(&e->nightMakeupDb, makeup, RELAXED);
    atomic_store_explicit(&e->nightEnabled, enabled, RELAXED);
}
void ts_engine_set_balance(TSEngine *e, float b) {
    if (!(b >= -1.0f)) b = -1.0f;
    if (b > 1.0f) b = 1.0f;
    atomic_store_explicit(&e->balance, b, RELAXED);
}
void ts_engine_set_mono(TSEngine *e, bool v) { atomic_store_explicit(&e->mono, v, RELAXED); }
void ts_engine_set_swap(TSEngine *e, bool v) { atomic_store_explicit(&e->swapChannels, v, RELAXED); }
void ts_engine_set_gain(TSEngine *e, float g) {
    if (!(g >= 0.0f)) g = 0.0f;
    if (g > 4.0f) g = 4.0f;
    atomic_store_explicit(&e->gain, g, RELAXED);
}
void ts_engine_set_enabled(TSEngine *e, bool v) { atomic_store_explicit(&e->enabled, v, RELAXED); }
void ts_engine_set_limiter(TSEngine *e, bool v) { atomic_store_explicit(&e->limiter, v, RELAXED); }
void ts_engine_set_delay_ms(TSEngine *e, float ms) {
    if (!(ms >= 0.0f)) ms = 0.0f;
    // up to 500 set by hand and 400 for the others to catch up
    if (ms > 900.0f) ms = 900.0f;
    atomic_store_explicit(&e->delayMs, ms, RELAXED);
}
void ts_engine_set_test_tone(TSEngine *e, int ch) { atomic_store_explicit(&e->testTone, ch, RELAXED); }
void ts_engine_set_discard(TSEngine *e, bool v) { atomic_store_explicit(&e->discard, v, RELAXED); }

uint64_t ts_engine_dropouts(TSEngine *e) { return atomic_load_explicit(&e->dropouts, RELAXED); }

int ts_disable_device_inputs(AudioObjectID device, AudioDeviceIOProcID procID, int tapCount) {
    AudioObjectPropertyAddress a = { kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput,
                                     kAudioObjectPropertyElementMain };
    UInt32 size = 0;
    OSStatus st = AudioObjectGetPropertyDataSize(device, &a, 0, NULL, &size);
    if (st == kAudioHardwareUnknownPropertyError || (st == noErr && size <= offsetof(AudioHardwareIOProcStreamUsage, mStreamIsOn)))
        return 0;  // no input streams at all
    if (st != noErr) return -1;
    AudioHardwareIOProcStreamUsage *u = (AudioHardwareIOProcStreamUsage *)calloc(1, size < sizeof(*u) ? sizeof(*u) : size);
    if (!u) return -1;
    u->mIOProc = (void *)procID;
    int off = -1;
    if (AudioObjectGetPropertyData(device, &a, 0, NULL, &size, u) == noErr) {
        int n = (int)u->mNumberStreams, own = n - tapCount;
        off = 0;
        for (int i = 0; i < own; i++) {
            if (u->mStreamIsOn[i]) { u->mStreamIsOn[i] = 0; off++; }
        }
        if (off > 0 && AudioObjectSetPropertyData(device, &a, 0, NULL, size, u) != noErr) off = -1;
    }
    free(u);
    return off;
}

OSStatus ts_engine_install(AudioObjectID device, TSEngine *engine, AudioDeviceIOProcID *outProcID) {
    return AudioDeviceCreateIOProcID(device, ts_engine_ioproc, engine, outProcID);
}

// ------------------------------------------------------------------ DSP helpers (audio thread)

/// Picks up a newly published coefficient set and starts the glide towards it.
static void ts_eq_take_new_set(TSEngine *e, double sr) {
    int m = atomic_load_explicit(&e->eqMiddle, memory_order_acquire);
    if (!(m & TS_EQ_DIRTY)) return;
    int prev = atomic_exchange_explicit(&e->eqMiddle, e->eqFront, memory_order_acq_rel);
    e->eqFront = prev & 3;
    const TSEQSet *t = &e->eqSets[e->eqFront];
    uint32_t n = (uint32_t)(TS_EQ_RAMP_SECONDS * sr);
    if (n < 64) n = 64;
    const double inv = 1.0 / (double)n;
    for (int b = 0; b < TS_EQ_BANDS; b++) {
        if (!e->eqBandLive[b]) {
            // a skipped band restarts from its own 0 dB form (an exact identity) with zero state: after two
            // samples the state matches the signal, and the glide then moves it smoothly to the new gain
            memcpy(e->eqCur[b], t->f[b], sizeof(e->eqCur[b]));
            if (!t->bandFlat[b]) {
                memset(e->eqX[b], 0, sizeof(e->eqX[b]));
                memset(e->eqY[b], 0, sizeof(e->eqY[b]));
                e->eqBandLive[b] = true;
            }
        }
        for (int k = 0; k < 5; k++) e->eqInc[b][k] = (t->c[b][k] - e->eqCur[b][k]) * inv;
    }
    e->eqRampLeft = n;
}

/// Equalizer on the stereo mix, in place. Direct Form I in double precision; during a glide the
/// coefficients move linearly sample by sample (a linear path between two stable biquads stays stable).
static void ts_eq_process(TSEngine *e, float *L, float *R, uint32_t frames) {
    const TSEQSet *t = &e->eqSets[e->eqFront];
    if (e->eqRampLeft == 0) {
        bool any = false;
        for (int b = 0; b < TS_EQ_BANDS; b++) any |= e->eqBandLive[b];
        if (!any) return;
    }
    uint32_t nr = e->eqRampLeft < frames ? e->eqRampLeft : frames;
    for (int b = 0; b < TS_EQ_BANDS; b++) {
        if (!e->eqBandLive[b]) continue;
        double c0 = e->eqCur[b][0], c1 = e->eqCur[b][1], c2 = e->eqCur[b][2], c3 = e->eqCur[b][3], c4 = e->eqCur[b][4];
        const double d0 = e->eqInc[b][0], d1 = e->eqInc[b][1], d2 = e->eqInc[b][2], d3 = e->eqInc[b][3], d4 = e->eqInc[b][4];
        double xl1 = e->eqX[b][0][0], xl2 = e->eqX[b][0][1], yl1 = e->eqY[b][0][0], yl2 = e->eqY[b][0][1];
        double xr1 = e->eqX[b][1][0], xr2 = e->eqX[b][1][1], yr1 = e->eqY[b][1][0], yr2 = e->eqY[b][1][1];
        uint32_t i = 0;
        for (; i < nr; i++) {
            c0 += d0; c1 += d1; c2 += d2; c3 += d3; c4 += d4;
            double xl = L[i], xr = R[i];
            double yl = c0 * xl + c1 * xl1 + c2 * xl2 - c3 * yl1 - c4 * yl2;
            double yr = c0 * xr + c1 * xr1 + c2 * xr2 - c3 * yr1 - c4 * yr2;
            xl2 = xl1; xl1 = xl; yl2 = yl1; yl1 = yl;
            xr2 = xr1; xr1 = xr; yr2 = yr1; yr1 = yr;
            L[i] = (float)yl; R[i] = (float)yr;
        }
        if (e->eqRampLeft == nr) {   // glide ends in this block: land exactly on the target
            c0 = t->c[b][0]; c1 = t->c[b][1]; c2 = t->c[b][2]; c3 = t->c[b][3]; c4 = t->c[b][4];
        }
        if (nr < frames) {
            for (; i < frames; i++) {
                double xl = L[i], xr = R[i];
                double yl = c0 * xl + c1 * xl1 + c2 * xl2 - c3 * yl1 - c4 * yl2;
                double yr = c0 * xr + c1 * xr1 + c2 * xr2 - c3 * yr1 - c4 * yr2;
                xl2 = xl1; xl1 = xl; yl2 = yl1; yl1 = yl;
                xr2 = xr1; xr1 = xr; yr2 = yr1; yr1 = yr;
                L[i] = (float)yl; R[i] = (float)yr;
            }
        }
        // flush denormals
        if (fabs(yl1) < 1e-25) yl1 = 0.0;
        if (fabs(yl2) < 1e-25) yl2 = 0.0;
        if (fabs(yr1) < 1e-25) yr1 = 0.0;
        if (fabs(yr2) < 1e-25) yr2 = 0.0;
        e->eqCur[b][0] = c0; e->eqCur[b][1] = c1; e->eqCur[b][2] = c2; e->eqCur[b][3] = c3; e->eqCur[b][4] = c4;
        e->eqX[b][0][0] = xl1; e->eqX[b][0][1] = xl2; e->eqY[b][0][0] = yl1; e->eqY[b][0][1] = yl2;
        e->eqX[b][1][0] = xr1; e->eqX[b][1][1] = xr2; e->eqY[b][1][0] = yr1; e->eqY[b][1][1] = yr2;
        // a band that has reached its 0 dB form is skipped once its state has settled onto the signal
        // (then y = x to within 1e-7, below the float resolution of a full-scale sample)
        if (e->eqRampLeft == nr && t->bandFlat[b] &&
            fabs(xl1 - yl1) < 1e-7 && fabs(xl2 - yl2) < 1e-7 && fabs(xr1 - yr1) < 1e-7 && fabs(xr2 - yr2) < 1e-7)
            e->eqBandLive[b] = false;
    }
    e->eqRampLeft -= nr;
}

static inline float ts_clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

/// Overload protection of the equalizer. What a curve adds may not fit under full scale: then the sound goes down by as much as its
/// peaks need, never by more than the curve adds, and slowly up again where it is quiet. With a flat curve nothing is touched.
static void ts_level_process(TSEngine *e, float *L, float *R, uint32_t frames, double sr) {
    const float floor = e->eqSets[e->eqFront].floor;
    const double seconds = frames / sr;
    float from = e->level, to = from;
    if (floor >= 1.0f && from == 1.0f) return;
    float peakL = 0.0f, peakR = 0.0f;
    vDSP_maxmgv(L, 1, &peakL, frames);
    vDSP_maxmgv(R, 1, &peakR, frames);
    const float peak = fmaxf(peakL, peakR);
    const float need = peak > TS_CEILING ? fmaxf(TS_CEILING / peak, floor) : 1.0f;
    if (from < floor) {              // the curve has changed: the level comes up together with it
        to = fminf(from + (float)(seconds / TS_EQ_RAMP_SECONDS), floor);
    } else if (need < 1.0f && need < from * 1.06f) {   // a peak that needs this level, or almost
        to = fminf(from, need);
        e->levelHold = TS_LEVEL_HOLD;
    } else if (e->levelHold > 0.0) {
        e->levelHold -= seconds;
    } else {
        to = fminf(from * powf(10.0f, (float)(TS_LEVEL_RISE * seconds) / 20.0f), 1.0f);
    }
    e->level = to;
    if (from == 1.0f && to == 1.0f) return;
    const float step = (to - from) / (float)frames;
    for (uint32_t i = 0; i < frames; i++) {
        from += step;
        L[i] *= from;
        R[i] *= from;
    }
}

// ------------------------------------------------------------------ IOProc

OSStatus ts_engine_ioproc(AudioObjectID inDevice, const AudioTimeStamp *inNow,
                          const AudioBufferList *inInputData, const AudioTimeStamp *inInputTime,
                          AudioBufferList *outOutputData, const AudioTimeStamp *inOutputTime,
                          void *inClientData) {
    (void)inDevice; (void)inNow;
    TSEngine *e = (TSEngine *)inClientData;
    if (e == NULL || outOutputData == NULL) return noErr;

    // ---- frame count from the first output buffer
    uint32_t frames = 0;
    for (UInt32 b = 0; b < outOutputData->mNumberBuffers; b++) {
        const AudioBuffer *ob = &outOutputData->mBuffers[b];
        if (ob->mData && ob->mNumberChannels > 0) {
            frames = ob->mDataByteSize / (uint32_t)(sizeof(float) * ob->mNumberChannels);
            break;
        }
    }
    if (frames == 0) return noErr;
    if (frames > TS_MAX_FRAMES) frames = TS_MAX_FRAMES;

    // ---- audio workgroup: join once on the IO thread (Core Audio normally has it joined already)
    int ws = atomic_load_explicit(&e->wgState, RELAXED);
    if (ws == TSWorkgroupPending) {
        int r = os_workgroup_join(e->wg, &e->wgToken);
        atomic_store_explicit(&e->wgState, r == 0 ? TSWorkgroupJoined : (r == EALREADY ? TSWorkgroupMember : TSWorkgroupFailed), RELAXED);
    } else if (ws == TSWorkgroupJoined && atomic_load_explicit(&e->wgLeave, RELAXED)) {
        os_workgroup_leave(e->wg, &e->wgToken);
        atomic_store_explicit(&e->wgState, TSWorkgroupLeft, RELAXED);
    }

    // ---- time from tap input to output inside the route (latency readout)
    if (inInputTime && inOutputTime && (inInputTime->mFlags & kAudioTimeStampSampleTimeValid) &&
        (inOutputTime->mFlags & kAudioTimeStampSampleTimeValid))
        atomic_store_explicit(&e->ioSpan, inOutputTime->mSampleTime - inInputTime->mSampleTime, RELAXED);

    // ---- dropout detection (gaps in the output timeline)
    if (inOutputTime && (inOutputTime->mFlags & kAudioTimeStampSampleTimeValid)) {
        double st = inOutputTime->mSampleTime;
        if (e->haveLastTime) {
            double expected = e->lastOutSampleTime + (double)e->lastOutFrames;
            if (fabs(st - expected) > 1.5) atomic_fetch_add_explicit(&e->dropouts, 1, RELAXED);
        }
        e->lastOutSampleTime = st;
        e->lastOutFrames = frames;
        e->haveLastTime = true;
    }

    // ---- parameters
    double sr = atomic_load_explicit(&e->sampleRate, RELAXED);
    ts_eq_take_new_set(e, sr);

    float *L = e->mixL, *R = e->mixR;
    memset(L, 0, frames * sizeof(float));
    memset(R, 0, frames * sizeof(float));

    // ---- 1. sources × per-program volume
    int inputCount = atomic_load_explicit(&e->inputCount, RELAXED);
    UInt32 nIn = inInputData ? inInputData->mNumberBuffers : 0;
    int firstTap = (int)nIn - inputCount;
    if (firstTap < 0) firstTap = 0;
    const float invFrames = 1.0f / (float)frames;
    for (UInt32 b = (UInt32)firstTap; b < nIn; b++) {
        int slot = (int)b - firstTap;
        if (slot >= TS_MAX_INPUTS) break;
        const AudioBuffer *ib = &inInputData->mBuffers[b];
        if (ib->mData == NULL || ib->mNumberChannels == 0) continue;
        uint32_t ch = ib->mNumberChannels;
        uint32_t n = ib->mDataByteSize / (uint32_t)(sizeof(float) * ch);
        if (n > frames) n = frames;
        float g1 = atomic_load_explicit(&e->inputGain[slot], RELAXED);
        float g0 = e->curInputGain[slot];
        e->curInputGain[slot] = g1;
        const float *src = (const float *)ib->mData;
        if (g0 == g1) {
            if (g1 == 0.0f) continue;
            if (ch == 1) {
                vDSP_vsma(src, 1, &g1, L, 1, L, 1, n);
                vDSP_vsma(src, 1, &g1, R, 1, R, 1, n);
            } else {
                vDSP_vsma(src, (vDSP_Stride)ch, &g1, L, 1, L, 1, n);
                vDSP_vsma(src + 1, (vDSP_Stride)ch, &g1, R, 1, R, 1, n);
            }
        } else {
            float dg = (g1 - g0) * invFrames;
            float g = g0;
            for (uint32_t i = 0; i < n; i++) {
                g += dg;
                float l = src[i * ch];
                float r = ch > 1 ? src[i * ch + 1] : l;
                L[i] += l * g;
                R[i] += r * g;
            }
        }
    }

    // ---- test tone (replaces the program sound while active)
    int tone = atomic_load_explicit(&e->testTone, RELAXED);
    if (tone != 0 || e->toneEnv > 0.0f) {
        if (tone != 0) e->toneChannel = tone;
        float target = tone != 0 ? 1.0f : 0.0f;
        float step = (float)(1.0 / (0.02 * sr));
        double inc = 2.0 * M_PI * 440.0 / sr;
        for (uint32_t i = 0; i < frames; i++) {
            if (e->toneEnv < target) { e->toneEnv += step; if (e->toneEnv > target) e->toneEnv = target; }
            else if (e->toneEnv > target) { e->toneEnv -= step; if (e->toneEnv < target) e->toneEnv = target; }
            float s = (float)sin(e->tonePhase) * 0.25f * e->toneEnv;
            e->tonePhase += inc;
            if (e->tonePhase > 2.0 * M_PI) e->tonePhase -= 2.0 * M_PI;
            float keep = 1.0f - e->toneEnv;
            if (e->toneChannel == 1) { L[i] = L[i] * keep + s; R[i] = R[i] * keep; }
            else { L[i] = L[i] * keep; R[i] = R[i] * keep + s; }
        }
    }

    // ---- 2. equalizer
    ts_eq_process(e, L, R, frames);

    // ---- 3. night mode (stereo-linked RMS compressor)
    if (atomic_load_explicit(&e->nightEnabled, RELAXED)) {
        float thr = atomic_load_explicit(&e->nightThresholdDb, RELAXED);
        float ratio = atomic_load_explicit(&e->nightRatio, RELAXED);
        float makeup = atomic_load_explicit(&e->nightMakeupDb, RELAXED);
        double atk = exp(-1.0 / (0.010 * sr));
        double rel = exp(-1.0 / (0.250 * sr));
        double env = e->compEnv;
        float slope = 1.0f - 1.0f / ratio;
        for (uint32_t i = 0; i < frames; i++) {
            double x = (double)fmaxf(L[i] * L[i], R[i] * R[i]);
            double c = x > env ? atk : rel;
            env = c * env + (1.0 - c) * x;
            float envDb = 10.0f * log10f((float)env + 1e-12f);
            float gr = envDb > thr ? -(envDb - thr) * slope : 0.0f;
            float g = powf(10.0f, (gr + makeup) * 0.05f);
            L[i] *= g;
            R[i] *= g;
        }
        if (env < 1e-15) env = 0.0;
        e->compEnv = env;
    } else {
        e->compEnv = 0.0;
    }

    // ---- 4. balance / mono / channel swap
    bool mono = atomic_load_explicit(&e->mono, RELAXED);
    bool swap = atomic_load_explicit(&e->swapChannels, RELAXED);
    if (swap) {
        for (uint32_t i = 0; i < frames; i++) { float t = L[i]; L[i] = R[i]; R[i] = t; }
    }
    if (mono) {
        for (uint32_t i = 0; i < frames; i++) { float m = 0.5f * (L[i] + R[i]); L[i] = m; R[i] = m; }
    }
    float bal1 = atomic_load_explicit(&e->balance, RELAXED);
    float bal0 = e->curBalance;
    e->curBalance = bal1;
    if (bal0 != 0.0f || bal1 != 0.0f) {
        float db = (bal1 - bal0) * invFrames;
        float b = bal0;
        for (uint32_t i = 0; i < frames; i++) {
            b += db;
            float gl = b > 0.0f ? 1.0f - b : 1.0f;
            float gr = b < 0.0f ? 1.0f + b : 1.0f;
            L[i] *= gl;
            R[i] *= gr;
        }
    }

    // ---- 5. device × master gain, 6. fade in/out
    float g1 = atomic_load_explicit(&e->gain, RELAXED);
    float g0 = e->curGain;
    e->curGain = g1;
    bool enabled = atomic_load_explicit(&e->enabled, RELAXED);
    float fadeStep = (float)(1.0 / (TS_FADE_SECONDS * sr));  // never switch hard: avoids clicks
    float fadeTarget = enabled ? 1.0f : 0.0f;
    float fade = e->fade;
    if (g0 == g1 && fade == fadeTarget) {
        float g = g1 * fade;
        if (g != 1.0f) {
            vDSP_vsmul(L, 1, &g, L, 1, frames);
            vDSP_vsmul(R, 1, &g, R, 1, frames);
        }
    } else {
        float dg = (g1 - g0) * invFrames;
        float g = g0;
        for (uint32_t i = 0; i < frames; i++) {
            g += dg;
            if (fade < fadeTarget) { fade += fadeStep; if (fade > fadeTarget) fade = fadeTarget; }
            else if (fade > fadeTarget) { fade -= fadeStep; if (fade < fadeTarget) fade = fadeTarget; }
            // equal-power-ish curve for the fade
            float f = fade * fade * (3.0f - 2.0f * fade);
            L[i] *= g * f;
            R[i] *= g * f;
        }
    }
    e->fade = fade;

    // ---- 7. overload protection: slowly for what the equalizer adds, then a limiter for what is left
    // (stereo-linked, instant attack, smooth release)
    if (atomic_load_explicit(&e->limiter, RELAXED)) {
        ts_level_process(e, L, R, frames, sr);
        const float thr = TS_CEILING;
        float rel = (float)(1.0 - exp(-1.0 / (0.080 * sr)));
        float lg = e->limGain;
        for (uint32_t i = 0; i < frames; i++) {
            float p = fmaxf(fabsf(L[i]), fabsf(R[i]));
            float target = p * lg > thr ? thr / p : 1.0f;
            if (target < lg) lg = target;
            else lg = fminf(lg + (1.0f - lg) * rel + 1e-7f, 1.0f);   // all the way back: the last step is too small for a float
            L[i] = ts_clampf(L[i] * lg, -1.0f, 1.0f);
            R[i] = ts_clampf(R[i] * lg, -1.0f, 1.0f);
        }
        e->limGain = lg;
    }

    // ---- 8. delay. The ring always records the signal (so a delay switched on later starts from real
    // sound), but at 0 ms the signal goes straight to the output without passing through it.
    float delayMs = atomic_load_explicit(&e->delayMs, RELAXED);
    uint32_t delayFrames = (uint32_t)(delayMs * 0.001 * sr);
    if (delayFrames > TS_MAX_DELAY_FRAMES - TS_MAX_FRAMES - 1) delayFrames = TS_MAX_DELAY_FRAMES - TS_MAX_FRAMES - 1;
    {
        const uint32_t w0 = e->delayWrite;
        uint32_t first = TS_MAX_DELAY_FRAMES - w0;
        if (first > frames) first = frames;
        memcpy(e->delayL + w0, L, first * sizeof(float));
        memcpy(e->delayR + w0, R, first * sizeof(float));
        if (first < frames) {
            memcpy(e->delayL, L + first, (frames - first) * sizeof(float));
            memcpy(e->delayR, R + first, (frames - first) * sizeof(float));
        }
        // the ring is much longer than one block plus the delay, so nothing read below is overwritten above
        if (delayFrames != e->delayNow) {
            // a new delay: from the old place in the ring to the new one within this block, without a click
            uint32_t from = (w0 + TS_MAX_DELAY_FRAMES - e->delayNow) % TS_MAX_DELAY_FRAMES;
            uint32_t to = (w0 + TS_MAX_DELAY_FRAMES - delayFrames) % TS_MAX_DELAY_FRAMES;
            for (uint32_t i = 0; i < frames; i++) {
                float t = (float)(i + 1) / (float)frames;
                L[i] = e->delayL[from] * (1.0f - t) + e->delayL[to] * t;
                R[i] = e->delayR[from] * (1.0f - t) + e->delayR[to] * t;
                if (++from >= TS_MAX_DELAY_FRAMES) from = 0;
                if (++to >= TS_MAX_DELAY_FRAMES) to = 0;
            }
            e->delayNow = delayFrames;
        } else if (delayFrames > 0) {
            uint32_t r = (w0 + TS_MAX_DELAY_FRAMES - delayFrames) % TS_MAX_DELAY_FRAMES;
            for (uint32_t i = 0; i < frames; i++) {
                L[i] = e->delayL[r];
                R[i] = e->delayR[r];
                if (++r >= TS_MAX_DELAY_FRAMES) r = 0;
            }
        }
        e->delayWrite = (w0 + frames) % TS_MAX_DELAY_FRAMES;
    }

    if (atomic_load_explicit(&e->discard, RELAXED)) {
        memset(L, 0, frames * sizeof(float));
        memset(R, 0, frames * sizeof(float));
    }

    // ---- 9. output: L to channel 0, R to channel 1, silence elsewhere
    uint32_t totalCh = 0;
    for (UInt32 b = 0; b < outOutputData->mNumberBuffers; b++) totalCh += outOutputData->mBuffers[b].mNumberChannels;
    uint32_t chBase = 0;
    for (UInt32 b = 0; b < outOutputData->mNumberBuffers; b++) {
        AudioBuffer *ob = &outOutputData->mBuffers[b];
        uint32_t ch = ob->mNumberChannels;
        if (ob->mData == NULL || ch == 0) continue;
        float *dst = (float *)ob->mData;
        uint32_t n = ob->mDataByteSize / (uint32_t)(sizeof(float) * ch);
        if (n > frames) n = frames;
        memset(dst, 0, ob->mDataByteSize);
        for (uint32_t c = 0; c < ch; c++) {
            uint32_t gch = chBase + c;
            if (totalCh == 1) {
                float half = 0.5f;
                vDSP_vasm(L, 1, R, 1, &half, dst + c, (vDSP_Stride)ch, n);
            } else if (gch == 0) {
                for (uint32_t i = 0; i < n; i++) dst[i * ch + c] = L[i];
            } else if (gch == 1) {
                for (uint32_t i = 0; i < n; i++) dst[i * ch + c] = R[i];
            }
        }
        chBase += ch;
    }

    return noErr;
}
