//! A baked height field: a rectangle of samples a landscape is worked out into once, so that
//! everything after (drawing, footing, where things may stand) is a lookup. The caller owns the
//! memory, so this serves a static buffer as well as an allocated one.
const std = @import("std");

pub const Grid = struct {
    cells: []f32,
    columns: usize,
    rows: usize,

    pub fn init(cells: []f32, columns: usize, rows: usize) Grid {
        std.debug.assert(cells.len >= columns * rows and columns >= 2 and rows >= 2);
        return .{ .cells = cells, .columns = columns, .rows = rows };
    }

    pub fn at(self: Grid, x: usize, z: usize) f32 {
        return self.cells[@min(z, self.rows - 1) * self.columns + @min(x, self.columns - 1)];
    }

    pub fn set(self: Grid, x: usize, z: usize, height: f32) void {
        self.cells[z * self.columns + x] = height;
    }

    /// The height at `u`, `v` in 0..1 across the field, between its four nearest samples.
    pub fn sample(self: Grid, u: f32, v: f32) f32 {
        const gx = @min(1, @max(0, u)) * @as(f32, @floatFromInt(self.columns - 1));
        const gz = @min(1, @max(0, v)) * @as(f32, @floatFromInt(self.rows - 1));
        const x: usize = @min(self.columns - 2, @as(usize, @intFromFloat(gx)));
        const z: usize = @min(self.rows - 2, @as(usize, @intFromFloat(gz)));
        const fx = gx - @as(f32, @floatFromInt(x));
        const fz = gz - @as(f32, @floatFromInt(z));
        const a = self.at(x, z) + (self.at(x + 1, z) - self.at(x, z)) * fx;
        const b = self.at(x, z + 1) + (self.at(x + 1, z + 1) - self.at(x, z + 1)) * fx;
        return a + (b - a) * fz;
    }

    /// How steep the ground is at a sample, as rise over run, for a spacing of `cell` between samples.
    pub fn slope(self: Grid, x: usize, z: usize, cell: f32) f32 {
        const dx = self.at(x + 1, z) - self.at(x -| 1, z);
        const dz = self.at(x, z + 1) - self.at(x, z -| 1);
        return @sqrt(dx * dx + dz * dz) / (2 * cell);
    }

    pub fn range(self: Grid) [2]f32 {
        var low = self.cells[0];
        var high = low;
        for (self.cells[0 .. self.columns * self.rows]) |h| {
            low = @min(low, h);
            high = @max(high, h);
        }
        return .{ low, high };
    }

    /// Fill every sample from a function of its place in 0..1 across the field.
    pub fn bake(self: Grid, context: anytype, comptime height: fn (@TypeOf(context), f32, f32) f32) void {
        for (0..self.rows) |z| for (0..self.columns) |x| {
            const u = @as(f32, @floatFromInt(x)) / @as(f32, @floatFromInt(self.columns - 1));
            const v = @as(f32, @floatFromInt(z)) / @as(f32, @floatFromInt(self.rows - 1));
            self.set(x, z, height(context, u, v));
        };
    }
};

test "a baked grid returns its samples and blends between them" {
    var cells: [9]f32 = undefined;
    const grid: Grid = .init(&cells, 3, 3);
    const Ramp = struct {
        fn height(scale: f32, u: f32, v: f32) f32 {
            return scale * (u + 2 * v);
        }
    };
    grid.bake(@as(f32, 10), Ramp.height);
    try std.testing.expectEqual(@as(f32, 0), grid.at(0, 0));
    try std.testing.expectEqual(@as(f32, 30), grid.at(2, 2));
    try std.testing.expectApproxEqAbs(@as(f32, 7.5), grid.sample(0.25, 0.25), 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 2), grid.slope(1, 1, 5), 0.4);
    try std.testing.expectEqual([2]f32{ 0, 30 }, grid.range());
}
