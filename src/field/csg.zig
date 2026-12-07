//! Combining fields: the arithmetic of solids. Every function takes the values of two fields at
//! one point and returns the value of the combined solid there, so a game writes its own field as
//! a few lines of these. All of it assumes the kit's rule, negative inside.
//!
//! The smooth forms melt one shape into the other over a band `k` wide in the fields' own values.
//! Fields that are not distances (most algebraic ones) change value at different rates, so tune
//! `k` by eye, or divide each value by the length of its gradient first (`solve.distance`).
const std = @import("std");

/// Both shapes together.
pub fn unite(a: f32, b: f32) f32 {
    return @min(a, b);
}

/// Only where both shapes are.
pub fn intersect(a: f32, b: f32) f32 {
    return @max(a, b);
}

/// The first shape with the second cut out of it.
pub fn subtract(a: f32, b: f32) f32 {
    return @max(a, -b);
}

/// Inside out: everywhere the shape is not.
pub fn complement(a: f32) f32 {
    return -a;
}

/// Both shapes together, with a fillet where they meet: limbs fused to a body, plates welded,
/// branches growing out of a trunk. `k` of zero or less is the plain union.
pub fn smoothUnite(a: f32, b: f32, k: f32) f32 {
    if (k <= 0) return @min(a, b);
    const h = @max(k - @abs(a - b), 0) / k;
    return @min(a, b) - h * h * k * 0.25;
}

/// Only where both shapes are, with the edge between them rounded off.
pub fn smoothIntersect(a: f32, b: f32, k: f32) f32 {
    return -smoothUnite(-a, -b, k);
}

/// The first shape with the second cut out of it, and the cut's edge eased.
pub fn smoothSubtract(a: f32, b: f32, k: f32) f32 {
    return smoothIntersect(a, -b, k);
}

const near = std.testing.expectApproxEqAbs;

test "csg: union, intersection and difference keep the right side of every point" {
    // Two fields at one point: inside the first (-0.5) and outside the second (0.25).
    try near(@as(f32, -0.5), unite(-0.5, 0.25), 0.0001);
    try near(@as(f32, 0.25), intersect(-0.5, 0.25), 0.0001);
    try near(@as(f32, -0.25), subtract(-0.5, 0.25), 0.0001);
    // Inside both: cutting the second out leaves this point outside.
    try near(@as(f32, 0.3), subtract(-0.5, -0.3), 0.0001);
    try near(@as(f32, 0.5), complement(-0.5), 0.0001);
}

test "csg: the smooth forms agree with the sharp ones away from the seam and fill it in" {
    // Further apart than the band: nothing changes.
    try near(unite(-0.5, 0.25), smoothUnite(-0.5, 0.25, 0.2), 0.0001);
    try near(intersect(-0.5, 0.25), smoothIntersect(-0.5, 0.25, 0.2), 0.0001);
    try near(subtract(-0.5, 0.25), smoothSubtract(-0.5, 0.25, 0.2), 0.0001);
    try near(unite(0.1, 0.1), smoothUnite(0.1, 0.1, 0), 0.0001);
    // On the seam, where the two are equal, the union gains a quarter of the band: a point just
    // outside both sharp shapes is inside the fillet.
    try near(@as(f32, 0.1 - 0.05), smoothUnite(0.1, 0.1, 0.2), 0.0001);
    try std.testing.expect(smoothUnite(0.04, 0.04, 0.2) < 0);
    // And the intersection loses it, rounding the edge off.
    try near(@as(f32, -0.1 + 0.05), smoothIntersect(-0.1, -0.1, 0.2), 0.0001);
    // The blend never rises above the sharp union and is the same whichever shape comes first.
    for ([_][2]f32{ .{ -0.3, 0.1 }, .{ 0.05, 0.02 }, .{ 0.4, 0.45 } }) |pair| {
        try std.testing.expect(smoothUnite(pair[0], pair[1], 0.3) <= unite(pair[0], pair[1]));
        try near(smoothUnite(pair[0], pair[1], 0.3), smoothUnite(pair[1], pair[0], 0.3), 0.0001);
    }
}
