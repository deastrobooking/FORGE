//! Deformers: shapes made by bending shapes the kit already has. A taper narrows a column toward
//! its top, a bend leans a horn or a blade, a shear rakes a fin, and a lattice lets a handful of
//! control points push a whole model about. A deformer is anything with `apply(point)`; `apply`
//! here runs one over a forged surface (rings or a sheet) and turns the normals with it.
//!
//! Deformers work in the shape's own space, before a `Basis` places it: up is y, forward x and
//! right z. Their polynomials list coefficients lowest power first, and behave best on a shape
//! about one unit tall.
const std = @import("std");
const vec = @import("../math/vector.zig");
const poly = @import("../math/polynomial.zig");
const deCasteljau = @import("../curves/bezier.zig").deCasteljau;
const V3 = vec.V3;

/// Widen or narrow a shape by its height: x and z are multiplied by `scale` at y.
/// `.{ 1, 0.2, -0.3, 0.1 }` is 1 + 0.2y - 0.3y^2 + 0.1y^3. Legs, boots, columns, trunks, handles.
pub const Taper = struct {
    scale: []const f32,

    pub fn apply(self: Taper, p: V3) V3 {
        const s = poly.horner(f32, self.scale, p[1]);
        return .{ p[0] * s, p[1], p[2] * s };
    }
};

/// Lean a shape by its height: it slides `forward` (along x) and to the `right` (along z) by a
/// polynomial of y. `.{ 0, 0, 0.5 }` is a curve that starts upright. Horns, tails, fins, blades.
pub const Bend = struct {
    forward: []const f32 = &.{},
    right: []const f32 = &.{},

    pub fn apply(self: Bend, p: V3) V3 {
        return .{ p[0] + poly.horner(f32, self.forward, p[1]), p[1], p[2] + poly.horner(f32, self.right, p[1]) };
    }
};

/// Rake a shape sideways: it slides forward (along x) by a polynomial of how far to the right (z)
/// a point is. A swept wing, a raked fin, a silhouette no straight shear gives.
pub const Shear = struct {
    slide: []const f32,

    pub fn apply(self: Shear, p: V3) V3 {
        return .{ p[0] + poly.horner(f32, self.slide, p[2]), p[1], p[2] };
    }
};

/// A box of control points, `nx` by `ny` by `nz`, that carries everything inside it along when
/// they move (free-form deformation). Start from `init`, which changes nothing, then move points.
/// Two each way only stretches and skews; three or four each way bulge and pinch.
pub fn Lattice(comptime nx: usize, comptime ny: usize, comptime nz: usize) type {
    if (nx < 2 or ny < 2 or nz < 2) @compileError("a lattice needs at least two control points each way");
    return struct {
        const Self = @This();

        min: V3,
        max: V3,
        /// `points[i][j][k]`: `i` steps along x, `j` along y, `k` along z.
        points: [nx][ny][nz]V3,

        /// The lattice over the box from `min` to `max` with its points evenly spread, which
        /// leaves every point where it is.
        pub fn init(min: V3, max: V3) Self {
            var out: Self = .{ .min = min, .max = max, .points = undefined };
            for (0..nx) |i| for (0..ny) |j| for (0..nz) |k| {
                const share: V3 = .{ vec.float(i) / vec.float(nx - 1), vec.float(j) / vec.float(ny - 1), vec.float(k) / vec.float(nz - 1) };
                out.points[i][j][k] = min + (max - min) * share;
            };
            return out;
        }

        /// Where the lattice carries `p`. Points outside the box follow the same polynomial, so
        /// keep the model inside it.
        pub fn apply(self: Self, p: V3) V3 {
            const t = (p - self.min) / (self.max - self.min);
            var slabs: [nx]V3 = undefined;
            for (&slabs, self.points) |*slab, sheet| {
                var lines: [ny]V3 = undefined;
                for (&lines, sheet) |*line, row| line.* = deCasteljau(row, t[2]);
                slab.* = deCasteljau(lines, t[1]);
            }
            return deCasteljau(slabs, t[0]);
        }
    };
}

