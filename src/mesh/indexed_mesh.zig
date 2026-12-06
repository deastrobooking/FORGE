//! An indexed triangle mesh, for a game whose renderer wants vertex and index buffers instead of
//! drawing rings itself. `fromRings` turns any forged surface into one, with normals and a UV
//! unwrap (round the surface is U, along it is V). The seam's vertices are doubled so a texture
//! wraps without smearing.
const std = @import("std");
const vec = @import("../math/vector.zig");

pub const Vertex = struct {
    position: [3]f32,
    normal: [3]f32,
    uv: [2]f32,
};

pub const Mesh = struct {
    vertices: []Vertex,
    indices: []u32,

    pub fn deinit(self: Mesh, allocator: std.mem.Allocator) void {
        allocator.free(self.vertices);
        allocator.free(self.indices);
    }
};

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
    return .{ .vertices = vertices, .indices = indices };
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
