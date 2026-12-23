//! Musik, die beim Spielen entsteht. Jede Welt hat Tonart, Tempo und Instrumente,
//! die Melodie wird aus einem Zufallswert gewuerfelt und in Phrasen A A B A wiederholt.
const std = @import("std");
const Look = @import("theme.zig").Look;

pub const Rate = 22050;

const Tone = enum { felt, marimba, string, bell, pad, bass, drum, brush };

const Song = struct {
    bpm: f32,
    /// Grundton als MIDI-Nummer, um C3 = 48 herum
    root: i32,
    scale: [7]i32,
    /// Stufen der Akkorde, jeder dauert einen Takt
    chords: [8]u8,
    lead: Tone,
    arp: Tone,
    drums: f32 = 0,
    pad: f32 = 1,
    seed: u32,
};

const Major = [7]i32{ 0, 2, 4, 5, 7, 9, 11 };
const Minor = [7]i32{ 0, 2, 3, 5, 7, 8, 10 };
const Dorian = [7]i32{ 0, 2, 3, 5, 7, 9, 10 };
const Lydian = [7]i32{ 0, 2, 4, 6, 7, 9, 11 };

const songs = std.EnumArray(Look, Song).init(.{
    .studio = .{ .bpm = 72, .root = 48, .scale = Major, .chords = .{ 0, 3, 5, 3, 0, 3, 1, 4 }, .lead = .felt, .arp = .felt, .seed = 3 },
    .meadow = .{ .bpm = 80, .root = 43, .scale = Major, .chords = .{ 0, 5, 3, 4, 0, 2, 3, 4 }, .lead = .felt, .arp = .marimba, .seed = 11 },
    .canyon = .{ .bpm = 74, .root = 50, .scale = Dorian, .chords = .{ 0, 0, 3, 0, 6, 3, 0, 6 }, .lead = .string, .arp = .string, .drums = 0.6, .pad = 0.8, .seed = 5 },
    .lagoon = .{ .bpm = 88, .root = 41, .scale = Lydian, .chords = .{ 0, 1, 0, 4, 5, 1, 0, 4 }, .lead = .marimba, .arp = .marimba, .drums = 0.35, .seed = 21 },
    .night = .{ .bpm = 60, .root = 45, .scale = Minor, .chords = .{ 0, 5, 2, 6, 0, 3, 5, 6 }, .lead = .bell, .arp = .felt, .pad = 1.3, .seed = 8 },
    .frost = .{ .bpm = 64, .root = 40, .scale = Minor, .chords = .{ 0, 2, 5, 6, 3, 0, 5, 4 }, .lead = .bell, .arp = .bell, .pad = 1.4, .seed = 14 },
    .core = .{ .bpm = 84, .root = 48, .scale = Minor, .chords = .{ 0, 0, 5, 6, 0, 3, 5, 4 }, .lead = .string, .arp = .felt, .drums = 1, .seed = 30 },
});

const Voice = struct {
    tone: Tone = .felt,
    freq: f32 = 0,
    phase: f32 = 0,
    phase2: f32 = 0,
    age: f32 = 0,
    length: f32 = 0,
    gain: f32 = 0,
    pan: f32 = 0,
    low: f32 = 0,
};

/// Ein Echo-Speicher fuer den Hall
fn Comb(comptime len: usize) type {
    return struct {
        buf: [len]f32 = @splat(0),
        i: usize = 0,
        low: f32 = 0,

        fn run(self: *@This(), in: f32) f32 {
            const out = self.buf[self.i];
            self.low += (out - self.low) * 0.42;
            self.buf[self.i] = in + self.low * 0.83;
            self.i = if (self.i + 1 == len) 0 else self.i + 1;
            return out;
        }
    };
}

