//! A spatial hash grid on the ground plane: points are dropped into square cells, and a query
//! visits only the cells a circle covers, so "what is near me" costs the neighbours, not the whole
//! level. Rebuilt each frame (`clear`, then `insert` each mover), with fixed storage and no
//! allocator. Points are (x, z) as the kit's `V2`.
const std = @import("std");
const vec = @import("forge").vec;
const V2 = vec.V2;

pub fn Grid(comptime capacity: u32, comptime buckets: u32) type {
    return struct {
        const Self = @This();
        const none: u32 = std.math.maxInt(u32);

        /// The side of a cell, in metres: about the radius most queries ask for.
        cell: f32,
        heads: [buckets]u32 = @splat(none),
        next: [capacity]u32 = undefined,
        points: [capacity]V2 = undefined,
        cells: [capacity][2]i32 = undefined,
        ids: [capacity]u32 = undefined,
        len: u32 = 0,

        pub fn init(cell: f32) Self {
            return .{ .cell = cell };
        }

        pub fn clear(self: *Self) void {
            self.heads = @splat(none);
            self.len = 0;
        }

        /// A cell index, clamped to the i32 range so a huge coordinate cannot overflow the cast.
        fn cellIndex(v: f32, cell: f32) i32 {
            const f = @floor(v / cell);
            return @intFromFloat(std.math.clamp(f, -2147483520.0, 2147483520.0));
        }

        fn cellOf(self: *const Self, p: V2) [2]i32 {
            return .{ cellIndex(p[0], self.cell), cellIndex(p[1], self.cell) };
        }

        fn finite(p: V2) bool {
            return std.math.isFinite(p[0]) and std.math.isFinite(p[1]);
        }

        fn bucket(c: [2]i32) u32 {
            const x: u32 = @bitCast(c[0]);
            const z: u32 = @bitCast(c[1]);
            return (x *% 73856093 ^ z *% 19349663) % buckets;
        }

        /// Adds a point under the caller's id; false when the grid is full or the point is not finite.
        pub fn insert(self: *Self, id: u32, p: V2) bool {
            if (self.len == capacity or !finite(p)) return false;
            const i = self.len;
            const c = self.cellOf(p);
            const b = bucket(c);
            self.points[i] = p;
            self.cells[i] = c;
            self.ids[i] = id;
            self.next[i] = self.heads[b];
            self.heads[b] = i;
            self.len += 1;
            return true;
        }

        /// Writes the ids of the points within `radius` of `center` into `out`, and returns how
        /// many there are (more than `out.len` when `out` was too small to hold them all). The
        /// order is not promised. A circle that covers more cells than the grid holds points is
        /// answered by walking the points, so no radius, however large, costs more than that.
        pub fn query(self: *const Self, center: V2, radius: f32, out: []u32) usize {
            if (!finite(center) or !std.math.isFinite(radius) or radius < 0) return 0;
            const lo = self.cellOf(center - @as(V2, @splat(radius)));
            const hi = self.cellOf(center + @as(V2, @splat(radius)));
            const r2 = radius * radius;
            var found: usize = 0;
            const wide = @as(i64, hi[0]) - lo[0] + 1;
            const deep = @as(i64, hi[1]) - lo[1] + 1;
            if (wide > self.len or deep > self.len or wide * deep > self.len) {
                for (self.points[0..self.len], self.ids[0..self.len]) |p, id| {
                    const d = p - center;
                    if (vec.dot(d, d) > r2) continue;
                    if (found < out.len) out[found] = id;
                    found += 1;
                }
                return found;
            }
            var cz = lo[1];
            while (cz <= hi[1]) : (cz += 1) {
                var cx = lo[0];
                while (cx <= hi[0]) : (cx += 1) {
                    var i = self.heads[bucket(.{ cx, cz })];
                    while (i != none) : (i = self.next[i]) {
                        // Another cell can share the bucket; count each point from its own cell.
                        if (self.cells[i][0] != cx or self.cells[i][1] != cz) continue;
                        const d = self.points[i] - center;
                        if (vec.dot(d, d) > r2) continue;
                        if (found < out.len) out[found] = self.ids[i];
                        found += 1;
                    }
                }
            }
            return found;
        }
    };
}

