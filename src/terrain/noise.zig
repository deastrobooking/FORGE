//! Noise for landscapes: a lattice hash, smooth value noise, and the sums built on it. Every
//! function is a pure function of its point and seed, so a world can be rebuilt from two numbers.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V2 = vec.V2;

/// A number in 0..1 for a lattice point.
pub fn hash(x: i32, z: i32, seed: u32) f32 {
    var k: u32 = @as(u32, @bitCast(x)) *% 0x27d4eb2d +% @as(u32, @bitCast(z)) *% 0x165667b1 +% seed *% 0x9e3779b9;
    k ^= k >> 15;
    k *%= 0x2c1b3c6d;
    k ^= k >> 12;
    k *%= 0x297a2d39;
    k ^= k >> 15;
    return @as(f32, @floatFromInt(k >> 8)) / 16777215.0;
}

fn fade(t: f32) f32 {
    return t * t * t * (t * (t * 6 - 15) + 10);
}

/// Smooth value noise in 0..1, one feature to a unit of `p`.
pub fn value(p: V2, seed: u32) f32 {
    const fx = @floor(p[0]);
    const fz = @floor(p[1]);
    const x: i32 = @intFromFloat(fx);
    const z: i32 = @intFromFloat(fz);
    const u = fade(p[0] - fx);
    const v = fade(p[1] - fz);
    const a = hash(x, z, seed);
    const b = hash(x + 1, z, seed);
    const c = hash(x, z + 1, seed);
    const d = hash(x + 1, z + 1, seed);
    return (a + (b - a) * u) + ((c + (d - c) * u) - (a + (b - a) * u)) * v;
}

/// How a sum of octaves is built: each octave is `lacunarity` times finer and `gain` times
/// fainter than the one before.
pub const Octaves = struct {
    count: u8 = 5,
    lacunarity: f32 = 2.03,
    gain: f32 = 0.5,
};

/// Fractal noise in 0..1: rolling hills and everything that looks like them.
pub fn fbm(p: V2, seed: u32, octaves: Octaves) f32 {
    var sum: f32 = 0;
    var weight: f32 = 0;
    var amplitude: f32 = 1;
    var q = p;
    for (0..octaves.count) |i| {
        sum += amplitude * value(q, seed +% @as(u32, @intCast(i)) *% 131);
        weight += amplitude;
        amplitude *= octaves.gain;
        q = q * @as(V2, @splat(octaves.lacunarity)) + V2{ 17.3, -9.1 };
    }
    return sum / weight;
}

/// Ridged noise in 0..1: sharp crests with valleys between, for mountain chains and dunes.
pub fn ridged(p: V2, seed: u32, octaves: Octaves) f32 {
    var sum: f32 = 0;
    var weight: f32 = 0;
    var amplitude: f32 = 1;
    var carry: f32 = 1;
    var q = p;
    for (0..octaves.count) |i| {
        const crest = 1 - @abs(2 * value(q, seed +% @as(u32, @intCast(i)) *% 197) - 1);
        const sharp = crest * crest;
        // A crest only carries fine detail where the octave before it was already high.
        sum += amplitude * sharp * carry;
        weight += amplitude;
        carry = @min(1, sharp * 1.6 + 0.25);
        amplitude *= octaves.gain;
        q = q * @as(V2, @splat(octaves.lacunarity)) + V2{ -5.7, 23.9 };
    }
    return sum / weight;
}

/// Push a point about by noise before sampling with it, so borders and coasts wander.
pub fn warp(p: V2, seed: u32, strength: f32) V2 {
    const octaves: Octaves = .{ .count = 3 };
    return p + V2{
        (fbm(p, seed +% 911, octaves) - 0.5) * 2 * strength,
        (fbm(p + V2{ 31.7, 11.3 }, seed +% 1783, octaves) - 0.5) * 2 * strength,
    };
}

test "noise stays in range, repeats for a seed and differs between seeds" {
    var low: f32 = 1;
    var high: f32 = 0;
    var differs = false;
    for (0..400) |i| {
        const p: V2 = .{ @as(f32, @floatFromInt(i % 20)) * 0.37 - 3.1, @as(f32, @floatFromInt(i / 20)) * 0.41 - 2.2 };
        for ([_]f32{ value(p, 7), fbm(p, 7, .{}), ridged(p, 7, .{}) }) |n| {
            try std.testing.expect(n >= 0 and n <= 1);
            low = @min(low, n);
            high = @max(high, n);
        }
        try std.testing.expectEqual(fbm(p, 7, .{}), fbm(p, 7, .{}));
        differs = differs or @abs(fbm(p, 7, .{}) - fbm(p, 8, .{})) > 0.05;
    }
    try std.testing.expect(differs and low < 0.2 and high > 0.8);
}

test "value noise is continuous across a lattice line" {
    const a = value(.{ 2.9999, 0.4 }, 3);
    const b = value(.{ 3.0001, 0.4 }, 3);
    try std.testing.expect(@abs(a - b) < 0.001);
}
