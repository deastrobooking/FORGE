//! Horns, tusks, claws and teeth: one tapered spike on a curve. `hornCurve` bends a Bezier back
//! and out from the skull; `curl` winds a ram's horn round a spiral; `hornSweep` gives either its
//! thickness and its growth rings.
const std = @import("std");
const vec = @import("../math/vector.zig");
const Bezier3 = @import("../curves/bezier.zig").Bezier3;
const Spiral = @import("../curves/spiral.zig").Spiral;
const Sweep = @import("../surfaces/sweep.zig").Sweep;
const V3 = vec.V3;

pub const HornParams = struct {
    length: f32 = 0.6,
    base_radius: f32 = 0.1,
    /// How far the tip hooks round from the way the horn sets off, as a share of its length.
    curvature: f32 = 0.5,
    /// Rings of growth along it. None gives a smooth tusk or claw.
    growth_rings: u8 = 0,
    /// How blunt it is: below one keeps it thick to near the tip.
    taper_power: f32 = 0.75,
    /// Turns of twist along it, for a spiralled horn. Pair it with `ridges`.
    twist: f32 = 0,
    ridges: u32 = 0,
};

/// A horn rooted at `basis.o`. It sets off along `rise` (in the basis's own axes) and hooks toward
/// `hook` as it goes. Its length is in the basis's units, so a scaled basis scales the horn.
pub fn hornCurve(basis: vec.Basis, rise: V3, hook: V3, p: HornParams) Bezier3 {
    const up = vec.unit(rise);
    const over = vec.unit(hook);
    const long = p.length;
    return .{
        .p0 = basis.o,
        .p1 = basis.point(vec.scale(up, long * 0.38)),
        .p2 = basis.point(vec.scale(up, long * 0.72) + vec.scale(over, long * p.curvature * 0.35)),
        .p3 = basis.point(vec.scale(up, long * (0.95 - 0.25 * p.curvature)) + vec.scale(over, long * p.curvature)),
    };
}

/// A ram's horn: out of the skull at `basis.o` and round. `basis.y` is the axis it winds about
/// (out to the side of the head), `basis.z` the way it first leaves the skull, and it curls over
/// toward `-basis.x`: give a basis with z back and x up and it goes back, down and forward again.
pub fn curl(basis: vec.Basis, size: f32, turns: f32) Spiral {
    return .{ .basis = basis, .initial_radius = size * 0.45, .expansion = 0.45, .turns = turns, .height = size * 0.55 };
}

/// The sweep for a horn. A ringed one takes two rows to a ring, so its rings are capped by `rows`.
pub fn hornSweep(p: HornParams, rows: usize, segments: usize) Sweep {
    const most = (rows - 1) / 2;
    const rings: usize = @min(p.growth_rings, most);
    return .{
        .rows = if (rings > 0) rings * 2 + 1 else rows,
        .segments = segments,
        .root_radius = p.base_radius,
        .tip_radius = p.base_radius * 0.06,
        .taper_power = p.taper_power,
        .rib_count = @floatFromInt(rings),
        .rib_strength = if (rings > 0) 0.13 else 0,
        .twist = p.twist * vec.tau,
        .ridges = p.ridges,
        .ridge_strength = if (p.ridges > 0) 0.14 else 0,
    };
}

test "horn: it sets off along its rise and hooks over, and its rings fit its rows" {
    const near = std.testing.expectApproxEqAbs;
    const horn = hornCurve(.{ .o = .{ 0, 2, 0 } }, .{ 0, 1, 0 }, .{ -1, 0, 0 }, .{ .length = 1, .curvature = 0.6 });
    try near(@as(f32, 1), horn.tangent(0)[1], 0.0001);
    try near(@as(f32, -0.6), horn.p3[0], 0.0001);
    try std.testing.expect(horn.p3[1] > 2.7 and horn.p3[1] < 2.9);
    const ringed = hornSweep(.{ .growth_rings = 12 }, 13, 8);
    try near(@as(f32, 6), ringed.rib_count, 0.0001);
    try std.testing.expectEqual(@as(usize, 13), ringed.rows);
    const smooth = hornSweep(.{}, 7, 6);
    try near(@as(f32, 0), smooth.rib_strength, 0.0001);
    try std.testing.expectEqual(@as(usize, 7), smooth.rows);
    const ram = curl(.{}, 0.4, 1.1);
    try std.testing.expect(vec.length(ram.evaluate(1) - ram.evaluate(0)) > 0.2);
}
