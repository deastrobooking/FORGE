//! A route network: every piece of a level as two ports, and the question a level builder most
//! needs answered, "can a rider get everywhere from the start?". Two pieces are linked when one's
//! way out runs straight on to the other's way in (`port.fit`) or a rider can jump the gap between
//! them (`launch.cross`). `reach` walks those links from a start and reports what was reached and
//! which reached pieces lead nowhere: the dead ends a builder should refuse or mark.
//!
//! Fixed capacity and no allocator: links are found on the fly, which for the few hundred pieces
//! of a level is cheaper than storing them.
const std = @import("std");
const vec = @import("../math/vector.zig");
const port_ = @import("port.zig");
const launch = @import("launch.zig");
const Port = port_.Port;
const flat = @import("track.zig").flat;

/// One piece of route, by its ends. `a` is where a rider comes on heading in, `b` where they come
/// off heading out. A deck or a walkway is `two_way`: either end works both ways.
pub const Piece = struct {
    a: Port,
    b: Port,
    two_way: bool = true,
    /// The speed a rider leaves `b` with, past running pace (a road, a boost pad, a spring).
    speed: f32 = 0,
    /// A place a route may end: a goal, a checkpoint, a ledge with a way down built elsewhere.
    goal: bool = false,
};

pub const Link = enum { none, run, jump };

pub fn Network(comptime capacity: usize) type {
    return struct {
        const Self = @This();
        pub const Set = std.StaticBitSet(capacity);

        pieces: [capacity]Piece = undefined,
        len: usize = 0,
        tolerance: port_.Tolerance = .{},

        pub fn add(self: *Self, piece: Piece) ?u16 {
            if (self.len == capacity) return null;
            self.pieces[self.len] = piece;
            self.len += 1;
            return @intCast(self.len - 1);
        }

        pub fn items(self: *const Self) []const Piece {
            return self.pieces[0..self.len];
        }

        /// The ways out of a piece: `b`, and for a two-way piece `a` turned round.
        fn exits(piece: Piece) [2]?Port {
            return .{ piece.b, if (piece.two_way) piece.a.turned() else null };
        }

        /// The ways in: `a`, and for a two-way piece `b` turned round.
        fn entries(piece: Piece) [2]?Port {
            return .{ piece.a, if (piece.two_way) piece.b.turned() else null };
        }

        /// How a rider gets from piece `from` to piece `to`, if at all: running on is preferred to
        /// jumping.
        pub fn link(self: *const Self, motion: launch.Motion, from: usize, to: usize) Link {
            if (from == to) return .none;
            const source = self.pieces[from];
            var best: Link = .none;
            for (exits(source), 0..) |maybe_out, end| {
                const out = maybe_out orelse continue;
                // Speed is carried out of `b` only.
                const speed = if (end == 0) source.speed else 0;
                for (entries(self.pieces[to])) |maybe_in| {
                    const in = maybe_in orelse continue;
                    if (port_.fit(out, in, self.tolerance).ok()) return .run;
                    // A short step up or down on to a walkable surface is run, not jumped.
                    const offset = in.at - out.at;
                    if (vec.length(flat(offset)) <= self.tolerance.gap and @abs(offset[1]) <= motion.step_height) return .run;
                    if (best == .none and launch.cross(motion, out, in, speed).ok) best = .jump;
                }
            }
            return best;
        }

        pub const Reach = struct {
            reached: Set,
            /// Reached pieces, other than the start and goals, whose only way on is back.
            dead_ends: Set,

            pub fn all(self: Reach, len: usize) bool {
                return self.reached.count() == len;
            }
        };

        /// Every piece a rider with `motion` can get to from `start`.
        pub fn reach(self: *const Self, motion: launch.Motion, start: usize) Reach {
            var result: Reach = .{ .reached = .empty, .dead_ends = .empty };
            if (start >= self.len) return result;
            var queue: [capacity]u16 = undefined;
            var head: usize = 0;
            var tail: usize = 1;
            queue[0] = @intCast(start);
            result.reached.set(start);
            while (head < tail) : (head += 1) {
                const at = queue[head];
                var ways: usize = 0;
                var only: usize = 0;
                for (0..self.len) |next| {
                    if (self.link(motion, at, next) == .none) continue;
                    ways += 1;
                    only = next;
                    if (result.reached.isSet(next)) continue;
                    result.reached.set(next);
                    queue[tail] = @intCast(next);
                    tail += 1;
                }
                // A dead end has no way on, or one that is only the way back. The start and the
                // goals are ends by design.
                const back_only = ways == 1 and self.link(motion, only, at) != .none;
                if ((ways == 0 or back_only) and at != start and !self.pieces[at].goal) result.dead_ends.set(at);
            }
            return result;
        }
    };
}

