//! Forge's contract for an open surface: a sheet of points, `rows` by `cols`, with a normal at
//! every point. Where `Rings` holds a closed volume, a sheet holds a panel: an armour plate, a
//! visor, a sail, a stretch of ground. Anything with `at(u, v)` fills one (`sample`), a game draws
//! it as quads or bakes it (`mesh.fromSheet`), and the capacity is chosen at compile time, so
//! nothing here allocates.
//!
//! `u` runs across the columns and `v` along the rows, both 0..1. A sheet faces the way the
//! right-hand rule gives from the `v` direction to the `u` direction, so ground laid out with u
//! along x and v along z faces up.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;
const float = vec.float;

pub fn Sheet(comptime max_rows: usize, comptime max_cols: usize) type {
    return struct {
        pub const row_capacity = max_rows;
        pub const col_capacity = max_cols;

        /// `position[row][col]`, and which way the surface faces there.
        position: [max_rows][max_cols]V3 = undefined,
        normal: [max_rows][max_cols]V3 = undefined,
        rows: usize = 0,
        cols: usize = 0,
    };
}

fn Of(comptime T: type) type {
    return switch (@typeInfo(T)) {
        .pointer => |pointer| pointer.child,
        else => T,
    };
}

/// Which way a surface faces at `u`, `v`, measured from the points just beside it. For a surface
/// that has no `normal` of its own.
pub fn facing(surface: anytype, u: f32, v: f32) V3 {
    const e: f32 = 0.001;
    const du = surface.at(@min(u + e, 1), v) - surface.at(@max(u - e, 0), v);
    const dv = surface.at(u, @min(v + e, 1)) - surface.at(u, @max(v - e, 0));
    return vec.unit(vec.cross(dv, du));
}

/// Fill a sheet from `surface`, anything with `at(u, v)`. Its own `normal(u, v)` is used if it has
/// one. `S` is the game's `Sheet` type; `rows` and `cols` are held to what it has room for.
pub fn sample(comptime S: type, surface: anytype, rows: usize, cols: usize) S {
    var out: S = .{};
    out.rows = @max(2, @min(rows, S.row_capacity));
    out.cols = @max(2, @min(cols, S.col_capacity));
    const exact = comptime @hasDecl(Of(@TypeOf(surface)), "normal");
    for (0..out.rows) |i| {
        const v = float(i) / float(out.rows - 1);
        for (0..out.cols) |j| {
            const u = float(j) / float(out.cols - 1);
            out.position[i][j] = surface.at(u, v);
            out.normal[i][j] = if (exact) surface.normal(u, v) else facing(surface, u, v);
        }
    }
    return out;
}

const near = std.testing.expectApproxEqAbs;

test "sheet: ground laid out along x and z faces up and follows its slope" {
    // A bowl, y = x^2 + z^2 over -1..1.
    const Bowl = struct {
        pub fn at(_: @This(), u: f32, v: f32) V3 {
            const x = u * 2 - 1;
            const z = v * 2 - 1;
            return .{ x, x * x + z * z, z };
        }
    };
    const ground = sample(Sheet(8, 8), Bowl{}, 5, 7);
    try std.testing.expectEqual(@as(usize, 5), ground.rows);
    try std.testing.expectEqual(@as(usize, 7), ground.cols);
    try near(@as(f32, 2), ground.position[0][0][1], 0.0001);
    try near(@as(f32, 0), ground.position[2][3][1], 0.0001);
    // Flat in the middle, and leaning back toward the middle at the rim: (-2x, 1, -2z) / length.
    try near(@as(f32, 1), ground.normal[2][3][1], 0.001);
    const rim = ground.normal[2][6];
    try near(@as(f32, -2.0 / @sqrt(5.0)), rim[0], 0.01);
    try near(@as(f32, 1.0 / @sqrt(5.0)), rim[1], 0.01);
    // Asking for more than there is room for is held to the room, and never fewer than two.
    try std.testing.expectEqual(@as(usize, 8), sample(Sheet(8, 8), Bowl{}, 99, 1).rows);
    try std.testing.expectEqual(@as(usize, 2), sample(Sheet(8, 8), Bowl{}, 99, 1).cols);
}

test "sheet: a surface's own normal is taken over the measured one" {
    const Tilted = struct {
        pub fn at(_: *const @This(), u: f32, v: f32) V3 {
            return .{ u, 0, v };
        }
        pub fn normal(_: *const @This(), _: f32, _: f32) V3 {
            return .{ 0, 0, 1 };
        }
    };
    const flat: Tilted = .{};
    try near(@as(f32, 1), sample(Sheet(4, 4), &flat, 3, 3).normal[1][1][2], 0.0001);
    try near(@as(f32, 1), facing(&flat, 0.5, 0.5)[1], 0.0001);
}
