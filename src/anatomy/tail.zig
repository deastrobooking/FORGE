//! Tails: a centre line from a handful of numbers, and a sweep for each kind. One generator makes
//! a lizard's tail, a whip, a fox's brush, a club and a fish's flattened tail; the difference is
//! in the radius, not in the mesh code.
const std = @import("std");
const vec = @import("../math/vector.zig");
const Bezier3 = @import("../curves/bezier.zig").Bezier3;
const Sweep = @import("../surfaces/sweep.zig").Sweep;
const V3 = vec.V3;

pub const TailStyle = enum {
    /// Thick at the root and tapering evenly, a little deeper than wide, with faint rings.
    reptilian,
    /// Thin all the way: a cat's, a rat's, a monkey's.
    whip,
    /// Swelling to a brush and closing to a point: a fox's, a wolf's.
    brush,
    /// A slim shaft with a knob on the end.
    clubbed,
    /// Flattened side to side to swim with.
    finned,
    /// Ringed from end to end: a scorpion's, a machine's.
    segmented,
};

pub const TailParams = struct {
    length: f32 = 1.0,
    /// How far the tail dips just behind the root before it rises, as a share of its length.
    droop: f32 = 0.15,
    /// How far above the root the tip ends, as a share of its length (negative trails on the ground).
    elevation: f32 = 0.3,
    /// How far the tip is carried to the right-hand side: the wag.
    lateral_bend: f32 = 0,
};

/// The centre line of a tail rooted at `basis.o`, running back along the basis's -x.
pub fn tailCurve(basis: vec.Basis, p: TailParams) Bezier3 {
    const long = p.length;
    return .{
        .p0 = basis.o,
        .p1 = basis.point(.{ -long * 0.3, -p.droop * long, p.lateral_bend * long * 0.2 }),
        .p2 = basis.point(.{ -long * 0.72, p.elevation * long * 0.35, p.lateral_bend * long * 0.9 }),
        .p3 = basis.point(.{ -long, p.elevation * long, p.lateral_bend * long * 0.6 }),
    };
}

/// A sweep for a tail of a kind, `thick` at the root.
pub fn tailSweep(style: TailStyle, thick: f32, rows: usize, segments: usize) Sweep {
    var s: Sweep = .{ .rows = rows, .segments = segments, .root_radius = thick, .tip_radius = thick * 0.08 };
    switch (style) {
        .reptilian => {
            s.taper_power = 1.15;
            s.ellipticity = 0.86;
        },
        .whip => {
            s.root_radius = thick * 0.6;
            s.tip_radius = thick * 0.22;
            s.taper_power = 0.9;
        },
        .brush => {
            s.root_radius = thick * 0.62;
            s.tip_radius = thick * 0.06;
            s.taper_power = 0.5;
            s.bulge = thick * 0.75;
            s.bulge_at = 0.62;
        },
        .clubbed => {
            s.root_radius = thick * 0.7;
            s.tip_radius = thick * 0.3;
            s.taper_power = 0.8;
            s.bulge = thick * 0.5;
            s.bulge_at = 0.9;
        },
        .finned => {
            s.taper_power = 1.0;
            s.ellipticity = 0.5;
        },
        .segmented => {
            s.taper_power = 0.9;
            s.tip_radius = thick * 0.3;
            s.rib_count = @floatFromInt(@max(1, (rows - 1) / 2));
            s.rib_strength = 0.14;
        },
    }
    return s;
}

test "tail: the curve leaves the root backwards and ends where its numbers say" {
    const near = std.testing.expectApproxEqAbs;
    const sweepRadius = @import("../surfaces/sweep.zig").sweepRadius;
    const curve = tailCurve(.{ .o = .{ 0, 1, 0 } }, .{ .length = 2, .elevation = 0.5, .lateral_bend = 0.2 });
    try near(@as(f32, 0), vec.length(curve.p0 - V3{ 0, 1, 0 }), 0.0001);
    try near(@as(f32, -2), curve.p3[0], 0.0001);
    try near(@as(f32, 2), curve.p3[1], 0.0001);
    try std.testing.expect(curve.tangent(0)[0] < -0.8);
    // A brush is fattest past its middle; a club at its end; a whip nowhere.
    const brush = tailSweep(.brush, 0.2, 9, 8);
    try std.testing.expect(sweepRadius(brush, 0.62, 0) > sweepRadius(brush, 0, 0) * 1.5);
    const club = tailSweep(.clubbed, 0.2, 9, 8);
    try std.testing.expect(sweepRadius(club, 0.9, 0) > sweepRadius(club, 0.5, 0));
    const whip = tailSweep(.whip, 0.2, 9, 8);
    try std.testing.expect(sweepRadius(whip, 0, 0) <= 0.2 * 0.6 + 0.0001);
    try near(@as(f32, 4), tailSweep(.segmented, 0.2, 9, 8).rib_count, 0.0001);
}
