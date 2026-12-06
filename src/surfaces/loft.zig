//! Profile lofting: a torso drawn through several different cross-sections along its spine, so
//! the hips, the waist, the rib cage and the shoulders each have their own width, depth and shape.
//! `Body` keeps its rings, so legs, wings, plates and spines can be stood on its skin.
const std = @import("std");
const vec = @import("../math/vector.zig");
const transport = @import("../curves/transport_frame.zig");
const quadric = @import("superquadric.zig");
const RingsOf = @import("rings.zig").Rings;
const Sample = @import("sweep.zig").Sample;
const V2 = vec.V2;
const V3 = vec.V3;
const Frame = transport.Frame;
const float = vec.float;

/// One cross-section of a lofted body, `t` of the way along its spine. `width` is half the body's
/// breadth and `height` half its depth.
pub const LoftProfile = struct {
    t: f32,
    width: f32,
    height: f32,
    /// Where the section's middle sits off the spine: to the side, and up.
    center_offset: V2 = .{ 0, 0 },
    /// One is an ellipse. Less squares the section off (a barrel chest, a shell); more pinches it
    /// toward a diamond (a keel, a ridge).
    shape_power: f32 = 1.0,
    twist: f32 = 0.0,
    /// Extra depth above the middle (withers, a hump) and below it (a belly, a dewlap).
    dorsal_bulge: f32 = 0.0,
    ventral_bulge: f32 = 0.0,
};

/// The section at `t`, eased between the two profiles either side of it. Easing never overshoots,
/// so a width cannot dip below either neighbour's or go negative.
pub fn loftAt(profiles: []const LoftProfile, t: f32) LoftProfile {
    if (t <= profiles[0].t) return profiles[0];
    const last = profiles[profiles.len - 1];
    if (t >= last.t) return last;
    var i: usize = 0;
    while (i + 2 < profiles.len and profiles[i + 1].t < t) i += 1;
    const a = profiles[i];
    const b = profiles[i + 1];
    const u = vec.smoothstep(a.t, b.t, t);
    return .{
        .t = t,
        .width = vec.mix(a.width, b.width, u),
        .height = vec.mix(a.height, b.height, u),
        .center_offset = vec.mix(a.center_offset, b.center_offset, u),
        .shape_power = vec.mix(a.shape_power, b.shape_power, u),
        .twist = vec.mix(a.twist, b.twist, u),
        .dorsal_bulge = vec.mix(a.dorsal_bulge, b.dorsal_bulge, u),
        .ventral_bulge = vec.mix(a.ventral_bulge, b.ventral_bulge, u),
    };
}

fn depthOf(p: LoftProfile, theta: f32) f32 {
    return p.height * (1 + (if (@sin(theta) >= 0) p.dorsal_bulge else p.ventral_bulge));
}

/// A point on a section's rim, as (side, up) from the spine. `theta` is zero at the right-hand
/// side and a quarter turn at the top of the back.
pub fn loftPoint(p: LoftProfile, theta: f32) V2 {
    const e = @min(2.0, @max(0.2, p.shape_power));
    return p.center_offset + V2{ p.width * quadric.signedPow(@cos(theta), e), depthOf(p, theta) * quadric.signedPow(@sin(theta), e) };
}

/// Which way the rim faces there, as (side, up).
pub fn loftNormal(p: LoftProfile, theta: f32) V2 {
    const e = @min(2.0, @max(0.2, p.shape_power));
    return vec.unit(V2{ quadric.signedPow(@cos(theta), 2 - e) / @max(0.0001, p.width), quadric.signedPow(@sin(theta), 2 - e) / @max(0.0001, depthOf(p, theta)) });
}

