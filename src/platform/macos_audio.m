// macOS Audio Engine using AVFoundation
// Plays real C&C Generals WAV SFX & EVA voice-overs with voice pooling and cooldown limiting

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#include <stdbool.h>
#include <stdint.h>

#define MAX_AUDIO_VOICES 16
#define MAX_COOLDOWN_SLOTS 16

static NSMutableArray<AVAudioPlayer *> *g_voices = nil;
static NSMutableDictionary<NSString *, NSData *> *g_soundCache = nil;
static NSTimeInterval g_lastPlayed[MAX_COOLDOWN_SLOTS] = {0};
static BOOL g_audioMuted = NO;
static BOOL g_audioInitialized = NO;
static NSString *g_audioBaseDir = nil;

static void ensureAudioInit(void) {
    if (g_audioInitialized) return;
    g_audioInitialized = YES;
    g_voices = [[NSMutableArray alloc] initWithCapacity:MAX_AUDIO_VOICES];
    g_soundCache = [[NSMutableDictionary alloc] init];

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *cwdPath = [[fm currentDirectoryPath] stringByAppendingPathComponent:@"assets/audio"];
    if ([fm fileExistsAtPath:cwdPath]) {
        g_audioBaseDir = cwdPath;
        return;
    }

    // Fallback: app bundle Resources/assets/audio
    NSString *resPath = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"assets/audio"];
    if (resPath && [fm fileExistsAtPath:resPath]) {
        g_audioBaseDir = resPath;
        return;
    }

    // Fallback: relative to executable directory
    NSString *execDir = [[[NSBundle mainBundle] executablePath] stringByDeletingLastPathComponent];
    NSString *relPath = [execDir stringByAppendingPathComponent:@"../../assets/audio"];
    if (relPath && [fm fileExistsAtPath:relPath]) {
        g_audioBaseDir = [relPath stringByStandardizingPath];
    }
}

void macos_audio_init(void) {
    @autoreleasepool {
        ensureAudioInit();
    }
}

void macos_audio_set_muted(bool muted) {
    g_audioMuted = muted ? YES : NO;
    if (g_audioMuted && g_voices) {
        @autoreleasepool {
            for (AVAudioPlayer *player in g_voices) {
                [player stop];
            }
            [g_voices removeAllObjects];
        }
    }
}

bool macos_audio_is_muted(void) {
    return g_audioMuted ? true : false;
}

void macos_audio_play_wav(const char *filename, float volume, uint32_t cooldown_slot, float min_interval_sec) {
    if (!filename || g_audioMuted) return;

    @autoreleasepool {
        ensureAudioInit();
        if (!g_audioBaseDir) return;

        NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
        if (cooldown_slot < MAX_COOLDOWN_SLOTS) {
            if (now - g_lastPlayed[cooldown_slot] < (NSTimeInterval)min_interval_sec) {
                return;
            }
            g_lastPlayed[cooldown_slot] = now;
        }

        // Prune finished players
        for (NSInteger i = (NSInteger)g_voices.count - 1; i >= 0; i--) {
            if (!g_voices[(NSUInteger)i].isPlaying) {
                [g_voices removeObjectAtIndex:(NSUInteger)i];
            }
        }
        if (g_voices.count >= MAX_AUDIO_VOICES) {
            [g_voices[0] stop];
            [g_voices removeObjectAtIndex:0];
        }

        NSString *name = [NSString stringWithUTF8String:filename];
        NSData *data = g_soundCache[name];
        if (!data) {
            NSString *fullPath = [g_audioBaseDir stringByAppendingPathComponent:name];
            if (![[NSFileManager defaultManager] fileExistsAtPath:fullPath]) {
                return;
            }
            data = [NSData dataWithContentsOfFile:fullPath];
            if (!data) return;
            if (g_soundCache.count < 64) {
                g_soundCache[name] = data;
            }
        }

        NSError *error = nil;
        AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:data error:&error];
        if (!player || error) return;

        player.volume = fmaxf(0.0f, fminf(1.0f, volume));
        if ([player play]) {
            [g_voices addObject:player];
        }
    }
}

void macos_audio_shutdown(void) {
    @autoreleasepool {
        if (g_voices) {
            for (AVAudioPlayer *player in g_voices) {
                [player stop];
            }
            [g_voices removeAllObjects];
        }
        [g_soundCache removeAllObjects];
        g_audioInitialized = NO;
    }
}
