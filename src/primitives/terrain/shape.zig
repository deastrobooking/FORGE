//! Shapes that turn noise into land: the envelope that makes an island of it, and the cuts and
//! heaps that give it a volcano, a canyon, a mesa or a flat place to build on. Each returns a
//! height or a weight for one point, so a game composes them however it likes.
const std = @import("std");
const vec = @import("../math/vector.zig");
const powi = @import("../math/polynomial.zig").powi;
const V2 = vec.V2;

const saturate = vec.saturate;
pub const smoothstep = vec.smoothstep;

/// An island's falloff: 1 in the middle and 0 at a radius of one. `p` sets how far the high
/// ground reaches toward the coast and `q` how steeply it then drops: `max(0, 1 - r^p)^q`.
pub fn envelope(r: f32, p: f32, q: f32) f32 {
    return std.math.pow(f32, @max(0, 1 - std.math.pow(f32, @max(0, r), p)), q);
}

/// Cut a height in 0..1 into `steps` shelves. `sharp` of 0 leaves it alone and 1 makes cliffs.
pub fn terrace(h: f32, steps: f32, sharp: f32) f32 {
    const scaled = h * steps;
    const step = @floor(scaled);
    const climb = smoothstep(0.5 - 0.5 * (1 - sharp), 0.5 + 0.5 * (1 - sharp), scaled - step);
    return h + ((step + climb) / steps - h) * sharp;
}

/// A volcano: a cone `height` tall over `radius`, with a crater `depth` deep cut into its top.
/// Returns what to add to the ground at `point`.
pub const Cone = struct {
    center: V2,
    radius: f32,
    height: f32,
    crater: f32,
    depth: f32,

    pub fn rise(self: Cone, point: V2) f32 {
        const d = vec.length(point - self.center);
        const slope = saturate(1 - d / self.radius);
        // Concave flanks: gentle at the foot and steep near the rim.
        const body = self.height * slope * slope * (0.55 + 0.45 * slope);
        const bowl = self.depth * (1 - smoothstep(self.crater * 0.35, self.crater, d));
        const rim_height = self.height * blk: {
            const s = saturate(1 - self.crater / self.radius);
            break :blk s * s * (0.55 + 0.45 * s);
        };
        return if (d < self.crater) @min(body, rim_height) - bowl else body;
    }
};

/// How far `point` is from the segment `a`–`b`.
pub fn segmentDistance(point: V2, a: V2, b: V2) f32 {
    const ab = b - a;
    const span = vec.dot(ab, ab);
    const t = if (span <= 0.000001) 0 else saturate(vec.dot(point - a, ab) / span);
    return vec.length(point - (a + ab * @as(V2, @splat(t))));
}

/// How far `point` is from a line drawn through `points`.
pub fn pathDistance(point: V2, points: []const V2) f32 {
    var nearest: f32 = std.math.inf(f32);
    for (points[0 .. points.len - 1], points[1..]) |a, b| nearest = @min(nearest, segmentDistance(point, a, b));
    return nearest;
}

/// A cut along a path: 1 on the floor of it, 0 beyond its walls. `floor` is half the width of the
/// flat bottom and `wall` how far the sides take to rise.
pub fn trench(distance: f32, floor: f32, wall: f32) f32 {
    return 1 - smoothstep(floor, floor + wall, distance);
}

/// A flat place: 1 inside the box and falling to 0 over `feather` beyond it.
pub fn shelf(point: V2, center: V2, half: V2, feather: f32) f32 {
    const out = @max(@abs(point - center) - half, @as(V2, @splat(0)));
    return 1 - smoothstep(0, feather, vec.length(out));
}

/// A round flat place, the same way.
pub fn disc(point: V2, center: V2, radius: f32, feather: f32) f32 {
    return 1 - smoothstep(radius, radius + feather, vec.length(point - center));
}

