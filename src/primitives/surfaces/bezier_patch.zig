//! Bezier patches: a surface pulled into shape by a grid of control points, the way a Bezier
//! curve is by a row of them. Four by four is the bicubic patch of a chest plate or a visor; six
//! by six, the biquintic, has room for a crease and a flare in one panel. Moving a control point
//! reshapes the panel without touching its mathematics. A patch has `at` and `normal`, so it fills
//! a `Sheet` (`sheet.sample`), and several patches that share an edge row make a larger skin.
const std = @import("std");
const vec = @import("../math/vector.zig");
const bezier = @import("../curves/bezier.zig");
const V3 = vec.V3;
const deCasteljau = bezier.deCasteljau;

/// A patch on `across` by `along` control points. `points[i][j]`: `i` steps across with `u`, `j`
/// along with `v`, and the corners of the grid are the corners of the patch.
pub fn BezierPatch(comptime across: usize, comptime along: usize) type {
    if (across < 2 or along < 2) @compileError("a patch needs at least two control points each way");
    return struct {
        const Self = @This();

        points: [across][along]V3,

        pub fn at(self: Self, u: f32, v: f32) V3 {
            var line: [across]V3 = undefined;
            for (&line, self.points) |*point, row| point.* = deCasteljau(row, v);
            return deCasteljau(line, u);
        }

        /// How the surface moves as `u` grows.
        pub fn du(self: Self, u: f32, v: f32) V3 {
            var line: [across]V3 = undefined;
            for (&line, self.points) |*point, row| point.* = deCasteljau(row, v);
            return (bezier.Bezier(across){ .points = line }).derivative(u);
        }

        /// How the surface moves as `v` grows.
        pub fn dv(self: Self, u: f32, v: f32) V3 {
            var line: [across]V3 = undefined;
            for (&line, self.points) |*point, row| point.* = (bezier.Bezier(along){ .points = row }).derivative(v);
            return deCasteljau(line, u);
        }

        /// Which way the patch faces: exact, from its two slopes. Zero where they line up (a
        /// corner whose control points have been gathered into one).
        pub fn normal(self: Self, u: f32, v: f32) V3 {
            return vec.unit(vec.cross(self.dv(u, v), self.du(u, v)));
        }
    };
}

const near = std.testing.expectApproxEqAbs;

/// A bicubic armour panel three units square, flat at its rim and raised in the middle.
fn panel() BezierPatch(4, 4) {
    var out: BezierPatch(4, 4) = .{ .points = undefined };
    const rise = [4][4]f32{ .{ 0, 0.2, 0.2, 0 }, .{ 0.3, 1.2, 1.2, 0.3 }, .{ 0.3, 1.2, 1.2, 0.3 }, .{ 0, 0.2, 0.2, 0 } };
    for (0..4) |i| for (0..4) |j| {
        out.points[i][j] = .{ vec.float(i) - 1.5, rise[i][j], vec.float(j) - 1.5 };
    };
    return out;
}

test "bezier patch: a panel keeps its corners, rises in the middle and faces out of its bulge" {
    const plate = panel();
    try near(@as(f32, 0), vec.length(plate.at(0, 0) - V3{ -1.5, 0, -1.5 }), 0.0001);
    try near(@as(f32, 0), vec.length(plate.at(1, 1) - V3{ 1.5, 0, 1.5 }), 0.0001);
    try near(@as(f32, 0), vec.length(plate.at(1, 0) - V3{ 1.5, 0, -1.5 }), 0.0001);
    // The middle: 9/16 of the inner height, 3/16 of the two edge heights and none of the corners'.
    const middle = plate.at(0.5, 0.5);
    try near(@as(f32, 0), middle[0], 0.0001);
    try near(@as(f32, (36.0 * 1.2 + 12.0 * 0.3 + 12.0 * 0.2) / 64.0), middle[1], 0.0001);
    try near(@as(f32, 1), plate.normal(0.5, 0.5)[1], 0.0001);
    // Toward the +x edge the plate falls away, so it faces partly along +x.
    try std.testing.expect(plate.normal(0.9, 0.5)[0] > 0.2);
    try std.testing.expect(plate.normal(0.1, 0.5)[0] < -0.2);
}

test "bezier patch: its slopes are the slopes of the surface, and it fills a sheet" {
    const plate = panel();
    const e: f32 = 0.001;
    for ([_][2]f32{ .{ 0.3, 0.6 }, .{ 0.8, 0.2 }, .{ 0.5, 0.5 } }) |uv| {
        const u = uv[0];
        const v = uv[1];
        const measured_u = vec.scale(plate.at(u + e, v) - plate.at(u - e, v), 0.5 / e);
        const measured_v = vec.scale(plate.at(u, v + e) - plate.at(u, v - e), 0.5 / e);
        try near(@as(f32, 0), vec.length(plate.du(u, v) - measured_u), 0.01);
        try near(@as(f32, 0), vec.length(plate.dv(u, v) - measured_v), 0.01);
    }
    const sheet = @import("sheet.zig");
    const skin = sheet.sample(sheet.Sheet(12, 12), plate, 9, 9);
    try near(@as(f32, 0), vec.length(skin.position[4][4] - plate.at(0.5, 0.5)), 0.0001);
    try near(@as(f32, 1), skin.normal[4][4][1], 0.0001);
    for (0..skin.rows) |i| for (0..skin.cols) |j| {
        try near(@as(f32, 1), vec.length(skin.normal[i][j]), 0.001);
        try std.testing.expect(skin.normal[i][j][1] > 0);
    };
    // A flat two-by-three patch is the plane through its points.
    const flat: BezierPatch(2, 3) = .{ .points = .{ .{ .{ 0, 0, 0 }, .{ 0, 0, 1 }, .{ 0, 0, 2 } }, .{ .{ 4, 0, 0 }, .{ 4, 0, 1 }, .{ 4, 0, 2 } } } };
    try near(@as(f32, 0), vec.length(flat.at(0.25, 0.5) - V3{ 1, 0, 1 }), 0.0001);
    try near(@as(f32, 1), flat.normal(0.25, 0.5)[1], 0.0001);
}
