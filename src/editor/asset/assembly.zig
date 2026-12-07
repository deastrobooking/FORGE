//! Making a model out of parts. A part is a mesh from anywhere in the kit (a stock solid, baked
//! rings, a baked sheet, a baked field), placed with a `Basis`, given a material, and optionally
//! tinted and assigned a cel pen. `assemble` copies every part into one mesh, grouped so that
//! each material is one submesh, and returns a `Model` ready to edit or `encode`.
//!
//! The parts' meshes are borrowed: the caller still owns them and frees them afterwards. A basis
//! may stretch, squash or mirror a part; normals are carried by the inverse transpose so they
//! stay square to the skin, and a mirrored part has its triangles turned so it still faces out.
const std = @import("std");
const forge = @import("forge");
const Mesh = forge.mesh.Mesh;
const Model = @import("Model.zig");
const V3 = forge.V3;
const vec = forge.vec;

pub const Part = struct {
    /// Borrowed, not freed.
    mesh: Mesh,
    /// Where the part sits. The axes need not be unit length or square to each other.
    place: forge.Basis = .{},
    /// Parts with the same name and colour share one material and one submesh.
    material: Model.Material = .{},
    /// Multiplies the part's vertex colours.
    tint: [3]f32 = .{ 1, 1, 1 },
    /// The cel pen of every vertex of the part. The model carries pens only if a part sets one.
    pen: u8 = 0,
};

pub const Error = error{
    OutOfMemory,
    /// No part has a triangle.
    Empty,
    /// More than `Model.max_materials` different materials.
    TooManyMaterials,
    /// More than `Model.max_vertices` vertices in all.
    TooLarge,
    /// A part's basis flattens it (its axes span no volume) or is not finite.
    Flat,
    /// A part's mesh has an index past its vertices, a stray index, or a pen past `Model.max_pens`.
    InvalidPart,
};

/// A basis that moves a part to `offset`, turns it by `yaw` radians about y (a right-handed
/// turn: its x axis swings toward -z) and scales it along its own axes.
pub fn placed(offset: V3, yaw: f32, size: V3) forge.Basis {
    const c = @cos(yaw);
    const s = @sin(yaw);
    return .{
        .x = vec.scale(V3{ c, 0, -s }, size[0]),
        .y = V3{ 0, size[1], 0 },
        .z = vec.scale(V3{ s, 0, c }, size[2]),
        .o = offset,
    };
}

fn sameMaterial(a: Model.Material, b: Model.Material) bool {
    return std.mem.eql(u8, &a.name, &b.name) and std.mem.eql(f32, &a.base_color, &b.base_color);
}