const runner: launch.Motion = .{ .gravity = 20, .run_speed = 8, .jump_speed = 9 };

/// A level deck from `x0` to `x1` along +X at height `y`.
fn deck(x0: f32, x1: f32, y: f32) Piece {
    return .{
        .a = .{ .at = .{ x0, y, 0 }, .ahead = .{ 1, 0 }, .half = 1.6 },
        .b = .{ .at = .{ x1, y, 0 }, .ahead = .{ 1, 0 }, .half = 1.6 },
    };
}

test "network: decks joined end to end, a jumpable gap and a spring all connect; a far deck does not" {
    const t = std.testing;
    var net: Network(16) = .{};
    _ = net.add(deck(0, 10, 0));
    _ = net.add(deck(10, 20, 0)); // flush
    _ = net.add(deck(25, 30, 0)); // a 5 m gap: one jump
    var sprung = deck(30, 32, 0);
    sprung.speed = 20; // a spring pad at its end
    _ = net.add(sprung);
    _ = net.add(deck(45, 50, 0)); // 13 m: only from the spring
    var finish = deck(80, 90, 0); // 30 m: nobody
    finish.goal = true;
    _ = net.add(finish);
    try t.expectEqual(Link.run, net.link(runner, 0, 1));
    try t.expectEqual(Link.jump, net.link(runner, 1, 2));
    try t.expectEqual(Link.jump, net.link(runner, 3, 4));
    try t.expectEqual(Link.none, net.link(runner, 2, 4));
    const result = net.reach(runner, 0);
    try t.expect(result.reached.isSet(4));
    try t.expect(!result.reached.isSet(5));
    try t.expect(!result.all(net.len));
    try t.expect(result.dead_ends.isSet(4)); // the last reachable deck leads nowhere new
    try t.expect(!result.dead_ends.isSet(1));
}

test "network: a one-way road is not ridden backwards, and a goal is not a dead end" {
    const t = std.testing;
    var net: Network(8) = .{};
    _ = net.add(deck(0, 10, 0));
    _ = net.add(.{
        .a = .{ .at = .{ 10, 0, 0 }, .ahead = .{ 1, 0 }, .half = 1.6, .mode = .ride },
        .b = .{ .at = .{ 40, 6, 0 }, .ahead = .{ 1, 0 }, .half = 1.6, .mode = .ride },
        .two_way = false,
    });
    var top = deck(40, 50, 6);
    top.goal = true;
    _ = net.add(top);
    const forward = net.reach(runner, 0);
    try t.expect(forward.all(net.len));
    try t.expect(forward.dead_ends.count() == 0);
    const backward = net.reach(runner, 2);
    try t.expect(!backward.reached.isSet(1)); // nobody climbs back down the road the wrong way
}

test "network: capacity is fixed and adding past it is refused" {
    var net: Network(2) = .{};
    try std.testing.expect(net.add(deck(0, 1, 0)) != null);
    try std.testing.expect(net.add(deck(1, 2, 0)) != null);
    try std.testing.expect(net.add(deck(2, 3, 0)) == null);
}
