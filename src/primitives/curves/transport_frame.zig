//! The frame a cross-section is drawn in as it travels a curve: the way the curve heads and two
//! axes across it. `transportFrame` carries it from one sample to the next turning it no more than
//! the bend asks (parallel transport), so a swept horn or tail never twists or flips the way a
//! Frenet frame does at an inflection or on a straight run.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;

pub const Frame = struct {
    tangent: V3,
    normal: V3,
    binormal: V3,

    /// The same frame turned about its tangent.
    pub fn twisted(self: Frame, angle: f32) Frame {
        if (angle == 0) return self;
        const c = @cos(angle);
        const s = @sin(angle);
        return .{
            .tangent = self.tangent,
            .normal = vec.scale(self.normal, c) + vec.scale(self.binormal, s),
            .binormal = vec.scale(self.binormal, c) - vec.scale(self.normal, s),
        };
    }
};

/// A frame to start a curve with, when nothing says which way its sections should face.
pub fn initialFrame(tangent: V3) Frame {
    const t = vec.unit(tangent);
    const reference: V3 = if (@abs(t[1]) < 0.95) .{ 0, 1, 0 } else .{ 1, 0, 0 };
    const n = vec.unit(vec.cross(reference, t));
    return .{ .tangent = t, .normal = n, .binormal = vec.unit(vec.cross(t, n)) };
}

/// A frame to start a curve with whose normal lies as near `hint` as the tangent allows, so a
/// flattened section (a fin, an ear, a ribbon) or a body's back faces the way the caller means.
pub fn aimedFrame(tangent: V3, hint: V3) Frame {
    const t = vec.unit(tangent);
    const across = hint - vec.scale(t, vec.dot(hint, t));
    if (vec.length(across) < 0.001) return initialFrame(t);
    const n = vec.unit(across);
    return .{ .tangent = t, .normal = n, .binormal = vec.unit(vec.cross(t, n)) };
}

/// Carry a frame on to where the curve heads along `tangent`.
pub fn transportFrame(previous: Frame, tangent: V3) Frame {
    const t = vec.unit(tangent);
    const v = vec.cross(previous.tangent, t);
    const c = @max(-1.0, @min(1.0, vec.dot(previous.tangent, t)));
    // The curve has doubled straight back: there is no least turn, so start again.
    if (c < -0.9999) return aimedFrame(t, previous.normal);
    const n0 = previous.normal;
    const rotated = n0 + vec.cross(v, n0) + vec.scale(vec.cross(v, vec.cross(v, n0)), 1.0 / (1.0 + c));
    // Take out what drift the arithmetic has let in.
    const n = vec.unit(rotated - vec.scale(t, vec.dot(rotated, t)));
    return .{ .tangent = t, .normal = n, .binormal = vec.unit(vec.cross(t, n)) };
}

const near = std.testing.expectApproxEqAbs;

pub fn expectSquare(f: Frame) !void {
    try near(@as(f32, 1), vec.length(f.tangent), 0.001);
    try near(@as(f32, 1), vec.length(f.normal), 0.001);
    try near(@as(f32, 1), vec.length(f.binormal), 0.001);
    try near(@as(f32, 0), vec.dot(f.tangent, f.normal), 0.001);
    try near(@as(f32, 0), vec.dot(f.tangent, f.binormal), 0.001);
    try near(@as(f32, 0), vec.dot(f.normal, f.binormal), 0.001);
}

test "transport: a frame stays square and never flips through an S bend" {
    const Bezier3 = @import("bezier.zig").Bezier3;
    // An S: the curvature changes sign half way, which is where a Frenet frame turns over.
    const curve: Bezier3 = .{ .p0 = .{ 0, 0, 0 }, .p1 = .{ 1, 2, 0 }, .p2 = .{ 2, -2, 0 }, .p3 = .{ 3, 0, 0 } };
    var frame = aimedFrame(curve.tangent(0), .{ 0, 0, 1 });
    try expectSquare(frame);
    var previous = frame.normal;
    for (1..33) |i| {
        frame = transportFrame(frame, curve.tangent(@as(f32, @floatFromInt(i)) / 32));
        try expectSquare(frame);
        try std.testing.expect(vec.dot(frame.normal, previous) > 0.9);
        previous = frame.normal;
    }
    // The curve lies in a plane, so the normal across the plane comes through unturned.
    try near(@as(f32, 1), frame.normal[2], 0.001);
}

test "transport: a frame survives a straight run, a hint along the curve and a doubling back" {
    var frame = aimedFrame(.{ 0, 1, 0 }, .{ 0, 1, 0 });
    try expectSquare(frame);
    for (0..8) |_| frame = transportFrame(frame, .{ 0, 1, 0 });
    try expectSquare(frame);
    frame = transportFrame(frame, .{ 0, -1, 0 });
    try expectSquare(frame);
    try near(@as(f32, -1), frame.tangent[1], 0.001);
    const turned = frame.twisted(vec.pi / 2.0);
    try expectSquare(turned);
    try near(@as(f32, 0), vec.dot(turned.normal, frame.normal), 0.001);
}
