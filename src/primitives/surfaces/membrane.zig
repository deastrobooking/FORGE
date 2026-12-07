//! Membranes: the skin stretched between two finger bones of a wing, a fin between its rays, a
//! frill, a web between toes. The skin sags in its middle and holds to both bones, and its
//! trailing edge can be drawn back into a scallop.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;
const float = vec.float;

/// A point on the skin between two curves, `u` of the way from `a` to `b` and `v` of the way out
/// along them. It hangs `sag` along `normal` in its middle and not at all along its edges.
pub fn membranePoint(a: anytype, b: anytype, normal: V3, u: f32, v: f32, sag: f32) V3 {
    const displacement = sag * @sin(vec.pi * u) * @sin(vec.pi * v);
    return vec.mix(a.evaluate(v), b.evaluate(v), u) + vec.scale(normal, displacement);
}

pub const Membrane = struct {
    /// Strips out along the bones, and panels across between them.
    rows: usize = 4,
    cols: usize = 3,
    sag: f32 = 0.1,
    /// How far the trailing edge is drawn back between the two tips, as a share of the bones'
    /// length: the scallop of a bat's wing.
    scallop: f32 = 0.18,
};

pub const max_rows = 8;
pub const max_cols = 6;

/// A membrane cut into panels: `points[row][col]`, row zero at the roots of the two bones and
/// column zero along the first of them.
pub const Patch = struct {
    points: [max_rows + 1][max_cols + 1]V3 = undefined,
    rows: usize = 0,
    cols: usize = 0,

    /// Which way a panel faces, by the right-hand rule from the first bone to the second.
    pub fn facing(self: *const Patch, row: usize, col: usize) V3 {
        const p = &self.points;
        return vec.unit(vec.cross(p[row + 1][col + 1] - p[row][col], p[row][col + 1] - p[row + 1][col]));
    }
};

/// Cut the skin between bones `a` and `b` (anything with `evaluate(t)`) into panels.
pub fn patch(a: anytype, b: anytype, normal: V3, m: Membrane) Patch {
    var out: Patch = .{ .rows = @max(1, @min(m.rows, max_rows)), .cols = @max(1, @min(m.cols, max_cols)) };
    for (0..out.rows + 1) |i| {
        const v = float(i) / float(out.rows);
        for (0..out.cols + 1) |j| {
            const u = float(j) / float(out.cols);
            // Short of the tips in the middle of the trailing edge, all the way out at both bones.
            const reach = v * (1 - m.scallop * @sin(vec.pi * u) * v);
            out.points[i][j] = membranePoint(a, b, normal, u, reach, m.sag);
        }
    }
    return out;
}

const near = std.testing.expectApproxEqAbs;

const Line = struct {
    from: V3,
    to: V3,
    pub fn evaluate(self: Line, t: f32) V3 {
        return vec.mix(self.from, self.to, t);
    }
};

test "membrane: the skin sags in its middle and holds to both bones and both ends" {
    const a: Line = .{ .from = .{ 0, 0, 0 }, .to = .{ 2, 0, 0 } };
    const b: Line = .{ .from = .{ 0, 0, 1 }, .to = .{ 2, 0, 1 } };
    const down: V3 = .{ 0, -1, 0 };
    try near(@as(f32, -0.3), membranePoint(a, b, down, 0.5, 0.5, 0.3)[1], 0.0001);
    for ([_]f32{ 0, 0.25, 0.5, 1 }) |x| {
        try near(@as(f32, 0), membranePoint(a, b, down, 0, x, 0.3)[1], 0.0001);
        try near(@as(f32, 0), membranePoint(a, b, down, 1, x, 0.3)[1], 0.0001);
        try near(@as(f32, 0), membranePoint(a, b, down, x, 0, 0.3)[1], 0.0001);
        try near(@as(f32, 0), membranePoint(a, b, down, x, 1, 0.3)[1], 0.0001);
    }
}

test "membrane: a patch reaches both tips and scallops between them" {
    const a: Line = .{ .from = .{ 0, 0, 0 }, .to = .{ 2, 0, 0 } };
    const b: Line = .{ .from = .{ 0, 0, 1 }, .to = .{ 2, 0, 1 } };
    const skin = patch(a, b, .{ 0, -1, 0 }, .{ .rows = 4, .cols = 4, .sag = 0, .scallop = 0.25 });
    try std.testing.expectEqual(@as(usize, 4), skin.rows);
    try near(@as(f32, 2), skin.points[4][0][0], 0.0001);
    try near(@as(f32, 2), skin.points[4][4][0], 0.0001);
    try near(@as(f32, 1.5), skin.points[4][2][0], 0.0001);
    try near(@as(f32, 1), @abs(skin.facing(1, 1)[1]), 0.0001);
    // Asking for more panels than there is room for is held to the room.
    try std.testing.expectEqual(@as(usize, max_rows), patch(a, b, .{ 0, 1, 0 }, .{ .rows = 99, .cols = 99 }).rows);
}