/// Where a normal `n` at `p` points once `deformer` has moved the surface. Measured from how the
/// deformer carries the points just round `p`, so it works for any deformer.
pub fn normal(deformer: anytype, p: V3, n: V3) V3 {
    const h = 0.001 * (1 + vec.length(p));
    // Two directions lying in the surface, a third of the way round from each other and from `n`.
    const off: V3 = if (@abs(n[1]) < 0.9) .{ 0, 1, 0 } else .{ 1, 0, 0 };
    const a = vec.unit(vec.cross(off, n));
    const b = vec.cross(n, a);
    const moved_a = deformer.apply(p + vec.scale(a, h)) - deformer.apply(p - vec.scale(a, h));
    const moved_b = deformer.apply(p + vec.scale(b, h)) - deformer.apply(p - vec.scale(b, h));
    const moved_n = deformer.apply(p + vec.scale(n, h)) - deformer.apply(p - vec.scale(n, h));
    var out = vec.cross(moved_a, moved_b);
    // A deformer that turns the shape inside out (a negative scale) still leaves outside outside.
    if (vec.dot(out, moved_n) < 0) out = -out;
    out = vec.unit(out);
    return if (vec.length(out) > 0.5) out else n;
}

/// Run `deformer` over a forged surface in place: `surface` points to rings or to a sheet. Its
/// points move and its normals turn with them. A `Tube` or `Body` keeps the frames it was made
/// with, so stand parts on its skin first, or measure them from the deformed points.
pub fn apply(deformer: anytype, surface: anytype) void {
    const Surface = @typeInfo(@TypeOf(surface)).pointer.child;
    const round = if (@hasField(Surface, "segments")) surface.segments else surface.cols;
    for (0..surface.rows) |i| for (0..round) |j| {
        const p = surface.position[i][j];
        surface.normal[i][j] = normal(deformer, p, surface.normal[i][j]);
        surface.position[i][j] = deformer.apply(p);
    };
}

const near = std.testing.expectApproxEqAbs;

test "deform: taper, bend and shear move a point by their polynomials" {
    const taper: Taper = .{ .scale = &.{ 1, 0.2, -0.3, 0.1 } };
    // At y = 2: 1 + 0.4 - 1.2 + 0.8 = 1.
    try near(@as(f32, 0), vec.length(taper.apply(.{ 3, 2, -1 }) - V3{ 3, 2, -1 }), 0.0001);
    // At y = 1 it is 1 exactly too, and at y = -1, 1 - 0.2 - 0.3 - 0.1 = 0.4.
    try near(@as(f32, 1.2), taper.apply(.{ 3, -1, -1 })[0], 0.0001);
    try near(@as(f32, -0.4), taper.apply(.{ 3, -1, -1 })[2], 0.0001);
    const bend: Bend = .{ .forward = &.{ 0, 0, 0.5, 0.25 } };
    try near(@as(f32, 1 + 0.5 * 4 + 0.25 * 8), bend.apply(.{ 1, 2, 7 })[0], 0.0001);
    try near(@as(f32, 7), bend.apply(.{ 1, 2, 7 })[2], 0.0001);
    try near(@as(f32, 1), bend.apply(.{ 1, 0, 7 })[0], 0.0001);
    const shear: Shear = .{ .slide = &.{ 0, 0, -0.5 } };
    try near(@as(f32, 1 - 0.5 * 9), shear.apply(.{ 1, 2, 3 })[0], 0.0001);
    try near(@as(f32, 2), shear.apply(.{ 1, 2, 3 })[1], 0.0001);
}

