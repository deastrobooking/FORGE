//! A wing built bones first: a shoulder, an elbow and a wrist, then fingers fanning from the
//! wrist. The skin of a leather wing is hung between those fingers (`panel`), and the feathers of
//! a feathered one are rooted along the same arm (`feather`). Fold it with `open`, beat it with
//! `lift`. The game draws the bones, the membranes and the blades however it likes.
const std = @import("std");
const vec = @import("../math/vector.zig");
const Bezier3 = @import("../curves/bezier.zig").Bezier3;
const V3 = vec.V3;
const float = vec.float;

pub const max_fingers = 5;

pub const WingParams = struct {
    /// From the shoulder to the tip of the leading finger, spread flat.
    span: f32 = 1.0,
    /// The upper arm and forearm as shares of the span. The leading finger is the rest.
    upper_arm: f32 = 0.24,
    forearm: f32 = 0.3,
    finger_count: u8 = 3,
    /// The angle between the leading finger and the trailing one, spread, in radians.
    finger_spread: f32 = 1.25,
    /// Each finger is this much shorter than the one before it.
    finger_falloff: f32 = 0.16,
    /// How far the finger tips droop below the plane of the wing, as a share of their length.
    finger_curl: f32 = 0.12,
    /// Zero is folded against the body and one is spread.
    open: f32 = 1,
    /// The beat: radians the whole wing is raised about the shoulder (negative is the downstroke).
    lift: f32 = 0,
    /// How far behind the shoulder the body takes the trailing edge, as a share of the span.
    flank: f32 = 0.42,
};

pub const Wing = struct {
    shoulder: V3,
    elbow: V3,
    wrist: V3,
    /// Where the trailing edge meets the body.
    flank: V3,
    fingers: [max_fingers]Bezier3 = undefined,
    finger_count: usize,
    /// The upper face of the wing, and the two directions in its plane.
    normal: V3,
    out: V3,
    back: V3,
    reach: f32,

    pub fn tip(self: *const Wing) V3 {
        return self.fingers[0].p3;
    }

    /// How many membrane panels the wing has: one between each pair of fingers, one from the last
    /// finger back to the body, and the armpit.
    pub fn panels(self: *const Wing) usize {
        return self.finger_count + 1;
    }

    /// The two curves a panel of skin hangs between, first bone then second.
    pub fn panel(self: *const Wing, index: usize) [2]Bezier3 {
        if (index + 1 < self.finger_count) return .{ self.fingers[index], self.fingers[index + 1] };
        if (index + 1 == self.finger_count) return .{ self.fingers[self.finger_count - 1], Bezier3.line(self.elbow, self.flank) };
        return .{ Bezier3.line(self.elbow, self.flank), Bezier3.line(self.shoulder, self.flank) };
    }

    /// A place along the leading edge: zero at the shoulder, through the elbow and the wrist, to
    /// one at the tip of the leading finger.
    pub fn leading(self: *const Wing, s: f32) V3 {
        const x = vec.saturate(s) * 3;
        if (x < 1) return vec.mix(self.shoulder, self.elbow, x);
        if (x < 2) return vec.mix(self.elbow, self.wrist, x - 1);
        return self.fingers[0].evaluate(x - 2);
    }

    pub const Quill = struct { root: V3, tip: V3 };

    /// Flight feather `index` of `count`, numbered from the body outward: where its quill is
    /// rooted on the arm and where its tip lies. The inner ones (secondaries) trail straight back
    /// and the outer ones (primaries) swing round to follow the leading finger.
    pub fn feather(self: *const Wing, index: usize, count: usize, length: f32) Quill {
        const s = if (count > 1) float(index) / float(count - 1) else 1;
        const root = self.leading(0.12 + 0.8 * s);
        const swing = s * s;
        const heading = vec.unit(vec.scale(self.back, 1 - 0.85 * swing) + vec.scale(self.out, 0.15 + 0.95 * swing));
        const long = length * (0.7 + 0.55 * s);
        return .{ .root = root, .tip = root + vec.scale(heading, long) - vec.scale(self.normal, long * 0.06) };
    }
};

