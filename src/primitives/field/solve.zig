//! Numerics on a field: which way its skin faces, roughly how far away it is, where it crosses a
//! line, and landing a loose point on it. These work on any field (anything with `value(point)`),
//! and take the field's own `gradient(point)` when it has one.
//!
//! An algebraic field is not a distance. `x^4 + y^4 + z^4 - 1` is zero on its skin but its value
//! elsewhere is not how far off the skin is; `distance` gives a first estimate that is good close
//! to the skin, and should not be trusted far from it.
const std = @import("std");
const forge = @import("forge");
const vec = forge.vec;
const V3 = forge.V3;

fn Of(comptime T: type) type {
    return switch (@typeInfo(T)) {
        .pointer => |pointer| pointer.child,
        else => T,
    };
}

/// The direction a field's value climbs fastest at `p`, by taking its value a step `h` either
/// side along each axis.
pub fn measured(field: anytype, p: V3, h: f32) V3 {
    const x: V3 = .{ h, 0, 0 };
    const y: V3 = .{ 0, h, 0 };
    const z: V3 = .{ 0, 0, h };
    return vec.scale(V3{
        field.value(p + x) - field.value(p - x),
        field.value(p + y) - field.value(p - y),
        field.value(p + z) - field.value(p - z),
    }, 0.5 / h);
}

/// The field's gradient at `p`: its own if it has one, measured if not.
pub fn gradient(field: anytype, p: V3) V3 {
    if (comptime @hasDecl(Of(@TypeOf(field)), "gradient")) return field.gradient(p);
    return measured(field, p, 0.002);
}

/// Which way the skin faces at (or near) `p`: outward, at a length of one. Zero at a point where
/// the field is level, such as the dead centre of a ball.
pub fn normal(field: anytype, p: V3) V3 {
    return vec.unit(gradient(field, p));
}

/// About how far `p` is from the skin, negative inside: the value over the gradient's length.
/// Close to the skin this is a fair distance; far from it, only a guide.
pub fn distance(field: anytype, p: V3) f32 {
    const steepness = vec.length(gradient(field, p));
    const value = field.value(p);
    return if (steepness > 0.000001) value / steepness else value;
}

/// Where the skin crosses the straight line from `a` to `b`, given the field's values `fa` and
/// `fb` at its ends, taking the field to run straight between them. With no clear crossing (the
/// two values equal) it is the middle.
pub fn crossing(a: V3, b: V3, fa: f32, fb: f32) V3 {
    const run = fa - fb;
    if (@abs(run) < 1e-12) return vec.mix(a, b, 0.5);
    return vec.mix(a, b, vec.saturate(fa / run));
}

/// The same, for a field that does not run straight: halve the line toward the crossing `steps`
/// times first, keeping the skin between the two ends, then take the straight guess on what is
/// left. `fa` and `fb` must be on opposite sides of zero. A sixteenth power wants three or four.
pub fn bracket(field: anytype, a: V3, b: V3, fa: f32, fb: f32, steps: usize) V3 {
    var lo = a;
    var hi = b;
    var f_lo = fa;
    var f_hi = fb;
    for (0..steps) |_| {
        const middle = vec.mix(lo, hi, 0.5);
        const f = field.value(middle);
        if ((f < 0) == (f_lo < 0)) {
            lo = middle;
            f_lo = f;
        } else {
            hi = middle;
            f_hi = f;
        }
    }
    return crossing(lo, hi, f_lo, f_hi);
}

pub const Project = struct {
    /// The most steps to take.
    steps: usize = 16,
    /// How close to zero the field's value must come for the point to count as landed.
    tolerance: f32 = 0.00001,
    /// The furthest one step may move the point. A field that is nearly level gives wild steps;
    /// a limit of about the size of the shape keeps them in hand.
    reach: f32 = std.math.inf(f32),
};

pub const Landing = struct {
    point: V3,
    /// How many steps were taken.
    steps: usize,
    /// Whether the point reached the skin. If not, `point` is as far as it got.
    landed: bool,
};

/// Bring `start` onto the skin of `field` by stepping down (or up) its gradient: Newton's method.
/// It finds a nearby point of the skin, not the nearest, and it can fail: where the field is
/// level, at a crease, or from too far away. So it says whether it landed.
pub fn project(field: anytype, start: V3, options: Project) Landing {
    var p = start;
    var steps: usize = 0;
    while (true) : (steps += 1) {
        const value = field.value(p);
        if (@abs(value) <= options.tolerance) return .{ .point = p, .steps = steps, .landed = true };
        if (steps == options.steps) break;
        const g = gradient(field, p);
        const steepness2 = vec.dot(g, g);
        if (steepness2 < 1e-12) break;
        var step = vec.scale(g, value / steepness2);
        const far = vec.length(step);
        if (far > options.reach) step = vec.scale(step, options.reach / far);
        p -= step;
    }
    return .{ .point = p, .steps = steps, .landed = false };
}

