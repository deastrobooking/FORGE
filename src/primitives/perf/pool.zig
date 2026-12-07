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
