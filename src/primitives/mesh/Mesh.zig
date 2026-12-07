//! The mesh every part of Forge agrees on: vertices and the triangles that index them. Rings,
//! sheets and fields bake into one (`indexed_mesh.zig`, `forge_field.bake`), the asset format
//! saves one (`forge_asset.Model`), the mesh editor edits one (`forge_edit`), and a game hands
//! one to its renderer. This file is the type itself, so `Mesh.Vertex` and `Mesh.cube` read as
//! they are written.
//!
//! A vertex is laid out as it is stored and uploaded: position, normal, UV and colour, eleven
//! floats with no padding. Colour is white unless something paints it. Below the type are the
//! stock solids a level is blocked out with (cube, block, quarter pipe, wheel, tube, orb, drum,
//! spike, shrub); each takes an allocator and the caller frees the result with `deinit`.
const std = @import("std");
const Mesh = @This();
pub const Vertex = extern struct { position: [3]f32, normal: [3]f32, uv: [2]f32, color: [3]f32 = .{ 1, 1, 1 } };
vertices: []Vertex,
indices: []u32,

pub fn deinit(self: Mesh, allocator: std.mem.Allocator) void {
    allocator.free(self.indices);
    allocator.free(self.vertices);
}

pub fn cube(allocator: std.mem.Allocator) !Mesh {
    const vertices = try allocator.alloc(Vertex, 24);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, 36);
    const normals = [6][3]f32{ .{ 0, 0, -1 }, .{ 0, 0, 1 }, .{ -1, 0, 0 }, .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 0, -1, 0 } };
    const corners = [6][4][3]f32{
        .{ .{ -0.5, 0, -0.5 }, .{ -0.5, 2, -0.5 }, .{ 0.5, 2, -0.5 }, .{ 0.5, 0, -0.5 } },
        .{ .{ 0.5, 0, 0.5 }, .{ 0.5, 2, 0.5 }, .{ -0.5, 2, 0.5 }, .{ -0.5, 0, 0.5 } },
        .{ .{ -0.5, 0, 0.5 }, .{ -0.5, 2, 0.5 }, .{ -0.5, 2, -0.5 }, .{ -0.5, 0, -0.5 } },
        .{ .{ 0.5, 0, -0.5 }, .{ 0.5, 2, -0.5 }, .{ 0.5, 2, 0.5 }, .{ 0.5, 0, 0.5 } },
        .{ .{ -0.5, 2, -0.5 }, .{ -0.5, 2, 0.5 }, .{ 0.5, 2, 0.5 }, .{ 0.5, 2, -0.5 } },
        .{ .{ -0.5, 0, 0.5 }, .{ -0.5, 0, -0.5 }, .{ 0.5, 0, -0.5 }, .{ 0.5, 0, 0.5 } },
    };
    const uv = [4][2]f32{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 1, 0 } };
    for (0..6) |face| {
        for (0..4) |v| vertices[face * 4 + v] = .{ .position = corners[face][v], .normal = normals[face], .uv = uv[v] };
        for ([_]u32{ 0, 1, 2, 0, 2, 3 }, 0..) |offset, i| indices[face * 6 + i] = @as(u32, @intCast(face * 4)) + offset;
    }
    return .{ .vertices = vertices, .indices = indices };
}

/// Centered unit cube (-0.5..0.5 on each axis) for instances scaled per axis.
pub fn block(allocator: std.mem.Allocator) !Mesh {
    const mesh = try cube(allocator);
    for (mesh.vertices) |*v| v.position[1] = v.position[1] / 2 - 0.5;
    return mesh;
}

