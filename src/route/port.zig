//! A port: one open end of a route piece, and everything another piece has to agree with to click
//! on to it. A tile builder snaps a new piece to the port the last one left open; a route check
//! asks whether two ports meet cleanly (`fit`), and if not, why.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V2 = vec.V2;
const V3 = vec.V3;

pub const Port = struct {
    /// The middle of the surface at the join.
    at: V3,
    /// The level heading along the route there, as (x, z): out of an exit, into an entry.
    ahead: V2,
    /// Rise per metre along `ahead`.
    grade: f32 = 0,
    /// Half the width of the surface at the join.
    half: f32,
    mode: Mode = .walk,

    /// How a rider travels across the join.
    pub const Mode = enum { walk, ride, grind, loop };

    /// Standard half widths. Pieces built to one of these meet flush.
    pub const Width = enum {
        plank,
        lane,
        road,
        boulevard,
        chase,

        pub fn half(self: Width) f32 {
            return switch (self) {
                .plank => 1.3,
                .lane => 1.6,
                .road => 2.9,
                .boulevard => 3.4,
                .chase => 4.2,
            };
        }
    };

    /// The same port seen from the other side: a piece's entry used as its way out.
    pub fn turned(self: Port) Port {
        var other = self;
        other.ahead = -self.ahead;
        other.grade = -self.grade;
        return other;
    }

    /// The far edge of a flat or sloped deck, `length` along `ahead` from `at`: where the next
    /// piece starts.
    pub fn along(self: Port, length: f32, rise: f32) Port {
        var next = self;
        next.at = self.at + V3{ self.ahead[0] * length, rise, self.ahead[1] * length };
        next.grade = if (length > 0) rise / length else 0;
        return next;
    }
};

/// How near two ports must be to count as one join.
pub const Tolerance = struct {
    /// Furthest apart the two middles may be.
    gap: f32 = 0.6,
    /// Least the headings must agree (the cosine of the angle between them).
    heading: f32 = 0.98,
    /// Largest step up or down in the surface.
    step: f32 = 0.15,
    /// Largest difference in half width.
    width: f32 = 0.05,
    /// Largest difference in grade, so a ramp does not kink into a flat.
    grade: f32 = 0.08,
};

pub const Fault = enum { loose, bent, step, width, kink };

/// What is wrong where an exit meets an entry: nothing, when `ok`.
pub const Fit = struct {
    faults: std.EnumSet(Fault) = .empty,
    gap: f32 = 0,
    heading: f32 = 1,
    step: f32 = 0,

    pub fn ok(self: Fit) bool {
        return self.faults.count() == 0;
    }
};

/// Whether a rider leaving by `out` runs straight on to `in`. A loose join reports only that it is
/// loose; anything nearer reports every way it fails.
pub fn fit(out: Port, in: Port, tolerance: Tolerance) Fit {
    var result: Fit = .{
        .gap = vec.length(in.at - out.at),
        .heading = vec.dot(in.ahead, out.ahead),
        .step = @abs(in.at[1] - out.at[1]),
    };
    if (result.gap > tolerance.gap) {
        result.faults.insert(.loose);
        return result;
    }
    if (result.heading < tolerance.heading) result.faults.insert(.bent);
    if (result.step > tolerance.step) result.faults.insert(.step);
    if (@abs(in.half - out.half) > tolerance.width) result.faults.insert(.width);
    if (@abs(in.grade - out.grade) > tolerance.grade) result.faults.insert(.kink);
    return result;
}

test "port: pieces laid end to end fit, and each fault is named" {
    const t = std.testing;
    const start: Port = .{ .at = .{ 0, 0, 0 }, .ahead = .{ 1, 0 }, .half = Port.Width.road.half(), .mode = .ride };
    const out = start.along(10, 0);
    try t.expect(fit(out, out, .{}).ok());
    try t.expect(fit(out, out.along(5, 0), .{}).faults.contains(.loose));
    var bent = out;
    bent.ahead = vec.unit(V2{ 1, 0.5 });
    try t.expect(fit(out, bent, .{}).faults.contains(.bent));
    var stepped = out;
    stepped.at[1] += 0.3;
    try t.expect(fit(out, stepped, .{}).faults.contains(.step));
    var narrow = out;
    narrow.half = Port.Width.lane.half();
    try t.expect(fit(out, narrow, .{}).faults.contains(.width));
    // A ramp's top meets a flat deck with a kink unless the grades agree.
    const ramp_top = start.along(8, 2);
    var deck = ramp_top;
    deck.grade = 0;
    try t.expect(fit(ramp_top, deck, .{}).faults.contains(.kink));
    try t.expectEqual(@as(f32, 0.25), ramp_top.grade);
    // Turned round, an entry heads the other way and its grade falls.
    try t.expectEqual(@as(f32, -1), ramp_top.turned().ahead[0]);
    try t.expectEqual(@as(f32, -0.25), ramp_top.turned().grade);
}
