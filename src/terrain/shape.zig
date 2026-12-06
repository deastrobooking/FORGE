//! Shapes that turn noise into land: the envelope that makes an island of it, and the cuts and
//! heaps that give it a volcano, a canyon, a mesa or a flat place to build on. Each returns a
//! height or a weight for one point, so a game composes them however it likes.
const std = @import("std");
const vec = @import("../math/vector.zig");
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
