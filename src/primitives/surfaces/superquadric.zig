//! Superquadrics: one volume that runs from a box through a ball to a spindle on two exponents.
//! Skulls, muzzles, shells, hooves, paws, chest plates and mecha armour are all this shape with
//! different numbers.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;
const float = vec.float;

/// `|x|^e` with the sign of `x`.
pub fn signedPow(x: f32, e: f32) f32 {
    const value = std.math.pow(f32, @abs(x), e);
    return if (x < 0.0) -value else value;
}

/// A point on a superellipsoid. `eta` runs from the bottom pole (-pi/2) to the top (pi/2) and
/// `omega` once round. Exponents of one give an ellipsoid; toward zero the shape squares off, and
/// toward two it pinches to an octahedron. `e1` shapes it pole to pole, `e2` round its waist.
pub fn superellipsoid(eta: f32, omega: f32, dimensions: V3, e1: f32, e2: f32) V3 {
    const c = signedPow(@cos(eta), e1);
    return .{
        dimensions[0] * c * signedPow(@cos(omega), e2),
        dimensions[1] * signedPow(@sin(eta), e1),
        dimensions[2] * c * signedPow(@sin(omega), e2),
    };
}

/// Which way the superellipsoid's surface faces at that point.
pub fn superellipsoidNormal(eta: f32, omega: f32, dimensions: V3, e1: f32, e2: f32) V3 {
    const c = signedPow(@cos(eta), 2 - e1);
    const n: V3 = .{
        c * signedPow(@cos(omega), 2 - e2) / dimensions[0],
        signedPow(@sin(eta), 2 - e1) / dimensions[1],
        c * signedPow(@sin(omega), 2 - e2) / dimensions[2],
    };
    if (vec.length(n) < 0.000001) return .{ 0, if (eta < 0) -1 else 1, 0 };
    return vec.unit(n);
}

/// A superellipsoid as rings, in `basis` (its poles on the basis's up axis). `R` is the game's
/// `Rings` type; `rows` and `segments` are held to what it has room for.
pub fn rings(comptime R: type, basis: vec.Basis, radii: V3, e1: f32, e2: f32, rows: usize, segments: usize) R {
    const a = @min(1.9, @max(0.15, e1));
    const b = @min(1.9, @max(0.15, e2));
    var out: R = .{};
    out.rows = @max(3, @min(rows, R.row_capacity));
    out.segments = @max(3, @min(segments, R.segment_capacity));
    for (0..out.rows) |i| {
        const eta = vec.pi * (float(i) / float(out.rows - 1) - 0.5);
        for (0..out.segments) |j| {
            const omega = vec.tau * float(j) / float(out.segments);
            out.position[i][j] = basis.point(superellipsoid(eta, omega, radii, a, b));
            out.normal[i][j] = vec.unit(basis.dir(superellipsoidNormal(eta, omega, radii, a, b)));
        }
    }
    return out;
}

const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;

test "superquadric: a ball at one, a box toward zero and a spindle toward two" {
    const size: V3 = .{ 1, 1, 1 };
    const a = vec.pi / 4.0;
    // On the equator, half way between two axes.
    try near(@as(f32, 1), vec.length(superellipsoid(0, a, size, 1, 1)), 0.0001);
    try expect(vec.length(superellipsoid(0, a, size, 1, 0.3)) > 1.25);
    try expect(vec.length(superellipsoid(0, a, size, 1, 1.9)) < 0.75);
    // Its poles are points whatever the exponents, and its normals are unit length.
    try near(@as(f32, 0), superellipsoid(vec.pi / 2.0, a, size, 0.5, 0.5)[0], 0.001);
    try near(@as(f32, 1), superellipsoidNormal(vec.pi / 2.0, a, size, 0.5, 0.5)[1], 0.0001);
    try near(@as(f32, 1), vec.length(superellipsoidNormal(0.3, 1.1, .{ 0.5, 2, 1 }, 0.6, 1.4)), 0.0001);
    // On a unit ball the normal is the point itself.
    try near(@as(f32, 0), vec.length(superellipsoidNormal(0.3, 1.1, size, 1, 1) - superellipsoid(0.3, 1.1, size, 1, 1)), 0.0001);
}

test "superquadric: rings stay inside their box and close at both poles" {
    const R = @import("rings.zig").Rings(14, 16);
    const skull = rings(R, .{ .o = .{ 0, 2, 0 } }, .{ 0.4, 0.3, 0.35 }, 0.6, 0.6, 8, 10);
    try std.testing.expectEqual(@as(usize, 8), skull.rows);
    for (0..skull.rows) |i| for (0..skull.segments) |j| {
        const p = skull.position[i][j] - V3{ 0, 2, 0 };
        try expect(@abs(p[0]) <= 0.4001 and @abs(p[1]) <= 0.3001 and @abs(p[2]) <= 0.3501);
        try near(@as(f32, 1), vec.length(skull.normal[i][j]), 0.001);
    };
    try near(@as(f32, 1.7), skull.position[0][3][1], 0.0001);
    try near(@as(f32, 2.3), skull.position[7][3][1], 0.0001);
    try std.testing.expectEqual(@as(usize, 14), rings(R, .{}, .{ 1, 1, 1 }, 1, 1, 99, 99).rows);
}
