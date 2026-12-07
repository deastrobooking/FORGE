//! Forge Field: solid shapes as fields, as their own module (`@import("forge_field")`). A field
//! gives every point in space a number: negative inside the shape, zero on its skin, positive
//! outside. That one rule is enough to add shapes together, cut one out of another, melt them into
//! each other, and at the end find the skin and bake it into a mesh. It is the way to make what
//! rings cannot: a body with a hole through it, armour with vents cut out, two limbs fused at a
//! joint.
//!
//! A field is anything with `value(point)`. If it also has `gradient(point)` the kit uses it, and
//! if not it measures one. `shape` holds the algebraic solids, `csg` the ways of combining values,
//! `solve` the numerics (normals, landing a point on the skin, finding a crossing), and `bake`
//! turns any field into a `forge.mesh.Mesh`. Like the rest of Forge it draws nothing; only `bake`
//! takes an allocator.
const std = @import("std");

pub const shape = @import("field/shape.zig");
pub const Superellipsoid = shape.Superellipsoid;
pub const Torus = shape.Torus;
pub const Goursat = shape.Goursat;
pub const Heart = shape.Heart;
pub const Barth = shape.Barth;
pub const Moved = shape.Moved;
pub const moved = shape.moved;

pub const csg = @import("field/csg.zig");
pub const solve = @import("field/solve.zig");

pub const isosurface = @import("field/isosurface.zig");
pub const Box = isosurface.Box;
pub const bake = isosurface.bake;

test {
    std.testing.refAllDecls(@This());
    _ = @import("field/shape.zig");
    _ = @import("field/csg.zig");
    _ = @import("field/solve.zig");
    _ = @import("field/isosurface.zig");
}

test "field: a vented shell is two fields and a cut, baked into one closed mesh" {
    const forge = @import("forge");
    // A chest plate with a slot cut through its front, the slot's edges eased.
    const Vented = struct {
        shell: Superellipsoid = .{ .radii = .{ 0.9, 1.2, 0.6 }, .exponent = 4 },
        slot: Superellipsoid = .{ .radii = .{ 0.35, 0.5, 2 }, .exponent = 4 },

        pub fn value(self: @This(), p: forge.V3) f32 {
            return csg.smoothSubtract(self.shell.value(p), self.slot.value(p), 0.05);
        }
    };
    const plate: Vented = .{};
    try std.testing.expect(plate.value(.{ 0.7, 0, 0 }) < 0);
    try std.testing.expect(plate.value(.{ 0, 0, 0 }) > 0);
    const mesh = try bake(std.testing.allocator, plate, .{ .min = .{ -1, -1.3, -0.7 }, .max = .{ 1, 1.3, 0.7 } }, .{ .cells = .{ 20, 26, 14 } });
    defer mesh.deinit(std.testing.allocator);
    // A solid with one hole through it: as many triangles as twice its vertices (a ball has four fewer).
    try std.testing.expectEqual(mesh.vertices.len * 2, mesh.indices.len / 3);
    for (mesh.vertices) |vertex| {
        try std.testing.expectApproxEqAbs(@as(f32, 0), plate.value(vertex.position), 0.02);
    }
}
