//! A cubic Bezier curve: four points make the centre line of a tail, a neck, a horn or a claw.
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

const near = std.testing.expectApproxEqAbs;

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
