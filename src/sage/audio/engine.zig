// 3D Spatial Audio Engine for C&C Generals: Zero Hour (powered by ~/Code/Libraries/zig-audio)
// Decodes real .wav and .mp3 files straight from zero-copy mmap'd .big archive slices,
// resamples linearly to 48kHz float32, and mixes up to 32 concurrent 3D spatial voices + looping music
// into CoreAudio AudioQueue (zero MilesAudioManager deadlocks!).

const std = @import("std");
const zig_audio = @import("audio");
const math = @import("../math.zig");
const vfs_mod = @import("../vfs/vfs.zig");
const ini_mod = @import("../ini/registry.zig");

pub const OUTPUT_RATE: u32 = 48000;
pub const MAX_VOICES: usize = 32;

pub const DecodedClip = struct {
    samples: []f32, // interleaved stereo or mono
    channels: u8,
    sample_rate: u32,
    frame_count: usize,
};

const ActiveVoice = struct {
    active: bool = false,
    clip: ?*const DecodedClip = null,
    play_pos: f64 = 0.0,
    rate_step: f64 = 1.0,
    gain_l: f32 = 1.0,
    gain_r: f32 = 1.0,
    loop: bool = false,
    is_music: bool = false,
    is_voice: bool = false,
};

pub const SageAudioRenderFn = *const fn (?*anyopaque, [*]f32, u32) callconv(.c) void;
pub extern "c" fn macos_audio_out_start(cb: SageAudioRenderFn, user_data: ?*anyopaque) bool;
pub extern "c" fn macos_audio_out_stop() void;
pub extern "c" fn macos_audio_decode_ext(data: [*]const u8, byte_len: u32, out_frames: *u32, out_channels: *u32) ?[*]f32;
pub extern "c" fn macos_audio_free_pcm(ptr: [*]f32) void;

