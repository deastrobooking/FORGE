//! Forge's surface contract: a closed surface as a stack of rings, each ring the same number of
//! points round, with an outward normal at every point. Every generator that makes a rounded
//! volume (a sweep, a loft, a superellipsoid) fills one of these, and a game draws it however its
//! renderer likes: as cel-shaded quads, or as an indexed mesh (`mesh/indexed_mesh.zig`). The
//! capacity is chosen by the game at compile time, so nothing here allocates.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;

pub fn Rings(comptime max_rows: usize, comptime max_segments: usize) type {
    return struct {
        pub const row_capacity = max_rows;
        pub const segment_capacity = max_segments;

        /// `position[row][segment]`, and which way the surface faces there. A row whose points
        /// all coincide is a pole: a closed tip or a capped end.
        position: [max_rows][max_segments]V3 = undefined,
        normal: [max_rows][max_segments]V3 = undefined,
        rows: usize = 0,
        segments: usize = 0,
    };
}

test "rings: a surface starts empty and reports the capacity the game chose" {
    const R = Rings(4, 5);
    const empty: R = .{};
    try std.testing.expectEqual(@as(usize, 4), R.row_capacity);
    try std.testing.expectEqual(@as(usize, 5), R.segment_capacity);
    try std.testing.expectEqual(@as(usize, 0), empty.rows);
    try std.testing.expectEqual(@as(usize, 0), empty.segments);
}
