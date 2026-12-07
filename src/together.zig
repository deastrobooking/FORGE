//! A check on the package's layout, not a module a game imports: one build that takes every Forge
//! module at once, the way a game or the editor app does. Modules reach each other by name
//! (`@import("forge")`), never by a path into another module's folder; a file that two modules
//! both reach by path belongs to both, and the compiler then refuses any build that imports the
//! two together. This test is that build, so the mistake is caught here and not in a game.
const std = @import("std");
const forge = @import("forge");
const field = @import("forge_field");
const perf = @import("forge_perf");
const studio = @import("forge_studio");
const asset = @import("forge_asset");
const edit = @import("forge_edit");

test "together: a solid is baked, found by the grid, saved, loaded and edited, in one build" {
    const allocator = std.testing.allocator;
    const plate: field.Superellipsoid = .{ .radii = .{ 1, 0.5, 1 }, .exponent = 8 };
    const mesh = try field.bake(allocator, plate, .{ .min = .{ -1.2, -0.7, -1.2 }, .max = .{ 1.2, 0.7, 1.2 } }, .{ .cells = .{ 12, 8, 12 } });
    defer mesh.deinit(allocator);
    try std.testing.expect(mesh.vertices.len > 0);

    // The primitives' vectors are the same type in every module: a baked vertex goes straight
    // into the spatial grid, on the ground plane.
    var grid: perf.Grid(1024, 64) = .init(0.5);
    for (mesh.vertices, 0..) |vertex, i| {
        const ground: forge.V2 = .{ vertex.position[0], vertex.position[2] };
        try std.testing.expect(grid.insert(@intCast(i), ground));
    }
    var near: [1024]u32 = undefined;
    const found = grid.query(.{ 1, 0 }, 0.3, &near);
    try std.testing.expect(found > 0 and found < mesh.vertices.len);

    // The editor tier takes the same mesh as it is: saved as a model, loaded back, and edited.
    const copy = try allocator.dupe(forge.Mesh.Vertex, mesh.vertices);
    errdefer allocator.free(copy);
    const indices = try allocator.dupe(u32, mesh.indices);
    const saved = try asset.Model.fromMesh(allocator, .{ .vertices = copy, .indices = indices }, .{});
    defer saved.deinit(allocator);
    const bytes = try saved.encode(allocator);
    defer allocator.free(bytes);
    var model = try asset.Model.decode(allocator, bytes);
    defer model.deinit(allocator);
    try std.testing.expectEqual(mesh.vertices.len, model.mesh.vertices.len);
    var editor = try edit.Editor.init(allocator, &model);
    defer editor.deinit();
    const hit = editor.pick(.{ 0, 5, 0 }, .{ 0, -1, 0 }, false) orelse return error.TestUnexpectedResult;
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), hit.point[1], 0.02);

    // And the editor services sit beside them.
    _ = studio.Knob;
    _ = studio.History;
}