pub const AudioEngine = struct {
    allocator: std.mem.Allocator,
    arena: std.heap.ArenaAllocator,
    vfs: *const vfs_mod.Vfs,
    reg: *const ini_mod.Registry,
    clips: std.StringHashMapUnmanaged(?*DecodedClip) = .empty,
    voices: [MAX_VOICES]ActiveVoice = @splat(.{}),
    lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    listener_pos: math.Vec3 = math.Vec3.zero,
    listener_right: math.Vec3 = .{ .x = 1, .y = 0, .z = 0 },
    master_volume: f32 = 0.85,
    music_volume: f32 = 0.30,
    muted: bool = false,
    prng: std.Random.DefaultPrng = std.Random.DefaultPrng.init(0xC0C2003),
    started: bool = false,

    pub fn init(
        allocator: std.mem.Allocator,
        vfs: *const vfs_mod.Vfs,
        reg: *const ini_mod.Registry,
    ) AudioEngine {
        return .{
            .allocator = allocator,
            .arena = std.heap.ArenaAllocator.init(allocator),
            .vfs = vfs,
            .reg = reg,
        };
    }

    pub fn deinit(self: *AudioEngine) void {
        if (self.started) {
            macos_audio_out_stop();
            self.started = false;
        }
        self.arena.deinit();
    }

    pub fn startOutput(self: *AudioEngine) void {
        if (self.started) return;
        self.started = macos_audio_out_start(&audioCallbackC, self);
    }

    fn acquireLock(self: *AudioEngine) void {
        while (self.lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    fn releaseLock(self: *AudioEngine) void {
        self.lock.store(0, .release);
    }

    pub fn setListener(self: *AudioEngine, pos: math.Vec3, yaw_rad: f32) void {
        self.acquireLock();
        defer self.releaseLock();
        self.listener_pos = pos;
        self.listener_right = .{ .x = @cos(yaw_rad), .y = -@sin(yaw_rad), .z = 0 };
    }

    pub fn decodeFromBytes(allocator: std.mem.Allocator, raw: []const u8) !DecodedClip {
        if (!zig_audio.wav.isWav(raw)) return error.UnsupportedAudioFormat;
        var frame = try zig_audio.wav.decode(allocator, raw);
        defer frame.deinit();

        const ch: u8 = @max(1, @min(2, frame.channels));
        const n: usize = @intCast(frame.num_samples);
        const out = try allocator.alloc(f32, n * ch);
        for (0..n) |i| {
            for (0..ch) |c| {
                out[i * ch + c] = frame.getSampleF32(@intCast(i), @intCast(c));
            }
        }
        return .{
            .samples = out,
            .channels = ch,
            .sample_rate = if (frame.sample_rate > 0) frame.sample_rate else 22050,
            .frame_count = n,
        };
    }

    fn getOrLoadClip(self: *AudioEngine, name: []const u8) ?*const DecodedClip {
        if (name.len == 0) return null;
        var kbuf: [256]u8 = undefined;
        if (name.len > kbuf.len) return null;
        for (name, 0..) |c, i| kbuf[i] = std.ascii.toLower(c);
        const lkey = kbuf[0..name.len];

        if (self.clips.get(lkey)) |cached| return cached;

        const alloc = self.arena.allocator();
        const owned_key = alloc.dupe(u8, lkey) catch return null;

        var fbuf: [280]u8 = undefined;
        const raw_opt: ?[]const u8 = self.vfs.readBigSlice(lkey) catch blk: {
            const w = std.fmt.bufPrint(&fbuf, "{s}.wav", .{lkey}) catch "";
            if (w.len > 0) {
                if (self.vfs.readBigSlice(w)) |s| break :blk s else |_| {}
            }
            const m = std.fmt.bufPrint(&fbuf, "{s}.mp3", .{lkey}) catch "";
            if (m.len > 0) {
                if (self.vfs.readBigSlice(m)) |s| break :blk s else |_| {}
            }
            break :blk null;
        };

        var clip_ptr: ?*DecodedClip = null;
        if (raw_opt) |raw| {
            if (decodeFromBytes(alloc, raw)) |decoded| {
                if (alloc.create(DecodedClip)) |p| {
                    p.* = decoded;
                    clip_ptr = p;
                } else |_| {}
            } else |_| {
                // Fallback to macOS AudioToolbox ExtAudioFile for MP3 & EA IMA-ADPCM WAVs
                var out_frames: u32 = 0;
                var out_ch: u32 = 2;
                if (macos_audio_decode_ext(raw.ptr, @intCast(raw.len), &out_frames, &out_ch)) |pcm| {
                    defer macos_audio_free_pcm(pcm);
                    if (out_frames > 0) {
                        const n = @as(usize, out_frames) * @as(usize, out_ch);
                        if (alloc.dupe(f32, pcm[0..n])) |copied| {
                            if (alloc.create(DecodedClip)) |p| {
                                p.* = .{
                                    .samples = copied,
                                    .channels = @intCast(out_ch),
                                    .sample_rate = OUTPUT_RATE,
                                    .frame_count = out_frames,
                                };
                                clip_ptr = p;
                            } else |_| {}
                        } else |_| {}
                    }
                }
            }
        }

        self.clips.put(alloc, owned_key, clip_ptr) catch {};
        return clip_ptr;
    }

    pub fn playFactionMusic(self: *AudioEngine, faction_name: []const u8) void {
        if (std.ascii.eqlIgnoreCase(faction_name, "USA")) {
            self.playEvent("MusicTrack_USA_01", null, true);
        } else if (std.ascii.eqlIgnoreCase(faction_name, "China")) {
            self.playEvent("MusicTrack_CHI_01", null, true);
        } else {
            self.playEvent("MusicTrack_GLA_01", null, true);
        }
    }

    /// Plays a SAGE AudioEvent from SoundEffects.ini / Voice.ini / Eva.ini / Music.ini.
    pub fn playEvent(self: *AudioEngine, event_name: []const u8, world_pos: ?math.Vec3, is_music: bool) void {
        if (self.muted or event_name.len == 0) return;
        const ev = self.reg.getAudioEvent(event_name);

        var clip_name: []const u8 = event_name;
        var base_vol: f32 = if (is_music) self.music_volume else 0.75;
        var min_r: f32 = 180.0;
        var max_r: f32 = 950.0;
        var loop = is_music;

        if (ev) |e| {
            if (e.sounds.len > 0) {
                const pick = self.prng.random().intRangeLessThan(usize, 0, e.sounds.len);
                clip_name = e.sounds[pick];
            }
            base_vol = std.math.clamp(e.volume * 0.01, 0.05, 1.0) * (if (is_music) self.music_volume else 0.75);
            min_r = e.min_range;
            max_r = @max(min_r + 100.0, e.max_range);
            if (e.loop) loop = true;
        }

        const clip = self.getOrLoadClip(clip_name) orelse return;
        if (clip.frame_count == 0) return;

        var gain_l = base_vol;
        var gain_r = base_vol;
        if (world_pos) |wp| {
            const delta = wp.sub(self.listener_pos);
            const dist = delta.len();
            const atten = if (dist <= min_r)
                1.0
            else if (dist >= max_r)
                0.08
            else
                1.0 - 0.92 * ((dist - min_r) / (max_r - min_r));
            const pan = std.math.clamp(delta.dot(self.listener_right) / @max(220.0, dist), -0.85, 0.85);
            // Constant-power pan law
            const theta = (pan + 1.0) * (std.math.pi * 0.25);
            gain_l = base_vol * atten * @cos(theta) * 1.414;
            gain_r = base_vol * atten * @sin(theta) * 1.414;
        }

        const pitch_jitter: f64 = if (is_music) 1.0 else (0.96 + self.prng.random().float(f64) * 0.08);
        const step = (@as(f64, @floatFromInt(clip.sample_rate)) / @as(f64, @floatFromInt(OUTPUT_RATE))) * pitch_jitter;

        self.acquireLock();
        defer self.releaseLock();

        // Replace existing music slot or find free voice slot
        var slot_idx: usize = 0;
        if (is_music) {
            slot_idx = 0;
        } else {
            slot_idx = 1;
            for (1..MAX_VOICES) |i| {
                if (!self.voices[i].active) {
                    slot_idx = i;
                    break;
                }
            }
        }
        self.voices[slot_idx] = .{
            .active = true,
            .clip = clip,
            .play_pos = 0.0,
            .rate_step = step,
            .gain_l = gain_l,
            .gain_r = gain_r,
            .loop = loop,
            .is_music = is_music,
            .is_voice = !is_music and world_pos == null,
        };
    }

    fn mixInto(self: *AudioEngine, out_stereo: [*]f32, frame_count: u32) void {
        const n: usize = frame_count;
        @memset(out_stereo[0 .. n * 2], 0.0);
        if (self.muted) return;

        self.acquireLock();
        defer self.releaseLock();

        var voice_active = false;
        for (self.voices) |v| {
            if (v.active and v.is_voice) {
                voice_active = true;
                break;
            }
        }
        const music_duck: f32 = if (voice_active) 0.40 else 1.0;

        for (&self.voices) |*v| {
            if (!v.active) continue;
            const clip = v.clip orelse {
                v.active = false;
                continue;
            };
            const duck: f32 = if (v.is_music) music_duck else 1.0;
            const gl = v.gain_l * duck * self.master_volume;
            const gr = v.gain_r * duck * self.master_volume;

            for (0..n) |f| {
                const idx: usize = @intFromFloat(v.play_pos);
                if (idx >= clip.frame_count) {
                    if (v.loop) {
                        v.play_pos = 0.0;
                    } else {
                        v.active = false;
                        break;
                    }
                }
                const si: usize = @min(@as(usize, @intFromFloat(v.play_pos)), clip.frame_count - 1);
                if (clip.channels == 1) {
                    const s = clip.samples[si];
                    out_stereo[f * 2 + 0] += s * gl;
                    out_stereo[f * 2 + 1] += s * gr;
                } else {
                    out_stereo[f * 2 + 0] += clip.samples[si * 2 + 0] * gl;
                    out_stereo[f * 2 + 1] += clip.samples[si * 2 + 1] * gr;
                }
                v.play_pos += v.rate_step;
            }
        }

        // Soft limiter on master bus to prevent clipping when many explosions overlap
        for (0 .. n * 2) |i| {
            const x = out_stereo[i];
            if (x > 0.95 or x < -0.95) {
                out_stereo[i] = std.math.tanh(x);
            }
        }
    }

    fn audioCallbackC(user_data: ?*anyopaque, out_stereo: [*]f32, frame_count: u32) callconv(.c) void {
        const self: *AudioEngine = @ptrCast(@alignCast(user_data orelse return));
        self.mixInto(out_stereo, frame_count);
    }
};