pub fn Body(comptime max_rows: usize, comptime max_segments: usize) type {
    return struct {
        const Self = @This();
        pub const Rings = RingsOf(max_rows, max_segments);

        rings: Rings = .{},
        profiles: []const LoftProfile,
        /// The spine and frame of each section, not counting the two closed ends.
        center: [max_rows]V3 = undefined,
        frames: [max_rows]Frame = undefined,
        count: usize = 0,
        /// Every width, depth and offset in the profiles is multiplied by this.
        scale: f32 = 1,

        /// Loft `profiles` along `spine`, anything with `evaluate(t)` and `tangent(t)`. `up` is
        /// the way the body's back faces. Both ends are rounded over. The profiles must outlive
        /// the body.
        pub fn init(spine: anytype, profiles: []const LoftProfile, rows: usize, segments: usize, up: V3, scale: f32) Self {
            var body: Self = .{ .profiles = profiles, .scale = scale };
            const count = @max(2, @min(rows, max_rows - 2));
            const sides = @max(4, @min(segments, max_segments));
            body.count = count;
            var frame = transport.aimedFrame(spine.tangent(0), up);
            for (0..count) |i| {
                const t = float(i) / float(count - 1);
                if (i != 0) frame = transport.transportFrame(frame, spine.tangent(t));
                body.center[i] = spine.evaluate(t);
                body.frames[i] = frame.twisted(loftAt(profiles, t).twist);
            }
            body.rings.segments = sides;
            body.rings.rows = count + 2;
            for (0..count) |i| {
                const t = float(i) / float(count - 1);
                const section = loftAt(profiles, t);
                // The back is the frame's normal and the right-hand side its binormal.
                const f = body.frames[i];
                const lo = if (i == 0) i else i - 1;
                const hi = @min(count - 1, i + 1);
                const before = loftAt(profiles, float(lo) / float(count - 1));
                const after = loftAt(profiles, float(hi) / float(count - 1));
                const run = vec.length(body.center[hi] - body.center[lo]);
                const slope = if (run > 0.00001) scale * (after.width + after.height - before.width - before.height) * 0.5 / run else 0;
                for (0..sides) |j| {
                    const theta = vec.tau * float(j) / float(sides);
                    const rim = loftPoint(section, theta);
                    const facing = loftNormal(section, theta);
                    body.rings.position[i + 1][j] = body.center[i] + vec.scale(f.binormal, rim[0] * scale) + vec.scale(f.normal, rim[1] * scale);
                    body.rings.normal[i + 1][j] = vec.unit(vec.scale(f.binormal, facing[0]) + vec.scale(f.normal, facing[1]) - vec.scale(f.tangent, slope));
                }
            }
            // Round each end over to a point a little way past the last section.
            for ([_]usize{ 0, count + 1 }, [_]usize{ 0, count - 1 }, [_]f32{ -1, 1 }) |row, ring, way| {
                const section = loftAt(profiles, if (way < 0) 0 else 1);
                const f = body.frames[ring];
                const middle = body.center[ring] + vec.scale(f.binormal, section.center_offset[0] * scale) + vec.scale(f.normal, section.center_offset[1] * scale);
                const point = middle + vec.scale(f.tangent, way * @min(section.width, section.height) * scale * 0.6);
                for (0..sides) |j| {
                    body.rings.position[row][j] = point;
                    body.rings.normal[row][j] = vec.scale(f.tangent, way);
                }
            }
            return body;
        }

        /// The axes on the spine `t` of the way along: forward along the body, up through its
        /// back, and out of its right-hand side.
        pub fn frameAt(self: *const Self, t: f32) vec.Basis {
            const x = vec.saturate(t) * float(self.count - 1);
            const i: usize = @min(self.count - 2, @as(usize, @intFromFloat(@floor(x))));
            const u = x - float(i);
            const a = self.frames[i];
            const b = self.frames[i + 1];
            const forward = vec.unit(vec.mix(a.tangent, b.tangent, u));
            const up = vec.unit(vec.mix(a.normal, b.normal, u));
            return .{ .x = forward, .y = up, .z = vec.unit(vec.cross(forward, up)), .o = vec.mix(self.center[i], self.center[i + 1], u) };
        }

        /// A point on the skin `t` of the way along the spine. `theta` is zero on the right-hand
        /// flank, a quarter turn on top of the back and minus that under the belly.
        pub fn at(self: *const Self, t: f32, theta: f32) Sample {
            const m = self.frameAt(t);
            const section = loftAt(self.profiles, vec.saturate(t));
            const rim = loftPoint(section, theta);
            const facing = loftNormal(section, theta);
            return .{
                .position = m.o + vec.scale(m.z, rim[0] * self.scale) + vec.scale(m.y, rim[1] * self.scale),
                .normal = vec.unit(vec.scale(m.z, facing[0]) + vec.scale(m.y, facing[1])),
                .tangent = m.x,
            };
        }
    };
}

