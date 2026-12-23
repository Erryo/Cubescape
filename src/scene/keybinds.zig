const rl = @import("raylib");
const std = @import("std");
const json = std.json;
const platform = @import("../core/platform.zig");
const Path = "assets/";
const json_suffix = ".json";
pub const BindDict = std.AutoHashMap(KeyName, Bind);
pub const BindList = struct {
    binds: BindDict,
    allocator: std.mem.Allocator,

    pub fn jsonStringify(self: @This(), jws: anytype) !void {
        try jws.beginObject();
        var it = self.binds.iterator();
        while (it.next()) |kv| {
            try jws.objectField(@tagName(kv.key_ptr.*));
            try jws.write(kv.value_ptr.*);
        }
        try jws.endObject();
    }
    pub fn deinit(self: *BindList) void {
        self.binds.deinit();
    }

    pub fn set_bind(self: *BindList, key: KeyName, bind: Bind) !void {
        try self.binds.put(key, bind);
    }

    pub fn init(allocator: std.mem.Allocator) BindList {
        const binds = BindDict.init(allocator);
        return BindList{
            .binds = binds,
            .allocator = allocator,
        };
    }

    /// Speichert die Belegung des Spielers. Die Vorgaben in assets/ bleiben unveraendert.
    pub fn export_json(self: BindList, name: []const u8) !void {
        var writer = std.Io.Writer.Allocating.init(self.allocator);
        defer writer.deinit();

        var stringify = std.json.Stringify{ .options = .{}, .writer = &writer.writer };
        try stringify.write(self);
        platform.save(name, writer.written());
    }

    /// Laedt die Vorgaben und danach, falls vorhanden, die Belegung des Spielers.
    pub fn import_init(name: []const u8, allocator: std.mem.Allocator) !BindList {
        var list = try import_defaults(name, allocator);
        errdefer list.deinit();
        var buf: [4096]u8 = undefined;
        if (platform.load(name, &buf)) |saved| list.merge_json(saved) catch |err|
            std.log.err("gespeicherte Tasten sind kaputt: {}", .{err});
        return list;
    }

    pub fn import_defaults(name: []const u8, allocator: std.mem.Allocator) !BindList {
        const full_path = try std.mem.concatWithSentinel(allocator, u8, &.{ Path, name, json_suffix }, 0);
        defer allocator.free(full_path);
        if (!rl.fileExists(full_path)) return error.FileNotFound;
        const json_data = rl.loadFileText(full_path);
        defer rl.unloadFileText(json_data);

        var list = BindList.init(allocator);
        errdefer list.deinit();

        try list.merge_json(json_data);
        return list;
    }

    fn merge_json(list: *BindList, json_data: []const u8) !void {
        const allocator = list.allocator;
        const parsed = try std.json.parseFromSlice(
            std.json.Value,
            allocator,
            json_data,
            .{},
        );
        defer parsed.deinit();

        if (parsed.value != .object) return error.UnexpectedToken;
        const root: std.StringArrayHashMap(json.Value) = parsed.value.object;
        var it = root.iterator();
        while (it.next()) |kv| {
            const keyname = std.meta.stringToEnum(KeyName, kv.key_ptr.*) orelse {
                std.debug.print("unknown key name:{s}\n", .{kv.key_ptr.*});
                continue;
            };
            const bind_parsed = json.parseFromValue(Bind, allocator, kv.value_ptr.*, .{}) catch {
                std.debug.print("unknown key name:{s}\n", .{kv.key_ptr.*});
                continue;
            };
            defer bind_parsed.deinit();
            const bind = bind_parsed.value;

            try list.set_bind(keyname, bind);
        }
    }

    pub fn check(self: BindList, key: KeyName, detection: DetectionType) bool {
        const bind = self.binds.get(key) orelse return false;
        return bind.check(detection);
    }
};

/// Name einer Taste, wie er im Menue steht.
pub fn keyLabel(bind: ?Bind, buf: []u8) [:0]const u8 {
    const b = bind orelse return "–";
    switch (b) {
        .mousebind => |m| return std.fmt.bufPrintZ(buf, "Maus {s}", .{@tagName(m.key)}) catch "?",
        .keybind => |k| {
            const name: [:0]const u8 = switch (k.key) {
                .up => "Pfeil hoch",
                .down => "Pfeil runter",
                .left => "Pfeil links",
                .right => "Pfeil rechts",
                .space => "Leertaste",
                .enter => "Enter",
                .escape => "Esc",
                .backspace => "Rücktaste",
                .left_shift, .right_shift => "Umschalt",
                .left_control, .right_control => "Strg",
                else => return upper(std.enums.tagName(rl.KeyboardKey, k.key) orelse "?", buf),
            };
            return name;
        },
    }
}

fn upper(name: []const u8, buf: []u8) [:0]const u8 {
    if (name.len + 1 > buf.len) return "?";
    for (name, 0..) |c, i| buf[i] = std.ascii.toUpper(c);
    buf[name.len] = 0;
    return buf[0..name.len :0];
}

pub const KeyName = enum {
    roll_north,
    roll_south,
    roll_east,
    roll_west,
    hide_player,
    go_up,
    go_down,
    to_menu,
    break_block,
    place_block,
    toolbar_zero,
    toolbar_one,
    toolbar_two,
    toolbar_three,
    toolbar_four,
    toolbar_five,
    toolbar_six,
    topdown_view,
    mod_fpv,
    clear_lvl,
    restart,
    free_look,
};

pub const Bind = union(enum) {
    keybind: Keybind,
    mousebind: MouseBind,

    //   pub fn jsonStringify(self: @This(), jws: anytype) !void {
    //       try jws.beginObject();
    //       switch (self) {
    //           .keybind => |b| {
    //               try jws.objectField("keybind");
    //               try jws.write(b);
    //           },
    //           .mousebind => |b| {
    //               try jws.objectField("mousebind");
    //               try jws.write(b);
    //           },
    //       }
    //       try jws.endObject();
    //   }

    pub fn check(self: Bind, detection: DetectionType) bool {
        switch (self) {
            .keybind => |bind| {
                switch (detection) {
                    .isPressed => return rl.isKeyPressed(bind.key),
                    .isDown => return rl.isKeyDown(bind.key),
                    .isUp => return rl.isKeyUp(bind.key),
                    .isReleased => return rl.isKeyReleased(bind.key),
                }
            },
            .mousebind => |bind| {
                switch (detection) {
                    .isPressed => return rl.isMouseButtonPressed(bind.key),
                    .isDown => return rl.isMouseButtonDown(bind.key),
                    .isUp => return rl.isMouseButtonUp(bind.key),
                    .isReleased => return rl.isMouseButtonReleased(bind.key),
                }
            },
        }
    }
};

pub const Keybind = struct {
    key: rl.KeyboardKey,
    //    pub fn jsonStringify(self: @This(), jws: anytype) !void {
    //        try jws.beginObject();
    //        try jws.objectField("key");
    //        try jws.write(@intFromEnum(self.key)); // store as int
    //        try jws.endObject();
    //    }
};
pub const MouseBind = struct {
    key: rl.MouseButton,
    //    pub fn jsonStringify(self: @This(), jws: anytype) !void {
    //        try jws.beginObject();
    //        try jws.objectField("key");
    //        try jws.write(@intFromEnum(self.key)); // store as int
    //        try jws.endObject();
    //    }
};
pub const DetectionType = enum { isPressed, isDown, isReleased, isUp };
