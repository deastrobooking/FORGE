//! The benchmark harness both games time their hot paths with, so a number from one game means
//! the same in the other: warm up, run a fixed number of timed repeats on the monotonic clock,
//! and report the best, the median and the worst, with whether the median fits a budget.
//!
//! The clock comes from the caller's `std.Io` (a game passes its own; a test passes
//! `std.testing.io`), so the harness reads no device of its own and allocates nothing.
const std = @import("std");

pub const max_repeats = 64;

pub const Options = struct {
    /// Untimed runs first, to fill caches and settle the clock.
    warmup: u32 = 3,
    /// Timed runs, at most `max_repeats`.
    repeats: u32 = 15,
    /// Work done per run, so `perItem` can say what one item costs.
    items: u64 = 1,
    /// The median a run must fit within, in nanoseconds, or null for no budget.
    budget_ns: ?u64 = null,
};

pub const Result = struct {
    name: []const u8,
    best_ns: u64,
    median_ns: u64,
    worst_ns: u64,
    repeats: u32,
    items: u64,
    budget_ns: ?u64,

    pub fn withinBudget(self: Result) bool {
        const budget = self.budget_ns orelse return true;
        return self.median_ns <= budget;
    }

    /// The median cost of one item, in nanoseconds.
    pub fn perItem(self: Result) f64 {
        return @as(f64, @floatFromInt(self.median_ns)) / @as(f64, @floatFromInt(@max(1, self.items)));
    }

    /// One line for a log: name, median, best and worst in microseconds, and the budget verdict.
    pub fn line(self: Result, buffer: []u8) []const u8 {
        const us = struct {
            fn of(ns: u64) f64 {
                return @as(f64, @floatFromInt(ns)) / 1000.0;
            }
        }.of;
        const verdict: []const u8 = if (self.budget_ns == null) "" else if (self.withinBudget()) " OK" else " OVER BUDGET";
        return std.fmt.bufPrint(buffer, "BENCH {s} median={d:.1}us best={d:.1}us worst={d:.1}us runs={d} per_item={d:.1}ns{s}", .{
            self.name, us(self.median_ns), us(self.best_ns), us(self.worst_ns), self.repeats, self.perItem(), verdict,
        }) catch self.name;
    }
};

fn elapsed(io: std.Io, from: std.Io.Timestamp) u64 {
    const span = from.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
    return if (span > 0) @intCast(span) else 0;
}

/// Times `work(context)`; `work` should return something derived from its work so the optimiser
/// cannot drop it.
pub fn run(io: std.Io, name: []const u8, options: Options, context: anytype, comptime work: anytype) Result {
    const repeats = std.math.clamp(options.repeats, 1, max_repeats);
    for (0..options.warmup) |_| std.mem.doNotOptimizeAway(work(context));
    var samples: [max_repeats]u64 = undefined;
    for (samples[0..repeats]) |*sample| {
        const start = std.Io.Clock.awake.now(io);
        std.mem.doNotOptimizeAway(work(context));
        sample.* = elapsed(io, start);
    }
    const timed = samples[0..repeats];
    std.mem.sort(u64, timed, {}, std.sort.asc(u64));
    return .{
        .name = name,
        .best_ns = timed[0],
        .median_ns = timed[repeats / 2],
        .worst_ns = timed[repeats - 1],
        .repeats = repeats,
        .items = options.items,
        .budget_ns = options.budget_ns,
    };
}

fn sum(values: []const u32) u64 {
    var total: u64 = 0;
    for (values) |v| total += v;
    return total;
}

test "bench: runs are timed and ordered, budgets are judged on the median, and the line reads" {
    const t = std.testing;
    var values: [4096]u32 = undefined;
    for (&values, 0..) |*v, i| v.* = @intCast(i * 7 % 101);
    const result = run(t.io, "sum", .{ .repeats = 9, .items = values.len }, @as([]const u32, &values), sum);
    try t.expectEqual(@as(u32, 9), result.repeats);
    try t.expect(result.best_ns <= result.median_ns and result.median_ns <= result.worst_ns);
    try t.expect(result.withinBudget());
    var judged = result;
    judged.budget_ns = 0;
    try t.expectEqual(result.median_ns == 0, judged.withinBudget());
    judged.budget_ns = std.math.maxInt(u64);
    try t.expect(judged.withinBudget());
    var buffer: [160]u8 = undefined;
    try t.expect(std.mem.startsWith(u8, judged.line(&buffer), "BENCH sum median="));
    try t.expect(std.mem.endsWith(u8, judged.line(&buffer), " OK"));
    // Asking for more repeats than the harness holds is clamped, never overrun.
    try t.expectEqual(@as(u32, max_repeats), run(t.io, "many", .{ .repeats = 1000, .warmup = 0 }, @as([]const u32, values[0..8]), sum).repeats);
}
