//! Jointed limbs: where the knee and the hock (or the elbow and the wrist) lie between a hip and
//! a foot that the game has already placed. A beast's hind leg folds forward at the knee and back
//! at the hock; its fore leg does the opposite, less sharply; a person's or a bear's has one bend.
//! The joints come back as points for a `Path`, with a `Sweep` that puts the muscle where it
//! belongs.
const std = @import("std");
const vec = @import("../math/vector.zig");
const Sweep = @import("../surfaces/sweep.zig").Sweep;
const V3 = vec.V3;

pub const Stance = enum {
    /// One bend: an arm, a person's leg, a bear's.
    plantigrade,
    /// Two bends, walking on the toes: a dog's or a cat's hind leg, a raptor's.
    digitigrade,
    /// Two shallow bends the other way round: a beast's fore leg.
    foreleg,
};

pub const Limb = struct {
    points: [4]V3,
    count: usize,

    pub fn slice(self: *const Limb) []const V3 {
        return self.points[0..self.count];
    }

    /// The first joint below the root: the knee or the elbow.
    pub fn joint(self: *const Limb) V3 {
        return self.points[1];
    }
};

/// Place the joints between `root` and `foot`. `forward` is the way the animal faces, and `bend`
/// how far the joints stand off the straight line, as a share of the limb's length. The line
/// through the joints is always a little longer than the straight one, so a limb drawn through
/// them never looks stretched thin.
pub fn limb(root: V3, foot: V3, forward: V3, stance: Stance, bend: f32) Limb {
    const span = foot - root;
    const long = vec.length(span);
    // Bend in the plane of the limb, square to it.
    var ahead = forward - vec.scale(span, if (long > 0.0001) vec.dot(forward, span) / (long * long) else 0);
    ahead = vec.scale(vec.unit(ahead), long * bend);
    return switch (stance) {
        .plantigrade => .{ .points = .{ root, vec.mix(root, foot, 0.5) + ahead, foot, foot }, .count = 3 },
        .digitigrade => .{ .points = .{ root, vec.mix(root, foot, 0.36) + ahead, vec.mix(root, foot, 0.74) - vec.scale(ahead, 0.9), foot }, .count = 4 },
        .foreleg => .{ .points = .{ root, vec.mix(root, foot, 0.42) - vec.scale(ahead, 0.6), vec.mix(root, foot, 0.8) + vec.scale(ahead, 0.25), foot }, .count = 4 },
    };
}

/// A sweep for a limb `thick` at the root: a swell of muscle high up, a lean shank, and an ankle
/// that carries a little weight.
pub fn muscled(thick: f32, ankle: f32, rows: usize, segments: usize) Sweep {
    return .{
        .rows = rows,
        .segments = segments,
        .root_radius = thick,
        .tip_radius = ankle,
        .taper_power = 1.25,
        .bulge = thick * 0.22,
        .bulge_at = 0.24,
        .cap_start = true,
        .cap_end = true,
    };
}

test "limb: a hind leg bends forward at the knee and back at the hock" {
    const expect = std.testing.expect;
    const hip: V3 = .{ 0, 1, 0 };
    const foot: V3 = .{ 0.1, 0, 0 };
    const hind = limb(hip, foot, .{ 1, 0, 0 }, .digitigrade, 0.2);
    try std.testing.expectEqual(@as(usize, 4), hind.count);
    const line = struct {
        fn off(a: V3, b: V3, p: V3) f32 {
            const along = vec.unit(b - a);
            const rel = p - a;
            return (rel - vec.scale(along, vec.dot(rel, along)))[0];
        }
    };
    try expect(line.off(hip, foot, hind.points[1]) > 0.15);
    try expect(line.off(hip, foot, hind.points[2]) < -0.12);
    const fore = limb(hip, foot, .{ 1, 0, 0 }, .foreleg, 0.2);
    try expect(line.off(hip, foot, fore.points[1]) < -0.08);
    const arm = limb(hip, foot, .{ 1, 0, 0 }, .plantigrade, -0.15);
    try std.testing.expectEqual(@as(usize, 3), arm.slice().len);
    try expect(line.off(hip, foot, arm.joint()) < -0.1);
    // A limb of no length does not divide by zero.
    const none = limb(hip, hip, .{ 1, 0, 0 }, .digitigrade, 0.2);
    for (none.slice()) |p| try expect(std.math.isFinite(p[0]));
}
