//! Forge Asset: what the editor saves and an engine loads, as its own module
//! (`@import("forge_asset")`). `Model` is a mesh with its materials, submeshes, bounds, skin and
//! cel pens, and the HWMS file format that carries them: `Model.decode` checks a file end to end
//! before returning it, and `model.encode` writes one. `Mesh` is the kit's mesh type, named here
//! too so a game that loads assets needs only this import for both.
//!
//! The format is HWMS at version 5, kept byte for byte, so files already written still load.
//! Skeletons, clips, materials as data and a written spec join it as the plan's slice 8 goes on.
const std = @import("std");

pub const Model = @import("Model.zig");
pub const Mesh = @import("forge").mesh.Mesh;
/// Making a model out of placed, coloured parts.
pub const assembly = @import("assembly.zig");
pub const Part = assembly.Part;
pub const assemble = assembly.assemble;
pub const placed = assembly.placed;

test {
    std.testing.refAllDecls(@This());
    _ = @import("Model.zig");
    _ = @import("assembly.zig");
}

test "asset: a forged shape is baked, saved as a model and loaded back the same" {
    const forge = @import("forge");
    const allocator = std.testing.allocator;
    const Kit = forge.Kit(14, 16);
    const tube = Kit.Tube.init(forge.Bezier3.line(.{ 0, 0, 0 }, .{ 0, 2, 0 }), .{ .rows = 8, .segments = 10, .root_radius = 0.3, .tip_radius = 0.2 }, .{ 1, 0, 0 });
    const baked = try forge.mesh.fromRings(allocator, tube.rings);
    // The model takes the mesh over, and frees it with everything else.
    const model = try Model.fromMesh(allocator, baked, .named("post", .{ 0.8, 0.7, 0.6, 1 }));
    defer model.deinit(allocator);
    try std.testing.expect(model.bounds_max[1] > 1.9 and model.bounds_min[1] < 0.1);
    const bytes = try model.encode(allocator);
    defer allocator.free(bytes);
    try std.testing.expectEqualStrings(Model.magic, bytes[0..4]);
    const back = try Model.decode(allocator, bytes);
    defer back.deinit(allocator);
    try std.testing.expectEqualSlices(Mesh.Vertex, model.mesh.vertices, back.mesh.vertices);
    try std.testing.expectEqualSlices(u32, model.mesh.indices, back.mesh.indices);
    // A baked vertex starts white, and the format keeps its colour.
    try std.testing.expectEqual([3]f32{ 1, 1, 1 }, back.mesh.vertices[0].color);
}
