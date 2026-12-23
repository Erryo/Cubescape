const std = @import("std");

/// Effekte, die auf dem Boden liegen und auf eine Seite des Spielsteins geklebt werden.
pub const Effect = enum(u8) {
    none,
    /// Nach dem Umkippen 2 Felder weiter, ueberspringt also eins.
    dash,
    /// Diese Seite darf auf Waende und Barrieren kippen.
    portal,
    /// Permanente Ruestung gegen Spikes.
    armor,
    /// Einmalige Ruestung, zerbricht beim ersten Spike.
    armor_once,
};

/// Ein Feld im Level. Der Name jeder Variante ist gleichzeitig der Name in der Leveldatei.
/// Bewegliche Steine sind kein Block, sondern liegen als `Mover` ueber dem Grid (siehe level.zig).
pub const Block = union(enum) {
    empty,
    simple,
    wall,
    spikes,
    /// Schwacher Boden: verschwindet, nachdem man ihn verlassen hat.
    weak,
    /// Verwirrungsstein: sieht aus wie `simple`, bis man darauf getreten ist.
    confusion,
    checkpoint,
    /// Eis: liegt der Stein ganz darauf, rutscht er in Kipprichtung weiter.
    ice,
    /// Schalter: jedes Mal, wenn der Stein darauf landet, wechseln alle Bruecken.
    button,
    /// Bruecke, die am Anfang da ist
    bridge_on,
    /// Bruecke, die am Anfang fehlt
    bridge_off,
    effect: Effect,

    /// Typname fuer die Leveldatei.
    pub fn name(self: Block) []const u8 {
        return switch (self) {
            .effect => |e| @tagName(e),
            else => @tagName(self),
        };
    }

    pub fn fromName(text: []const u8) ?Block {
        if (std.meta.stringToEnum(Effect, text)) |e| {
            if (e != .none) return .{ .effect = e };
        }
        const tag = std.meta.stringToEnum(std.meta.Tag(Block), text) orelse return null;
        return switch (tag) {
            .effect => null,
            inline else => |t| @unionInit(Block, @tagName(t), {}),
        };
    }
};

test "Blocknamen gehen hin und zurueck" {
    const all = [_]Block{ .simple, .wall, .spikes, .weak, .confusion, .checkpoint, .ice, .button, .bridge_off, .{ .effect = .dash }, .{ .effect = .armor_once } };
    for (all) |b| try std.testing.expectEqual(b, Block.fromName(b.name()).?);
    try std.testing.expectEqual(null, Block.fromName("quatsch"));
}
