//! The universal sweep: one cross-section carried along a curve, tapering, swelling, ribbed or
//! ridged as its settings say. A tail, a horn, a tusk, a claw, a neck, a tentacle and a limb are
//! all this with different numbers. `Tube` keeps its rings after it is made, so spikes, scutes and
//! fins can be stood on its skin (`at`, `frameAt`).
const std = @import("std");
const vec = @import("../math/vector.zig");
const transport = @import("../curves/transport_frame.zig");
const RingsOf = @import("rings.zig").Rings;
const V3 = vec.V3;
const Frame = transport.Frame;
const float = vec.float;

/// How a section changes along a swept curve. Radii are in the units of the curve's points.
pub const Sweep = struct {
    /// Rings along the curve and points round each, up to what the kit was made to hold.
    rows: usize = 8,
    segments: usize = 8,
    root_radius: f32 = 0.5,
    tip_radius: f32 = 0.02,
    /// Above one the shape thins quickly and runs on as a whip; below one it stays thick and
    /// closes late, as a horn or a tusk does.
    taper_power: f32 = 1.5,
    /// Extra radius swelling to its most at `bulge_at`: a muscle's belly, the brush of a tail.
    bulge: f32 = 0,
    bulge_at: f32 = 0.5,
    /// Thickness across the frame's binormal as a share of the width along its normal.
    ellipticity: f32 = 1.0,
    /// How far the section turns about the curve from root to tip, in radians.
    twist: f32 = 0,
    /// Rings of swelling along the length: growth rings, belly plates, a segmented shell. Give the
    /// sweep two rows to a rib or they cannot show.
    rib_count: f32 = 0,
    rib_strength: f32 = 0,
    /// Ridges that run the length of the shape, spiralling if it is twisted.
    ridges: u32 = 0,
    ridge_strength: f32 = 0,
    cap_start: bool = false,
    cap_end: bool = true,
};

/// The radius of a sweep `t` of the way along it, at the angle `theta` round its section.
pub fn sweepRadius(s: Sweep, t: f32, theta: f32) f32 {
    const taper = std.math.pow(f32, @max(0, 1.0 - t), s.taper_power);
    var base = s.tip_radius + (s.root_radius - s.tip_radius) * taper;
    if (s.bulge != 0) {
        // Bend `t` so the swell peaks where it is asked to.
        const at = @min(0.95, @max(0.05, s.bulge_at));
        const bent = std.math.pow(f32, vec.saturate(t), @log(@as(f32, 0.5)) / @log(at));
        base += s.bulge * @sin(vec.pi * bent);
    }
    const ribs = 1.0 + s.rib_strength * @cos(t * vec.tau * s.rib_count);
    const ridges = 1.0 + s.ridge_strength * @cos(theta * @as(f32, @floatFromInt(s.ridges)));
    return @max(0.0001, base * ribs * ridges);
}

/// A place on a forged surface, and which way it faces and runs.
pub const Sample = struct {
    position: V3,
    normal: V3,
    tangent: V3,
};

