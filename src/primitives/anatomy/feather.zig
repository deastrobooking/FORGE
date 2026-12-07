//! A flight feather as a flat blade: a shaft from quill to tip with a vane either side, widest
//! two fifths of the way out. The same outline does a fin ray's web, a leaf or a mecha's wing
//! blade. The game fills the two vanes.
const std = @import("std");
const vec = @import("../math/vector.zig");
const V3 = vec.V3;

pub const Blade = struct {
    root: V3,
    tip: V3,
    /// Two points on the shaft, and the vane's edge beside each: leading side then trailing.
    mid: V3,
    far: V3,
    mid_lead: V3,
    mid_trail: V3,
    far_lead: V3,
    far_trail: V3,
};

/// A blade from `root` to `tip`, `width` across at its widest, lying in the plane of `across`.
/// The leading vane is on the side `across` points to.
pub fn blade(root: V3, tip: V3, across: V3, width: f32) Blade {
    const shaft = vec.unit(tip - root);
    var side = across - vec.scale(shaft, vec.dot(across, shaft));
    if (vec.length(side) < 0.0001) side = vec.cross(shaft, .{ 0, 1, 0 });
    side = vec.scale(vec.unit(side), width * 0.5);
    const mid = vec.mix(root, tip, 0.42);
    const far = vec.mix(root, tip, 0.8);
    return .{
        .root = root,
        .tip = tip,
        .mid = mid,
        .far = far,
        .mid_lead = mid + side,
        .mid_trail = mid - side,
        .far_lead = far + vec.scale(side, 0.8),
        .far_trail = far - vec.scale(side, 0.8),
    };
}

test "feather: a blade is as wide as asked, square to its shaft" {
    const near = std.testing.expectApproxEqAbs;
    const b = blade(.{ 0, 0, 0 }, .{ 0, 0, 2 }, .{ 1, 0, 0.5 }, 0.3);
    try near(@as(f32, 0.3), vec.length(b.mid_lead - b.mid_trail), 0.0001);
    try near(@as(f32, 0), vec.dot(b.mid_lead - b.mid, b.tip - b.root), 0.0001);
    try near(@as(f32, 0.84), b.mid[2], 0.0001);
    try std.testing.expect(b.mid_lead[0] > 0 and b.far_trail[0] < 0);
    // An `across` along the shaft still gives a blade.
    const odd = blade(.{ 0, 0, 0 }, .{ 0, 0, 2 }, .{ 0, 0, 1 }, 0.3);
    try near(@as(f32, 0.3), vec.length(odd.mid_lead - odd.mid_trail), 0.0001);
}
