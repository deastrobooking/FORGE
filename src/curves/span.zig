//! A stretch of a longer curve as a curve of its own, so one long centre line (a snake, a rope,
//! a tentacle, a road) can be shared out between several surfaces, each with its own rows.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;

pub fn Span(comptime P: type) type {
    return struct {
        path: P,
        from: f32 = 0,
        to: f32 = 1,

        pub fn evaluate(self: @This(), t: f32) V3 {
            return self.path.evaluate(vec.mix(self.from, self.to, t));
        }

        /// The way the stretch is heading, which is against the curve if it is taken backwards.
        pub fn tangent(self: @This(), t: f32) V3 {
            const along = self.path.tangent(vec.mix(self.from, self.to, t));
            return if (self.to < self.from) -along else along;
        }
    };
}

/// The part of `path` between `from` and `to` (each zero to one along it).
pub fn span(path: anytype, from: f32, to: f32) Span(@TypeOf(path)) {
    return .{ .path = path, .from = from, .to = to };
}

test "span: a stretch of a curve starts and ends where it is told, either way round" {
    const Bezier3 = @import("bezier.zig").Bezier3;
    const near = std.testing.expectApproxEqAbs;
    const line = Bezier3.line(.{ 0, 0, 0 }, .{ 4, 0, 0 });
    const part = span(line, 0.25, 0.75);
    try near(@as(f32, 1), part.evaluate(0)[0], 0.0001);
    try near(@as(f32, 2), part.evaluate(0.5)[0], 0.0001);
    try near(@as(f32, 3), part.evaluate(1)[0], 0.0001);
    try near(@as(f32, 1), part.tangent(0.5)[0], 0.0001);
    const back = span(line, 1, 0);
    try near(@as(f32, 4), back.evaluate(0)[0], 0.0001);
    try near(@as(f32, -1), back.tangent(0.5)[0], 0.0001);
}
