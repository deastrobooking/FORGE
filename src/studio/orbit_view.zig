//! The one orbit camera of a game's 3D editors: a heading, an elevation and a distance round
//! whatever the editor is showing. Each 3D editor holds one, so the same drag, wheel, keys and
//! stick turn each view by the same amount; the game routes its input to whichever editor is open.
//!
//! It names no subject: an editor says what it looks at and how big that is when it asks for the
//! camera (`pose`), and sets `limits` to suit (a model on a plate is never seen from below). The
//! direction convention is a yaw round +Y measured from +Z, and a pitch that is negative looking
//! down, so `forward(0, 0)` is +Z.
const std = @import("std");

pub const OrbitView = struct {
    pub const V = [3]f32;

    /// How far the view may tilt, and how near and far it may sit.
    pub const Limits = struct {
        pitch: [2]f32 = .{ -1.4, 1.4 },
        zoom: [2]f32 = .{ 0.25, 6 },
    };

    /// Heading round the subject, in radians, kept within one turn.
    yaw: f32 = 0,
    /// Elevation: negative looks down on the subject.
    pitch: f32 = -0.15,
    /// Distance, as a multiple of the span the editor passes to `pose`.
    zoom: f32 = 1.5,
    limits: Limits = .{},

    /// One rate each for the pointer, the keys, the stick and the wheel, in every editor.
    pub const drag_yaw: f32 = 0.008;
    pub const drag_pitch: f32 = 0.006;
    pub const key_yaw: f32 = 0.18;
    pub const key_pitch: f32 = 0.1;
    pub const key_zoom: f32 = 0.88;
    pub const stick_yaw: f32 = 2.2;
    pub const stick_pitch: f32 = 1.6;
    pub const wheel_zoom: f32 = 0.9;

    /// What every editor's help line says about its view.
    pub const help = "RIGHT-DRAG ORBIT  WHEEL ZOOM  J L I K TURN";

    /// A view key: J and L turn, I and K tilt, = and - move in and out.
    pub const Key = enum { left, right, up, down, in, out };

    pub fn turn(self: *OrbitView, yaw: f32, pitch: f32) void {
        self.yaw = @mod(self.yaw + yaw, 2 * std.math.pi);
        self.pitch = std.math.clamp(self.pitch + pitch, self.limits.pitch[0], self.limits.pitch[1]);
    }

    pub fn scale(self: *OrbitView, factor: f32) void {
        self.zoom = std.math.clamp(self.zoom * factor, self.limits.zoom[0], self.limits.zoom[1]);
    }

    /// The pointer dragged by (`dx`, `dy`) canvas units with the orbit button held: right turns the
    /// heading right, and down brings the camera over the subject.
    pub fn drag(self: *OrbitView, dx: f32, dy: f32) void {
        self.turn(dx * drag_yaw, -dy * drag_pitch);
    }

    /// Wheel steps: positive moves in.
    pub fn wheel(self: *OrbitView, steps: f32) void {
        self.scale(std.math.pow(f32, wheel_zoom, steps));
    }

    pub fn key(self: *OrbitView, k: Key) void {
        switch (k) {
            .left => self.turn(-key_yaw, 0),
            .right => self.turn(key_yaw, 0),
            .up => self.turn(0, -key_pitch),
            .down => self.turn(0, key_pitch),
            .in => self.scale(key_zoom),
            .out => self.scale(1 / key_zoom),
        }
    }

    /// A stick held at (`x`, `y`), each in -1..1, for `dt` seconds.
    pub fn stick(self: *OrbitView, x: f32, y: f32, dt: f32) void {
        self.turn(x * stick_yaw * dt, -y * stick_pitch * dt);
    }

    /// Sets the tilt directly (an editor's preset views), within the limits.
    pub fn tilt(self: *OrbitView, pitch: f32) void {
        self.pitch = std.math.clamp(pitch, self.limits.pitch[0], self.limits.pitch[1]);
    }

    /// The unit direction the camera looks along, for a camera whose yaw is `yaw` and pitch
    /// `pitch`.
    pub fn forward(yaw: f32, pitch: f32) V {
        return .{ @sin(yaw) * @cos(pitch), @sin(pitch), @cos(yaw) * @cos(pitch) };
    }

    pub const Pose = struct { eye: V, yaw: f32, pitch: f32 };

    /// Where the camera sits to look at `target`, a subject `span` units across. `facing` is added
    /// to the heading, for an editor whose subject has a front (the view starts in front of it).
    pub fn pose(self: OrbitView, target: V, span: f32, facing: f32) Pose {
        const yaw = facing + self.yaw;
        const f = forward(yaw, self.pitch);
        const distance = self.zoom * span;
        return .{ .eye = .{ target[0] - f[0] * distance, target[1] - f[1] * distance, target[2] - f[2] * distance }, .yaw = yaw, .pitch = self.pitch };
    }
};

