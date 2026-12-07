//! Jumps, springs and cannons as arithmetic: how far a rider carries from a launch, whether a gap
//! between two ports can be crossed, and the velocity that lands a launch on a chosen point. A
//! builder uses these to refuse a gap nobody can jump; a game uses `aim` for its springs and
//! cannons, so what the builder promised is what the physics does.
//!
//! The arcs are drag-free, which is what a platformer's physics is. A game whose physics has drag
//! or a capped fall speed should give a `Motion` with a little margin.
const std = @import("std");
const vec = @import("../math/vector.zig");
const Port = @import("port.zig").Port;
const flat = @import("track.zig").flat;
const V2 = vec.V2;
const V3 = vec.V3;

/// What a rider can do: the numbers a game's player physics uses.
pub const Motion = struct {
    gravity: f32,
    /// Ground speed when running, and the fastest a rider can be going anywhere (a boost, a road).
    run_speed: f32,
    top_speed: f32 = 0,
    /// Upward speed of a jump from the ground.
    jump_speed: f32,
    /// Jumps a rider may take in the air, each at `air_jump_speed`, best taken at the top.
    air_jumps: u8 = 0,
    air_jump_speed: f32 = 0,
    /// The tallest step walked up without a jump.
    step_height: f32 = 0.4,
    /// The furthest a rider may fall and still count as a route (a game may hurt a long fall).
    max_drop: f32 = std.math.inf(f32),

    /// The tallest a rider gets above take-off from standing, with every air jump.
    pub fn height(self: Motion) f32 {
        var rise = apex(self.jump_speed, self.gravity);
        for (0..self.air_jumps) |_| rise += apex(self.air_jump_speed, self.gravity);
        return rise;
    }
};

/// How high an upward speed carries.
pub fn apex(up: f32, gravity: f32) f32 {
    return if (up > 0) up * up / (2 * gravity) else 0;
}

/// Seconds until a launch at upward speed `up` comes down on a surface `rise` above where it
/// started, or null when it never gets that high.
pub fn airTime(up: f32, gravity: f32, rise: f32) ?f32 {
    const disc = up * up - 2 * gravity * rise;
    if (disc < 0) return null;
    return (up + @sqrt(disc)) / gravity;
}

/// A launch: speed along the ground and upward.
pub const Launch = struct {
    level: f32,
    up: f32,

    /// Leaving the surface of `port` at `speed` along its grade, jumping if `jump` is given.
    pub fn off(port: Port, speed: f32, jump: f32) Launch {
        const along = 1 / @sqrt(1 + port.grade * port.grade);
        return .{ .level = speed * along, .up = speed * port.grade * along + jump };
    }
};

/// How far along the ground a launch carries before landing `rise` above where it left, taking
/// each of `air_jumps` at the top of the arc before it; null when it cannot get that high.
pub fn reach(launch: Launch, gravity: f32, rise: f32, air_jumps: u8, air_jump_speed: f32) ?f32 {
    var height: f32 = 0;
    var time: f32 = 0;
    var up = launch.up;
    var jumps = air_jumps;
    while (jumps > 0 and air_jump_speed > 0 and height + apex(up, gravity) < rise + apex(air_jump_speed, gravity)) : (jumps -= 1) {
        // Rise to the top, then jump again from there.
        if (up > 0) {
            time += up / gravity;
            height += apex(up, gravity);
        }
        up = air_jump_speed;
    }
    const fall = airTime(up, gravity, rise - height) orelse return null;
    return launch.level * (time + fall);
}

/// The velocity that carries a launch from one point to another `delta` away in `time` seconds,
/// for a spring, a cannon or a thrown rider.
pub fn aim(delta: V3, gravity: f32, time: f32) V3 {
    return .{ delta[0] / time, (delta[1] + 0.5 * gravity * time * time) / time, delta[2] / time };
}

/// The answer to whether a gap can be crossed, with the numbers behind it.
pub const Gap = struct {
    ok: bool,
    /// Ground distance between the ports, height gained, and the furthest the rider carries.
    distance: f32,
    rise: f32,
    reach: f32,
};

/// Whether a rider leaving by `from` at `speed` (at least its run speed) can jump on to `to`.
/// The target must lie ahead of the rider, within reach, and no further below than `max_drop`.
pub fn cross(motion: Motion, from: Port, to: Port, speed: f32) Gap {
    const offset = flat(to.at - from.at);
    const distance = vec.length(offset);
    const rise = to.at[1] - from.at[1];
    const pace = @max(motion.run_speed, if (motion.top_speed > 0) @min(speed, motion.top_speed) else speed);
    const carried = reach(Launch.off(from, pace, motion.jump_speed), motion.gravity, rise, motion.air_jumps, motion.air_jump_speed) orelse 0;
    // Landing anywhere on the target's width counts, so its nearest edge is what has to be reached.
    const needed = @max(0, distance - to.half * 0.5);
    const ahead = distance < 0.001 or vec.dot(from.ahead, vec.scale(offset, 1 / distance)) > 0.5;
    return .{
        .ok = ahead and -rise <= motion.max_drop and carried >= needed and carried > 0,
        .distance = distance,
        .rise = rise,
        .reach = carried,
    };
}

const near = std.testing.expectApproxEqAbs;

test "launch: an arc lands where aim says, and higher landings are reached sooner" {
    const g: f32 = 20;
    try near(@as(f32, 2.025), apex(9, g), 0.0001);
    try near(@as(f32, 0.9), airTime(9, g, 0).?, 0.0001);
    try std.testing.expect(airTime(9, g, 3) == null);
    try std.testing.expect(airTime(9, g, 1).? < 0.9);
    // aim, then fly the arc: it lands on the target.
    const delta: V3 = .{ 6, 2, -3 };
    const v = aim(delta, g, 1.2);
    const landed = vec.scale(v, 1.2) + V3{ 0, -0.5 * g * 1.2 * 1.2, 0 };
    try near(@as(f32, 0), vec.length(landed - delta), 0.0001);
}

test "launch: a gap is crossed or refused by speed, height, air jumps and direction" {
    const runner: Motion = .{ .gravity = 20, .run_speed = 8, .jump_speed = 9 };
    const edge: Port = .{ .at = .{ 0, 0, 0 }, .ahead = .{ 1, 0 }, .half = 1.6 };
    var far = edge;
    far.at = .{ 6, 0, 0 };
    try std.testing.expect(cross(runner, edge, far, 0).ok); // 0.9 s at 8 m/s is 7.2 m
    far.at = .{ 12, 0, 0 };
    try std.testing.expect(!cross(runner, edge, far, 0).ok);
    try std.testing.expect(cross(runner, edge, far, 16).ok); // a boost carries it
    var high = edge;
    high.at = .{ 2, 2.5, 0 };
    try std.testing.expect(!cross(runner, edge, high, 0).ok); // above a single jump
    var doubled = runner;
    doubled.air_jumps = 1;
    doubled.air_jump_speed = 7;
    try std.testing.expect(cross(doubled, edge, high, 0).ok);
    try near(@as(f32, 2.025 + 1.225), doubled.height(), 0.0001);
    var behind = edge;
    behind.at = .{ -3, 0, 0 };
    try std.testing.expect(!cross(runner, edge, behind, 0).ok);
    // Off the top of a ramp, the rider carries further than off the flat.
    var ramp = edge;
    ramp.grade = 0.4;
    far.at = .{ 9, 0, 0 };
    try std.testing.expect(!cross(runner, edge, far, 0).ok);
    try std.testing.expect(cross(runner, ramp, far, 0).ok);
}
