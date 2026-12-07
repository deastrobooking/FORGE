//! Forge Edit: mesh editing as operations on a model, as its own module (`@import("forge_edit")`).
//! `Editor` works in place on a `forge_asset.Model` it does not own: pick with a ray, select
//! vertices, faces and islands, move, rotate and scale with a soft falloff, sculpt and paint with
//! brushes, paint bone weights and cel pens, pull a lattice, extrude, split, collapse and delete,
//! and tear a selection off as a model of its own. Every change is one undoable stroke.
//!
//! It is the headless half of a mesh editor: no window, no panels, no input. A game or the editor
//! app turns a pointer into a ray and a key into a call, and draws what the model then holds.
//! `mesh` is the whole namespace; the names below are the ones callers reach for most.
const std = @import("std");

pub const mesh = @import("mesh_edit.zig");
pub const Editor = mesh.Editor;
pub const Topology = mesh.Topology;
pub const Hit = mesh.Hit;
pub const Brush = mesh.Brush;
pub const Dab = mesh.Dab;
pub const Blend = mesh.Blend;
pub const Ramp = mesh.Ramp;
pub const Gradient = mesh.Gradient;
pub const WeightOp = mesh.WeightOp;

/// The tool layer: tools, brush options, and press, drag and release on pointer rays.
pub const workbench = @import("workbench.zig");
pub const Workbench = workbench.Workbench;
pub const Tool = workbench.Tool;
pub const Command = workbench.Command;
pub const Report = workbench.Report;
pub const Ray = workbench.Ray;
pub const Placement = workbench.Placement;

test {
    std.testing.refAllDecls(@This());
    _ = @import("mesh_edit.zig");
    _ = @import("workbench.zig");
}

test "edit: a baked solid is picked, pulled and painted, and one undo each puts it back" {
    const forge = @import("forge");
    const Model = @import("forge_asset").Model;
    const allocator = std.testing.allocator;
    var model = try Model.fromMesh(allocator, try forge.Mesh.orb(allocator), .{});
    defer model.deinit(allocator);
    var editor = try Editor.init(allocator, &model);
    defer editor.deinit();

    // A ray straight down onto the orb's top picks a vertex there.
    const hit = editor.pick(.{ 0.02, 5, 0.03 }, .{ 0, -1, 0 }, false) orelse return error.TestUnexpectedResult;
    try std.testing.expect(hit.point[1] > 0.45 and editor.selectedCount() > 0);
    const before = model.mesh.vertices[hit.vertex];

    // Pull the top up, with the pull fading out over the upper part of the orb.
    try editor.prepareSoft(0.4);
    editor.begin();
    try editor.move(.{ 0, 0.25, 0 });
    try editor.end();
    try std.testing.expectApproxEqAbs(before.position[1] + 0.25, model.mesh.vertices[hit.vertex].position[1], 0.0001);
    try std.testing.expect(editor.takeDirty().len > 0);

    // Paint what is selected, as a second step.
    editor.begin();
    try editor.fillSelection(.{ 1, 0.2, 0.1 });
    try editor.end();
    try std.testing.expectApproxEqAbs(@as(f32, 0.2), model.mesh.vertices[hit.vertex].color[1], 0.0001);

    try std.testing.expect(try editor.undo());
    try std.testing.expectEqual(before.color, model.mesh.vertices[hit.vertex].color);
    try std.testing.expect(try editor.undo());
    try std.testing.expectEqual(before.position, model.mesh.vertices[hit.vertex].position);
    try std.testing.expect(!editor.canUndo() and editor.canRedo());
}
