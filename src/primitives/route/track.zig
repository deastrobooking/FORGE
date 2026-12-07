//! A track: one stretch of route a rider stays on, given as a centre line and the frame a rider
//! needs along it (which way is ahead, up and to the right, how hard it bends and how far it
//! leans). Roads, grind rails, slides, loops and corkscrews, and spiral ramps share one interface,
//! so a game's physics, drawing and route checks read the same numbers.
//!
//! Axes are the kit's: y up, and a rider heading along +X has its right at +Z. `ahead` vectors on
//! the ground are `V2`s of (x, z). A track is geometry only; what it looks like, what is on it and
//! what follows it are the game's records, which hold a track.
//!
//! The shapes came from NOVABOY's course pieces, where they carry its expressways, loops and
//! spiral ramps.
const std = @import("std");
const vec = @import("../math/vector.zig");
const Bezier3 = @import("../curves/bezier.zig").Bezier3;
const Port = @import("port.zig").Port;
const V2 = vec.V2;
const V3 = vec.V3;

/// Where a point lies on the ground: its (x, z).
pub fn flat(v: V3) V2 {
    return .{ v[0], v[2] };
}

/// A ground point `v` raised to height `y`.
pub fn lift(v: V2, y: f32) V3 {
    return .{ v[0], y, v[1] };
}

/// The ground direction a quarter turn to the right of `ahead`.
pub fn rightOf(ahead: V2) V2 {
    return .{ -ahead[1], ahead[0] };
}

pub const Kind = enum {
    /// A banked road along a curve: driven, skated or run, with lanes across it.
    road,
    /// A grind rail along a curve, in a bundle of `lanes`.
    rail,
    /// A slide along a curve, never banked.
    slope,
    /// A vertical loop, or a corkscrew of several turns.
    loop,
    /// A ramp that winds round a middle point as it climbs or falls.
    spiral,
};

pub const LoopStyle = enum {
    round,
    /// Taller than it is long.
    oval,
    /// Rolled toward the outside as it goes over.
    banked,
    /// A coil that tightens as it turns, each turn nesting beside the last.
    spiral,
};

