//! A fixed pool: up to `capacity` things of one type, handed out and returned without an
//! allocator, each named by a handle that goes stale when its slot is reused, so a game that
//! keeps a handle to a dead projectile or particle gets null instead of someone else's.
const std = @import("std");

pub fn Pool(comptime T: type, comptime capacity: u16) type {
    return struct {
        const Self = @This();

        pub const Handle = struct {
            index: u16,
            generation: u16,
        };

        items: [capacity]T = undefined,
        generations: [capacity]u16 = @splat(0),
        live: std.StaticBitSet(capacity) = .empty,
        /// Free slots, used from the top.
        free: [capacity]u16 = blk: {
            var slots: [capacity]u16 = undefined;
            for (&slots, 0..) |*slot, i| slot.* = @intCast(capacity - 1 - i);
            break :blk slots;
        },
        free_len: u16 = capacity,

        /// A slot holding `value`, or null when the pool is full.
        pub fn acquire(self: *Self, value: T) ?Handle {
            if (self.free_len == 0) return null;
            self.free_len -= 1;
            const index = self.free[self.free_len];
            self.items[index] = value;
            self.live.set(index);
            return .{ .index = index, .generation = self.generations[index] };
        }

        /// Returns a slot; a stale or already returned handle is ignored.
        pub fn release(self: *Self, handle: Handle) bool {
            if (self.get(handle) == null) return false;
            self.live.unset(handle.index);
            self.generations[handle.index] +%= 1;
            self.free[self.free_len] = handle.index;
            self.free_len += 1;
            return true;
        }

        pub fn get(self: *Self, handle: Handle) ?*T {
            if (handle.index >= capacity or !self.live.isSet(handle.index) or self.generations[handle.index] != handle.generation) return null;
            return &self.items[handle.index];
        }

        pub fn count(self: *const Self) usize {
            return capacity - self.free_len;
        }

        /// Every live slot, in slot order: `while (it.next()) |item| ...`.
        pub fn iterator(self: *Self) Iterator {
            return .{ .pool = self, .bits = self.live.iterator(.{}) };
        }

        pub const Iterator = struct {
            pool: *Self,
            bits: std.StaticBitSet(capacity).Iterator(.{}),

            pub fn next(self: *Iterator) ?*T {
                const index = self.bits.next() orelse return null;
                return &self.pool.items[index];
            }
        };
    };
}

test "pool: slots come and go, stale handles find nothing, and a full pool refuses" {
    const t = std.testing;
    var pool: Pool(f32, 3) = .{};
    const a = pool.acquire(1).?;
    const b = pool.acquire(2).?;
    _ = pool.acquire(3).?;
    try t.expect(pool.acquire(4) == null);
    try t.expectEqual(@as(usize, 3), pool.count());
    try t.expect(pool.release(a));
    try t.expect(!pool.release(a)); // twice is ignored
    try t.expect(pool.get(a) == null);
    const c = pool.acquire(5).?;
    try t.expectEqual(a.index, c.index); // the slot is reused
    try t.expect(pool.get(a) == null); // and the old handle stays stale
    try t.expectEqual(@as(f32, 5), pool.get(c).?.*);
    var total: f32 = 0;
    var it = pool.iterator();
    while (it.next()) |value| total += value.*;
    try t.expectEqual(@as(f32, 2 + 3 + 5), total);
    try t.expectEqual(@as(f32, 2), pool.get(b).?.*);
}

test "pool: thousands of random acquires and releases keep the count, the values and every stale handle right" {
    const t = std.testing;
    const P = Pool(u32, 16);
    var pool: P = .{};
    var prng: std.Random.DefaultPrng = .init(0x5eed);
    const random = prng.random();
    // What the test believes: the live handles with their values, and handles that were released.
    var live: [16]struct { handle: P.Handle, value: u32 } = undefined;
    var live_len: usize = 0;
    var stale: [64]P.Handle = undefined;
    var stale_len: usize = 0;
    var next_value: u32 = 1;

    for (0..5000) |_| {
        switch (random.uintLessThan(u8, 4)) {
            0, 1 => {
                const got = pool.acquire(next_value);
                if (live_len == 16) {
                    try t.expect(got == null);
                } else {
                    live[live_len] = .{ .handle = got.?, .value = next_value };
                    live_len += 1;
                    next_value += 1;
                }
            },
            2 => if (live_len > 0) {
                const pick = random.uintLessThan(usize, live_len);
                try t.expect(pool.release(live[pick].handle));
                stale[stale_len % stale.len] = live[pick].handle;
                stale_len += 1;
                live[pick] = live[live_len - 1];
                live_len -= 1;
            },
            else => if (stale_len > 0) {
                // A handle from the past never reaches whatever took its slot, and cannot free it.
                const old = stale[random.uintLessThan(usize, @min(stale_len, stale.len))];
                try t.expect(pool.get(old) == null);
                try t.expect(!pool.release(old));
            },
        }
        try t.expectEqual(live_len, pool.count());
        var sum: u64 = 0;
        for (live[0..live_len]) |entry| {
            try t.expectEqual(entry.value, pool.get(entry.handle).?.*);
            sum += entry.value;
        }
        var seen: usize = 0;
        var it = pool.iterator();
        while (it.next()) |value| {
            sum -= value.*;
            seen += 1;
        }
        try t.expectEqual(live_len, seen);
        try t.expectEqual(@as(u64, 0), sum);
    }
    try t.expect(next_value > 1000);
}