test "grid: a query finds exactly the points within its radius, across cells and collisions" {
    const t = std.testing;
    // Few buckets on purpose, so cells collide.
    var grid: Grid(256, 7) = .init(4);
    var seed: u32 = 12345;
    var points: [200]V2 = undefined;
    for (&points, 0..) |*p, i| {
        seed = seed *% 1103515245 +% 12345;
        const x = @as(f32, @floatFromInt(seed % 4000)) / 40 - 50;
        seed = seed *% 1103515245 +% 12345;
        const z = @as(f32, @floatFromInt(seed % 4000)) / 40 - 50;
        p.* = .{ x, z };
        try t.expect(grid.insert(@intCast(i), p.*));
    }
    for ([_]V2{ .{ 0, 0 }, .{ -40, 33 }, .{ 12.5, -7.25 } }) |center| for ([_]f32{ 3, 9, 25 }) |radius| {
        var out: [200]u32 = undefined;
        const n = grid.query(center, radius, &out);
        var want: usize = 0;
        for (points) |p| {
            const d = p - center;
            want += @intFromBool(vec.dot(d, d) <= radius * radius);
        }
        try t.expectEqual(want, n);
        for (out[0..n]) |id| {
            const d = points[id] - center;
            try t.expect(vec.dot(d, d) <= radius * radius);
        }
    };
    // Non-finite input is refused, not cast: NaN and infinity must not reach the integer conversion.
    try t.expect(!grid.insert(999, .{ std.math.nan(f32), 0 }));
    try t.expect(!grid.insert(999, .{ std.math.inf(f32), 0 }));
    try t.expectEqual(@as(u32, 200), grid.len);
    var none_found: [4]u32 = undefined;
    try t.expectEqual(@as(usize, 0), grid.query(.{ std.math.nan(f32), 0 }, 5, &none_found));
    // A huge but finite coordinate clamps to an edge cell instead of overflowing.
    try t.expect(grid.insert(1000, .{ 1e30, -1e30 }));
    try t.expectEqual(@as(usize, 1), grid.query(.{ 1e30, -1e30 }, 1, &none_found));
    var small: [1]u32 = undefined;
    try t.expect(grid.query(.{ 0, 0 }, 25, &small) > 1); // counts past a full buffer
    // A radius of any size is answered at once, from the points: the 200 near the origin and
    // not the far one. (Walking the cells such a circle covers would never finish.)
    try t.expectEqual(@as(usize, 200), grid.query(.{ 0, 0 }, 1e6, &small));
    try t.expectEqual(@as(usize, 200), grid.query(.{ 0, 0 }, 1e18, &small));
    // And a small circle is still answered from its cells: the same ids either way.
    var by_cells: [256]u32 = undefined;
    var by_points: [256]u32 = undefined;
    const near_count = grid.query(.{ 5, 5 }, 6, &by_cells);
    var brute: usize = 0;
    for (points, 0..) |p, i| {
        const d = p - V2{ 5, 5 };
        if (vec.dot(d, d) <= 36) {
            by_points[brute] = @intCast(i);
            brute += 1;
        }
    }
    try t.expectEqual(brute, near_count);
    std.mem.sort(u32, by_cells[0..near_count], {}, std.sort.asc(u32));
    try t.expectEqualSlices(u32, by_points[0..brute], by_cells[0..near_count]);
    grid.clear();
    var out: [4]u32 = undefined;
    try t.expectEqual(@as(usize, 0), grid.query(.{ 0, 0 }, 100, &out));
}

test "grid: random fills and queries of every size agree with checking each point" {
    const t = std.testing;
    var grid: Grid(64, 5) = .init(2);
    var prng: std.Random.DefaultPrng = .init(0x96d);
    const random = prng.random();
    var points: [64]V2 = undefined;
    var from_grid: [64]u32 = undefined;
    var by_hand: [64]u32 = undefined;
    var from_cells: usize = 0;
    var from_points: usize = 0;

    for (0..300) |_| {
        grid.clear();
        const count = random.uintLessThan(u32, 80);
        var held: u32 = 0;
        for (0..count) |_| {
            const p: V2 = .{ (random.float(f32) - 0.5) * 60, (random.float(f32) - 0.5) * 60 };
            // The sixty-fifth point is refused and the grid is as it was.
            try t.expectEqual(held < 64, grid.insert(held, p));
            if (held < 64) {
                points[held] = p;
                held += 1;
            }
        }
        try t.expectEqual(held, grid.len);
        for (0..8) |_| {
            const center: V2 = .{ (random.float(f32) - 0.5) * 80, (random.float(f32) - 0.5) * 80 };
            // From a hand's width to far past the whole field.
            const radius = std.math.pow(f32, 10, random.float(f32) * 7 - 2);
            const found = grid.query(center, radius, &from_grid);
            var expected: usize = 0;
            for (points[0..held], 0..) |p, id| {
                const d = p - center;
                if (vec.dot(d, d) <= radius * radius) {
                    by_hand[expected] = @intCast(id);
                    expected += 1;
                }
            }
            try t.expectEqual(expected, found);
            std.mem.sort(u32, from_grid[0..found], {}, std.sort.asc(u32));
            try t.expectEqualSlices(u32, by_hand[0..expected], from_grid[0..found]);
            // Both ways of answering were exercised: by cells, and by points when the circle is wide.
            const cells = (2 * radius / grid.cell + 1) * (2 * radius / grid.cell + 1);
            if (cells > @as(f32, @floatFromInt(held)) * 2) from_points += 1 else if (cells * 2 < @as(f32, @floatFromInt(held))) from_cells += 1;
        }
    }
    try t.expect(from_cells > 100 and from_points > 100);
}