pub fn Tube(comptime max_rows: usize, comptime max_segments: usize) type {
    return struct {
        const Self = @This();
        pub const Rings = RingsOf(max_rows, max_segments);

        rings: Rings = .{},
        settings: Sweep = .{},
        /// The centre line and frame of each ring, not counting the caps.
        center: [max_rows]V3 = undefined,
        frames: [max_rows]Frame = undefined,
        count: usize = 0,

        /// Sweep `settings` along `path`, anything with `evaluate(t)` and `tangent(t)`. `hint` is
        /// the way the section's width faces; its thickness (`ellipticity`) lies across that.
        pub fn init(path: anytype, settings: Sweep, hint: V3) Self {
            var tube: Self = .{ .settings = settings };
            const caps = @as(usize, @intFromBool(settings.cap_start)) + @intFromBool(settings.cap_end);
            const count = @max(2, @min(settings.rows, max_rows - caps));
            const segments = @max(3, @min(settings.segments, max_segments));
            tube.count = count;
            var frame = transport.aimedFrame(path.tangent(0), hint);
            for (0..count) |i| {
                const t = float(i) / float(count - 1);
                if (i != 0) frame = transport.transportFrame(frame, path.tangent(t));
                tube.center[i] = path.evaluate(t);
                tube.frames[i] = frame.twisted(settings.twist * t);
            }
            tube.rings.segments = segments;
            var row: usize = 0;
            if (settings.cap_start) {
                const back = -tube.frames[0].tangent;
                const point = tube.center[0] + vec.scale(back, sweepRadius(settings, 0, 0) * 0.55);
                for (0..segments) |j| {
                    tube.rings.position[row][j] = point;
                    tube.rings.normal[row][j] = back;
                }
                row += 1;
            }
            const e = @max(0.05, settings.ellipticity);
            for (0..count) |i| {
                const t = float(i) / float(count - 1);
                const f = tube.frames[i];
                // How fast the shape is closing or opening here tips its skin toward or away from
                // the way the curve runs.
                const before = if (i == 0) i else i - 1;
                const after = @min(count - 1, i + 1);
                const run = vec.length(tube.center[after] - tube.center[before]);
                const change = sweepRadius(settings, float(after) / float(count - 1), 0) - sweepRadius(settings, float(before) / float(count - 1), 0);
                const slope = if (run > 0.00001) change / run else 0;
                for (0..segments) |j| {
                    const theta = vec.tau * float(j) / float(segments);
                    const radius = sweepRadius(settings, t, theta);
                    const out = vec.scale(f.normal, @cos(theta)) + vec.scale(f.binormal, @sin(theta) * e);
                    const facing = vec.unit(vec.scale(f.normal, @cos(theta) * e) + vec.scale(f.binormal, @sin(theta)));
                    tube.rings.position[row][j] = tube.center[i] + vec.scale(out, radius);
                    tube.rings.normal[row][j] = vec.unit(facing - vec.scale(f.tangent, slope));
                }
                row += 1;
            }
            if (settings.cap_end) {
                const ahead = tube.frames[count - 1].tangent;
                const point = tube.center[count - 1] + vec.scale(ahead, sweepRadius(settings, 1, 0) * 0.55);
                for (0..segments) |j| {
                    tube.rings.position[row][j] = point;
                    tube.rings.normal[row][j] = ahead;
                }
                row += 1;
            }
            tube.rings.rows = row;
            return tube;
        }

        /// Where the curve is `t` of the way along, and the frame its section is drawn in there.
        pub fn frameAt(self: *const Self, t: f32) struct { center: V3, frame: Frame } {
            const x = vec.saturate(t) * float(self.count - 1);
            const i: usize = @min(self.count - 2, @as(usize, @intFromFloat(@floor(x))));
            const u = x - float(i);
            const a = self.frames[i];
            const b = self.frames[i + 1];
            const tangent = vec.unit(vec.mix(a.tangent, b.tangent, u));
            const normal = vec.unit(vec.mix(a.normal, b.normal, u));
            return .{
                .center = vec.mix(self.center[i], self.center[i + 1], u),
                .frame = .{ .tangent = tangent, .normal = normal, .binormal = vec.unit(vec.cross(tangent, normal)) },
            };
        }

        /// A point on the skin `t` of the way along, `theta` round from the hint the tube was
        /// made with.
        pub fn at(self: *const Self, t: f32, theta: f32) Sample {
            const ring = self.frameAt(t);
            const f = ring.frame;
            const e = @max(0.05, self.settings.ellipticity);
            const radius = sweepRadius(self.settings, vec.saturate(t), theta);
            const out = vec.scale(f.normal, @cos(theta)) + vec.scale(f.binormal, @sin(theta) * e);
            return .{
                .position = ring.center + vec.scale(out, radius),
                .normal = vec.unit(vec.scale(f.normal, @cos(theta) * e) + vec.scale(f.binormal, @sin(theta))),
                .tangent = f.tangent,
            };
        }
    };
}

const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;

