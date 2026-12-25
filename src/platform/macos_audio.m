// macOS Audio Engine using AVFoundation
// Plays real C&C Generals WAV SFX & EVA voice-overs with voice pooling and cooldown limiting

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#include <stdbool.h>
#include <stdint.h>

#define MAX_AUDIO_VOICES 20
#define MAX_COOLDOWN_SLOTS 32

static NSMutableArray<AVAudioPlayer *> *g_voices = nil;
static NSMutableDictionary<NSString *, NSData *> *g_soundCache = nil;
static AVAudioPlayer *g_musicPlayer = nil;
static NSString *g_currentMusic = nil;
static float g_musicVolume = 0.25f;
static float g_masterVolume = 1.0f;
static BOOL g_musicDucked = NO;
static NSTimeInterval g_lastPlayed[MAX_COOLDOWN_SLOTS] = {0};

static inline float effectiveMusicVolume(void) {
    return g_musicVolume * g_masterVolume * (g_musicDucked ? 0.35f : 1.0f);
}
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

    // Fallback 1: app bundle Resources/audio (used by macOS .app bundles)
    NSString *resAudioPath = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"audio"];
    if (resAudioPath && [fm fileExistsAtPath:resAudioPath]) {
        g_audioBaseDir = resAudioPath;
        return;
    }

    // Fallback 2: app bundle Resources/assets/audio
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
    @autoreleasepool {
        if (g_audioMuted) {
            if (g_voices) {
                for (AVAudioPlayer *player in g_voices) {
                    [player stop];
                }
                [g_voices removeAllObjects];
            }
            if (g_musicPlayer && g_musicPlayer.isPlaying) {
                [g_musicPlayer pause];
            }
        } else {
            if (g_musicPlayer && !g_musicPlayer.isPlaying) {
                g_musicPlayer.volume = effectiveMusicVolume();
                [g_musicPlayer play];
            }
        }
    }
}

void macos_audio_set_music_duck(bool ducked) {
    BOOL d = ducked ? YES : NO;
    if (g_musicDucked == d) return;
    g_musicDucked = d;
    @autoreleasepool {
        if (g_musicPlayer) {
            g_musicPlayer.volume = effectiveMusicVolume();
        }
    }
}

void macos_audio_set_master_volume(float vol) {
    g_masterVolume = fmaxf(0.0f, fminf(1.0f, vol));
    @autoreleasepool {
        if (g_musicPlayer) {
            g_musicPlayer.volume = effectiveMusicVolume();
        }
    }
}

float macos_audio_get_master_volume(void) {
    return g_masterVolume;
}

void macos_audio_play_music(const char *rel_path, float volume, bool loop) {
    if (!rel_path) return;
    @autoreleasepool {
        ensureAudioInit();
        if (!g_audioBaseDir) return;

        NSString *rel = [NSString stringWithUTF8String:rel_path];
        if (g_currentMusic && [g_currentMusic isEqualToString:rel] && g_musicPlayer) {
            g_musicVolume = fmaxf(0.0f, fminf(1.0f, volume));
            g_musicPlayer.volume = effectiveMusicVolume();
            if (!g_audioMuted && !g_musicPlayer.isPlaying) {
                [g_musicPlayer play];
            }
            return;
        }

        NSString *fullPath = [g_audioBaseDir stringByAppendingPathComponent:rel];
        if (![[NSFileManager defaultManager] fileExistsAtPath:fullPath]) {
            return;
        }

        if (g_musicPlayer) {
            [g_musicPlayer stop];
            g_musicPlayer = nil;
        }

        NSURL *url = [NSURL fileURLWithPath:fullPath];
        NSError *error = nil;
        AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&error];
        if (!player || error) return;

        g_musicVolume = fmaxf(0.0f, fminf(1.0f, volume));
        player.volume = effectiveMusicVolume();
        player.numberOfLoops = loop ? -1 : 0;
        [player prepareToPlay];
        g_musicPlayer = player;
        g_currentMusic = rel;
        if (!g_audioMuted) {
            [g_musicPlayer play];
        }
    }
}

void macos_audio_stop_music(void) {
    @autoreleasepool {
        if (g_musicPlayer) {
            [g_musicPlayer stop];
            g_musicPlayer = nil;
        }
        g_currentMusic = nil;
    }
}

bool macos_audio_is_muted(void) {
    return g_audioMuted ? true : false;
}

void macos_audio_play_wav_spatial(const char *filename, float volume, float pan, float rate, uint32_t cooldown_slot, float min_interval_sec) {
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
            if (g_soundCache.count < 128) {
                g_soundCache[name] = data;
            }
        }

        NSError *error = nil;
        AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:data error:&error];
        if (!player || error) return;

        player.volume = fmaxf(0.0f, fminf(1.0f, volume * g_masterVolume));
        player.pan = fmaxf(-0.85f, fminf(0.85f, pan));
        if (fabsf(rate - 1.0f) > 0.005f) {
            player.enableRate = YES;
            player.rate = fmaxf(0.85f, fminf(1.15f, rate));
        }
        if ([player play]) {
            [g_voices addObject:player];
        }
    }
}

void macos_audio_play_wav(const char *filename, float volume, uint32_t cooldown_slot, float min_interval_sec) {
    macos_audio_play_wav_spatial(filename, volume, 0.0f, 1.0f, cooldown_slot, min_interval_sec);
}

void macos_audio_shutdown(void) {
    @autoreleasepool {
        if (g_musicPlayer) {
            [g_musicPlayer stop];
            g_musicPlayer = nil;
        }
        g_currentMusic = nil;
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
