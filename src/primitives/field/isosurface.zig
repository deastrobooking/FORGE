//! Finding a field's skin and baking it into a mesh. The box is cut into cells; every cell the
//! skin passes through gets one vertex, placed where the skin crosses the cell's edges and then
//! brought onto the skin itself; and every cell edge the skin crosses gets a quad joining the four
//! cells round it. (This is the surface-nets way: no tables, quads that follow the shape, and one
//! vertex a cell.) Normals come from the field's gradient, so they are as exact as the field's.
//!
//! This is a bake: it takes an allocator, samples the field at every cell corner, and is meant to
//! run when a shape changes, not every frame. Detail smaller than a cell is lost, and a sharp
//! crease comes out as eased as the cells are wide.
const std = @import("std");
const forge = @import("forge");
const solve = @import("solve.zig");
const vec = forge.vec;
const V3 = forge.V3;
const Mesh = forge.mesh.Mesh;
const Vertex = forge.mesh.Vertex;

/// The part of space to bake. It should hold the whole shape: where the skin runs out through a
/// wall of the box the mesh is left open there.
pub const Box = struct {
    min: V3,
    max: V3,
};

pub const Options = struct {
    /// Cells along x, y and z, at least two each. The work and the memory grow with their product.
    cells: [3]usize = .{ 24, 24, 24 },
    /// Halvings of each crossed edge before the straight guess (`solve.bracket`). A high power
    /// changes value fast near its skin and wants three or four; a gentle field needs none.
    refine: usize = 3,
    /// Newton steps that bring each vertex onto the skin, held inside its own cell.
    settle: usize = 2,
};

const none = std.math.maxInt(u32);

/// The field's values at the corners of the cells, and where those corners are.
const Samples = struct {
    values: []const f32,
    cells: [3]usize,
    min: V3,
    step: V3,

    fn value(self: Samples, i: usize, j: usize, k: usize) f32 {
        return self.values[(k * (self.cells[1] + 1) + j) * (self.cells[0] + 1) + i];
    }

    fn inside(self: Samples, i: usize, j: usize, k: usize) bool {
        return self.value(i, j, k) < 0;
    }

    fn corner(self: Samples, i: usize, j: usize, k: usize) V3 {
        return self.min + self.step * V3{ vec.float(i), vec.float(j), vec.float(k) };
    }

    fn cell(self: Samples, i: usize, j: usize, k: usize) usize {
        return (k * self.cells[1] + j) * self.cells[0] + i;
    }

    /// Whether the skin passes through the cell whose lowest corner is `i`, `j`, `k`.
    fn crossed(self: Samples, i: usize, j: usize, k: usize) bool {
        const first = self.inside(i, j, k);
        for (1..8) |c| {
            if (self.inside(i + (c & 1), j + ((c >> 1) & 1), k + (c >> 2)) != first) return true;
        }
        return false;
    }
};

/// Bake the skin of `field` (anything with `value(point)`, negative inside) within `box`. The
/// caller owns the mesh and frees it with `deinit`. Its triangles and normals face outward. A
/// field has no unwrap, so each vertex's UV is its place across the box, seen from the front
/// (x and y).
pub fn bake(allocator: std.mem.Allocator, field: anytype, box: Box, options: Options) !Mesh {
    const nx, const ny, const nz = options.cells;
    if (nx < 2 or ny < 2 or nz < 2) return error.InvalidResolution;
    const size = box.max - box.min;
    if (!(size[0] > 0 and size[1] > 0 and size[2] > 0)) return error.InvalidBox;
    const step = size / V3{ vec.float(nx), vec.float(ny), vec.float(nz) };

    const values = try allocator.alloc(f32, (nx + 1) * (ny + 1) * (nz + 1));
    defer allocator.free(values);
    const samples: Samples = .{ .values = values, .cells = options.cells, .min = box.min, .step = step };
    for (0..nz + 1) |k| for (0..ny + 1) |j| for (0..nx + 1) |i| {
        values[(k * (ny + 1) + j) * (nx + 1) + i] = field.value(samples.corner(i, j, k));
    };

    // Number the cells the skin passes through: each will hold one vertex.
    const slots = try allocator.alloc(u32, nx * ny * nz);
    defer allocator.free(slots);
    var count: u32 = 0;
    for (0..nz) |k| for (0..ny) |j| for (0..nx) |i| {
        const crossed = samples.crossed(i, j, k);
        slots[samples.cell(i, j, k)] = if (crossed) count else none;
        if (crossed) count += 1;
    };

    const vertices = try allocator.alloc(Vertex, count);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, quads(samples, slots, null) * 6);
    errdefer allocator.free(indices);

    for (0..nz) |k| for (0..ny) |j| for (0..nx) |i| {
        const slot = slots[samples.cell(i, j, k)];
        if (slot == none) continue;
        const low = samples.corner(i, j, k);
        const high = low + step;
        // The middle of the places where the skin crosses this cell's twelve edges.
        var sum: V3 = @splat(0);
        var crossings: f32 = 0;
        for (0..8) |c| for ([_]usize{ 1, 2, 4 }) |bit| {
            if (c & bit != 0) continue;
            const d = c | bit;
            const ai, const aj, const ak = .{ i + (c & 1), j + ((c >> 1) & 1), k + (c >> 2) };
            const bi, const bj, const bk = .{ i + (d & 1), j + ((d >> 1) & 1), k + (d >> 2) };
            const fa = samples.value(ai, aj, ak);
            const fb = samples.value(bi, bj, bk);
            if ((fa < 0) == (fb < 0)) continue;
            sum += solve.bracket(field, samples.corner(ai, aj, ak), samples.corner(bi, bj, bk), fa, fb, options.refine);
            crossings += 1;
        };
        var p = vec.scale(sum, 1.0 / crossings);
        for (0..options.settle) |_| {
            const g = solve.gradient(field, p);
            const steepness2 = vec.dot(g, g);
            if (steepness2 < 1e-12) break;
            p = @max(low, @min(high, p - vec.scale(g, field.value(p) / steepness2)));
        }
        var facing = solve.normal(field, p);
        if (vec.length(facing) < 0.5) facing = .{ 0, 1, 0 };
        const across = (p - box.min) / size;
        vertices[slot] = .{ .position = p, .normal = facing, .uv = .{ across[0], across[1] } };
    };

    _ = quads(samples, slots, indices);
    return .{ .vertices = vertices, .indices = indices };
}