const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;

test "loft: sections ease between their profiles without overshooting either" {
    const torso = [_]LoftProfile{
        .{ .t = 0, .width = 0.3, .height = 0.3 },
        .{ .t = 0.4, .width = 0.8, .height = 1.0, .dorsal_bulge = 0.2 },
        .{ .t = 1, .width = 0.2, .height = 0.25, .shape_power = 0.6 },
    };
    try near(@as(f32, 0.3), loftAt(&torso, -1).width, 0.0001);
    try near(@as(f32, 0.8), loftAt(&torso, 0.4).width, 0.0001);
    try near(@as(f32, 0.2), loftAt(&torso, 2).width, 0.0001);
    var t: f32 = 0;
    while (t <= 1) : (t += 0.05) {
        const p = loftAt(&torso, t);
        try expect(p.width >= 0.2 - 0.0001 and p.width <= 0.8 + 0.0001);
        try expect(p.height >= 0.25 - 0.0001 and p.height <= 1.0 + 0.0001);
    }
    // The back stands taller than the belly hangs where the profile says so.
    const chest = loftAt(&torso, 0.4);
    try near(@as(f32, 1.2), loftPoint(chest, vec.pi / 2.0)[1], 0.0001);
    try near(@as(f32, -1.0), loftPoint(chest, -vec.pi / 2.0)[1], 0.0001);
    try near(@as(f32, 0.8), loftPoint(chest, 0)[0], 0.0001);
    try near(@as(f32, 1), loftNormal(chest, 0)[0], 0.0001);
    try near(@as(f32, 1), loftNormal(chest, vec.pi / 2.0)[1], 0.0001);
}

test "loft: a torso is as wide and as deep as its profiles say, and closed at both ends" {
    const Bezier3 = @import("../curves/bezier.zig").Bezier3;
    const spine: Bezier3 = .{ .p0 = .{ -0.6, 1, 0 }, .p1 = .{ -0.2, 1.05, 0 }, .p2 = .{ 0.2, 1.05, 0 }, .p3 = .{ 0.6, 1, 0 } };
    const torso = [_]LoftProfile{
        .{ .t = 0, .width = 0.5, .height = 0.5 },
        .{ .t = 0.5, .width = 0.7, .height = 0.9, .dorsal_bulge = 0.1 },
        .{ .t = 1, .width = 1.0, .height = 1.0 },
    };
    const body = Body(14, 16).init(spine, &torso, 9, 10, .{ 0, 1, 0 }, 0.3);
    try std.testing.expectEqual(@as(usize, 11), body.rings.rows);
    const middle = body.frameAt(0.5);
    try near(@as(f32, 1), middle.x[0], 0.01);
    try near(@as(f32, 1), middle.y[1], 0.01);
    try near(@as(f32, 1), middle.z[2], 0.01);
    // Half way: 0.7 wide and 0.9 deep at a scale of 0.3, with a tenth more over the back.
    try near(@as(f32, 0.21), body.at(0.5, 0).position[2], 0.002);
    try near(@as(f32, -0.21), body.at(0.5, vec.pi).position[2], 0.002);
    try near(middle.o[1] + 0.297, body.at(0.5, vec.pi / 2.0).position[1], 0.002);
    try near(middle.o[1] - 0.27, body.at(0.5, -vec.pi / 2.0).position[1], 0.002);
    try expect(body.at(0.5, vec.pi / 2.0).normal[1] > 0.99);
    // Both ends are poles, past the spine's own ends.
    try expect(body.rings.position[0][0][0] < -0.6 and body.rings.position[10][3][0] > 0.6);
    try near(@as(f32, 0), vec.length(body.rings.position[0][0] - body.rings.position[0][7]), 0.0001);
    for (0..body.rings.rows) |i| for (0..body.rings.segments) |j| {
        try near(@as(f32, 1), vec.length(body.rings.normal[i][j]), 0.001);
    };
}