test "deform: a lattice at rest moves nothing, and one moved point carries its neighbourhood" {
    var cage = Lattice(3, 3, 3).init(.{ -1, 0, -1 }, .{ 1, 2, 1 });
    for ([_]V3{ .{ 0, 1, 0 }, .{ -0.7, 0.2, 0.9 }, .{ 1, 2, 1 }, .{ -1, 0, -1 } }) |p| {
        try near(@as(f32, 0), vec.length(cage.apply(p) - p), 0.0001);
    }
    // Lift the middle of the top face by one: the top's centre rises a quarter (its share of that
    // point), its corners stay, and the floor does not move at all.
    cage.points[1][2][1][1] += 1;
    try near(@as(f32, 2.25), cage.apply(.{ 0, 2, 0 })[1], 0.0001);
    try near(@as(f32, 2), cage.apply(.{ 1, 2, 1 })[1], 0.0001);
    try near(@as(f32, 0), cage.apply(.{ 0, 0, 0 })[1], 0.0001);
    try std.testing.expect(cage.apply(.{ 0, 1, 0 })[1] > 1.05);
}

test "deform: a tapered ball narrows toward its top and its normals lean with its skin" {
    const superquadric = @import("superquadric.zig");
    const Rings = @import("rings.zig").Rings(14, 16);
    var ball = superquadric.rings(Rings, .{}, .{ 1, 1, 1 }, 1, 1, 9, 12);
    const before = ball;
    // Half as wide at the top (y = 1) as at the bottom (y = -1).
    const taper: Taper = .{ .scale = &.{ 0.75, -0.25 } };
    apply(taper, &ball);
    // The waist (row 4, y = 0) is three quarters as wide, and no point has changed height.
    try near(@as(f32, 0.75), ball.position[4][0][0], 0.0001);
    for (0..ball.rows) |i| for (0..ball.segments) |j| {
        try near(before.position[i][j][1], ball.position[i][j][1], 0.0001);
        try near(@as(f32, 1), vec.length(ball.normal[i][j]), 0.001);
    };
    // A cone's side faces a little upward: the waist's normal has tipped up from level.
    try near(@as(f32, 0), before.normal[4][0][1], 0.0001);
    try std.testing.expect(ball.normal[4][0][1] > 0.2 and ball.normal[4][0][0] > 0.9);
    // The exact normal there: the skin runs along (-0.25, 1, 0) and round, so it faces (1, 0.25, 0).
    try near(@as(f32, 1.0 / @sqrt(1.0 + 0.0625)), ball.normal[4][0][0], 0.005);
}

test "deform: a sheet bends as rings do, and a mirror keeps its outside outside" {
    const sheet = @import("sheet.zig");
    const Flat = struct {
        pub fn at(_: @This(), u: f32, v: f32) V3 {
            return .{ u, v, 0 };
        }
    };
    // A wall standing in the x-y plane; `Sheet` faces it along -z here (from v to u).
    var wall = sheet.sample(sheet.Sheet(6, 6), Flat{}, 5, 5);
    try near(@as(f32, -1), wall.normal[2][2][2], 0.0001);
    const bend: Bend = .{ .right = &.{ 0, 0, 1 } };
    apply(bend, &wall);
    // z = y^2: at the top (y = 1) the wall leans a slope of two, so it faces (0, 2, -1) / sqrt 5.
    try near(@as(f32, 1), wall.position[4][2][2], 0.0001);
    try near(@as(f32, 2.0 / @sqrt(5.0)), wall.normal[4][2][1], 0.01);
    try near(@as(f32, -1.0 / @sqrt(5.0)), wall.normal[4][2][2], 0.01);
    const Mirror = struct {
        pub fn apply(_: @This(), p: V3) V3 {
            return .{ -p[0], p[1], p[2] };
        }
    };
    try near(@as(f32, -1), normal(Mirror{}, .{ 1, 0, 0 }, .{ 1, 0, 0 })[0], 0.0001);
    try near(@as(f32, 1), normal(Mirror{}, .{ 1, 0, 0 }, .{ 0, 1, 0 })[1], 0.0001);
}