test "orbit view: the camera stays its distance from the target and looks at it, whatever the heading" {
    const t = std.testing;
    var view: OrbitView = .{ .zoom = 2 };
    const target: OrbitView.V = .{ 3, 10, -4 };
    for (0..40) |i| {
        view.turn(0.37, if (i % 2 == 0) 0.21 else -0.13);
        const p = view.pose(target, 5, 1.1);
        const d: OrbitView.V = .{ target[0] - p.eye[0], target[1] - p.eye[1], target[2] - p.eye[2] };
        try t.expectApproxEqAbs(@as(f32, 10), @sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]), 1e-3);
        const f = OrbitView.forward(p.yaw, p.pitch);
        for (0..3) |k| try t.expectApproxEqAbs(f[k] * 10, d[k], 1e-3);
        try t.expect(view.yaw >= 0 and view.yaw < 2 * std.math.pi);
        try t.expect(view.pitch >= view.limits.pitch[0] and view.pitch <= view.limits.pitch[1]);
    }
}

test "orbit view: pointer, keys, stick and wheel move the same view and stop at its limits" {
    const t = std.testing;
    var view: OrbitView = .{ .yaw = 1, .pitch = 0, .zoom = 1, .limits = .{ .pitch = .{ -1.35, 0.6 }, .zoom = .{ 0.4, 2.5 } } };
    // Dragging right turns the heading right; dragging down brings the camera over the subject.
    view.drag(100, 0);
    try t.expectApproxEqAbs(@as(f32, 1.8), view.yaw, 1e-5);
    view.drag(0, 50);
    try t.expectApproxEqAbs(@as(f32, -0.3), view.pitch, 1e-5);
    view.drag(0, -50);
    // The keys undo each other exactly.
    const before = view;
    for ([_]OrbitView.Key{ .left, .right, .up, .down, .in, .out }) |k| view.key(k);
    try t.expectApproxEqAbs(before.yaw, view.yaw, 1e-5);
    try t.expectApproxEqAbs(before.pitch, view.pitch, 1e-5);
    try t.expectApproxEqAbs(before.zoom, view.zoom, 1e-5);
    view.key(.left);
    try t.expectApproxEqAbs(before.yaw - OrbitView.key_yaw, view.yaw, 1e-5);
    view.key(.up);
    try t.expectApproxEqAbs(before.pitch - OrbitView.key_pitch, view.pitch, 1e-5);
    // A stick held right for a second is `stick_yaw` radians; held up it tilts the same way as I.
    view = before;
    view.stick(1, 0, 0.5);
    try t.expectApproxEqAbs(before.yaw + OrbitView.stick_yaw * 0.5, view.yaw, 1e-5);
    view.stick(0, 1, 0.25);
    try t.expectApproxEqAbs(before.pitch - OrbitView.stick_pitch * 0.25, view.pitch, 1e-5);
    // The wheel moves in on positive steps; everything stops at the editor's limits.
    view.wheel(1);
    try t.expectApproxEqAbs(OrbitView.wheel_zoom, view.zoom, 1e-5);
    view.wheel(100);
    try t.expectEqual(@as(f32, 0.4), view.zoom);
    view.wheel(-100);
    try t.expectEqual(@as(f32, 2.5), view.zoom);
    for (0..100) |_| view.key(.up);
    try t.expectEqual(@as(f32, -1.35), view.pitch);
    for (0..100) |_| view.key(.down);
    try t.expectEqual(@as(f32, 0.6), view.pitch);
    view.tilt(-9);
    try t.expectEqual(@as(f32, -1.35), view.pitch);
    // The heading wraps instead of growing without bound.
    for (0..1000) |_| view.key(.right);
    try t.expect(view.yaw >= 0 and view.yaw < 2 * std.math.pi);
}
