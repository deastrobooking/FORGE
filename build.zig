//! Forge as a package of its own: `zig build test` here runs the kit's tests with no game around
//! it, and another project takes it as a dependency and imports what it needs: the `forge` module
//! (shapes and routes), `forge_studio` (editor services), `forge_perf` (measuring, fast paths) and
//! `forge_field` (solids as fields, combined and baked into meshes).
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const forge = b.addModule("forge", .{
        .root_source_file = b.path("src/forge.zig"),
        .target = target,
        .optimize = optimize,
    });
    // The editor services (undo, knobs, brush, mirror, orbit view) are a module of their own, so a
    // game takes only the parts it uses.
    const studio = b.addModule("forge_studio", .{
        .root_source_file = b.path("src/studio/studio.zig"),
        .target = target,
        .optimize = optimize,
    });
    // Measuring and fast paths: the benchmark harness, pools, the spatial grid, batch maths.
    const perf = b.addModule("forge_perf", .{
        .root_source_file = b.path("src/forge_perf.zig"),
        .target = target,
        .optimize = optimize,
    });
    // Solids as fields: algebraic shapes, cutting and blending them, and baking the result. It
    // builds on the shapes module (its vectors, polynomials and mesh), so it imports that one.
    const field = b.addModule("forge_field", .{
        .root_source_file = b.path("src/forge_field.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "forge", .module = forge }},
    });
    const test_step = b.step("test", "Run the Forge kit's own tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = forge })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = studio })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = perf })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = field })).step);
}
