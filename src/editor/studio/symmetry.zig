//! The one mirror toggle of a game's 3D editors: what it is called and what an editor says when it
//! is switched, so MIRROR reads the same in every editor that has one. M switches it in each of
//! them. How a mirror is applied stays with the editor (blocks, brush strokes, an outline), each
//! across its own centreline.
const std = @import("std");

/// What an editor's mirror button and readout say.
pub fn label(on: bool) []const u8 {
    return if (on) "MIRROR ON" else "MIRROR OFF";
}

/// What an editor reports when the mirror is switched.
pub fn message(on: bool) []const u8 {
    return if (on) "MIRROR ON: BOTH SIDES BUILD TOGETHER" else "MIRROR OFF";
}

test "symmetry: the message starts with the label, so a button and a report never disagree" {
    const t = std.testing;
    try t.expectEqualStrings("MIRROR ON", label(true));
    try t.expectEqualStrings("MIRROR OFF", label(false));
    try t.expect(std.mem.startsWith(u8, message(true), label(true)));
    try t.expectEqualStrings(label(false), message(false));
}
