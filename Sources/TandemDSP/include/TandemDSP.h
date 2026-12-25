/* Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md. */

// TandemDSP: real-time safe audio processing for Tandem Sound.
//
// Everything in this module that runs on the audio thread (ts_engine_ioproc)
// is plain C: no allocation, no locks, no Objective-C/Swift calls.
// Parameters are passed through C11 atomics (lock-free on arm64/x86_64).

#ifndef TANDEM_DSP_H
#define TANDEM_DSP_H

#include <CoreAudio/CoreAudio.h>
#include <os/workgroup.h>
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TS_MAX_INPUTS 32
#define TS_EQ_BANDS 10

typedef struct TSEngine TSEngine;

/// Allocates an engine with all buffers it will ever need. Main thread only.
TSEngine *_Nonnull ts_engine_create(void);
/// Frees the engine. Call only after the IOProc using it has been destroyed.
void ts_engine_destroy(TSEngine *_Nonnull engine);

// ---- Parameters (any thread, lock-free) ----
void ts_engine_set_sample_rate(TSEngine *_Nonnull e, double sampleRate);
/// Number of tap inputs; they are the last `count` input buffers of the aggregate device.
void ts_engine_set_input_count(TSEngine *_Nonnull e, int count);
void ts_engine_set_input_gain(TSEngine *_Nonnull e, int slot, float gain);
/// Equalizer: TS_EQ_BANDS gains in dB (-12...+12). Call from the control thread only: the coefficients are computed here,
/// outside the audio thread, and handed over through a lock-free triple buffer; the audio thread then glides to them in
/// about 30 ms, so preset changes never click. Bands at 0 dB are not processed at all.
void ts_engine_set_eq(TSEngine *_Nonnull e, const float *_Nonnull gainsDb);
void ts_engine_set_night(TSEngine *_Nonnull e, bool enabled, float thresholdDb, float ratio, float makeupDb);
void ts_engine_set_balance(TSEngine *_Nonnull e, float balance);  // -1 (left) ... +1 (right)
void ts_engine_set_mono(TSEngine *_Nonnull e, bool mono);
void ts_engine_set_swap(TSEngine *_Nonnull e, bool swap);
/// Software gain (device × master boost part), linear.
void ts_engine_set_gain(TSEngine *_Nonnull e, float gain);
/// Sound on/off for this route, within a quarter of a second.
void ts_engine_set_enabled(TSEngine *_Nonnull e, bool enabled);
/// Overload protection: nothing gets over -0.3 dBFS, whatever the equalizer and the volume add.
void ts_engine_set_limiter(TSEngine *_Nonnull e, bool enabled);
void ts_engine_set_delay_ms(TSEngine *_Nonnull e, float ms);
/// 0 = off, 1 = left channel, 2 = right channel.
void ts_engine_set_test_tone(TSEngine *_Nonnull e, int channel);
/// Output silence regardless of input (used for the "silence" sink).
void ts_engine_set_discard(TSEngine *_Nonnull e, bool discard);

// ---- Statistics (any thread) ----
/// How often the output has jumped in time: something was lost.
uint64_t ts_engine_dropouts(TSEngine *_Nonnull e);
/// Measured distance between the input (tap) and output time stamps of the last IO cycle, in frames:
/// how long sound spends inside the route before it reaches the output device. 0 until measured.
double ts_engine_io_span_frames(TSEngine *_Nonnull e);

// ---- Audio workgroup (kAudioDevicePropertyIOThreadOSWorkgroup) ----
typedef enum {
    TSWorkgroupNone = 0,      // the device has no workgroup
    TSWorkgroupPending = 1,   // the IOProc joins it on its next cycle
    TSWorkgroupJoined = 2,    // joined by the engine (left again before the device stops)
    TSWorkgroupMember = 3,    // the IO thread was already a member (Core Audio joins it itself)
    TSWorkgroupFailed = 4,
    TSWorkgroupLeft = 5,
} TSWorkgroupState;
/// Takes the IO thread workgroup of `device`; the IOProc joins it on its first cycle. Main thread, before start.
void ts_engine_attach_workgroup(TSEngine *_Nonnull e, AudioObjectID device);
int ts_engine_workgroup_state(TSEngine *_Nonnull e);
/// Asks the IOProc to leave a workgroup it joined itself (call before AudioDeviceStop, then wait a cycle).
void ts_engine_workgroup_leave(TSEngine *_Nonnull e);
/// The device stands still and will be started again: its new IO thread has to join as well.
void ts_engine_workgroup_again(TSEngine *_Nonnull e);

/// Turns off, for `procID`, every input stream of `device` (an aggregate) except the last `tapCount` ones (the
/// taps): the output device's own inputs (a headset or USB microphone) are then never opened, so a Bluetooth
/// headset stays in its high-quality A2DP profile and no microphone indicator appears. Returns the number of
/// streams turned off, or -1 on error.
int ts_disable_device_inputs(AudioObjectID device, AudioDeviceIOProcID _Nonnull procID, int tapCount);

/// Installs ts_engine_ioproc on `device` with `engine` as client data.
OSStatus ts_engine_install(AudioObjectID device, TSEngine *_Nonnull engine, AudioDeviceIOProcID _Nullable *_Nonnull outProcID);

/// The IOProc. inClientData must be a TSEngine*.
OSStatus ts_engine_ioproc(AudioObjectID inDevice,
                          const AudioTimeStamp *_Nonnull inNow,
                          const AudioBufferList *_Nonnull inInputData,
                          const AudioTimeStamp *_Nonnull inInputTime,
                          AudioBufferList *_Nonnull outOutputData,
                          const AudioTimeStamp *_Nonnull inOutputTime,
                          void *_Nullable inClientData);

#ifdef __cplusplus
}
#endif

#endif