pub const Track = struct {
    kind: Kind,
    /// The start. For a spiral, the middle it winds round, level with where it starts.
    a: V3,
    /// The curve's control point (roads, rails and slopes).
    b: V3 = @splat(0),
    /// A second control point, for a road whose ends are shaped apart.
    end_control: ?V3 = null,
    /// The end of a curve. Loops and spirals end where `at(1)` says.
    c: V3 = @splat(0),
    /// Half the width of a road, a slide, or a loop's band.
    half: f32 = 0,
    /// A narrower (or wider) half width at the exit, eased in over the last half.
    end_half: ?f32 = null,
    /// Grind rails side by side, `rail_gap` apart.
    lanes: u8 = 1,
    /// A loop's turns: more than one makes a corkscrew, sliding `drift` to the right as it goes.
    turns: u8 = 1,
    drift: f32 = 0,
    radius: f32 = 0,
    /// Which way a loop runs; for a spiral, which way from its middle it starts.
    dir: V2 = .{ 1, 0 },
    /// How far round a spiral goes, in radians (positive turns right), and how far it climbs.
    /// A loop also climbs `rise` from entry to exit.
    sweep: f32 = 0,
    rise: f32 = 0,
    loop_style: LoopStyle = .round,
    /// How far a loop moves on along `dir` from entry to exit, so its exit clears its entry.
    loop_advance: f32 = 0.6,
    /// Banking: the speed a road is banked for (a rider at it is pressed straight into the road),
    /// the gravity it is banked against, and the steepest it leans, in radians.
    design_speed: f32 = 18,
    gravity: f32 = 20,
    steepest: f32 = 0.55,
    /// Distance along the track at 32 even steps of `t`, filled by `bake`.
    distance: [samples + 1]f32 = @splat(0),

    pub const samples = 32;
    /// How far apart the rails of a bundle run.
    pub const rail_gap: f32 = 0.7;
    /// How much of its radius a spiral loop still has at its exit.
    pub const spiral_tighten: f32 = 0.4;

    fn curve3(self: Track) Bezier3 {
        if (self.end_control) |control| return .{ .p0 = self.a, .p1 = self.b, .p2 = control, .p3 = self.c };
        return Bezier3.through(self.a, self.b, self.c);
    }

    /// Roads and spirals are ridden at speed and banked into their bends.
    pub fn banked(self: Track) bool {
        return self.kind == .road or self.kind == .spiral;
    }

    pub fn widthAt(self: Track, t: f32) f32 {
        const end = self.end_half orelse return self.half;
        return vec.mix(self.half, end, vec.smoothstep(0.42, 1, t));
    }

    /// Fills the distance table, so `metres` and `parameter` measure along the track.
    pub fn bake(self: *Track) void {
        self.distance[0] = 0;
        var previous = self.at(0);
        for (self.distance[1..], 1..) |*out, i| {
            const now = self.at(vec.float(i) / samples);
            out.* = self.distance[i - 1] + vec.length(now - previous);
            previous = now;
        }
    }

    /// Distance along a baked track at `t`.
    pub fn metres(self: Track, t: f32) f32 {
        const scaled = vec.saturate(t) * samples;
        const i: usize = @intFromFloat(@min(samples - 1, scaled));
        return vec.mix(self.distance[i], self.distance[i + 1], scaled - vec.float(i));
    }

    /// The `t` at a distance along a baked track.
    pub fn parameter(self: Track, distance: f32) f32 {
        var lo: usize = 0;
        var hi: usize = samples;
        while (hi - lo > 1) {
            const mid = (lo + hi) / 2;
            if (self.distance[mid] < distance) lo = mid else hi = mid;
        }
        const share = vec.saturate((distance - self.distance[lo]) / @max(0.001, self.distance[hi] - self.distance[lo]));
        return (vec.float(lo) + share) / samples;
    }

    /// How far off the centre line the rail nearest `across` runs.
    pub fn railOffset(self: Track, across: f32) f32 {
        const most = vec.float(@max(self.lanes, 1) - 1) * 0.5;
        const nth = std.math.clamp(@round(across / rail_gap + most), 0, most * 2);
        return (nth - most) * rail_gap;
    }

    /// How far round a loop goes in all, in radians.
    pub fn wound(self: Track) f32 {
        return vec.tau * vec.float(@max(1, self.turns));
    }

    fn turned(self: Track, t: f32) f32 {
        return std.math.atan2(self.dir[1], self.dir[0]) + self.sweep * t;
    }

    fn cant(self: Track, t: f32) f32 {
        const s = @sin(vec.pi * t);
        return if (self.loop_style == .banked) 0.34 * s * s else 0;
    }

    fn loopRadii(self: Track) V2 {
        return switch (self.loop_style) {
            .round, .spiral => @splat(self.radius),
            .oval => .{ self.radius * 0.77, self.radius * 1.24 },
            .banked => .{ self.radius, self.radius * 1.12 },
        };
    }

    fn coil(self: Track, t: f32) f32 {
        return if (self.loop_style == .spiral) 1 - spiral_tighten * t else 1;
    }

    fn coilRate(self: Track) f32 {
        return if (self.loop_style == .spiral) -spiral_tighten else 0;
    }

    pub fn at(self: Track, t: f32) V3 {
        switch (self.kind) {
            .road, .rail, .slope => return self.curve3().evaluate(t),
            .spiral => {
                const angle = self.turned(t);
                return self.a + V3{ @cos(angle) * self.radius, self.rise * t, @sin(angle) * self.radius };
            },
            .loop => {
                const angle = t * self.wound();
                const radii = self.loopRadii();
                const m = self.coil(t);
                const high = radii[1] * m * (1 - @cos(angle));
                const roll = self.cant(t);
                const blend = t * t * (3 - 2 * t);
                const across = if (self.loop_style == .round or self.loop_style == .spiral) self.drift * t else self.drift * blend;
                const ground = vec.scale(self.dir, radii[0] * m * @sin(angle) + self.loop_advance * t) +
                    vec.scale(rightOf(self.dir), across + high * @sin(roll));
                return self.a + V3{ ground[0], high * @cos(roll) + self.rise * blend, ground[1] };
            },
        }
    }

    /// The rate of change of `at` with `t` (not of unit length).
    pub fn slope(self: Track, t: f32) V3 {
        switch (self.kind) {
            .road, .rail, .slope => return self.curve3().derivative(t),
            .spiral => {
                const angle = self.turned(t);
                return .{ -@sin(angle) * self.radius * self.sweep, self.rise, @cos(angle) * self.radius * self.sweep };
            },
            .loop => {
                const angle = t * self.wound();
                const radii = self.loopRadii();
                const m = self.coil(t);
                const dm = self.coilRate();
                const high = radii[1] * m * (1 - @cos(angle));
                const climb = radii[1] * (m * self.wound() * @sin(angle) + dm * (1 - @cos(angle)));
                const roll = self.cant(t);
                const roll_rate: f32 = if (self.loop_style == .banked) 0.34 * vec.pi * @sin(vec.tau * t) else 0;
                const easing = 6 * t * (1 - t);
                const across = if (self.loop_style == .round or self.loop_style == .spiral) self.drift else self.drift * easing;
                const ground = vec.scale(self.dir, radii[0] * (m * self.wound() * @cos(angle) + dm * @sin(angle)) + self.loop_advance) +
                    vec.scale(rightOf(self.dir), across + climb * @sin(roll) + high * @cos(roll) * roll_rate);
                return .{ ground[0], climb * @cos(roll) - high * @sin(roll) * roll_rate + self.rise * easing, ground[1] };
            },
        }
    }

    /// The unit direction of travel at `t`.
    pub fn tangent(self: Track, t: f32) V3 {
        return vec.unit(self.slope(t));
    }

    /// The level direction to a rider's right.
    pub fn side(self: Track, t: f32) V3 {
        if (self.kind == .loop) {
            const roll = self.cant(t);
            const right = rightOf(self.dir);
            return .{ right[0] * @cos(roll), -@sin(roll), right[1] * @cos(roll) };
        }
        return lift(rightOf(vec.unit(flat(self.slope(t)))), 0);
    }

    /// How hard the track turns at `t` seen from above: one over the radius of the turn, above
    /// zero toward the rider's right.
    pub fn curvature(self: Track, t: f32) f32 {
        switch (self.kind) {
            .road, .rail, .slope => {
                const run = flat(self.curve3().derivative(t));
                const bend = flat(self.curve3().second(t));
                const pace = vec.length(run);
                if (pace < 0.0001) return 0;
                return (run[0] * bend[1] - run[1] * bend[0]) / (pace * pace * pace);
            },
            .spiral => return if (self.radius > 0) std.math.sign(self.sweep) / self.radius else 0,
            .loop => return 0,
        }
    }

    /// How far a road or spiral leans into its bend at `t`, in radians: as far as a rider at the
    /// design speed needs, up to `steepest`, eased in and out at the ends so one stretch runs on
    /// into the next without a twist.
    pub fn bank(self: Track, t: f32) f32 {
        if (!self.banked()) return 0;
        const bend = self.curvature(t);
        const lean = std.math.atan(self.design_speed * self.design_speed * @abs(bend) / self.gravity);
        const length = @max(1, self.long());
        const ease = if (self.end_control != null) @min(0.5, 8.0 / length) else @min(0.22, 5.0 / length);
        const easing = vec.smoothstep(0, ease, t) * vec.smoothstep(0, ease, 1 - t);
        var limited = @min(self.steepest, lean);
        if (self.kind == .road) {
            // Blend into the limit, so the edge does not kink as the road reaches full tilt.
            const blend_width = self.steepest * 0.75;
            const start = self.steepest - blend_width;
            if (lean > start) {
                const rest = 1 - vec.saturate((lean - start) / (2 * blend_width));
                limited = self.steepest - blend_width * rest * rest;
            }
        }
        return std.math.sign(bend) * limited * easing;
    }

    /// About how long the track is, end to end along it: exact once baked.
    pub fn long(self: Track) f32 {
        if (self.distance[samples] > 0) return self.distance[samples];
        switch (self.kind) {
            .spiral => return @sqrt(self.sweep * self.sweep * self.radius * self.radius + self.rise * self.rise),
            .loop => return self.wound() * self.radius,
            .road, .rail, .slope => {
                const c = self.curve3();
                return (vec.length(c.p1 - c.p0) + vec.length(c.p2 - c.p1) + vec.length(c.p3 - c.p2) + vec.length(c.p3 - c.p0)) * 0.5;
            },
        }
    }

    /// Which way is up for a rider: straight up, except across a banked road and inside a loop.
    pub fn up(self: Track, t: f32) V3 {
        switch (self.kind) {
            .rail, .slope => return .{ 0, 1, 0 },
            .road, .spiral => {
                const lean = self.bank(t);
                return vec.scale(V3{ 0, 1, 0 }, @cos(lean)) + vec.scale(self.side(t), @sin(lean));
            },
            .loop => {
                if (self.loop_style != .round) return vec.unit(vec.cross(self.lane(t), self.slope(t)));
                const angle = t * self.wound();
                return .{ -self.dir[0] * @sin(angle), @cos(angle), -self.dir[1] * @sin(angle) };
            },
        }
    }

    /// A rider's right across the surface: level, except where the track leans.
    pub fn lane(self: Track, t: f32) V3 {
        if (self.kind == .loop and self.loop_style != .round) {
            const along = self.tangent(t);
            const rail = self.side(t);
            return vec.unit(rail - vec.scale(along, vec.dot(rail, along)));
        }
        if (!self.banked()) return self.side(t);
        return vec.unit(vec.cross(self.tangent(t), self.up(t)));
    }

    /// The port at `t`: where another piece meets this one.
    fn portAt(self: Track, t: f32) Port {
        const run = self.slope(t);
        const ground = flat(run);
        const level = vec.length(ground);
        return .{
            .at = self.at(t),
            .ahead = if (level > 0.0001) vec.unit(ground) else self.dir,
            .grade = if (level > 0.0001) run[1] / level else 0,
            .half = if (self.kind == .rail) vec.float(@max(self.lanes, 1)) * rail_gap * 0.5 else self.widthAt(t),
            .mode = switch (self.kind) {
                .road, .spiral, .slope => .ride,
                .rail => .grind,
                .loop => .loop,
            },
        };
    }

    /// Where a rider comes on, heading in.
    pub fn entry(self: Track) Port {
        return self.portAt(0);
    }

    /// Where a rider comes off, heading out.
    pub fn exit(self: Track) Port {
        return self.portAt(1);
    }
};