/// One quad for every cell edge the skin crosses, joining the vertices of the four cells that
/// share the edge. Edges on the walls of the box have fewer than four cells and are passed over.
/// With `out` null it only counts them.
fn quads(samples: Samples, slots: []const u32, out: ?[]u32) usize {
    const nx, const ny, const nz = samples.cells;
    var n: usize = 0;
    // Edges along x, with the four cells round each in turn about +x; then y, then z.
    for (1..nz) |k| for (1..ny) |j| for (0..nx) |i| {
        const start = samples.inside(i, j, k);
        if (start == samples.inside(i + 1, j, k)) continue;
        if (out) |indices| quad(indices[n * 6 ..][0..6], start, .{
            slots[samples.cell(i, j - 1, k - 1)], slots[samples.cell(i, j, k - 1)],
            slots[samples.cell(i, j, k)],         slots[samples.cell(i, j - 1, k)],
        });
        n += 1;
    };
    for (1..nz) |k| for (0..ny) |j| for (1..nx) |i| {
        const start = samples.inside(i, j, k);
        if (start == samples.inside(i, j + 1, k)) continue;
        if (out) |indices| quad(indices[n * 6 ..][0..6], start, .{
            slots[samples.cell(i - 1, j, k - 1)], slots[samples.cell(i - 1, j, k)],
            slots[samples.cell(i, j, k)],         slots[samples.cell(i, j, k - 1)],
        });
        n += 1;
    };
    for (0..nz) |k| for (1..ny) |j| for (1..nx) |i| {
        const start = samples.inside(i, j, k);
        if (start == samples.inside(i, j, k + 1)) continue;
        if (out) |indices| quad(indices[n * 6 ..][0..6], start, .{
            slots[samples.cell(i - 1, j - 1, k)], slots[samples.cell(i, j - 1, k)],
            slots[samples.cell(i, j, k)],         slots[samples.cell(i - 1, j, k)],
        });
        n += 1;
    };
    return n;
}

/// Two triangles for a quad whose corners turn anticlockwise seen from the far end of its edge.
/// The skin faces that way when the edge starts inside the shape, and the other way when not.
fn quad(out: *[6]u32, starts_inside: bool, corners: [4]u32) void {
    const a, const b, const c, const d = corners;
    out.* = if (starts_inside) .{ a, b, c, a, c, d } else .{ a, c, b, a, d, c };
}

const near = std.testing.expectApproxEqAbs;
const expect = std.testing.expect;
const shape = @import("shape.zig");

/// Whether every triangle of a mesh faces the way its corners' normals do.
fn facesOut(mesh: Mesh) bool {
    var i: usize = 0;
    while (i < mesh.indices.len) : (i += 3) {
        const a: V3 = mesh.vertices[mesh.indices[i]].position;
        const b: V3 = mesh.vertices[mesh.indices[i + 1]].position;
        const c: V3 = mesh.vertices[mesh.indices[i + 2]].position;
        const face = vec.cross(b - a, c - a);
        const out: V3 = @as(V3, mesh.vertices[mesh.indices[i]].normal) + @as(V3, mesh.vertices[mesh.indices[i + 1]].normal) + @as(V3, mesh.vertices[mesh.indices[i + 2]].normal);
        if (vec.dot(face, out) < 0) return false;
    }
    return true;
}