/// A unit quarter-pipe (bowl wall) in [-0.5, 0.5] on every axis: flat floor at the -x edge
/// curving smoothly up to a vertical face at +x, solid underneath, extruded along z. Scaled by a
/// piece's size it makes skate-bowl transitions that draw and collide as one smooth surface.
pub const pipe_segments = 12;
pub fn quarterPipe(allocator: std.mem.Allocator) !Mesh {
    const n = pipe_segments;
    // Riding surface strip, back face, floor, and a fan cap at each end.
    const vertex_count = (n + 1) * 2 + 4 + 4 + 2 * (n + 2);
    const index_count = n * 6 + 6 + 6 + 2 * n * 3;
    const vertices = try allocator.alloc(Vertex, vertex_count);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, index_count);
    var v: usize = 0;
    var i: usize = 0;
    const Build = struct {
        fn point(t: usize) [2]f32 {
            const theta = @as(f32, @floatFromInt(t)) / n * std.math.pi / 2.0;
            return .{ -0.5 + @sin(theta), 0.5 - @cos(theta) };
        }
        /// Adds a triangle wound so its face normal agrees with `outward`.
        fn tri(vs: []const Vertex, out: []u32, at: *usize, a: usize, b: usize, c: usize, outward: [3]f32) void {
            const pa = vs[a].position;
            const pb = vs[b].position;
            const pc = vs[c].position;
            const u = [3]f32{ pb[0] - pa[0], pb[1] - pa[1], pb[2] - pa[2] };
            const w = [3]f32{ pc[0] - pa[0], pc[1] - pa[1], pc[2] - pa[2] };
            const cross = [3]f32{ u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0] };
            const agree = cross[0] * outward[0] + cross[1] * outward[1] + cross[2] * outward[2] >= 0;
            out[at.*] = @intCast(a);
            out[at.* + 1] = @intCast(if (agree) b else c);
            out[at.* + 2] = @intCast(if (agree) c else b);
            at.* += 3;
        }
    };
    // Surface: normals point at the curve's centre (-0.5, 0.5), up and back toward the floor.
    for (0..n + 1) |t| {
        const p = Build.point(t);
        const theta = @as(f32, @floatFromInt(t)) / n * std.math.pi / 2.0;
        const normal = [3]f32{ -@sin(theta), @cos(theta), 0 };
        for ([_]f32{ -0.5, 0.5 }) |z| {
            vertices[v] = .{ .position = .{ p[0], p[1], z }, .normal = normal, .uv = .{ @as(f32, @floatFromInt(t)) / n, z + 0.5 } };
            v += 1;
        }
    }
    for (0..n) |t| {
        const a = t * 2;
        const mid_theta = (@as(f32, @floatFromInt(t)) + 0.5) / n * std.math.pi / 2.0;
        const outward = [3]f32{ -@sin(mid_theta), @cos(mid_theta), 0 };
        Build.tri(vertices, indices, &i, a, a + 2, a + 1, outward);
        Build.tri(vertices, indices, &i, a + 1, a + 2, a + 3, outward);
    }
    // Back (+x) and floor (-y) faces.
    const quads = [2]struct { corners: [4][3]f32, normal: [3]f32 }{
        .{ .corners = .{ .{ 0.5, -0.5, -0.5 }, .{ 0.5, 0.5, -0.5 }, .{ 0.5, 0.5, 0.5 }, .{ 0.5, -0.5, 0.5 } }, .normal = .{ 1, 0, 0 } },
        .{ .corners = .{ .{ -0.5, -0.5, -0.5 }, .{ 0.5, -0.5, -0.5 }, .{ 0.5, -0.5, 0.5 }, .{ -0.5, -0.5, 0.5 } }, .normal = .{ 0, -1, 0 } },
    };
    for (quads) |q| {
        const base = v;
        for (q.corners, 0..) |c, k| {
            vertices[v] = .{ .position = c, .normal = q.normal, .uv = .{ @floatFromInt(k & 1), @floatFromInt(k >> 1) } };
            v += 1;
        }
        Build.tri(vertices, indices, &i, base, base + 1, base + 2, q.normal);
        Build.tri(vertices, indices, &i, base, base + 2, base + 3, q.normal);
    }
    // End caps: a fan from the bottom back corner, which sees the whole curve.
    for ([_]f32{ -0.5, 0.5 }) |z| {
        const normal = [3]f32{ 0, 0, if (z < 0) -1 else 1 };
        const corner = v;
        vertices[v] = .{ .position = .{ 0.5, -0.5, z }, .normal = normal, .uv = .{ 1, 0 } };
        v += 1;
        for (0..n + 1) |t| {
            const p = Build.point(t);
            vertices[v] = .{ .position = .{ p[0], p[1], z }, .normal = normal, .uv = .{ p[0] + 0.5, p[1] + 0.5 } };
            v += 1;
        }
        for (0..n) |t| Build.tri(vertices, indices, &i, corner, corner + 1 + t, corner + 2 + t, normal);
    }
    std.debug.assert(v == vertex_count and i == index_count);
    return .{ .vertices = vertices, .indices = indices };
}

