//! Forge Perf: measuring and fast paths in plain `std`, as their own module
//! (`@import("forge_perf")`). The harness comes first because it decides where the rest pays:
//! `bench` times a hot path the same way in every game, `Pool` hands out fixed slots with handles
//! that go stale, `Grid` answers "what is near" from the cells a circle covers, and `batch` runs
//! a loop eight lanes at a time with the same answers as the plain loop.
const std = @import("std");

pub const bench = @import("perf/bench.zig");
pub const Pool = @import("perf/pool.zig").Pool;
pub const Grid = @import("perf/grid.zig").Grid;
pub const batch = @import("perf/batch.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("perf/bench.zig");
    _ = @import("perf/pool.zig");
    _ = @import("perf/grid.zig");
    _ = @import("perf/batch.zig");
    _ = Pool(u8, 4);
    _ = Grid(16, 8);
}

test "perf: the harness times the plain and the batched nearest-point search on the same data" {
    const t = std.testing;
    const n = 4096;
    var xs: [n]f32 = undefined;
    var zs: [n]f32 = undefined;
    for (&xs, &zs, 0..) |*x, *z, i| {
        const f: f32 = @floatFromInt(i);
        x.* = @sin(f * 0.37) * 500;
        z.* = @cos(f * 0.11) * 500;
    }
    const Data = struct { xs: []const f32, zs: []const f32 };
    const data: Data = .{ .xs = &xs, .zs = &zs };
    const plain = bench.run(t.io, "nearest plain", .{ .items = n }, data, struct {
        fn work(d: Data) usize {
            var best: f32 = std.math.inf(f32);
            var index: usize = 0;
            for (d.xs, d.zs, 0..) |x, z, i| {
                const d2 = (x - 3) * (x - 3) + (z + 7) * (z + 7);
                if (d2 < best) {
                    best = d2;
                    index = i;
                }
            }
            return index;
        }
    }.work);
    const batched = bench.run(t.io, "nearest batch", .{ .items = n }, data, struct {
        fn work(d: Data) usize {
            return batch.nearest(d.xs, d.zs, .{ 3, -7 }).?.index;
        }
    }.work);
    // Timings vary by machine; what is checked is that both were measured.
    try t.expect(plain.repeats == 15 and batched.repeats == 15);
    try t.expect(plain.worst_ns >= plain.best_ns and batched.worst_ns >= batched.best_ns);
}
