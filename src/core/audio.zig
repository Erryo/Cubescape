//! Alle Geraeusche werden beim Start berechnet, es gibt keine Audiodateien.
const std = @import("std");
const rl = @import("raylib");

pub const Sfx = enum { roll, bump, dash, pickup, armor, crack, fall, spike, confuse, checkpoint, win, crown, click };

const Rate = 22050;
const MaxSamples = Rate;

pub const Audio = struct {
    sounds: std.EnumArray(Sfx, rl.Sound),
    enabled: bool = true,

    pub fn init() Audio {
        rl.initAudioDevice();
        var a: Audio = .{ .sounds = undefined };
        for (std.enums.values(Sfx)) |s| a.sounds.set(s, synth(s));
        return a;
    }

    pub fn deinit(self: *Audio) void {
        for (self.sounds.values) |s| rl.unloadSound(s);
        rl.closeAudioDevice();
    }

    pub fn play(self: *Audio, sfx: Sfx, pitch: f32) void {
        if (!self.enabled) return;
        const s = self.sounds.get(sfx);
        rl.setSoundPitch(s, pitch);
        rl.playSound(s);
    }
};

fn synth(sfx: Sfx) rl.Sound {
    var data: [MaxSamples]i16 = undefined;
    var rng = std.Random.DefaultPrng.init(7);
    const r = rng.random();
    const len: f32 = switch (sfx) {
        .roll => 0.11,
        .bump => 0.12,
        .dash => 0.26,
        .pickup, .checkpoint => 0.42,
        .armor, .crack => 0.24,
        .fall => 0.7,
        .spike => 0.45,
        .confuse => 0.5,
        .win => 0.95,
        .crown => 0.35,
        .click => 0.05,
    };
    const n: usize = @intFromFloat(len * Rate);
    var phase: f32 = 0;
    var low: f32 = 0;
    for (data[0..n], 0..) |*out, i| {
        const t = @as(f32, @floatFromInt(i)) / Rate;
        const x = t / len;
        const noise = r.float(f32) * 2 - 1;
        const v: f32 = switch (sfx) {
            .roll => blk: {
                low += (noise - low) * 0.22;
                phase += (150 - 70 * x) / Rate;
                break :blk (0.55 * sine(phase) + 0.6 * low) * decay(x, 7);
            },
            .bump => blk: {
                phase += (95 - 30 * x) / Rate;
                break :blk 0.7 * sine(phase) * decay(x, 6);
            },
            .dash => blk: {
                low += (noise - low) * (0.08 + 0.5 * x);
                break :blk 0.9 * low * @sin(std.math.pi * @min(1, x * 1.1)) * (1 - x);
            },
            .pickup => notes(t, &.{ 523, 784, 1047 }, 0.075, 5),
            .checkpoint => notes(t, &.{ 392, 587 }, 0.12, 5),
            .armor => blk: {
                break :blk 0.3 * (sine(t * 1310) + sine(t * 1975) + sine(t * 2790)) * decay(x, 6);
            },
            .crack => blk: {
                low += (noise - low) * 0.5;
                const step = @floor(x * 5);
                break :blk 0.7 * low * decay(x * 5 - step, 5) * (1 - x);
            },
            .fall => blk: {
                phase += (520 * @exp(-2.6 * x)) / Rate;
                break :blk 0.4 * sine(phase) * (1 - x);
            },
            .spike => blk: {
                low += (noise - low) * 0.35;
                phase += (240 - 190 * x) / Rate;
                break :blk (0.5 * square(phase) * 0.5 + 0.7 * low) * decay(x, 5);
            },
            .confuse => blk: {
                phase += (420 + 160 * @sin(t * 45)) / Rate;
                break :blk 0.4 * sine(phase) * (1 - x);
            },
            .win => notes(t, &.{ 523, 659, 784, 1047, 1319 }, 0.095, 3.2),
            .crown => 0.5 * (sine(t * 880) + 0.5 * sine(t * 1760)) * decay(x, 5),
            .click => 0.35 * sine(t * 900) * decay(x, 5),
        };
        out.* = @intFromFloat(@max(-1, @min(1, v * 0.7)) * 32000);
    }
    return rl.loadSoundFromWave(.{ .frameCount = @intCast(n), .sampleRate = Rate, .sampleSize = 16, .channels = 1, .data = &data });
}

fn sine(cycles: f32) f32 {
    return @sin(cycles * std.math.tau);
}

fn square(cycles: f32) f32 {
    return if (cycles - @floor(cycles) < 0.5) 1 else -1;
}

fn decay(x: f32, k: f32) f32 {
    return @exp(-k * x) * (1 - x);
}

/// Toene nacheinander, jeder klingt weiter aus.
fn notes(t: f32, freq: []const f32, gap: f32, k: f32) f32 {
    var v: f32 = 0;
    for (freq, 0..) |f, i| {
        const s = t - gap * @as(f32, @floatFromInt(i));
        if (s < 0) break;
        v += 0.3 * (sine(s * f) + 0.3 * sine(s * f * 2)) * @exp(-k * 2 * s) * @min(1, s * 200);
    }
    return v;
}