test "quarter pipe: a closed solid in the unit box, flat at one edge and vertical at the other" {
    const pipe = try quarterPipe(std.testing.allocator);
    defer pipe.deinit(std.testing.allocator);
    for (pipe.vertices) |vertex| for (vertex.position) |c| try std.testing.expect(c >= -0.5001 and c <= 0.5001);
    // Every edge is shared by exactly two triangles: the solid is watertight for collision.
    var edges = std.AutoHashMap([2][3]i32, u32).init(std.testing.allocator);
    defer edges.deinit();
    var t: usize = 0;
    while (t < pipe.indices.len) : (t += 3) for (0..3) |k| {
        var a = pipe.vertices[pipe.indices[t + k]].position;
        var b = pipe.vertices[pipe.indices[t + (k + 1) % 3]].position;
        var ka: [3]i32 = undefined;
        var kb: [3]i32 = undefined;
        for (0..3) |d| {
            ka[d] = @intFromFloat(@round(a[d] * 10000));
            kb[d] = @intFromFloat(@round(b[d] * 10000));
        }
        const key: [2][3]i32 = if (std.mem.lessThan(i32, &ka, &kb)) .{ ka, kb } else .{ kb, ka };
        _ = &a;
        _ = &b;
        const entry = try edges.getOrPutValue(key, 0);
        entry.value_ptr.* += 1;
    };
    var it = edges.valueIterator();
    while (it.next()) |count| try std.testing.expectEqual(@as(u32, 2), count.*);
    // The surface starts level (normal straight up) and ends vertical (normal along -x).
    try std.testing.expectApproxEqAbs(@as(f32, 1), pipe.vertices[0].normal[1], 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -1), pipe.vertices[pipe_segments * 2].normal[0], 1e-5);
}

/// Unit-diameter, unit-width cylinder along X (a wheel). UVs stripe around the rim so spin
/// is visible under the checker texture.
pub fn wheel(allocator: std.mem.Allocator) !Mesh {
    const segments = 16;
    const vertices = try allocator.alloc(Vertex, segments * 4 + 4);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, segments * 12);
    for (0..segments + 1) |i| {
        const a = @as(f32, @floatFromInt(i)) / segments * 2 * std.math.pi;
        const y = @cos(a) * 0.5;
        const z = @sin(a) * 0.5;
        const v = @as(f32, @floatFromInt(i)) / segments * 8;
        vertices[i * 2] = .{ .position = .{ -0.5, y, z }, .normal = .{ 0, y * 2, z * 2 }, .uv = .{ 0, v } };
        vertices[i * 2 + 1] = .{ .position = .{ 0.5, y, z }, .normal = .{ 0, y * 2, z * 2 }, .uv = .{ 0.5, v } };
    }
    // Caps: one center vertex per side plus a ring.
    const cap = (segments + 1) * 2;
    for ([_]f32{ -0.5, 0.5 }, 0..) |x, side| {
        vertices[cap + side] = .{ .position = .{ x, 0, 0 }, .normal = .{ x * 2, 0, 0 }, .uv = .{ 0.25, 0.25 } };
    }
    const ring = cap + 2;
    for (0..segments) |i| {
        const a = @as(f32, @floatFromInt(i)) / segments * 2 * std.math.pi;
        for ([_]f32{ -0.5, 0.5 }, 0..) |x, side| {
            vertices[ring + i * 2 + side] = .{ .position = .{ x, @cos(a) * 0.5, @sin(a) * 0.5 }, .normal = .{ x * 2, 0, 0 }, .uv = .{ 0.25 + @cos(a) * 0.2, 0.25 + @sin(a) * 0.2 } };
        }
    }
    var n: usize = 0;
    for (0..segments) |i| {
        const a: u32 = @intCast(i * 2);
        for ([_]u32{ a, a + 2, a + 1, a + 1, a + 2, a + 3 }) |index| {
            indices[n] = index;
            n += 1;
        }
        const r0: u32 = @intCast(ring + i * 2);
        const r1: u32 = @intCast(ring + ((i + 1) % segments) * 2);
        for ([_]u32{ @intCast(cap), r1, r0, @intCast(cap + 1), r0 + 1, r1 + 1 }) |index| {
            indices[n] = index;
            n += 1;
        }
    }
    return .{ .vertices = vertices, .indices = indices };
}