test "isosurface: a ball bakes to a closed mesh on its skin, facing out" {
    const allocator = std.testing.allocator;
    const ball: shape.Superellipsoid = .{};
    const mesh = try bake(allocator, ball, .{ .min = .{ -1.3, -1.3, -1.3 }, .max = .{ 1.3, 1.3, 1.3 } }, .{ .cells = .{ 12, 12, 12 } });
    defer mesh.deinit(allocator);
    try expect(mesh.vertices.len > 100);
    // Closed, with no hole through it: twice as many triangles as vertices, less four.
    try std.testing.expectEqual((mesh.vertices.len - 2) * 2, mesh.indices.len / 3);
    for (mesh.vertices) |vertex| {
        const p: V3 = vertex.position;
        try near(@as(f32, 1), vec.length(p), 0.002);
        try near(@as(f32, 0), vec.length(@as(V3, vertex.normal) - p), 0.005);
        try expect(vertex.uv[0] > 0 and vertex.uv[0] < 1 and vertex.uv[1] > 0 and vertex.uv[1] < 1);
    }
    try expect(facesOut(mesh));
    for (mesh.indices) |index| try expect(index < mesh.vertices.len);
}

test "isosurface: a torus keeps its hole and an eighth-power box its flat faces" {
    const allocator = std.testing.allocator;
    const ring: shape.Torus = .{ .major = 1, .minor = 0.4 };
    const hoop = try bake(allocator, ring, .{ .min = .{ -1.6, -0.6, -1.6 }, .max = .{ 1.6, 0.6, 1.6 } }, .{ .cells = .{ 32, 12, 32 } });
    defer hoop.deinit(allocator);
    // One hole through it: exactly twice as many triangles as vertices.
    try std.testing.expectEqual(hoop.vertices.len * 2, hoop.indices.len / 3);
    try expect(facesOut(hoop));
    for (hoop.vertices) |vertex| {
        // Every vertex is the tube's radius from the circle down the tube's middle.
        const p: V3 = vertex.position;
        const from_axis = @sqrt(p[0] * p[0] + p[2] * p[2]) - 1;
        try near(@as(f32, 0.4), @sqrt(from_axis * from_axis + p[1] * p[1]), 0.005);
    }
    const plate: shape.Superellipsoid = .{ .radii = .{ 0.9, 0.4, 1.2 }, .exponent = 8 };
    const armour = try bake(allocator, plate, .{ .min = .{ -1, -0.5, -1.3 }, .max = .{ 1, 0.5, 1.3 } }, .{ .cells = .{ 20, 10, 26 }, .refine = 4, .settle = 3 });
    defer armour.deinit(allocator);
    try std.testing.expectEqual((armour.vertices.len - 2) * 2, armour.indices.len / 3);
    try expect(facesOut(armour));
    var flat: usize = 0;
    for (armour.vertices) |vertex| {
        try near(@as(f32, 0), solve.distance(plate, vertex.position), 0.004);
        if (vertex.normal[1] > 0.99) flat += 1;
    }
    // Much of its top is level, as a ball's is not.
    try expect(flat * 8 > armour.vertices.len);
}

test "isosurface: an empty box gives an empty mesh, and a bad one is refused" {
    const allocator = std.testing.allocator;
    const ball: shape.Superellipsoid = .{};
    const nothing = try bake(allocator, ball, .{ .min = .{ 4, 4, 4 }, .max = .{ 5, 5, 5 } }, .{ .cells = .{ 4, 4, 4 } });
    defer nothing.deinit(allocator);
    try std.testing.expectEqual(@as(usize, 0), nothing.vertices.len);
    try std.testing.expectEqual(@as(usize, 0), nothing.indices.len);
    try std.testing.expectError(error.InvalidResolution, bake(allocator, ball, .{ .min = .{ -2, -2, -2 }, .max = .{ 2, 2, 2 } }, .{ .cells = .{ 8, 1, 8 } }));
    try std.testing.expectError(error.InvalidBox, bake(allocator, ball, .{ .min = .{ -2, -2, -2 }, .max = .{ 2, -2, 2 } }, .{}));
    // The skin running out through a wall of the box is left open there, not closed off.
    const half = try bake(allocator, ball, .{ .min = .{ -1.3, 0, -1.3 }, .max = .{ 1.3, 1.3, 1.3 } }, .{ .cells = .{ 12, 6, 12 } });
    defer half.deinit(allocator);
    try expect(half.vertices.len > 40 and half.indices.len / 3 < (half.vertices.len - 2) * 2);
    try expect(facesOut(half));
}