/// One model from `parts`. Materials keep the order in which they first appear.
pub fn assemble(allocator: std.mem.Allocator, parts: []const Part) Error!Model {
    var materials: [Model.max_materials]Model.Material = undefined;
    var material_count: usize = 0;
    var vertex_total: usize = 0;
    var index_total: usize = 0;
    var any_pen = false;

    // First pass: check every part and name the materials.
    for (parts) |part| {
        if (part.mesh.indices.len == 0) continue;
        if (part.mesh.indices.len % 3 != 0 or part.pen >= Model.max_pens) return error.InvalidPart;
        for (part.mesh.indices) |index| if (index >= part.mesh.vertices.len) return error.InvalidPart;
        const volume = vec.dot(part.place.x, vec.cross(part.place.y, part.place.z));
        if (!std.math.isFinite(volume) or @abs(volume) < 1e-12) return error.Flat;
        if (!std.math.isFinite(vec.dot(part.place.o, part.place.o))) return error.Flat;
        if (materialIndex(materials[0..material_count], part.material) == null) {
            if (material_count == materials.len) return error.TooManyMaterials;
            materials[material_count] = part.material;
            material_count += 1;
        }
        vertex_total += part.mesh.vertices.len;
        index_total += part.mesh.indices.len;
        any_pen = any_pen or part.pen != 0;
    }
    if (index_total == 0) return error.Empty;
    if (vertex_total > Model.max_vertices) return error.TooLarge;

    const vertices = try allocator.alloc(Mesh.Vertex, vertex_total);
    errdefer allocator.free(vertices);
    const indices = try allocator.alloc(u32, index_total);
    errdefer allocator.free(indices);
    const pens: ?[]u8 = if (any_pen) try allocator.alloc(u8, vertex_total) else null;
    errdefer if (pens) |p| allocator.free(p);
    const out_materials = try allocator.dupe(Model.Material, materials[0..material_count]);
    errdefer allocator.free(out_materials);
    const submeshes = try allocator.alloc(Model.Submesh, material_count);
    errdefer allocator.free(submeshes);

    // Second pass: one material at a time, so each material's triangles sit together.
    var v_at: usize = 0;
    var i_at: usize = 0;
    for (submeshes, 0..) |*submesh, material| {
        const first = i_at;
        for (parts) |part| {
            if (part.mesh.indices.len == 0) continue;
            if (materialIndex(materials[0..material_count], part.material).? != material) continue;
            const b = part.place;
            // The cofactors of the basis carry a normal; the sign of its volume says whether the
            // part was mirrored.
            const cx = vec.cross(b.y, b.z);
            const cy = vec.cross(b.z, b.x);
            const cz = vec.cross(b.x, b.y);
            const mirrored = vec.dot(b.x, cx) < 0;
            const side: f32 = if (mirrored) -1 else 1;
            for (part.mesh.vertices, vertices[v_at..][0..part.mesh.vertices.len]) |source, *out| {
                out.* = source;
                out.position = b.point(source.position);
                const n = vec.scale(cx, source.normal[0]) + vec.scale(cy, source.normal[1]) + vec.scale(cz, source.normal[2]);
                out.normal = vec.scale(vec.unit(n), side);
                for (&out.color, part.tint) |*c, t| c.* *= t;
            }
            if (pens) |p| @memset(p[v_at..][0..part.mesh.vertices.len], part.pen);
            const base: u32 = @intCast(v_at);
            var t: usize = 0;
            while (t < part.mesh.indices.len) : (t += 3) {
                const tri = part.mesh.indices[t..][0..3];
                indices[i_at + t] = base + tri[0];
                indices[i_at + t + 1] = base + tri[if (mirrored) 2 else 1];
                indices[i_at + t + 2] = base + tri[if (mirrored) 1 else 2];
            }
            v_at += part.mesh.vertices.len;
            i_at += part.mesh.indices.len;
        }
        submesh.* = .{ .first_index = @intCast(first), .index_count = @intCast(i_at - first), .material = @intCast(material) };
    }

    var model: Model = .{
        .mesh = .{ .vertices = vertices, .indices = indices },
        .submeshes = submeshes,
        .materials = out_materials,
        .bounds_min = undefined,
        .bounds_max = undefined,
        .pens = pens,
    };
    model.computeBounds();
    return model;
}

fn materialIndex(materials: []const Model.Material, wanted: Model.Material) ?usize {
    for (materials, 0..) |m, i| if (sameMaterial(m, wanted)) return i;
    return null;
}

/// How far a triangle's stored normals agree with the way it is wound: the dot of the face
/// normal with the mean of its three vertex normals.
fn agreement(model: Model, t: usize) f32 {
    const v = model.mesh.vertices;
    const tri = model.mesh.indices[t * 3 ..][0..3];
    const a: V3 = v[tri[0]].position;
    const b: V3 = v[tri[1]].position;
    const c: V3 = v[tri[2]].position;
    const face = vec.unit(vec.cross(b - a, c - a));
    const na: V3 = v[tri[0]].normal;
    const nb: V3 = v[tri[1]].normal;
    const nc: V3 = v[tri[2]].normal;
    return vec.dot(face, vec.unit(na + nb + nc));
}

test "assembly: parts sharing a material share a submesh, and the model survives the file format" {
    const allocator = std.testing.allocator;
    const orb = try Mesh.orb(allocator);
    defer orb.deinit(allocator);
    const drum = try Mesh.drum(allocator);
    defer drum.deinit(allocator);
    const steel: Model.Material = .named("steel", .{ 0.6, 0.62, 0.7, 1 });
    const glass: Model.Material = .named("glass", .{ 0.5, 0.8, 1, 0.4 });

    const model = try assemble(allocator, &.{
        .{ .mesh = drum, .material = steel, .place = placed(.{ 0, 0, 0 }, 0, .{ 1, 2, 1 }) },
        .{ .mesh = orb, .material = glass, .place = placed(.{ 0, 2.4, 0 }, 0, .{ 1, 1, 1 }), .pen = 3 },
        .{ .mesh = drum, .material = steel, .place = placed(.{ 3, 0, 0 }, 0.5, .{ 1, 1, 1 }), .tint = .{ 1, 0.5, 0.25 } },
    });
    defer model.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 2), model.materials.len);
    try std.testing.expectEqual(@as(usize, 2), model.submeshes.len);
    try std.testing.expectEqual(drum.vertices.len * 2 + orb.vertices.len, model.mesh.vertices.len);
    // Both drums come first, as steel, then the orb as glass.
    try std.testing.expectEqual(@as(u32, @intCast(drum.indices.len * 2)), model.submeshes[0].index_count);
    try std.testing.expectEqual(model.submeshes[0].index_count, model.submeshes[1].first_index);
    try std.testing.expectEqual(@as(u32, 1), model.submeshes[1].material);
    // The orb's vertices carry its pen, the drums' carry none; the second drum is tinted.
    const pens = model.pens.?;
    try std.testing.expectEqual(@as(u8, 0), pens[0]);
    try std.testing.expectEqual(@as(u8, 3), pens[pens.len - 1]);
    try std.testing.expectEqual([3]f32{ 1, 0.5, 0.25 }, model.mesh.vertices[drum.vertices.len].color);
    try std.testing.expect(model.bounds_max[0] > 3 and model.bounds_max[1] > 2.4);

    const bytes = try model.encode(allocator);
    defer allocator.free(bytes);
    const back = try Model.decode(allocator, bytes);
    defer back.deinit(allocator);
    try std.testing.expectEqualSlices(Mesh.Vertex, model.mesh.vertices, back.mesh.vertices);
    try std.testing.expectEqualSlices(u8, pens, back.pens.?);
}

