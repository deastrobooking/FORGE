//! Batch maths on SIMD lanes, for loops over many things held as one array per field (x's, z's,
//! velocities): eight at a time, with a plain tail for what is left. Each function gives exactly
//! what its one-at-a-time loop would, so a game can switch to it without changing behaviour; the
//! harness (`bench.zig`) says whether it paid.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V2 = vec.V2;

pub const lanes = 8;
const F = @Vector(lanes, f32);

fn load(values: []const f32, at: usize) F {
    return values[at..][0..lanes].*;
}

/// The point nearest `center` on the ground and its squared distance, or null for none.
pub fn nearest(xs: []const f32, zs: []const f32, center: V2) ?struct { index: usize, d2: f32 } {
    std.debug.assert(xs.len == zs.len);
    if (xs.len == 0) return null;
    var best: f32 = std.math.inf(f32);
    var index: usize = 0;
    const cx: F = @splat(center[0]);
    const cz: F = @splat(center[1]);
    var i: usize = 0;
    while (i + lanes <= xs.len) : (i += lanes) {
        const dx = load(xs, i) - cx;
        const dz = load(zs, i) - cz;
        const d2 = dx * dx + dz * dz;
        const least = @reduce(.Min, d2);
        if (least < best) {
            best = least;
            const as_array: [lanes]f32 = d2;
            for (as_array, 0..) |d, k| if (d == least) {
                index = i + k;
                break;
            };
        }
    }
    while (i < xs.len) : (i += 1) {
        const dx = xs[i] - center[0];
        const dz = zs[i] - center[1];
        const d2 = dx * dx + dz * dz;
        if (d2 < best) {
            best = d2;
            index = i;
        }
    }
    return .{ .index = index, .d2 = best };
}

/// One step of falling motion for many bodies: velocity gains gravity, position gains velocity.
pub fn integrate(ys: []f32, xs: []f32, zs: []f32, vxs: []const f32, vys: []f32, vzs: []const f32, gravity: f32, dt: f32) void {
    const n = xs.len;
    std.debug.assert(ys.len == n and zs.len == n and vxs.len == n and vys.len == n and vzs.len == n);
    const step: F = @splat(dt);
    const fall: F = @splat(gravity * dt);
    var i: usize = 0;
    while (i + lanes <= n) : (i += lanes) {
        const vy = load(vys, i) - fall;
        vys[i..][0..lanes].* = vy;
        xs[i..][0..lanes].* = load(xs, i) + load(vxs, i) * step;
        ys[i..][0..lanes].* = load(ys, i) + vy * step;
        zs[i..][0..lanes].* = load(zs, i) + load(vzs, i) * step;
    }
    while (i < n) : (i += 1) {
        vys[i] -= gravity * dt;
        xs[i] += vxs[i] * dt;
        ys[i] += vys[i] * dt;
        zs[i] += vzs[i] * dt;
    }
}

/// A polynomial at many x's: `coefficients` lowest power first, by Horner's nested
/// multiplication. For a profile or a height curve worked out along a whole row at once.
pub fn horner(coefficients: []const f32, xs: []const f32, out: []f32) void {
    std.debug.assert(out.len == xs.len);
    var i: usize = 0;
    while (i + lanes <= xs.len) : (i += lanes) {
        const x = load(xs, i);
        var result: F = @splat(0);
        var c = coefficients.len;
        while (c > 0) {
            c -= 1;
            result = result * x + @as(F, @splat(coefficients[c]));
        }
        out[i..][0..lanes].* = result;
    }
    while (i < xs.len) : (i += 1) {
        var result: f32 = 0;
        var c = coefficients.len;
        while (c > 0) {
            c -= 1;
            result = result * xs[i] + coefficients[c];
        }
        out[i] = result;
    }
}

/// `x` to a whole power on every lane, by repeated squaring.
fn powi(x: anytype, exponent: u32) @TypeOf(x) {
    var result: @TypeOf(x) = if (@typeInfo(@TypeOf(x)) == .vector) @splat(1) else 1;
    var base = x;
    var power = exponent;
    while (power != 0) {
        if (power & 1 != 0) result *= base;
        power >>= 1;
        if (power != 0) base *= base;
    }
    return result;
}

/// The superellipsoid field at many points: `(x/a)^n + (y/b)^n + (z/c)^n - 1`, negative inside.
/// Sampling a solid at every corner of a grid is the hot loop of baking it.
pub fn superellipsoid(xs: []const f32, ys: []const f32, zs: []const f32, radii: [3]f32, exponent: u32, out: []f32) void {
    const n = xs.len;
    std.debug.assert(ys.len == n and zs.len == n and out.len == n);
    const a: F = @splat(radii[0]);
    const b: F = @splat(radii[1]);
    const c: F = @splat(radii[2]);
    const one: F = @splat(1);
    var i: usize = 0;
    while (i + lanes <= n) : (i += lanes) {
        out[i..][0..lanes].* = powi(load(xs, i) / a, exponent) + powi(load(ys, i) / b, exponent) + powi(load(zs, i) / c, exponent) - one;
    }
    while (i < n) : (i += 1) {
        out[i] = powi(xs[i] / radii[0], exponent) + powi(ys[i] / radii[1], exponent) + powi(zs[i] / radii[2], exponent) - 1;
    }
}