test "sweep: a radius runs from root to tip, with ribs and ridges on the way" {
    const horn: Sweep = .{ .root_radius = 0.4, .tip_radius = 0.02, .taper_power = 0.7 };
    try near(@as(f32, 0.4), sweepRadius(horn, 0, 0), 0.0001);
    try near(@as(f32, 0.02), sweepRadius(horn, 1, 0), 0.0001);
    // A taper below one keeps a horn thick past its middle; above one makes a whip.
    const whip: Sweep = .{ .root_radius = 0.4, .tip_radius = 0.02, .taper_power = 2.5 };
    try expect(sweepRadius(horn, 0.5, 0) > 0.21 and sweepRadius(whip, 0.5, 0) < 0.12);
    const ribbed: Sweep = .{ .root_radius = 0.4, .tip_radius = 0.4, .rib_count = 4, .rib_strength = 0.1 };
    try near(@as(f32, 0.44), sweepRadius(ribbed, 0.25, 0), 0.0001);
    try near(@as(f32, 0.36), sweepRadius(ribbed, 0.125, 0), 0.0001);
    const ridged: Sweep = .{ .root_radius = 0.4, .tip_radius = 0.4, .ridges = 6, .ridge_strength = 0.2 };
    try near(@as(f32, 0.48), sweepRadius(ridged, 0.3, 0), 0.0001);
    try near(@as(f32, 0.32), sweepRadius(ridged, 0.3, vec.pi / 6.0), 0.0001);
    // A swell peaks where it is asked to.
    const calf: Sweep = .{ .root_radius = 0.1, .tip_radius = 0.1, .bulge = 0.05, .bulge_at = 0.3 };
    try near(@as(f32, 0.15), sweepRadius(calf, 0.3, 0), 0.0001);
    try expect(sweepRadius(calf, 0.7, 0) < 0.135);
}

test "sweep: a swept tail's skin is a radius from its centre line, and things can stand on it" {
    const Bezier3 = @import("../curves/bezier.zig").Bezier3;
    const tail: Bezier3 = .{ .p0 = .{ 0, 1, 0 }, .p1 = .{ -0.6, 1, 0 }, .p2 = .{ -1.0, 1.4, 0.3 }, .p3 = .{ -1.4, 1.9, 0.2 } };
    const settings: Sweep = .{ .rows = 9, .segments = 8, .root_radius = 0.2, .tip_radius = 0.02, .taper_power = 1.3 };
    const tube = Tube(14, 16).init(tail, settings, .{ 0, 1, 0 });
    try std.testing.expectEqual(@as(usize, 10), tube.rings.rows);
    try std.testing.expectEqual(@as(usize, 8), tube.rings.segments);
    for ([_]f32{ 0, 0.3, 0.7, 1 }) |t| {
        const ring = tube.frameAt(t);
        for ([_]f32{ 0, 1.2, 3.0 }) |theta| {
            const s = tube.at(t, theta);
            try near(sweepRadius(settings, t, theta), vec.length(s.position - ring.center), 0.002);
            try expect(vec.dot(s.normal, s.position - ring.center) > 0);
            try near(@as(f32, 0), vec.dot(s.normal, s.tangent), 0.01);
        }
    }
    // The top of it is where the hint pointed.
    try expect(tube.at(0, 0).position[1] > 1.19);
    for (0..tube.rings.rows) |i| for (0..tube.rings.segments) |j| {
        const place: [3]f32 = tube.rings.position[i][j];
        const facing: [3]f32 = tube.rings.normal[i][j];
        for (place, facing) |p, n| try expect(std.math.isFinite(p) and std.math.isFinite(n));
        try near(@as(f32, 1), vec.length(tube.rings.normal[i][j]), 0.001);
    };
    // The last row is the closed tip.
    try near(@as(f32, 0), vec.length(tube.rings.position[9][0] - tube.rings.position[9][5]), 0.0001);
}

test "sweep: a ram's horn follows its spiral without its section jumping, and asks for no more rows than there are" {
    const Spiral = @import("../curves/spiral.zig").Spiral;
    const horn: Spiral = .{ .basis = .{ .o = .{ 0, 1, 0 } }, .initial_radius = 0.12, .expansion = 0.5, .turns = 1.2, .height = 0.2 };
    const tube = Tube(14, 16).init(horn, .{ .rows = 40, .segments = 40, .root_radius = 0.09, .tip_radius = 0.01, .taper_power = 0.8, .rib_count = 6, .rib_strength = 0.12 }, .{ 0, 1, 0 });
    try std.testing.expectEqual(@as(usize, 14), tube.rings.rows);
    try std.testing.expectEqual(@as(usize, 16), tube.rings.segments);
    for (1..tube.count) |i| {
        try transport.expectSquare(tube.frames[i]);
        try expect(vec.dot(tube.frames[i].normal, tube.frames[i - 1].normal) > 0.7);
    }
}
