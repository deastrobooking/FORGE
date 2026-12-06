//! Forge's own vector maths, on Zig's SIMD vectors, so the kit leans on no game or engine. `V3`
//! is `@Vector(3, f32)`, which is the same type wherever it is spelled, so a game's own points go
//! in and come out without conversion. `Basis` is a placed set of three axes.
const std = @import("std");

pub const V2 = @Vector(2, f32);
pub const V3 = @Vector(3, f32);
pub const pi: f32 = std.math.pi;
pub const tau: f32 = 2.0 * pi;

pub fn scale(v: anytype, s: f32) @TypeOf(v) {
    return v * @as(@TypeOf(v), @splat(s));
}

pub fn dot(a: anytype, b: @TypeOf(a)) f32 {
    return @reduce(.Add, a * b);
}

pub fn cross(a: V3, b: V3) V3 {
    return .{ a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0] };
}

pub fn length(v: anytype) f32 {
    return @sqrt(dot(v, v));
}

/// The same direction at a length of one, or zero for a vector too short to have a direction.
pub fn unit(v: anytype) @TypeOf(v) {
    const magnitude = length(v);
    return if (magnitude > 0.000001) scale(v, 1.0 / magnitude) else @splat(0);
}

/// From `a` to `b`, `t` of the way, for numbers and vectors alike.
pub fn mix(a: anytype, b: @TypeOf(a), t: f32) @TypeOf(a) {
    const T = @TypeOf(a);
    if (@typeInfo(T) == .vector) return a + (b - a) * @as(T, @splat(t));
    return a + (b - a) * t;
}

pub fn saturate(x: f32) f32 {
    return @max(0.0, @min(1.0, x));
}

pub fn smoothstep(lo: f32, hi: f32, x: f32) f32 {
    const t = saturate((x - lo) / (hi - lo));
    return t * t * (3.0 - 2.0 * t);
}

pub fn float(n: usize) f32 {
    return @floatFromInt(n);
}

/// Three axes and where they stand: forward, up and the right-hand side, as a game's own model
/// frames have them.
pub const Basis = struct {
    x: V3 = .{ 1, 0, 0 },
    y: V3 = .{ 0, 1, 0 },
    z: V3 = .{ 0, 0, 1 },
    o: V3 = .{ 0, 0, 0 },

    pub fn dir(self: Basis, local: V3) V3 {
        return scale(self.x, local[0]) + scale(self.y, local[1]) + scale(self.z, local[2]);
    }

    pub fn point(self: Basis, local: V3) V3 {
        return self.o + self.dir(local);
    }
};

test "vector: the helpers agree with the arithmetic" {
    const near = std.testing.expectApproxEqAbs;
    try near(@as(f32, 5), length(V3{ 3, 4, 0 }), 0.0001);
    try near(@as(f32, 1), length(unit(V3{ 3, 4, 12 })), 0.0001);
    try near(@as(f32, 0), length(unit(V3{ 0, 0, 0 })), 0.0001);
    try near(@as(f32, 1), cross(.{ 1, 0, 0 }, .{ 0, 1, 0 })[2], 0.0001);
    try near(@as(f32, 2.5), mix(@as(f32, 2), 3, 0.5), 0.0001);
    try near(@as(f32, 2), mix(V3{ 0, 0, 0 }, V3{ 4, 0, 0 }, 0.5)[0], 0.0001);
    try near(@as(f32, 0.5), smoothstep(0, 2, 1), 0.0001);
    const basis: Basis = .{ .x = .{ 0, 0, 1 }, .z = .{ -1, 0, 0 }, .o = .{ 10, 0, 0 } };
    try near(@as(f32, 2), basis.point(.{ 2, 0, 0 })[2], 0.0001);
    try near(@as(f32, 9), basis.point(.{ 0, 0, 1 })[0], 0.0001);
}
