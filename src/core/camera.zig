const rl = @import("raylib");
const std = @import("std");

/// Folgt dem Spieler weich. Im freien Modus laesst sich das Level in Ruhe anschauen.
pub const Camera = struct {
    pub const Default_Pitch = std.math.degreesToRadians(50.0);
    pub const Default_Yaw = std.math.degreesToRadians(60.0);
    pub const Top_Pitch = std.math.degreesToRadians(88.0);
    pub const Fovy: f32 = 35;

    camera: rl.Camera3D = .{
        .position = .{ .x = 0, .y = 0, .z = 0 },
        .target = .{ .x = 0, .y = 0, .z = 0 },
        .up = .{ .x = 0, .y = 1, .z = 0 },
        .fovy = Fovy,
        .projection = .perspective,
    },
    target: rl.Vector3 = .{ .x = 0, .y = 0, .z = 0 },
    distance: f32 = 15,
    pitch: f32 = Default_Pitch,
    yaw: f32 = Default_Yaw,
    shake: f32 = 0,
    time: f32 = 0,

    pub const Goal = struct {
        target: rl.Vector3,
        distance: f32,
        pitch: f32 = Default_Pitch,
        yaw: f32 = Default_Yaw,
    };

    pub fn follow(self: *Camera, goal: Goal, dt: f32) void {
        const k = 1 - @exp(-6.5 * dt);
        self.target = .{
            .x = self.target.x + (goal.target.x - self.target.x) * k,
            .y = self.target.y + (goal.target.y - self.target.y) * k,
            .z = self.target.z + (goal.target.z - self.target.z) * k,
        };
        self.distance += (goal.distance - self.distance) * k;
        self.pitch += (goal.pitch - self.pitch) * k;
        self.yaw += (goal.yaw - self.yaw) * k;
        self.time += dt;
        self.shake *= @exp(-9 * dt);
        self.apply();
    }

    pub fn snap(self: *Camera, goal: Goal) void {
        self.target = goal.target;
        self.distance = goal.distance;
        self.pitch = goal.pitch;
        self.yaw = goal.yaw;
        self.shake = 0;
        self.apply();
    }

    fn apply(self: *Camera) void {
        const flat = self.distance * @cos(self.pitch);
        var t = self.target;
        t.y += self.shake * @sin(self.time * 70);
        t.x += self.shake * @sin(self.time * 53);
        self.camera.target = t;
        self.camera.position = .{
            .x = t.x + flat * @sin(self.yaw),
            .y = t.y + self.distance * @sin(self.pitch),
            .z = t.z + flat * @cos(self.yaw),
        };
    }

    /// Abstand, bei dem `span` Felder ins Bild passen, egal ob Hoch- oder Querformat.
    pub fn fit(span_w: f32, span_h: f32, aspect: f32) f32 {
        const t = @tan(std.math.degreesToRadians(Fovy) / 2);
        return @max(span_h / (2 * t), span_w / (2 * t * aspect));
    }

    pub fn direction(self: *const Camera) rl.Vector3 {
        return self.camera.target.subtract(self.camera.position).normalize();
    }
};