const near = std.testing.expectApproxEqAbs;
const shape = @import("shape.zig");

/// A ball of radius two with no gradient of its own, so the measured one is used.
const Ball = struct {
    pub fn value(_: Ball, p: V3) f32 {
        return vec.dot(p, p) - 4;
    }
};

test "solve: a measured gradient agrees with the exact one, and normals face out" {
    const box: shape.Superellipsoid = .{ .radii = .{ 1, 2, 0.5 }, .exponent = 4 };
    for ([_]V3{ .{ 0.9, 0.3, 0.1 }, .{ -0.4, 1.6, -0.3 }, .{ 0.2, -0.5, 0.45 } }) |p| {
        try near(@as(f32, 0), vec.length(measured(box, p, 0.002) - box.gradient(p)), 0.02);
    }
    try near(@as(f32, 0), vec.length(gradient(Ball{}, .{ 1, -2, 0.5 }) - V3{ 2, -4, 1 }), 0.01);
    try near(@as(f32, 1), normal(Ball{}, .{ 0, 2, 0 })[1], 0.001);
    try near(@as(f32, 1), normal(&box, .{ 1, 0, 0 })[0], 0.0001);
    try near(@as(f32, 0), vec.length(normal(Ball{}, .{ 0, 0, 0 })), 0.0001);
    // Near the skin the estimate is close to the real distance; (r^2 - 4) / 2r at r = 2.1.
    try near(@as(f32, 0.1), distance(Ball{}, .{ 2.1, 0, 0 }), 0.005);
    try near(@as(f32, -0.1), distance(Ball{}, .{ 0, -1.9, 0 }), 0.005);
}

test "solve: a crossing is found on a straight field and bracketed on a steep one" {
    try near(@as(f32, 0.25), crossing(.{ 0, 0, 0 }, .{ 1, 0, 0 }, -1, 3)[0], 0.0001);
    try near(@as(f32, 0.5), crossing(.{ 0, 0, 0 }, .{ 1, 0, 0 }, 2, 2)[0], 0.0001);
    // x^16 - 1 between x = 0.5 and x = 1.5: the straight guess is far off, the bracket is not.
    const box: shape.Superellipsoid = .{ .exponent = 16 };
    const a: V3 = .{ 0.5, 0, 0 };
    const b: V3 = .{ 1.5, 0, 0 };
    const straight = crossing(a, b, box.value(a), box.value(b));
    try std.testing.expect(@abs(straight[0] - 1) > 0.4);
    try near(@as(f32, 1), bracket(box, a, b, box.value(a), box.value(b), 8)[0], 0.001);
    try near(straight[0], bracket(box, a, b, box.value(a), box.value(b), 0)[0], 0.0001);
}

test "solve: a point lands on the skin, and says so when it cannot" {
    const box: shape.Superellipsoid = .{ .exponent = 4 };
    const landing = project(box, .{ 0.9, 0.8, 0.3 }, .{});
    try std.testing.expect(landing.landed and landing.steps < 16);
    try near(@as(f32, 0), box.value(landing.point), 0.0001);
    // The polynomial kernel is a field too.
    const quartic: forge.Polynomial = .{ .terms = &.{
        .{ .coefficient = 1, .powers = .{ 4, 0, 0 } },
        .{ .coefficient = 1, .powers = .{ 0, 4, 0 } },
        .{ .coefficient = 1, .powers = .{ 0, 0, 4 } },
        .{ .coefficient = -1 },
    } };
    const same = project(quartic.field(), .{ 0.9, 0.8, 0.3 }, .{});
    try std.testing.expect(same.landed);
    try near(@as(f32, 0), vec.length(same.point - landing.point), 0.001);
    // From the dead centre there is no way to go, and one step is not enough from far off.
    try std.testing.expect(!project(box, .{ 0, 0, 0 }, .{}).landed);
    const short = project(Ball{}, .{ 9, 0, 0 }, .{ .steps = 1 });
    try std.testing.expect(!short.landed and short.steps == 1);
    // A reach holds each step to that length.
    const held = project(Ball{}, .{ 9, 0, 0 }, .{ .steps = 1, .reach = 0.5 });
    try near(@as(f32, 8.5), held.point[0], 0.0001);
    try std.testing.expect(project(Ball{}, .{ 9, 0, 0 }, .{}).landed);
}