pub const Music = struct {
    look: Look = .studio,
    wanted: Look = .studio,
    playing: bool = true,
    volume: f32 = 0,
    voices: [28]Voice = @splat(.{}),
    next_voice: usize = 0,
    /// Achtelnoten seit dem Anfang des Lieds
    step: u32 = 0,
    /// Wo jedes Lied stehen geblieben ist, dort geht es beim naechsten Mal weiter
    places: std.EnumArray(Look, u32) = .initFill(0),
    until_step: f32 = 0,
    /// Stelle der Melodie auf der Tonleiter
    rng: std.Random.DefaultPrng = .init(1),
    left: struct { a: Comb(1117), b: Comb(1361), c: Comb(1553) } = .{ .a = .{}, .b = .{}, .c = .{} },
    right: struct { a: Comb(1187), b: Comb(1277), c: Comb(1613) } = .{ .a = .{}, .b = .{}, .c = .{} },
    noise: u32 = 1,

    /// MIDI-Nummer einer Stufe, auch ueber die Oktave hinaus
    fn note(song: *const Song, degree: i32) i32 {
        return song.root + song.scale[@intCast(@mod(degree, 7))] + 12 * @divFloor(degree, 7);
    }

    /// Ein Ton aus dem Akkord, der gerade klingt, fuer die Geraeusche im Spiel
    pub fn chordNote(self: *const Music, k: u32) i32 {
        const song = songs.getPtrConst(self.look);
        const bar = (self.step -| 1) / 8;
        const chord: i32 = song.chords[bar % 8];
        var n = note(song, chord + @as(i32, @intCast(k % 3)) * 2);
        while (n > 57) n -= 12;
        while (n < 46) n += 12;
        return n;
    }

    pub fn keyOffset(self: *const Music) i32 {
        return @mod(songs.get(self.look).root + 5, 12) - 5;
    }

    fn start(self: *Music, tone: Tone, midi: i32, gain: f32, pan: f32, length: f32) void {
        self.voices[self.next_voice] = .{ .tone = tone, .freq = 440 * std.math.pow(f32, 2, @as(f32, @floatFromInt(midi - 69)) / 12), .gain = gain, .pan = pan, .length = length };
        self.next_voice = (self.next_voice + 1) % self.voices.len;
    }

    /// Welche Toene auf dieses Achtel fallen
    fn play(self: *Music) void {
        const song = songs.getPtrConst(self.look);
        const beat = 60 / song.bpm;
        const bar = self.step / 8;
        const eighth = self.step % 8;
        const chord: i32 = song.chords[bar % 8];
        const section = bar / 8 % 4;
        const human = self.rng.random();

        if (eighth == 0) {
            for ([_]i32{ 0, 2, 4 }, [_]f32{ -0.5, 0, 0.5 }) |d, pan| {
                var n = note(song, chord + d);
                while (n < 50) n += 12;
                while (n > 64) n -= 12;
                self.start(.pad, n, 0.040 * song.pad, pan, beat * 4);
            }
            if (section != 0 or bar % 8 > 3) {
                var low = note(song, chord);
                while (low > 45) low -= 12;
                self.start(.bass, low, 0.16, 0, beat * 2);
            }
        }
        if (eighth == 5 and section == 2) {
            var low = note(song, chord + 4);
            while (low > 47) low -= 12;
            self.start(.bass, low, 0.10, 0, beat);
        }

        // Melodie: vier Takte je Phrase, B ist anders, und die Wiederholungen von A enden jedes Mal neu.
        // Alle 16 Takte kommt ein neues Thema, erst nach 128 Takten geht es von vorne los.
        const phrase = bar / 4 % 4;
        if (section != 1 or phrase % 2 == 0) {
            const theme = bar / 16 % 8;
            const ending: u32 = if (phrase != 2 and bar % 4 >= 2) phrase *% 50021 else 0;
            const kind: u32 = if (phrase == 2) 1 else 0;
            var r = std.Random.DefaultPrng.init(song.seed *% 977 +% kind *% 31 +% (bar % 4) *% 131 +% theme *% 7919 +% ending);
            const random = r.random();
            var degree: i32 = 7 + random.intRangeAtMost(i32, -2, 3);
            for (0..eighth + 1) |k| {
                const rest = random.float(f32);
                const leap = random.intRangeAtMost(i32, -2, 2);
                const strong = k % 4 == 0;
                degree = std.math.clamp(degree + leap, 3, 11);
                const chance: f32 = if (strong) 0.85 else if (k % 2 == 0) 0.42 else 0.16;
                const sounds = rest < chance;
                if (k != eighth or !sounds) continue;
                var d = degree;
                // Auf schweren Zeiten den naechsten Akkordton nehmen
                if (strong) while (@mod(d - chord, 7) != 0 and @mod(d - chord, 7) != 2 and @mod(d - chord, 7) != 4) {
                    d -= 1;
                };
                var n = note(song, d);
                while (n > 72) n -= 12;
                while (n < 58) n += 12;
                self.start(song.lead, n, 0.15 * (0.8 + 0.3 * human.float(f32)), 0.25, beat * 2);
            }
        }
        // Begleitung in Achteln
        if (section == 2 or (section == 3 and bar % 2 == 0) or (section == 1 and eighth % 2 == 0)) {
            const shape = [8]i32{ 0, 2, 4, 2, 7, 4, 2, 4 };
            var n = note(song, chord + shape[eighth]);
            while (n > 67) n -= 12;
            while (n < 52) n += 12;
            self.start(song.arp, n, 0.055 * (0.75 + 0.4 * human.float(f32)), -0.4, beat);
        }
        if (song.drums > 0 and section != 0) {
            if (eighth == 0 or (eighth == 3 and bar % 2 == 1)) self.start(.drum, 36, 0.20 * song.drums, 0, 0.3);
            if (eighth == 4) self.start(.drum, 43, 0.12 * song.drums, 0.1, 0.25);
            if (eighth % 2 == 1) self.start(.brush, 60, 0.025 * song.drums, -0.2, 0.1);
        }
    }

    /// Fuellt `out` mit Stereo-Samples.
    pub fn render(self: *Music, out: []i16) void {
        var i: usize = 0;
        while (i + 1 < out.len) : (i += 2) {
            const goal: f32 = if (self.playing and self.look == self.wanted) 1 else 0;
            self.volume += std.math.clamp(goal - self.volume, -1.6 / @as(f32, Rate), 0.7 / @as(f32, Rate));
            if (self.volume <= 0 and self.look != self.wanted) {
                self.places.set(self.look, self.step - self.step % 8);
                self.look = self.wanted;
                self.step = self.places.get(self.look);
                self.until_step = 0;
                self.voices = @splat(.{});
            }
            if (self.volume <= 0) {
                out[i] = 0;
                out[i + 1] = 0;
                continue;
            }
            self.until_step -= 1;
            if (self.until_step <= 0) {
                self.play();
                // Leicht punktiert, klingt weniger nach Maschine
                const swing: f32 = if (self.step % 2 == 0) 1.06 else 0.94;
                self.until_step += Rate * 30 / songs.get(self.look).bpm * swing;
                self.step += 1;
            }
            var l: f32 = 0;
            var r: f32 = 0;
            for (&self.voices) |*v| {
                if (v.gain == 0) continue;
                const s = self.sample(v);
                l += s * (1 - 0.6 * @max(0, v.pan));
                r += s * (1 + 0.6 * @min(0, v.pan));
            }
            const send = (l + r) * 0.16;
            const wl = self.left.a.run(send) + self.left.b.run(send) + self.left.c.run(send);
            const wr = self.right.a.run(send) + self.right.b.run(send) + self.right.c.run(send);
            const k = self.volume * self.volume;
            out[i] = toInt((l + wl * 0.55) * k);
            out[i + 1] = toInt((r + wr * 0.55) * k);
        }
    }

    fn sample(self: *Music, v: *Voice) f32 {
        const dt = 1.0 / @as(f32, Rate);
        v.age += dt;
        v.phase += v.freq * dt;
        if (v.phase >= 1) v.phase -= 1;
        const t = v.age;
        const p = v.phase;
        const rise = @min(1, t * 140);
        switch (v.tone) {
            .felt => {
                const e = @exp(-2.4 * t);
                if (e < 0.004) v.gain = 0;
                return v.gain * rise * (sin(p) * e + 0.30 * sin(2 * p) * e * e + 0.07 * sin(3 * p) * e * e * e);
            },
            .marimba => {
                const e = @exp(-5.0 * t);
                if (e < 0.004) v.gain = 0;
                return v.gain * 1.2 * rise * (sin(p) * e + 0.16 * sin(4 * p) * e * e * e * e);
            },
            .string => {
                const e = @exp(-3.2 * t);
                if (e < 0.004) v.gain = 0;
                return v.gain * rise * (sin(p) * e + 0.42 * sin(2 * p) * e * e + 0.20 * sin(3 * p) * e * e * e + 0.1 * sin(5 * p) * e * e * e * e * e);
            },
            .bell => {
                const e = @exp(-1.6 * t);
                if (e < 0.004) v.gain = 0;
                v.phase2 += v.freq * 2.006 * dt;
                if (v.phase2 >= 1) v.phase2 -= 1;
                return v.gain * 0.85 * rise * (sin(p) * e + 0.22 * sin(v.phase2) * e * e);
            },
            .pad => {
                const in = @min(1, t / 1.1);
                const release = std.math.clamp(1 - (t - v.length) / 1.6, 0, 1);
                if (release == 0) v.gain = 0;
                v.phase2 += v.freq * 1.0043 * dt;
                if (v.phase2 >= 1) v.phase2 -= 1;
                return v.gain * in * in * release * (sin(p) + sin(v.phase2) + 0.34 * sin(2 * p) + 0.12 * sin(3 * v.phase2));
            },
            .bass => {
                const e = @exp(-1.5 * t);
                if (e < 0.004) v.gain = 0;
                return v.gain * @min(1, t * 60) * e * (sin(p) + 0.5 * sin(2 * p) + 0.22 * sin(3 * p));
            },
            .drum => {
                const e = @exp(-14 * t);
                if (e < 0.004) v.gain = 0;
                v.phase += v.freq * 1.2 * e * dt;
                v.low += (self.white() - v.low) * 0.12;
                return v.gain * rise * e * (sin(p) + 0.8 * v.low);
            },
            .brush => {
                const e = @exp(-30 * t);
                if (e < 0.004) v.gain = 0;
                v.low += (self.white() - v.low) * 0.35;
                return v.gain * rise * e * v.low;
            },
        }
    }

    fn white(self: *Music) f32 {
        self.noise = self.noise *% 1664525 +% 1013904223;
        return @as(f32, @floatFromInt(self.noise >> 16)) / 32768.0 - 1;
    }
};

