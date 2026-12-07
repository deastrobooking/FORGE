//! Bezier curves. `Bezier3`, the cubic: four points make the centre line of a tail, a neck, a horn
//! or a claw. `Bezier(count)`, a curve on any number of control points, for a profile that wants
//! more say than four give it (six, the quintic, set both ends' place, heading and bend). And
//! `deCasteljau`, the repeated blend they are both made of, which the patches and lattices reuse.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;

pub const Bezier3 = struct {
    p0: V3,
    p1: V3,
    p2: V3,
    p3: V3,

    /// The cubic that follows the quadratic curve from `a` to `c` pulled toward `b`.
    pub fn through(a: V3, b: V3, c: V3) Bezier3 {
        return .{ .p0 = a, .p1 = vec.mix(a, b, 2.0 / 3.0), .p2 = vec.mix(c, b, 2.0 / 3.0), .p3 = c };
    }

    /// A straight run from `a` to `b`, for a bone or a shaft that wants a curve's interface.
    pub fn line(a: V3, b: V3) Bezier3 {
        return .{ .p0 = a, .p1 = vec.mix(a, b, 1.0 / 3.0), .p2 = vec.mix(a, b, 2.0 / 3.0), .p3 = b };
    }

    pub fn evaluate(self: Bezier3, t: f32) V3 {
        const u = 1.0 - t;
        return vec.scale(self.p0, u * u * u) + vec.scale(self.p1, 3.0 * u * u * t) + vec.scale(self.p2, 3.0 * u * t * t) + vec.scale(self.p3, t * t * t);
    }

    pub fn derivative(self: Bezier3, t: f32) V3 {
        const u = 1.0 - t;
        return vec.scale(self.p1 - self.p0, 3.0 * u * u) + vec.scale(self.p2 - self.p1, 6.0 * u * t) + vec.scale(self.p3 - self.p2, 3.0 * t * t);
    }

    /// How fast `derivative` is turning: the curve's second derivative, for its curvature.
    pub fn second(self: Bezier3, t: f32) V3 {
        return vec.scale(self.p2 - vec.scale(self.p1, 2) + self.p0, 6.0 * (1.0 - t)) + vec.scale(self.p3 - vec.scale(self.p2, 2) + self.p1, 6.0 * t);
    }

    /// The way the curve is heading. Where a handle sits on its end point the slope is zero, and
    /// the chord stands in for it.
    pub fn tangent(self: Bezier3, t: f32) V3 {
        const slope = self.derivative(t);
        if (vec.length(slope) > 0.0001) return vec.unit(slope);
        return vec.unit(self.p3 - self.p0);
    }
};

/// The point `t` of the way along the Bezier curve on `points`, an array of numbers or vectors:
/// blend each neighbouring pair, then the results, until one is left. Steady at any degree, where
/// the expanded polynomial is not.
pub fn deCasteljau(points: anytype, t: f32) @typeInfo(@TypeOf(points)).array.child {
    if (points.len == 0) @compileError("a Bezier curve needs at least one point");
    var work = points;
    var count: usize = work.len;
    while (count > 1) : (count -= 1) {
        for (0..count - 1) |i| work[i] = vec.mix(work[i], work[i + 1], t);
    }
    return work[0];
}

/// A Bezier curve on `count` control points, so of degree `count - 1`. It has `evaluate` and
/// `tangent`, so it sweeps like any other curve in the kit.
pub fn Bezier(comptime count: usize) type {
    if (count == 0) @compileError("a Bezier curve needs at least one point");
    return struct {
        const Self = @This();
        pub const degree = count - 1;

        points: [count]V3,

        pub fn evaluate(self: Self, t: f32) V3 {
            return deCasteljau(self.points, t);
        }

        /// The curve one degree lower on the steps between the control points.
        pub fn derivative(self: Self, t: f32) V3 {
            if (count < 2) {
                return @splat(0);
            } else {
                var steps: [count - 1]V3 = undefined;
                for (&steps, 0..) |*step, i| step.* = vec.scale(self.points[i + 1] - self.points[i], vec.float(degree));
                return deCasteljau(steps, t);
            }
        }

        /// The way the curve is heading, with the chord standing in where the slope is zero.
        pub fn tangent(self: Self, t: f32) V3 {
            const slope = self.derivative(t);
            if (vec.length(slope) > 0.0001) return vec.unit(slope);
            return vec.unit(self.points[count - 1] - self.points[0]);
        }
    };
}

