//! Baking forged surfaces into meshes, for a game whose renderer wants vertex and index buffers
//! instead of drawing rings itself. `fromRings` turns any forged volume into a `Mesh`, with normals
//! and a UV unwrap (round the surface is U, along it is V). Its triangles are wound to face the
//! way the rings' normals do, whichever way round a generator ran its rings. The seam's vertices are doubled so a
//! texture wraps without smearing. `fromSheet` does the same for an open panel, whose U and V are
//! its own. The mesh is the kit's one mesh type (`Mesh.zig`), so what is baked here can be saved by
//! `forge_asset` and edited by `forge_edit` as it is; its vertices start white.
const std = @import("std");
const vec = @import("../math/vector.zig");

pub const Mesh = @import("Mesh.zig");
pub const Vertex = Mesh.Vertex;

/// Triangulate a `Rings` surface (anything with `position`, `normal`, `rows` and `segments`).
pub fn fromRings(allocator: std.mem.Allocator, rings: anytype) !Mesh {
    if (rings.rows < 2 or rings.segments < 3) return error.InvalidResolution;
    const stride = rings.segments + 1;
    const vertices = try allocator.alloc(Vertex, rings.rows * stride);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, (rings.rows - 1) * rings.segments * 6);
    errdefer allocator.free(indices);
    for (0..rings.rows) |i| {
        for (0..stride) |j| {
            const from = j % rings.segments;
            vertices[i * stride + j] = .{
                .position = rings.position[i][from],
                .normal = rings.normal[i][from],
                .uv = .{ vec.float(j) / vec.float(rings.segments), vec.float(i) / vec.float(rings.rows - 1) },
            };
        }
    }
    var cursor: usize = 0;
    for (0..rings.rows - 1) |i| {
        for (0..rings.segments) |j| {
            const a: u32 = @intCast(i * stride + j);
            const b: u32 = a + 1;
            const c: u32 = @intCast((i + 1) * stride + j);
            const d: u32 = c + 1;
            indices[cursor..][0..6].* = .{ a, b, c, b, d, c };
            cursor += 6;
        }
    }
    // Generators do not agree on which way round a ring runs (a sweep and a superellipsoid run
    // opposite ways), and the contract only promises outward normals. So wind by those: if the
    // triangles as laid face against the normals on the whole, turn every one.
    var agreement: f32 = 0;
    var t: usize = 0;
    while (t < indices.len) : (t += 3) {
        const p: vec.V3 = vertices[indices[t]].position;
        const q: vec.V3 = vertices[indices[t + 1]].position;
        const r: vec.V3 = vertices[indices[t + 2]].position;
        var stored: vec.V3 = @splat(0);
        for (indices[t..][0..3]) |index| stored += vertices[index].normal;
        agreement += vec.dot(vec.cross(q - p, r - p), stored);
    }
    if (agreement < 0) {
        t = 0;
        while (t < indices.len) : (t += 3) std.mem.swap(u32, &indices[t + 1], &indices[t + 2]);
    }
    return .{ .vertices = vertices, .indices = indices };
}

/// Triangulate a `Sheet` (anything with `position`, `normal`, `rows` and `cols`). Its triangles
/// face the way the sheet does.
pub fn fromSheet(allocator: std.mem.Allocator, sheet: anytype) !Mesh {
    if (sheet.rows < 2 or sheet.cols < 2) return error.InvalidResolution;
    const vertices = try allocator.alloc(Vertex, sheet.rows * sheet.cols);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, (sheet.rows - 1) * (sheet.cols - 1) * 6);
    errdefer allocator.free(indices);
    for (0..sheet.rows) |i| {
        for (0..sheet.cols) |j| {
            vertices[i * sheet.cols + j] = .{
                .position = sheet.position[i][j],
                .normal = sheet.normal[i][j],
                .uv = .{ vec.float(j) / vec.float(sheet.cols - 1), vec.float(i) / vec.float(sheet.rows - 1) },
            };
        }
    }
    var cursor: usize = 0;
    for (0..sheet.rows - 1) |i| {
        for (0..sheet.cols - 1) |j| {
            const a: u32 = @intCast(i * sheet.cols + j);
            const b: u32 = a + 1;
            const c: u32 = @intCast((i + 1) * sheet.cols + j);
            const d: u32 = c + 1;
            indices[cursor..][0..6].* = .{ a, c, b, b, c, d };
            cursor += 6;
        }
    }
    return .{ .vertices = vertices, .indices = indices };
}