const table: [1025]f32 = blk: {
    @setEvalBranchQuota(20_000);
    var t: [1025]f32 = undefined;
    for (&t, 0..) |*v, i| v.* = @sin(@as(f32, @floatFromInt(i)) / 1024.0 * std.math.tau);
    break :blk t;
};

/// Sinus aus einer Tabelle, x in Umdrehungen
fn sin(x: f32) f32 {
    const f = (x - @floor(x)) * 1024;
    const i: usize = @intFromFloat(f);
    const k = f - @as(f32, @floatFromInt(i));
    return table[@min(i, 1023)] * (1 - k) + table[@min(i + 1, 1024)] * k;
}

fn toInt(x: f32) i16 {
    // Weich begrenzen statt abschneiden
    const y = x / (1 + 0.35 * @abs(x));
    return @intFromFloat(std.math.clamp(y, -1, 1) * 32000);
}

test "Musik laeuft und uebersteuert nicht" {
    for (std.enums.values(Look)) |look| {
        var m: Music = .{ .look = look, .wanted = look };
        var buf: [Rate / 2]i16 = undefined;
        var peak: u32 = 0;
        for (0..80) |_| {
            m.render(&buf);
            for (buf) |s| peak = @max(peak, @abs(@as(i32, s)));
        }
        try std.testing.expect(peak > 3000);
        try std.testing.expect(peak < 31000);
    }
}