const near = std.testing.expectApproxEqAbs;

test "bezier: a curve of any degree ends on its end points and matches the cubic at four" {
    const cubic: Bezier3 = .{ .p0 = .{ 0, 0, 0 }, .p1 = .{ 0, 1, 0 }, .p2 = .{ 2, 1, 0.5 }, .p3 = .{ 2, 0, 1 } };
    const same: Bezier(4) = .{ .points = .{ cubic.p0, cubic.p1, cubic.p2, cubic.p3 } };
    for ([_]f32{ 0, 0.2, 0.5, 0.9, 1 }) |t| {
        try near(@as(f32, 0), vec.length(same.evaluate(t) - cubic.evaluate(t)), 0.0001);
        try near(@as(f32, 0), vec.length(same.derivative(t) - cubic.derivative(t)), 0.0001);
    }
    // A quintic: six points, and the slope at an end is five times the first step.
    const quintic: Bezier(6) = .{ .points = .{ .{ 0, 0, 0 }, .{ 1, 0, 0 }, .{ 2, 1, 0 }, .{ 3, 1, 0 }, .{ 4, 0, 0 }, .{ 5, 0, 0 } } };
    try std.testing.expectEqual(@as(usize, 5), Bezier(6).degree);
    try near(@as(f32, 0), vec.length(quintic.evaluate(0) - V3{ 0, 0, 0 }), 0.0001);
    try near(@as(f32, 0), vec.length(quintic.evaluate(1) - V3{ 5, 0, 0 }), 0.0001);
    try near(@as(f32, 5), quintic.derivative(0)[0], 0.0001);
    try near(@as(f32, 1), quintic.tangent(1)[0], 0.0001);
    // By symmetry its middle is half way along, lifted by 20/32 of the two raised points.
    try near(@as(f32, 2.5), quintic.evaluate(0.5)[0], 0.0001);
    try near(@as(f32, 0.625), quintic.evaluate(0.5)[1], 0.0001);
    // The blend works on plain numbers too, and one point is a curve that stays put.
    try near(@as(f32, 2.5), deCasteljau([3]f32{ 0, 4, 2 }, 0.5), 0.0001);
    const still: Bezier(1) = .{ .points = .{.{ 1, 2, 3 }} };
    try near(@as(f32, 2), still.evaluate(0.7)[1], 0.0001);
    try near(@as(f32, 0), vec.length(still.derivative(0.7)), 0.0001);
}

test "bezier: a cubic starts and ends on its end points and heads along its handles" {
    const curve: Bezier3 = .{ .p0 = .{ 0, 0, 0 }, .p1 = .{ 0, 1, 0 }, .p2 = .{ 2, 1, 0 }, .p3 = .{ 2, 0, 0 } };
    try near(@as(f32, 0), vec.length(curve.evaluate(0) - curve.p0), 0.0001);
    try near(@as(f32, 0), vec.length(curve.evaluate(1) - curve.p3), 0.0001);
    try near(@as(f32, 1), curve.tangent(0)[1], 0.0001);
    try near(@as(f32, -1), curve.tangent(1)[1], 0.0001);
    // The quadratic's cubic twin passes through the same middle: a/4 + b/2 + c/4.
    const twin = Bezier3.through(.{ 0, 0, 0 }, .{ 1, 2, 0 }, .{ 2, 0, 0 });
    try near(@as(f32, 0), vec.length(twin.evaluate(0.5) - V3{ 1, 1, 0 }), 0.0001);
    // A handle laid on its end point still has a heading.
    const flat: Bezier3 = .{ .p0 = .{ 0, 0, 0 }, .p1 = .{ 0, 0, 0 }, .p2 = .{ 1, 0, 0 }, .p3 = .{ 1, 0, 0 } };
    try near(@as(f32, 1), flat.tangent(0)[0], 0.0001);
    const bone = Bezier3.line(.{ 0, 0, 0 }, .{ 0, 3, 0 });
    try near(@as(f32, 1.5), bone.evaluate(0.5)[1], 0.0001);
    try near(@as(f32, 1), bone.tangent(0.2)[1], 0.0001);
}