test "indexed mesh: a sheet becomes a grid of triangles that face the way it does" {
    const sheets = @import("../surfaces/sheet.zig");
    const allocator = std.testing.allocator;
    const Hill = struct {
        pub fn at(_: @This(), u: f32, v: f32) vec.V3 {
            const x = u * 2 - 1;
            const z = v * 2 - 1;
            return .{ x, 1 - x * x - z * z, z };
        }
    };
    const ground = sheets.sample(sheets.Sheet(8, 8), Hill{}, 6, 7);
    const mesh = try fromSheet(allocator, ground);
    defer mesh.deinit(allocator);
    try std.testing.expectEqual(@as(usize, 6 * 7), mesh.vertices.len);
    try std.testing.expectEqual(@as(usize, 5 * 6 * 6), mesh.indices.len);
    try std.testing.expectEqual([2]f32{ 1, 1 }, mesh.vertices[41].uv);
    var i: usize = 0;
    while (i < mesh.indices.len) : (i += 3) {
        const a: vec.V3 = mesh.vertices[mesh.indices[i]].position;
        const b: vec.V3 = mesh.vertices[mesh.indices[i + 1]].position;
        const c: vec.V3 = mesh.vertices[mesh.indices[i + 2]].position;
        const face = vec.cross(b - a, c - a);
        // Ground faces up, and each triangle agrees with the normals at its corners.
        try std.testing.expect(face[1] > 0);
        const out: vec.V3 = mesh.vertices[mesh.indices[i]].normal;
        try std.testing.expect(vec.dot(face, out) > 0);
    }
    try std.testing.expectError(error.InvalidResolution, fromSheet(allocator, sheets.Sheet(8, 8){}));
}

test "indexed mesh: a swept tube becomes vertices and triangles that face outward" {
    const Bezier3 = @import("../curves/bezier.zig").Bezier3;
    const sweep = @import("../surfaces/sweep.zig");
    const allocator = std.testing.allocator;
    const tube = sweep.Tube(32, 32).init(Bezier3.line(.{ 0, 0, 0 }, .{ 0, 2, 0 }), .{ .rows = 16, .segments = 12, .root_radius = 0.3, .tip_radius = 0.3, .cap_end = false }, .{ 1, 0, 0 });
    const mesh = try fromRings(allocator, tube.rings);
    defer mesh.deinit(allocator);
    try std.testing.expectEqual(@as(usize, 16 * 13), mesh.vertices.len);
    try std.testing.expectEqual(@as(usize, 15 * 12 * 6), mesh.indices.len);
    // The seam is doubled: same place, U at zero and at one.
    try std.testing.expectEqual(mesh.vertices[0].position, mesh.vertices[12].position);
    try std.testing.expectApproxEqAbs(@as(f32, 1), mesh.vertices[12].uv[0], 0.0001);
    var i: usize = 0;
    while (i < mesh.indices.len) : (i += 3) {
        const a: vec.V3 = mesh.vertices[mesh.indices[i]].position;
        const b: vec.V3 = mesh.vertices[mesh.indices[i + 1]].position;
        const c: vec.V3 = mesh.vertices[mesh.indices[i + 2]].position;
        const face = vec.cross(b - a, c - a);
        const out: vec.V3 = mesh.vertices[mesh.indices[i]].normal;
        try std.testing.expect(vec.dot(face, out) > 0);
    }
    try std.testing.expectError(error.InvalidResolution, fromRings(allocator, sweep.Tube(32, 32).Rings{}));
}

test "indexed mesh: a superellipsoid faces outward too, as it is and mirrored" {
    const superquadric = @import("../surfaces/superquadric.zig");
    const R = @import("../surfaces/rings.zig").Rings(16, 16);
    const allocator = std.testing.allocator;
    // Its rings run round the other way from a sweep's, and a mirrored basis turns them again.
    for ([_]vec.Basis{ .{}, .{ .z = .{ 0, 0, -1 }, .o = .{ 3, 1, 0 } } }) |basis| {
        const mesh = try fromRings(allocator, superquadric.rings(R, basis, .{ 1, 0.6, 0.8 }, 0.7, 1.2, 9, 12));
        defer mesh.deinit(allocator);
        var facing_out: usize = 0;
        var facing_in: usize = 0;
        var i: usize = 0;
        while (i < mesh.indices.len) : (i += 3) {
            const a: vec.V3 = mesh.vertices[mesh.indices[i]].position;
            const b: vec.V3 = mesh.vertices[mesh.indices[i + 1]].position;
            const c: vec.V3 = mesh.vertices[mesh.indices[i + 2]].position;
            const face = vec.cross(b - a, c - a);
            // A sliver at a pole (its points a rounding error apart) has no area and no side.
            if (vec.dot(face, face) < 1e-9) continue;
            // Outward from the middle of a convex solid is away from its centre.
            if (vec.dot(face, (a + b + c) / @as(vec.V3, @splat(3)) - basis.o) > 0) facing_out += 1 else facing_in += 1;
        }
        try std.testing.expect(facing_out > 150);
        try std.testing.expectEqual(@as(usize, 0), facing_in);
    }
}