/// A closed round pipe of unit diameter and unit length along z, centred on the origin, so it
/// scales like a box beam: x and y for the bore, z for the run. UVs are zero, so the surface
/// checker never patterns it.
pub fn tube(allocator: std.mem.Allocator) !Mesh {
    const sides = 12;
    const vertices = try allocator.alloc(Vertex, sides * 4 + 2);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, sides * 12);
    for (0..sides) |i| {
        const a = @as(f32, @floatFromInt(i)) / sides * 2 * std.math.pi;
        const c = @cos(a);
        const s = @sin(a);
        vertices[i] = .{ .position = .{ c * 0.5, s * 0.5, -0.5 }, .normal = .{ c, s, 0 }, .uv = .{ 0, 0 } };
        vertices[sides + i] = .{ .position = .{ c * 0.5, s * 0.5, 0.5 }, .normal = .{ c, s, 0 }, .uv = .{ 0, 0 } };
        vertices[sides * 2 + i] = .{ .position = .{ c * 0.5, s * 0.5, -0.5 }, .normal = .{ 0, 0, -1 }, .uv = .{ 0, 0 } };
        vertices[sides * 3 + i] = .{ .position = .{ c * 0.5, s * 0.5, 0.5 }, .normal = .{ 0, 0, 1 }, .uv = .{ 0, 0 } };
    }
    vertices[sides * 4] = .{ .position = .{ 0, 0, -0.5 }, .normal = .{ 0, 0, -1 }, .uv = .{ 0, 0 } };
    vertices[sides * 4 + 1] = .{ .position = .{ 0, 0, 0.5 }, .normal = .{ 0, 0, 1 }, .uv = .{ 0, 0 } };
    for (0..sides) |i| {
        const at: u32 = @intCast(i);
        const next: u32 = @intCast((i + 1) % sides);
        const s: u32 = sides;
        // Counter-clockwise seen from outside, matching `block`.
        const wall = [_]u32{ at, next, s + at, next, s + next, s + at };
        const back = [_]u32{ s * 4, s * 2 + next, s * 2 + at };
        const front = [_]u32{ s * 4 + 1, s * 3 + at, s * 3 + next };
        for (wall, 0..) |v, j| indices[i * 12 + j] = v;
        for (back, 0..) |v, j| indices[i * 12 + 6 + j] = v;
        for (front, 0..) |v, j| indices[i * 12 + 9 + j] = v;
    }
    return .{ .vertices = vertices, .indices = indices };
}

test "tube: a closed unit pipe along z whose faces point outward" {
    var mesh = try tube(std.testing.allocator);
    defer mesh.deinit(std.testing.allocator);
    var lo: [3]f32 = @splat(std.math.inf(f32));
    var hi: [3]f32 = @splat(-std.math.inf(f32));
    for (mesh.vertices) |v| for (v.position, 0..) |p, axis| {
        lo[axis] = @min(lo[axis], p);
        hi[axis] = @max(hi[axis], p);
    };
    for (0..3) |axis| try std.testing.expectApproxEqAbs(@as(f32, 1), hi[axis] - lo[axis], 1e-5);
    var i: usize = 0;
    while (i < mesh.indices.len) : (i += 3) {
        const a = mesh.vertices[mesh.indices[i]].position;
        const b = mesh.vertices[mesh.indices[i + 1]].position;
        const c = mesh.vertices[mesh.indices[i + 2]].position;
        const u: [3]f32 = .{ b[0] - a[0], b[1] - a[1], b[2] - a[2] };
        const w: [3]f32 = .{ c[0] - a[0], c[1] - a[1], c[2] - a[2] };
        const n: [3]f32 = .{ u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0] };
        const centre: [3]f32 = .{ (a[0] + b[0] + c[0]) / 3, (a[1] + b[1] + c[1]) / 3, (a[2] + b[2] + c[2]) / 3 };
        // Wall faces point away from the axis; caps point along it.
        const out: [3]f32 = if (@abs(n[2]) > @abs(n[0]) + @abs(n[1])) .{ 0, 0, centre[2] } else .{ centre[0], centre[1], 0 };
        try std.testing.expect(n[0] * out[0] + n[1] * out[1] + n[2] * out[2] > 0);
    }
}

