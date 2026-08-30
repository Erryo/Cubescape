const std = @import("std");
const model_suffix = ".obj";
const ModelPath = "assets/models/";

pub const Block = union(enum) {
    pub const Blender_Unit_2_Raylib_Unit = 0.50;
    ground: GroundBlock,
    spawn: SpawnBlock,
    end: EndBlock,
    wall: WallBlock,

    pub fn t1(self: Block) void {
        if (self == .wall) {}
    }
    //    pub const BlockID = enum {
    //        empty,
    //        simple,
    //        green,
    //        blue,
    //        red,
    //        wall,
    //        spawn_point,
    //        pub fn get_path(self: BlockID, allocator: std.mem.Allocator) ![]u8 {
    //            const name = @tagName(self);
    //            const full_path = try std.mem.concat(allocator, u8, &[_][]const u8{ ModelPath, name, model_suffix });
    //            return full_path;
    //        }
    //    };
    //
    //    pub const enum_fields = [_]BlockID{
    //        .empty,
    //        .simple,
    //        .green,
    //        .blue,
    //        .red,
    //        .spawn_point,
    //        .wall,
    //    };
};

pub const GroundBlock = struct {};
pub const SpawnBlock = struct {};
pub const EndBlock = struct {};
pub const WallBlock = struct {};

// Block
// - type
// - union
// - each type own struct
