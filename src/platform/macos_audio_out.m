// Minimal CoreAudio AudioQueue 48kHz Stereo Float32 Output Bridge
// Pulls mixed 3D spatial PCM buffers from our pure-Zig zig-audio Mixer (zero Objective-C allocations on audio thread,
// avoiding MilesAudioManager thread deadlocks!).

#import <AudioToolbox/AudioToolbox.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

// In-memory AudioFile callbacks for decoding MP3 & EA IMA-ADPCM WAV straight from .big mmap slices
typedef struct {
    const uint8_t *bytes;
    int64_t len;
} MemAudioCtx;

static OSStatus memReadProc(void *inClientData, SInt64 inPosition, UInt32 requestCount, void *buffer, UInt32 *actualCount) {
    MemAudioCtx *ctx = (MemAudioCtx *)inClientData;
    if (inPosition < 0 || inPosition >= ctx->len) {
        *actualCount = 0;
        return noErr;
    }
    int64_t avail = ctx->len - inPosition;
    UInt32 toCopy = (UInt32)(avail < (int64_t)requestCount ? avail : (int64_t)requestCount);
    memcpy(buffer, ctx->bytes + inPosition, toCopy);
    *actualCount = toCopy;
    return noErr;
}

static SInt64 memGetSizeProc(void *inClientData) {
    return ((MemAudioCtx *)inClientData)->len;
}

/// Decodes MP3 / IMA-ADPCM WAV directly from memory into 48kHz stereo float32 (caller frees with macos_audio_free_pcm).
float *macos_audio_decode_ext(const uint8_t *data, uint32_t byte_len, uint32_t *out_frames, uint32_t *out_channels) {
    if (!data || byte_len < 16 || !out_frames || !out_channels) return NULL;
    *out_frames = 0;
    *out_channels = 2;

    MemAudioCtx ctx = { data, (int64_t)byte_len };
    AudioFileID afid = NULL;
    OSStatus st = AudioFileOpenWithCallbacks(&ctx, memReadProc, NULL, memGetSizeProc, NULL, 0, &afid);
    if (st != noErr || !afid) return NULL;

    ExtAudioFileRef ext = NULL;
    st = ExtAudioFileWrapAudioFileID(afid, false, &ext);
    if (st != noErr || !ext) {
        AudioFileClose(afid);
        return NULL;
    }

    AudioStreamBasicDescription outFmt = {0};
    outFmt.mSampleRate = 48000.0;
    outFmt.mFormatID = kAudioFormatLinearPCM;
    outFmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    outFmt.mFramesPerPacket = 1;
    outFmt.mChannelsPerFrame = 2;
    outFmt.mBitsPerChannel = 32;
    outFmt.mBytesPerFrame = 8;
    outFmt.mBytesPerPacket = 8;
    ExtAudioFileSetProperty(ext, kExtAudioFileProperty_ClientDataFormat, sizeof(outFmt), &outFmt);

    SInt64 estFrames = 0;
    UInt32 propSz = sizeof(estFrames);
    ExtAudioFileGetProperty(ext, kExtAudioFileProperty_FileLengthFrames, &propSz, &estFrames);
    size_t cap = (estFrames > 0 && estFrames < 48000 * 600) ? (size_t)estFrames * 2 + 16384 : 48000 * 10;

    float *buf = (float *)malloc(cap * 2 * sizeof(float));
    if (!buf) {
        ExtAudioFileDispose(ext);
        AudioFileClose(afid);
        return NULL;
    }

    size_t total = 0;
    while (true) {
        if (total + 8192 > cap) {
            cap *= 2;
            float *nb = (float *)realloc(buf, cap * 2 * sizeof(float));
            if (!nb) break;
            buf = nb;
        }
        AudioBufferList abl;
        abl.mNumberBuffers = 1;
        abl.mBuffers[0].mNumberChannels = 2;
        abl.mBuffers[0].mDataByteSize = 8192 * 2 * sizeof(float);
        abl.mBuffers[0].mData = buf + total * 2;
        UInt32 framesRead = 8192;
        st = ExtAudioFileRead(ext, &framesRead, &abl);
        if (st != noErr || framesRead == 0) break;
        total += framesRead;
    }

    ExtAudioFileDispose(ext);
    AudioFileClose(afid);
    if (total == 0) {
        free(buf);
        return NULL;
    }
    *out_frames = (uint32_t)total;
    *out_channels = 2;
    return buf;
}

void macos_audio_free_pcm(float *ptr) {
    free(ptr);
}

#define AUDIO_SAMPLE_RATE 48000
#define AUDIO_CHANNELS    2
#define AUDIO_BUF_FRAMES  1024
#define AUDIO_NUM_BUFS    3

typedef void (*SageAudioRenderFn)(void *user_data, float *out_stereo, uint32_t frame_count);

static AudioQueueRef g_aq = NULL;
static AudioQueueBufferRef g_aqBufs[AUDIO_NUM_BUFS];
static SageAudioRenderFn g_renderFn = NULL;
static void *g_userData = NULL;
static bool g_running = false;

static void aqCallback(void *inUserData, AudioQueueRef inAQ, AudioQueueBufferRef inBuffer) {
    (void)inUserData;
    if (!g_running) return;
    float *samples = (float *)inBuffer->mAudioData;
    uint32_t frames = AUDIO_BUF_FRAMES;
    if (g_renderFn) {
        g_renderFn(g_userData, samples, frames);
    } else {
        memset(samples, 0, frames * AUDIO_CHANNELS * sizeof(float));
    }
    inBuffer->mAudioDataByteSize = frames * AUDIO_CHANNELS * sizeof(float);
    AudioQueueEnqueueBuffer(inAQ, inBuffer, 0, NULL);
}

bool macos_audio_out_start(SageAudioRenderFn cb, void *user_data) {
    if (g_running) return true;
    g_renderFn = cb;
    g_userData = user_data;

    AudioStreamBasicDescription fmt = {0};
    fmt.mSampleRate = AUDIO_SAMPLE_RATE;
    fmt.mFormatID = kAudioFormatLinearPCM;
    fmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    fmt.mFramesPerPacket = 1;
    fmt.mChannelsPerFrame = AUDIO_CHANNELS;
    fmt.mBitsPerChannel = 32;
    fmt.mBytesPerFrame = AUDIO_CHANNELS * sizeof(float);
    fmt.mBytesPerPacket = fmt.mBytesPerFrame;

    OSStatus st = AudioQueueNewOutput(&fmt, aqCallback, NULL, NULL, NULL, 0, &g_aq);
    if (st != noErr || !g_aq) return false;

    g_running = true;
    uint32_t byteSize = AUDIO_BUF_FRAMES * AUDIO_CHANNELS * sizeof(float);
    for (int i = 0; i < AUDIO_NUM_BUFS; i++) {
        AudioQueueAllocateBuffer(g_aq, byteSize, &g_aqBufs[i]);
        memset(g_aqBufs[i]->mAudioData, 0, byteSize);
        g_aqBufs[i]->mAudioDataByteSize = byteSize;
        AudioQueueEnqueueBuffer(g_aq, g_aqBufs[i], 0, NULL);
    }
    AudioQueueStart(g_aq, NULL);
    return true;
}

void macos_audio_out_stop(void) {
    if (!g_running) return;
    g_running = false;
    if (g_aq) {
        AudioQueueStop(g_aq, true);
        AudioQueueDispose(g_aq, true);
        g_aq = NULL;
    }
    g_renderFn = NULL;
    g_userData = NULL;
}
