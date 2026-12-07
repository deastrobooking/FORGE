//! An expanding spiral, `r = a * e^(b t)`, climbing its basis's up axis as it turns: the centre
//! line of a ram's horn or a snail's shell. It starts at the basis's origin.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;

pub const Spiral = struct {
    basis: vec.Basis = .{},
    initial_radius: f32 = 0.15,
    expansion: f32 = 0.6,
    turns: f32 = 1.3,
    height: f32 = 0.35,

    pub fn evaluate(self: Spiral, t: f32) V3 {
        const theta = vec.tau * self.turns * t;
        const radius = self.initial_radius * @exp(self.expansion * t);
        return self.basis.point(.{ radius * @cos(theta) - self.initial_radius, self.height * t, radius * @sin(theta) });
    }

    pub fn derivative(self: Spiral, t: f32) V3 {
        const theta = vec.tau * self.turns * t;
        const radius = self.initial_radius * @exp(self.expansion * t);
        const grow = self.expansion * radius;
        const spin = vec.tau * self.turns;
        return self.basis.dir(.{ grow * @cos(theta) - radius * @sin(theta) * spin, self.height, grow * @sin(theta) + radius * @cos(theta) * spin });
    }

    pub fn tangent(self: Spiral, t: f32) V3 {
        return vec.unit(self.derivative(t));
    }
};

test "spiral: it opens out as it climbs, and its slope agrees with it" {
    const near = std.testing.expectApproxEqAbs;
    const horn: Spiral = .{};
    try near(@as(f32, 0), vec.length(horn.evaluate(0)), 0.0001);
    try near(horn.height, horn.evaluate(1)[1], 0.0001);
    var t: f32 = 0.05;
    while (t < 1) : (t += 0.05) {
        const step = vec.unit(horn.evaluate(t + 0.001) - horn.evaluate(t - 0.001));
        try std.testing.expect(vec.dot(step, horn.tangent(t)) > 0.9999);
    }
    // Further from its axis at the end than at the start.
    const axis_at = struct {
        fn of(s: Spiral, at: f32) f32 {
            const p = s.evaluate(at) + V3{ s.initial_radius, 0, 0 };
            return @sqrt(p[0] * p[0] + p[2] * p[2]);
        }
    };
    try std.testing.expect(axis_at.of(horn, 1) > axis_at.of(horn, 0) * 1.5);
}