const near = std.testing.expectApproxEqAbs;

fn expectNear3(want: V3, got: V3, tolerance: f32) !void {
    try near(@as(f32, 0), vec.length(want - got), tolerance);
}

test "track: a round loop comes back to the ground heading the way it went in, just ahead" {
    const loop: Track = .{ .kind = .loop, .a = .{ 2, 0, 3 }, .radius = 4, .half = 1.5 };
    try expectNear3(.{ 2, 0, 3 }, loop.at(0), 0.0001);
    try expectNear3(.{ 2.6, 0, 3 }, loop.at(1), 0.0001);
    try near(@as(f32, 8), loop.at(0.5)[1], 0.0001); // over the top at twice the radius
    try near(@as(f32, -1), loop.up(0.5)[1], 0.0001); // upside down there
    try near(@as(f32, 1), loop.entry().ahead[0], 0.0001);
    try near(@as(f32, 1), loop.exit().ahead[0], 0.0001);
    try std.testing.expectEqual(Port.Mode.loop, loop.entry().mode);
    // The slope is the derivative of the position, all the way round.
    for (1..20) |i| {
        const t = vec.float(i) / 20;
        const h: f32 = 0.0005;
        try expectNear3(vec.scale(loop.at(t + h) - loop.at(t - h), 1.0 / (2.0 * h)), loop.slope(t), 0.05);
    }
}