test "assembly: a stretched part keeps unit normals square to its skin, and a mirrored part still faces out" {
    const allocator = std.testing.allocator;
    const orb = try Mesh.orb(allocator);
    defer orb.deinit(allocator);

    const plain = try assemble(allocator, &.{.{ .mesh = orb }});
    defer plain.deinit(allocator);
    const squashed = try assemble(allocator, &.{.{ .mesh = orb, .place = placed(.{ 0, 0, 0 }, 0.7, .{ 3, 0.5, 1 }) }});
    defer squashed.deinit(allocator);
    const mirrored = try assemble(allocator, &.{.{ .mesh = orb, .place = placed(.{ 0, 0, 0 }, 0, .{ -1, 1, 1 }) }});
    defer mirrored.deinit(allocator);

    for (squashed.mesh.vertices) |v| {
        const n: V3 = v.normal;
        try std.testing.expectApproxEqAbs(@as(f32, 1), vec.length(n), 1e-4);
    }
    // Every triangle that faced out before still does, whatever was done to the part.
    var t: usize = 0;
    while (t < plain.mesh.indices.len / 3) : (t += 1) {
        const before = agreement(plain, t);
        if (@abs(before) < 0.5 or !std.math.isFinite(before)) continue;
        try std.testing.expect(agreement(squashed, t) * before > 0);
        try std.testing.expect(agreement(mirrored, t) * before > 0);
    }
    // The mirror moved +x to -x.
    try std.testing.expectApproxEqAbs(plain.bounds_max[0], -mirrored.bounds_min[0], 1e-5);
}

test "assembly: what cannot be a model is refused" {
    const allocator = std.testing.allocator;
    const cube = try Mesh.cube(allocator);
    defer cube.deinit(allocator);

    try std.testing.expectError(error.Empty, assemble(allocator, &.{}));
    try std.testing.expectError(error.Flat, assemble(allocator, &.{.{ .mesh = cube, .place = placed(.{ 0, 0, 0 }, 0, .{ 1, 0, 1 }) }}));
    try std.testing.expectError(error.Flat, assemble(allocator, &.{.{ .mesh = cube, .place = placed(.{ std.math.nan(f32), 0, 0 }, 0, .{ 1, 1, 1 }) }}));
    try std.testing.expectError(error.InvalidPart, assemble(allocator, &.{.{ .mesh = cube, .pen = Model.max_pens }}));

    var bad = [_]u32{ 0, 1, 99 };
    try std.testing.expectError(error.InvalidPart, assemble(allocator, &.{.{ .mesh = .{ .vertices = cube.vertices, .indices = &bad } }}));

    var many: [Model.max_materials + 1]Part = undefined;
    var names: [Model.max_materials + 1][2]u8 = undefined;
    for (&many, &names, 0..) |*part, *name, i| {
        name.* = .{ 'm', @intCast('a' + i) };
        part.* = .{ .mesh = cube, .material = .named(name, .{ 1, 1, 1, 1 }) };
    }
    try std.testing.expectError(error.TooManyMaterials, assemble(allocator, &many));
    // Sixteen is fine.
    const full = try assemble(allocator, many[0..Model.max_materials]);
    defer full.deinit(allocator);
    try std.testing.expectEqual(@as(usize, Model.max_materials), full.submeshes.len);
}