/// Smooth sphere of unit diameter, centred on the origin. UVs are all zero so the surface checker
/// never patterns it (a game tints it per part).
pub fn orb(allocator: std.mem.Allocator) !Mesh {
    const rows = 10;
    const cols = 16;
    const vertices = try allocator.alloc(Vertex, (rows + 1) * (cols + 1));
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, rows * cols * 6);
    for (0..rows + 1) |r| for (0..cols + 1) |c| {
        const lat = std.math.pi * @as(f32, @floatFromInt(r)) / rows;
        const lon = 2 * std.math.pi * @as(f32, @floatFromInt(c)) / cols;
        const n = [3]f32{ @sin(lat) * @cos(lon), @cos(lat), @sin(lat) * @sin(lon) };
        vertices[r * (cols + 1) + c] = .{ .position = .{ n[0] * 0.5, n[1] * 0.5, n[2] * 0.5 }, .normal = n, .uv = .{ 0, 0 } };
    };
    var k: usize = 0;
    for (0..rows) |r| for (0..cols) |c| {
        const a: u32 = @intCast(r * (cols + 1) + c);
        const b: u32 = a + cols + 1;
        // Wound to face outward, like every solid here.
        for ([_]u32{ a, a + 1, b, a + 1, b + 1, b }) |i| {
            indices[k] = i;
            k += 1;
        }
    };
    return .{ .vertices = vertices, .indices = indices };
}

/// A closed cylinder of unit diameter and unit height standing on y = 0 (barrels, gas bottles,
/// drums): scale x and z for the width, y for the height.
pub fn drum(allocator: std.mem.Allocator) !Mesh {
    const sides = 16;
    // A ring pair for the wall, plus a centre vertex and ring for each cap.
    const vertices = try allocator.alloc(Vertex, sides * 4 + 2);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, sides * 12);
    for (0..sides) |i| {
        const a = @as(f32, @floatFromInt(i)) / sides * 2 * std.math.pi;
        const c = @cos(a);
        const s = @sin(a);
        vertices[i] = .{ .position = .{ c * 0.5, 0, s * 0.5 }, .normal = .{ c, 0, s }, .uv = .{ 0, 0 } };
        vertices[sides + i] = .{ .position = .{ c * 0.5, 1, s * 0.5 }, .normal = .{ c, 0, s }, .uv = .{ 0, 0 } };
        vertices[sides * 2 + i] = .{ .position = .{ c * 0.5, 0, s * 0.5 }, .normal = .{ 0, -1, 0 }, .uv = .{ 0, 0 } };
        vertices[sides * 3 + i] = .{ .position = .{ c * 0.5, 1, s * 0.5 }, .normal = .{ 0, 1, 0 }, .uv = .{ 0, 0 } };
    }
    vertices[sides * 4] = .{ .position = .{ 0, 0, 0 }, .normal = .{ 0, -1, 0 }, .uv = .{ 0, 0 } };
    vertices[sides * 4 + 1] = .{ .position = .{ 0, 1, 0 }, .normal = .{ 0, 1, 0 }, .uv = .{ 0, 0 } };
    for (0..sides) |i| {
        const at: u32 = @intCast(i);
        const next: u32 = @intCast((i + 1) % sides);
        const s: u32 = sides;
        // Wound to face outward, like every solid here.
        const quad = [_]u32{ at, s + at, next, next, s + at, s + next };
        const bottom = [_]u32{ s * 4, s * 2 + at, s * 2 + next };
        const top = [_]u32{ s * 4 + 1, s * 3 + next, s * 3 + at };
        for (quad, 0..) |v, j| indices[i * 12 + j] = v;
        for (bottom, 0..) |v, j| indices[i * 12 + 6 + j] = v;
        for (top, 0..) |v, j| indices[i * 12 + 9 + j] = v;
    }
    return .{ .vertices = vertices, .indices = indices };
}

test "drum: a closed unit cylinder standing on the ground" {
    var mesh = try drum(std.testing.allocator);
    defer mesh.deinit(std.testing.allocator);
    var lo: [3]f32 = @splat(std.math.inf(f32));
    var hi: [3]f32 = @splat(-std.math.inf(f32));
    for (mesh.vertices) |v| for (v.position, 0..) |p, axis| {
        lo[axis] = @min(lo[axis], p);
        hi[axis] = @max(hi[axis], p);
    };
    try std.testing.expectEqual(@as(f32, 0), lo[1]);
    try std.testing.expectEqual(@as(f32, 1), hi[1]);
    try std.testing.expectApproxEqAbs(@as(f32, 1), hi[0] - lo[0], 1e-5);
    for (mesh.indices) |i| try std.testing.expect(i < mesh.vertices.len);
}

