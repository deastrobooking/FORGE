//! A smooth curve through every one of its points, in order (uniform Catmull-Rom): a coiled
//! snake, a jointed leg, anything with more bends than one Bezier holds.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;

pub const Path = struct {
    points: []const V3,

    fn knot(self: Path, i: isize) V3 {
        const last: isize = @intCast(self.points.len - 1);
        if (i < 0) return vec.scale(self.points[0], 2) - self.points[1];
        if (i > last) return vec.scale(self.points[@intCast(last)], 2) - self.points[@intCast(last - 1)];
        return self.points[@intCast(i)];
    }

    const Span = struct { p: [4]V3, u: f32 };

    fn span(self: Path, t: f32) Span {
        const pieces: f32 = @floatFromInt(self.points.len - 1);
        const x = vec.saturate(t) * pieces;
        const i: isize = @intFromFloat(@min(pieces - 1, @floor(x)));
        return .{ .p = .{ self.knot(i - 1), self.knot(i), self.knot(i + 1), self.knot(i + 2) }, .u = x - @as(f32, @floatFromInt(i)) };
    }

    pub fn evaluate(self: Path, t: f32) V3 {
        const s = self.span(t);
        const u = s.u;
        const a = vec.scale(s.p[1], 2);
        const b = s.p[2] - s.p[0];
        const c = vec.scale(s.p[0], 2) - vec.scale(s.p[1], 5) + vec.scale(s.p[2], 4) - s.p[3];
        const d = vec.scale(s.p[1] - s.p[2], 3) + s.p[3] - s.p[0];
        return vec.scale(a + vec.scale(b, u) + vec.scale(c, u * u) + vec.scale(d, u * u * u), 0.5);
    }

    pub fn derivative(self: Path, t: f32) V3 {
        const s = self.span(t);
        const u = s.u;
        const b = s.p[2] - s.p[0];
        const c = vec.scale(s.p[0], 2) - vec.scale(s.p[1], 5) + vec.scale(s.p[2], 4) - s.p[3];
        const d = vec.scale(s.p[1] - s.p[2], 3) + s.p[3] - s.p[0];
        return vec.scale(b + vec.scale(c, 2 * u) + vec.scale(d, 3 * u * u), 0.5);
    }

    pub fn tangent(self: Path, t: f32) V3 {
        const slope = self.derivative(t);
        if (vec.length(slope) > 0.0001) return vec.unit(slope);
        return vec.unit(self.points[self.points.len - 1] - self.points[0]);
    }
};

test "catmull-rom: a path passes through its points and heads on between them" {
    const near = std.testing.expectApproxEqAbs;
    const points = [_]V3{ .{ 0, 0, 0 }, .{ 1, 1, 0 }, .{ 2, 0, 1 }, .{ 3, -1, 0 } };
    const path: Path = .{ .points = &points };
    for (points, 0..) |point, i| {
        try near(@as(f32, 0), vec.length(path.evaluate(@as(f32, @floatFromInt(i)) / 3) - point), 0.0001);
    }
    try std.testing.expect(path.tangent(0.5)[0] > 0.4);
    // The slope agrees with the curve.
    const step = vec.unit(path.evaluate(0.41) - path.evaluate(0.4));
    try std.testing.expect(vec.dot(step, path.tangent(0.405)) > 0.999);
    // Two points make a straight line.
    const two = [_]V3{ .{ 0, 0, 0 }, .{ 0, 2, 0 } };
    try near(@as(f32, 1), (Path{ .points = &two }).evaluate(0.5)[1], 0.0001);
}