test "track: a corkscrew drifts to the right and comes out beside where it went in" {
    const screw: Track = .{ .kind = .loop, .a = .{ 0, 0, 0 }, .radius = 3, .turns = 2, .drift = 4, .half = 1 };
    try near(@as(f32, 4), screw.at(1)[2], 0.0001); // right of +X is +Z
    try near(@as(f32, 0), screw.at(1)[1], 0.0001);
    try near(@as(f32, 2 * vec.tau), screw.wound(), 0.0001);
}

test "track: a straight road does not bank, a bend to the right banks right, and a spiral climbs" {
    const straight: Track = .{ .kind = .road, .a = .{ 0, 0, 0 }, .b = .{ 10, 0, 0 }, .c = .{ 20, 0, 0 }, .half = 3 };
    try near(@as(f32, 0), straight.bank(0.5), 0.0001);
    try expectNear3(.{ 0, 1, 0 }, straight.up(0.5), 0.0001);
    try expectNear3(.{ 0, 0, 1 }, straight.side(0.5), 0.0001);
    // Heading +X and bending toward +Z: a right-hand bend.
    const bend: Track = .{ .kind = .road, .a = .{ 0, 0, 0 }, .b = .{ 30, 0, 0 }, .c = .{ 30, 0, 30 }, .half = 3 };
    try std.testing.expect(bend.curvature(0.5) > 0);
    try std.testing.expect(bend.bank(0.5) > 0.1 and bend.bank(0.5) <= bend.steepest);
    try std.testing.expect(bend.up(0.5)[2] > 0); // leaning into the bend
    try near(@as(f32, 0), bend.bank(0), 0.0001); // eased to level at the ends
    var spiral: Track = .{ .kind = .spiral, .a = .{ 0, 0, 0 }, .radius = 10, .sweep = vec.tau, .rise = 6, .half = 3 };
    try near(@as(f32, 6), spiral.at(1)[1], 0.0001);
    try near(@as(f32, 0.1), spiral.curvature(0.5), 0.0001);
    spiral.bake();
    try near(spiral.long(), spiral.metres(1), 0.001);
    try near(@as(f32, 0.5), spiral.parameter(spiral.metres(0.5)), 0.01);
    try near(@sqrt(vec.tau * vec.tau * 100 + 36), spiral.long(), 0.3); // a baked length is a chord sum
}

test "track: rail bundles snap a rider to the nearest rail, and ends report their ports" {
    const rails: Track = .{ .kind = .rail, .a = .{ 0, 1, 0 }, .b = .{ 5, 2, 0 }, .c = .{ 10, 1, 0 }, .lanes = 3 };
    try near(@as(f32, -0.7), rails.railOffset(-0.9), 0.0001);
    try near(@as(f32, 0), rails.railOffset(0.2), 0.0001);
    try near(@as(f32, 0.7), rails.railOffset(5), 0.0001);
    try near(@as(f32, 1.05), rails.entry().half, 0.0001);
    try std.testing.expect(rails.entry().grade > 0 and rails.exit().grade < 0);
    try std.testing.expectEqual(Port.Mode.grind, rails.exit().mode);
}