/// A hill on an oval footprint: 1 at `center`, 0 at the rim and beyond, `max(0, 1 - r^2)^power`.
/// One is a dome that meets the ground at an angle; each power more makes the foot gentler and
/// the peak narrower, and the join with the ground one derivative smoother.
pub fn mound(point: V2, center: V2, radii: V2, power: u32) f32 {
    const d = (point - center) / radii;
    return powi(@max(0, 1 - vec.dot(d, d)), power);
}

/// One hill of a range: where it stands, how wide and long it is, how tall and how pointed.
pub const Mound = struct {
    center: V2,
    radii: V2,
    height: f32,
    power: u32 = 3,

    pub fn rise(self: Mound, point: V2) f32 {
        return self.height * mound(point, self.center, self.radii, self.power);
    }
};

/// A range of hills: what all of them together add to the ground at `point`.
pub fn range(point: V2, mounds: []const Mound) f32 {
    var total: f32 = 0;
    for (mounds) |m| total += m.rise(point);
    return total;
}

/// A flat-topped rise on a rounded-square footprint: 1 across the top, 0 at `half` and beyond,
/// `max(0, 1 - x^order - z^order)^power`. `order` is even; eight gives a broad top with steep
/// sides, and higher squares the footprint off. A mesa, a castle mound, an arena.
pub fn plateau(point: V2, center: V2, half: V2, order: u32, power: u32) f32 {
    const d = (point - center) / half;
    return powi(@max(0, 1 - powi(d[0], order) - powi(d[1], order)), power);
}

/// A ridge lying along z: sharp across (x) and long and level along (z), 1 on its crest and 0 at
/// `half` and beyond. `(1 - x^2)^4 * (1 - z^8)^2`.
pub fn ridge(point: V2, center: V2, half: V2) f32 {
    const d = (point - center) / half;
    return powi(@max(0, 1 - d[0] * d[0]), 4) * powi(@max(0, 1 - powi(d[1], 8)), 2);
}

/// A crater's wall seen from its middle: 0 at the centre, 1 on the rim's crest half way out
/// (`r` = 0.5) and 0 again at `r` = 1 and beyond. `r^2 * (1 - r^2)^3`, scaled to peak at one.
pub fn craterRim(r: f32) f32 {
    const r2 = r * r;
    return (256.0 / 27.0) * r2 * powi(@max(0, 1 - r2), 3);
}

test "an island's envelope is whole in the middle and gone at the coast" {
    try std.testing.expectApproxEqAbs(@as(f32, 1), envelope(0, 2.4, 1.2), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), envelope(1, 2.4, 1.2));
    try std.testing.expectEqual(@as(f32, 0), envelope(1.4, 2.4, 1.2));
    try std.testing.expect(envelope(0.5, 2.4, 1.2) > envelope(0.8, 2.4, 1.2));
}

test "terraces keep the ends and flatten between" {
    try std.testing.expectApproxEqAbs(@as(f32, 0), terrace(0, 5, 1), 0.001);
    try std.testing.expectApproxEqAbs(terrace(0.42, 5, 0.9), terrace(0.45, 5, 0.9), 0.02);
    try std.testing.expectEqual(@as(f32, 0.37), terrace(0.37, 5, 0));
}

test "a volcano has a rim higher than its crater floor and its foot" {
    const cone: Cone = .{ .center = .{ 0, 0 }, .radius = 100, .height = 80, .crater = 20, .depth = 14 };
    const floor = cone.rise(.{ 0, 0 });
    const rim = cone.rise(.{ 20, 0 });
    try std.testing.expect(rim > floor + 10 and rim > cone.rise(.{ 60, 0 }));
    try std.testing.expectEqual(@as(f32, 0), cone.rise(.{ 120, 0 }));
}

test "a trench is cut along its path and a shelf covers its box" {
    const road = [_]V2{ .{ 0, 0 }, .{ 10, 0 }, .{ 10, 10 } };
    try std.testing.expectApproxEqAbs(@as(f32, 1), trench(pathDistance(.{ 10, 5 }, &road), 2, 3), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), trench(pathDistance(.{ 0, 9 }, &road), 2, 3));
    try std.testing.expectEqual(@as(f32, 1), shelf(.{ 1, 1 }, .{ 0, 0 }, .{ 2, 2 }, 4));
    try std.testing.expectEqual(@as(f32, 0), shelf(.{ 9, 0 }, .{ 0, 0 }, .{ 2, 2 }, 4));
}