test "batch: a polynomial and a superellipsoid give what the one-at-a-time loops give" {
    const t = std.testing;
    const n = 29; // not a multiple of the lane count, so the tail runs too
    var xs: [n]f32 = undefined;
    var ys: [n]f32 = undefined;
    var zs: [n]f32 = undefined;
    for (&xs, &ys, &zs, 0..) |*x, *y, *z, i| {
        const f: f32 = @floatFromInt(i);
        x.* = @sin(f * 1.3) * 1.2;
        y.* = @cos(f * 0.7) * 1.2;
        z.* = @sin(f * 2.9) * 1.2;
    }
    const coefficients = [_]f32{ 1, 0.2, -0.3, 0.1, 0.05 };
    var got: [n]f32 = undefined;
    var want: [n]f32 = undefined;
    horner(&coefficients, &xs, &got);
    for (&want, xs) |*w, x| w.* = (((0.05 * x + 0.1) * x + -0.3) * x + 0.2) * x + 1;
    for (want, got) |w, g| try t.expectApproxEqAbs(w, g, 1e-6);
    // The lanes and the tail agree exactly: the same points in a different order give the same answers.
    var shifted: [n]f32 = undefined;
    var shifted_got: [n]f32 = undefined;
    for (&shifted, 0..) |*x, i| x.* = xs[(i + 5) % n];
    horner(&coefficients, &shifted, &shifted_got);
    for (0..n) |i| try t.expectEqual(got[(i + 5) % n], shifted_got[i]);
    horner(&.{}, &xs, &got);
    try t.expectEqual(@as(f32, 0), got[n - 1]);

    for ([_]u32{ 2, 4, 8, 16 }) |exponent| {
        superellipsoid(&xs, &ys, &zs, .{ 1.8, 0.8, 2.4 }, exponent, &got);
        for (0..n) |i| {
            const plain = powi(xs[i] / 1.8, exponent) + powi(ys[i] / 0.8, exponent) + powi(zs[i] / 2.4, exponent) - 1;
            try t.expectEqual(plain, got[i]);
        }
    }
    // A point on the skin is zero, and the middle is as far inside as it gets.
    superellipsoid(&.{ 1.8, 0 }, &.{ 0, 0 }, &.{ 0, 0 }, .{ 1.8, 0.8, 2.4 }, 8, got[0..2]);
    try t.expectApproxEqAbs(@as(f32, 0), got[0], 1e-6);
    try t.expectEqual(@as(f32, -1), got[1]);
}

test "batch: nearest and integrate give what the one-at-a-time loops give" {
    const t = std.testing;
    const n = 37; // not a multiple of the lane count, so the tail runs too
    var xs: [n]f32 = undefined;
    var zs: [n]f32 = undefined;
    for (&xs, &zs, 0..) |*x, *z, i| {
        const f: f32 = @floatFromInt(i);
        x.* = @sin(f * 1.7) * 30;
        z.* = @cos(f * 0.9) * 30;
    }
    for ([_]V2{ .{ 0, 0 }, .{ 25, -10 }, .{ -30, 30 } }) |center| {
        var want: usize = 0;
        var want_d2: f32 = std.math.inf(f32);
        for (xs, zs, 0..) |x, z, i| {
            const d2 = (x - center[0]) * (x - center[0]) + (z - center[1]) * (z - center[1]);
            if (d2 < want_d2) {
                want_d2 = d2;
                want = i;
            }
        }
        const got = nearest(&xs, &zs, center).?;
        try t.expectEqual(want, got.index);
        try t.expectApproxEqAbs(want_d2, got.d2, 1e-3);
    }
    try t.expect(nearest(&.{}, &.{}, .{ 0, 0 }) == null);

    var ys: [n]f32 = @splat(10);
    var vys: [n]f32 = @splat(3);
    var vxs: [n]f32 = undefined;
    var vzs: [n]f32 = undefined;
    for (&vxs, &vzs, 0..) |*vx, *vz, i| {
        vx.* = @floatFromInt(i);
        vz.* = -@as(f32, @floatFromInt(i));
    }
    var sx = xs;
    var sy = ys;
    var sz = zs;
    var svy = vys;
    integrate(&ys, &xs, &zs, &vxs, &vys, &vzs, 20, 0.01);
    for (0..n) |i| {
        svy[i] -= 20 * 0.01;
        sx[i] += vxs[i] * 0.01;
        sy[i] += svy[i] * 0.01;
        sz[i] += vzs[i] * 0.01;
    }
    try t.expectEqualSlices(f32, &sx, &xs);
    try t.expectEqualSlices(f32, &sy, &ys);
    try t.expectEqualSlices(f32, &sz, &zs);
    try t.expectEqualSlices(f32, &svy, &vys);
}
