//! Geraeusche und Musik werden berechnet, es gibt keine Audiodateien.
//! Alles klingt tief und weich: Holz, Filz und Marimba statt Piepsen.
const std = @import("std");
const rl = @import("raylib");
const Music = @import("music.zig").Music;
const Look = @import("theme.zig").Look;

pub const Sfx = enum { roll, bump, dash, slide, pickup, armor, crack, fall, spike, confuse, checkpoint, button, win, crown, click };

pub const Rate = 22050;
const MaxSamples = Rate * 2;
const Buffer = 4096;

pub const Audio = struct {
    sounds: std.EnumArray(Sfx, rl.Sound),
    /// Schnelle Zuege duerfen sich ueberlagern
    rolls: [3]rl.Sound,
    count: u32 = 0,
    enabled: bool = true,
    /// false, wenn der Rechner gar keine Tonausgabe hat
    ready: bool = false,
    stream: rl.AudioStream,
    music: Music = .{},

    pub fn init() !Audio {
        rl.initAudioDevice();
        var a: Audio = .{ .sounds = undefined, .rolls = undefined, .stream = undefined };
        a.ready = rl.isAudioDeviceReady();
        if (!a.ready) return a;
        for (std.enums.values(Sfx)) |s| a.sounds.set(s, load(s));
        for (&a.rolls) |*s| s.* = rl.loadSoundAlias(a.sounds.get(.roll));
        rl.setAudioStreamBufferSizeDefault(Buffer);
        a.stream = try rl.loadAudioStream(Rate, 16, 2);
        rl.setAudioStreamVolume(a.stream, 0.75);
        rl.playAudioStream(a.stream);
        return a;
    }

    pub fn deinit(self: *Audio) void {
        if (!self.ready) return;
        rl.unloadAudioStream(self.stream);
        for (self.rolls) |s| rl.unloadSoundAlias(s);
        for (self.sounds.values) |s| rl.unloadSound(s);
        rl.closeAudioDevice();
    }

    /// Einmal pro Bild: neue Musik nachlegen
    pub fn update(self: *Audio) void {
        if (!self.ready) return;
        var buf: [Buffer * 2]i16 = undefined;
        // Hoechstens zwei Stuecke, sonst kaeme ein sehr langsames Geraet nie mehr heraus
        for (0..2) |_| {
            if (!rl.isAudioStreamProcessed(self.stream)) return;
            self.music.render(&buf);
            rl.updateAudioStream(self.stream, &buf, Buffer);
        }
    }

    pub fn setMusic(self: *Audio, look: Look) void {
        self.music.wanted = look;
    }

    pub fn play(self: *Audio, sfx: Sfx, pitch: f32) void {
        if (!self.enabled or !self.ready) return;
        self.count +%= 1;
        // Rollen spielt Toene aus dem Akkord der Musik, der Rest folgt der Tonart
        const semitones = if (sfx == .roll) self.music.chordNote(self.count *% 7 / 3) - 48 else self.music.keyOffset();
        const tuned = pitch * std.math.pow(f32, 2, @as(f32, @floatFromInt(semitones)) / 12);
        const s = if (sfx == .roll) self.rolls[self.count % self.rolls.len] else self.sounds.get(sfx);
        rl.setSoundPitch(s, tuned);
        rl.playSound(s);
    }
};

fn load(sfx: Sfx) rl.Sound {
    var data: [MaxSamples]i16 = undefined;
    const n = synth(sfx, &data);
    return rl.loadSoundFromWave(.{ .frameCount = @intCast(n), .sampleRate = Rate, .sampleSize = 16, .channels = 1, .data = &data });
}

// Toene um C herum, in Hz. Hoeher als C5 geht es nirgends.
const C3 = 130.8;
const E3 = 164.8;
const G3 = 196.0;
const C4 = 261.6;
const D4 = 293.7;
const E4 = 329.6;
const G4 = 392.0;

