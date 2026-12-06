//! Forge as a package of its own: `zig build test` here runs the kit's tests with no game around
//! it, and another project takes it as a dependency and imports the `forge` module.
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const forge = b.addModule("forge", .{
        .root_source_file = b.path("src/forge.zig"),
        .target = target,
        .optimize = optimize,
    });
    const tests = b.addTest(.{ .root_module = forge });
    b.step("test", "Run the Forge kit's own tests").dependOn(&b.addRunArtifact(tests).step);
}