test "a mound is whole at its middle, gone at its rim and gentler with each power" {
    const near = std.testing.expectApproxEqAbs;
    try near(@as(f32, 1), mound(.{ 5, 5 }, .{ 5, 5 }, .{ 10, 20 }, 4), 0.0001);
    try std.testing.expectEqual(@as(f32, 0), mound(.{ 15, 5 }, .{ 5, 5 }, .{ 10, 20 }, 4));
    try std.testing.expectEqual(@as(f32, 0), mound(.{ 5, 40 }, .{ 5, 5 }, .{ 10, 20 }, 4));
    // Half way to the rim along x: (1 - 0.25)^n.
    try near(@as(f32, 0.75), mound(.{ 10, 5 }, .{ 5, 5 }, .{ 10, 20 }, 1), 0.0001);
    try near(@as(f32, 0.31640625), mound(.{ 10, 5 }, .{ 5, 5 }, .{ 10, 20 }, 4), 0.0001);
    // The same share of the way out along the long axis is the same height.
    try near(mound(.{ 10, 5 }, .{ 5, 5 }, .{ 10, 20 }, 4), mound(.{ 5, 15 }, .{ 5, 5 }, .{ 10, 20 }, 4), 0.0001);
    const hills = [_]Mound{
        .{ .center = .{ 0, 0 }, .radii = .{ 10, 10 }, .height = 30 },
        .{ .center = .{ 8, 0 }, .radii = .{ 10, 10 }, .height = 12, .power = 2 },
    };
    try near(@as(f32, 30) + hills[1].rise(.{ 0, 0 }), range(.{ 0, 0 }, &hills), 0.0001);
    try std.testing.expect(hills[1].rise(.{ 0, 0 }) > 0);
    try std.testing.expectEqual(@as(f32, 0), range(.{ 40, 40 }, &hills));
}

test "a plateau is level on top, a ridge runs long, and a crater's rim peaks half way out" {
    const near = std.testing.expectApproxEqAbs;
    // Within a third of the way out the top has lost almost nothing; at the edge it is gone.
    try near(@as(f32, 1), plateau(.{ 3, 0 }, .{ 0, 0 }, .{ 10, 10 }, 8, 3), 0.001);
    try std.testing.expect(plateau(.{ 3, 3 }, .{ 0, 0 }, .{ 10, 10 }, 8, 3) > 0.999);
    try std.testing.expect(plateau(.{ 8, 0 }, .{ 0, 0 }, .{ 10, 10 }, 8, 3) < 0.6);
    try std.testing.expectEqual(@as(f32, 0), plateau(.{ 10, 0 }, .{ 0, 0 }, .{ 10, 10 }, 8, 3));
    try std.testing.expectEqual(@as(f32, 0), plateau(.{ -11, 4 }, .{ 0, 0 }, .{ 10, 10 }, 8, 3));
    // Half way out, a ridge has fallen away across itself and hardly at all along itself.
    try near(@as(f32, 1), ridge(.{ 0, 0 }, .{ 0, 0 }, .{ 4, 40 }), 0.0001);
    try std.testing.expect(ridge(.{ 2, 0 }, .{ 0, 0 }, .{ 4, 40 }) < 0.35);
    try std.testing.expect(ridge(.{ 0, 20 }, .{ 0, 0 }, .{ 4, 40 }) > 0.99);
    try std.testing.expectEqual(@as(f32, 0), ridge(.{ 0, 41 }, .{ 0, 0 }, .{ 4, 40 }));
    try near(@as(f32, 0), craterRim(0), 0.0001);
    try near(@as(f32, 1), craterRim(0.5), 0.0001);
    try std.testing.expect(craterRim(0.4) < 1 and craterRim(0.6) < 1);
    try std.testing.expectEqual(@as(f32, 0), craterRim(1));
    try std.testing.expectEqual(@as(f32, 0), craterRim(1.3));
}
