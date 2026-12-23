/// Norden zeigt von der Kamera weg (-x), Osten nach rechts (-y im Grid).
pub const Direction = enum(u2) {
    north,
    south,
    east,
    west,

    pub fn inv(dir: Direction) Direction {
        return switch (dir) {
            .north => .south,
            .south => .north,
            .east => .west,
            .west => .east,
        };
    }

    /// Schritt im Grid als {x, y}.
    pub fn delta(dir: Direction) [2]i16 {
        return switch (dir) {
            .north => .{ -1, 0 },
            .south => .{ 1, 0 },
            .east => .{ 0, -1 },
            .west => .{ 0, 1 },
        };
    }
};
