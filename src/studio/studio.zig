//! Forge Studio: the editor services a game's design tools share, as their own module
//! (`@import("forge_studio")`). Undo and redo, macro knobs, a cage brush, the mirror's wording and
//! the orbit camera. Like the rest of Forge they depend on `std` alone, draw nothing, read no
//! device and name no subject: a game draws the panels, routes the input and decides what an edit
//! means; these keep the rules the same in every editor that uses them.
const std = @import("std");

/// Bounded undo and redo, the `Readout` every editor reports through, and the Z key rule.
pub const history = @import("history.zig");
pub const History = history.History;
pub const Snapshot = history.Snapshot;
pub const Step = history.Step;
pub const Readout = history.Readout;

/// One 0..1 slider driving several parameters.
pub const Knob = @import("knob.zig").Knob;
/// A smooth pull on a one-dimensional control cage.
pub const brush = @import("brush.zig");
/// What the mirror toggle is called and what an editor says when it is switched.
pub const symmetry = @import("symmetry.zig");
/// The orbit camera of a 3D editor.
pub const OrbitView = @import("orbit_view.zig").OrbitView;

test {
    std.testing.refAllDecls(@This());
    _ = @import("knob.zig");
    _ = @import("orbit_view.zig");
}