/// A smooth cone of unit base diameter: base at the origin, tip at +y (ears, beaks, horns).
pub fn spike(allocator: std.mem.Allocator) !Mesh {
    const sides = 12;
    const vertices = try allocator.alloc(Vertex, sides * 2 + 1);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, sides * 6);
    const slope = 0.5;
    for (0..sides) |i| {
        const a = @as(f32, @floatFromInt(i)) / sides * 2 * std.math.pi;
        const n = [3]f32{ @cos(a), slope, @sin(a) };
        const l = @sqrt(1 + slope * slope);
        vertices[i] = .{ .position = .{ @cos(a) * 0.5, 0, @sin(a) * 0.5 }, .normal = .{ n[0] / l, n[1] / l, n[2] / l }, .uv = .{ 0, 0 } };
        vertices[sides + i] = .{ .position = .{ 0, 1, 0 }, .normal = .{ n[0] / l, n[1] / l, n[2] / l }, .uv = .{ 0, 0 } };
    }
    vertices[sides * 2] = .{ .position = .{ 0, 0, 0 }, .normal = .{ 0, -1, 0 }, .uv = .{ 0, 0 } };
    for (0..sides) |i| {
        const next: u32 = @intCast((i + 1) % sides);
        const at: u32 = @intCast(i);
        for ([_]u32{ at, sides + at, next, next, sides * 2, at }, 0..) |v, j| indices[i * 6 + j] = v;
    }
    return .{ .vertices = vertices, .indices = indices };
}

/// A faceted, six-sided shrub: a low spire of six flat faces, made once and drawn many times.
pub fn vegetation(allocator: std.mem.Allocator) !Mesh {
    const vertices = try allocator.alloc(Vertex, 18);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, 18);
    for (0..6) |i| {
        const a = @as(f32, @floatFromInt(i)) * std.math.pi / 3;
        const b = @as(f32, @floatFromInt(i + 1)) * std.math.pi / 3;
        const p = [3]f32{ @cos(a) * 0.8, 0, @sin(a) * 0.8 };
        const q = [3]f32{ @cos(b) * 0.8, 0, @sin(b) * 0.8 };
        const mid = (a + b) / 2;
        const normal = [3]f32{ @cos(mid) * 0.94, 0.341, @sin(mid) * 0.94 };
        vertices[i * 3] = .{ .position = p, .normal = normal, .uv = .{ 0, 0 } };
        vertices[i * 3 + 1] = .{ .position = .{ 0, 2, 0 }, .normal = normal, .uv = .{ 0.5, 1 } };
        vertices[i * 3 + 2] = .{ .position = q, .normal = normal, .uv = .{ 1, 0 } };
    }
    for (indices, 0..) |*v, i| v.* = @intCast(i);
    return .{ .vertices = vertices, .indices = indices };
}

test "every stock solid is wound to face outward, so normals rebuilt from its triangles stay put" {
    const allocator = std.testing.allocator;
    inline for (.{ "cube", "block", "quarterPipe", "wheel", "tube", "orb", "drum", "spike", "vegetation" }) |name| {
        const mesh = try @field(Mesh, name)(allocator);
        defer mesh.deinit(allocator);
        var t: usize = 0;
        while (t < mesh.indices.len) : (t += 3) {
            const a: @Vector(3, f32) = mesh.vertices[mesh.indices[t]].position;
            const e1 = @as(@Vector(3, f32), mesh.vertices[mesh.indices[t + 1]].position) - a;
            const e2 = @as(@Vector(3, f32), mesh.vertices[mesh.indices[t + 2]].position) - a;
            const face = @Vector(3, f32){ e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0] };
            // A sliver at a pole has no area and no side.
            if (@reduce(.Add, face * face) < 1e-14) continue;
            var stored: @Vector(3, f32) = @splat(0);
            for (mesh.indices[t..][0..3]) |index| stored += mesh.vertices[index].normal;
            errdefer std.debug.print("{s}, triangle {d}\n", .{ name, t / 3 });
            try std.testing.expect(@reduce(.Add, face * stored) > 0);
        }
    }
}
