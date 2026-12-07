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