/// Pose a wing at a shoulder. `basis` has x forward, y up and z out from the body on the wing's
/// own side: mirror the basis's z for the other wing.
pub fn wing(basis: vec.Basis, p: WingParams) Wing {
    const open = vec.saturate(p.open);
    const lift = p.lift + 0.5 * (1 - open);
    const out = vec.unit(basis.dir(.{ 0, @sin(lift), @cos(lift) }));
    const normal = vec.unit(basis.dir(.{ 0, @cos(lift), -@sin(lift) }));
    const back = vec.unit(-basis.x);
    const reach = p.span * vec.length(basis.z);
    const upper = reach * p.upper_arm;
    const fore = reach * p.forearm;
    const hand = reach * @max(0.1, 1 - p.upper_arm - p.forearm);
    // The arm makes a shallow M: the elbow is carried up and back, the wrist forward again.
    const elbow = basis.o + vec.scale(out, upper * (0.45 + 0.5 * open)) + vec.scale(back, upper * (0.5 - 0.2 * open)) + vec.scale(normal, upper * (0.35 + 0.35 * (1 - open)));
    const wrist = elbow + vec.scale(out, fore * (0.2 + 0.72 * open)) - vec.scale(back, fore * (0.38 * open + 0.1)) + vec.scale(normal, fore * (0.1 + 0.5 * (1 - open)));
    const count: usize = @max(2, @min(p.finger_count, max_fingers));
    var made: Wing = .{
        .shoulder = basis.o,
        .elbow = elbow,
        .wrist = wrist,
        .flank = basis.o + vec.scale(back, reach * p.flank) - vec.scale(normal, reach * 0.06),
        .finger_count = count,
        .normal = normal,
        .out = out,
        .back = back,
        .reach = reach,
    };
    for (0..count) |i| {
        const f = float(i) / float(count - 1);
        // Folded, the fingers close together and trail back along the body.
        const angle = 0.18 * open + (1.25 * (1 - open)) + p.finger_spread * open * f + 0.25 * (1 - open) * f;
        const long = hand * (1 - p.finger_falloff * float(i)) * (0.55 + 0.45 * open);
        const heading = vec.scale(out, @cos(angle)) + vec.scale(back, @sin(angle));
        made.fingers[i] = .{
            .p0 = wrist,
            .p1 = wrist + vec.scale(heading, long * 0.35) + vec.scale(normal, long * 0.09),
            .p2 = wrist + vec.scale(heading, long * 0.72) + vec.scale(normal, long * 0.05),
            .p3 = wrist + vec.scale(heading, long) - vec.scale(normal, long * p.finger_curl),
        };
    }
    return made;
}

const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;

test "wing: spread, it reaches its span; folded, it stays by the body" {
    const spread = wing(.{}, .{ .span = 2, .open = 1 });
    try expect(spread.tip()[2] > 1.5 and spread.tip()[2] < 2.05);
    try expect(spread.wrist[2] > spread.elbow[2] and spread.elbow[2] > 0);
    // The trailing finger points back, and every finger starts at the wrist.
    const last = spread.fingers[spread.finger_count - 1];
    try expect(last.p3[0] < spread.wrist[0] - 0.3);
    for (0..spread.finger_count) |i| try near(@as(f32, 0), vec.length(spread.fingers[i].p0 - spread.wrist), 0.0001);
    const folded = wing(.{}, .{ .span = 2, .open = 0 });
    try expect(folded.tip()[2] < spread.tip()[2] * 0.6);
    // A beat raises the tip.
    try expect(wing(.{}, .{ .span = 2, .lift = 0.6 }).tip()[1] > spread.tip()[1] + 0.5);
    // The other wing is the mirror of this one.
    const left = wing(.{ .z = .{ 0, 0, -1 } }, .{ .span = 2 });
    try near(-spread.tip()[2], left.tip()[2], 0.0001);
    try near(spread.tip()[1], left.tip()[1], 0.0001);
}

test "wing: its panels join finger to finger and back to the body, and its feathers fan" {
    const w = wing(.{}, .{ .span = 2, .finger_count = 4 });
    try std.testing.expectEqual(@as(usize, 5), w.panels());
    for (0..w.panels() - 1) |i| {
        // Each panel's second bone is the next panel's first.
        try near(@as(f32, 0), vec.length(w.panel(i)[1].p3 - w.panel(i + 1)[0].p3), 0.0001);
    }
    try near(@as(f32, 0), vec.length(w.panel(4)[1].p0 - w.shoulder), 0.0001);
    try near(@as(f32, 0), vec.length(w.leading(0) - w.shoulder), 0.0001);
    try near(@as(f32, 0), vec.length(w.leading(1) - w.tip()), 0.0001);
    const inner = w.feather(0, 9, 0.6);
    const outer = w.feather(8, 9, 0.6);
    // Secondaries trail back; primaries reach out past the wrist and are the longer.
    try expect(inner.tip[0] < inner.root[0] - 0.3);
    try expect(outer.tip[2] > outer.root[2] + 0.3);
    try expect(vec.length(outer.tip - outer.root) > vec.length(inner.tip - inner.root));
}