pub fn synth(sfx: Sfx, data: *[MaxSamples]i16) usize {
    var rng = std.Random.DefaultPrng.init(7);
    const r = rng.random();
    const len: f32 = switch (sfx) {
        .roll => 0.42,
        .bump => 0.22,
        .dash => 0.34,
        .slide => 0.55,
        .pickup => 0.9,
        .checkpoint => 1.1,
        .armor => 0.7,
        .button => 0.5,
        .crack => 0.35,
        .fall => 0.8,
        .spike => 0.5,
        .confuse => 0.8,
        .win => 1.95,
        .crown => 0.8,
        .click => 0.09,
    };
    const n: usize = @intFromFloat(len * Rate);
    var phase: f32 = 0;
    var low: f32 = 0;
    var low2: f32 = 0;
    var smooth: f32 = 0;
    for (data[0..n], 0..) |*out, i| {
        const t = @as(f32, @floatFromInt(i)) / Rate;
        const x = t / len;
        const noise = r.float(f32) * 2 - 1;
        // Rauschen immer zweimal gefiltert, sonst zischt es
        const cut: f32 = switch (sfx) {
            .dash => 0.05 + 0.10 * @sin(std.math.pi * x),
            .slide => 0.06 + 0.05 * @sin(std.math.pi * x),
            .crack => 0.24,
            else => 0.13,
        };
        low += (noise - low) * cut;
        low2 += (low - low2) * cut;
        const v: f32 = switch (sfx) {
            .roll => blk: {
                phase += (62 + 50 * @exp(-30 * t)) / Rate;
                break :blk 0.55 * sine(phase) * @exp(-16 * t) + 1.5 * low2 * @exp(-38 * t) + 0.34 * wood(t, C3);
            },
            .bump => blk: {
                phase += (55 + 40 * @exp(-30 * t)) / Rate;
                break :blk 0.7 * sine(phase) * @exp(-15 * t) + 1.6 * low2 * @exp(-30 * t);
            },
            .dash => 3.2 * low2 * @sin(std.math.pi * x) * (1 - 0.4 * x),
            .slide => blk: {
                phase += (C3 * (1 + 0.12 * x)) / Rate;
                break :blk (3.0 * low2 + 0.10 * sine(phase)) * @sin(std.math.pi * @min(1, x * 1.6)) * (1 - x);
            },
            .pickup => notes(t, &.{ G3, C4, E4 }, 0.085),
            .checkpoint => notes(t, &.{ C3, G3, D4 }, 0.13),
            .armor => 0.30 * (sine(t * 110) + 0.7 * sine(t * 220) + 0.35 * sine(t * 303)) * @exp(-6 * t),
            .button => 0.5 * wood(t, 98) + 2.0 * low2 * @exp(-40 * t) + if (t > 0.09) 0.42 * wood(t - 0.09, G3) else 0,
            .crack => blk: {
                const step = @floor(x * 5);
                break :blk (1.7 * low2 + 0.25 * sine(t * 90)) * @exp(-4.5 * (x * 5 - step)) * (1 - x);
            },
            .fall => blk: {
                phase += (70 + 130 * @exp(-3 * x)) / Rate;
                break :blk 0.42 * sine(phase) * (1 - x) * @min(1, t * 40);
            },
            .spike => blk: {
                phase += (48 + 70 * @exp(-14 * t)) / Rate;
                break :blk 0.75 * sine(phase) * @exp(-8 * t) + 2.0 * low2 * @exp(-12 * t);
            },
            .confuse => blk: {
                phase += (E3 * (1 + 0.05 * @sin(t * 26))) / Rate;
                break :blk 0.36 * (sine(phase) + 0.25 * sine(2 * phase)) * (1 - x) * @min(1, t * 60);
            },
            .win => 0.95 * notes(t, &.{ C3, G3, C4, E4, G4 }, 0.12),
            .crown => 0.75 * wood(t, C4) + 0.35 * wood(t, C3),
            .click => 0.55 * sine(t * 185) * @exp(-60 * t) + 1.2 * low2 * @exp(-80 * t),
        };
        smooth += (v - smooth) * 0.55;
        const end = @min(1, (1 - x) * 12);
        out.* = @intFromFloat(std.math.clamp(smooth * 0.8 * end, -1, 1) * 32000);
    }
    return n;
}

fn sine(cycles: f32) f32 {
    return @sin(cycles * std.math.tau);
}

/// Klangholz: weicher Grundton, die Obertoene verklingen sofort
fn wood(t: f32, f: f32) f32 {
    const e = @exp(-6.5 * t);
    return @min(1, t * 400) * (sine(t * f) * e + 0.30 * sine(t * f * 2) * e * e + 0.14 * sine(t * f * 4) * @exp(-26 * t));
}

/// Toene nacheinander, jeder klingt weiter aus.
fn notes(t: f32, freq: []const f32, gap: f32) f32 {
    var v: f32 = 0;
    for (freq, 0..) |f, i| {
        const s = t - gap * @as(f32, @floatFromInt(i));
        if (s < 0) break;
        v += 0.36 * @min(1, s * 250) * (sine(s * f) + 0.28 * sine(s * f * 2)) * @exp(-3.6 * s);
    }
    return v;
}
