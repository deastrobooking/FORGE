//! Forge as a package of its own: `zig build test` here runs the kit's tests with no game around
//! it, and another project takes it as a dependency and imports what it needs by module name.
//!
//! The source is in two tiers. `src/primitives` is what an engine builds on: the `forge` module
//! (shapes and routes), `forge_field` (solids as fields, combined and baked into meshes) and
//! `forge_perf` (measuring, fast paths). `src/editor` is what an editor needs on top of them:
//! `forge_studio` (undo, knobs, brush, mirror, orbit view), `forge_asset` (the model format the
//! editor saves and an engine loads) and `forge_edit` (mesh editing as operations on a model).
//! Editor modules may import primitives; primitives never import editor modules. Each module's root sits in its own folder and a module reaches another by name,
//! so a game that wants no editor compiles none of it.
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Primitives.
    const forge = b.addModule("forge", .{
        .root_source_file = b.path("src/primitives/forge.zig"),
        .target = target,
        .optimize = optimize,
    });
    const forge_import: std.Build.Module.Import = .{ .name = "forge", .module = forge };
    // Solids as fields: algebraic shapes, cutting and blending them, and baking the result. It
    // builds on the shapes module (its vectors, polynomials and mesh).
    const field = b.addModule("forge_field", .{
        .root_source_file = b.path("src/primitives/field/field.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{forge_import},
    });
    // Measuring and fast paths: the benchmark harness, pools, the spatial grid, batch maths. Its
    // points are the shapes module's vectors.
    const perf = b.addModule("forge_perf", .{
        .root_source_file = b.path("src/primitives/perf/perf.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{forge_import},
    });

    // Editor features.
    // The editor services (undo, knobs, brush, mirror, orbit view) are a module of their own, so a
    // game takes only the parts it uses.
    const studio = b.addModule("forge_studio", .{
        .root_source_file = b.path("src/editor/studio/studio.zig"),
        .target = target,
        .optimize = optimize,
    });

    // The asset format: a model and the file it is saved as. Its mesh is the primitives' mesh.
    const asset = b.addModule("forge_asset", .{
        .root_source_file = b.path("src/editor/asset/asset.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{forge_import},
    });
    // Mesh editing: operations on a model, each an undoable stroke.
    const edit = b.addModule("forge_edit", .{
        .root_source_file = b.path("src/editor/edit/edit.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ forge_import, .{ .name = "forge_asset", .module = asset } },
    });

    // Every module at once, as a game imports them: see `src/together.zig`.
    const together = b.createModule(.{
        .root_source_file = b.path("src/together.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            forge_import,
            .{ .name = "forge_field", .module = field },
            .{ .name = "forge_perf", .module = perf },
            .{ .name = "forge_studio", .module = studio },
            .{ .name = "forge_asset", .module = asset },
            .{ .name = "forge_edit", .module = edit },
        },
    });

    const test_step = b.step("test", "Run the Forge kit's own tests");
    for ([_]*std.Build.Module{ forge, field, perf, studio, asset, edit, together }) |module| {
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = module })).step);
    }
}
