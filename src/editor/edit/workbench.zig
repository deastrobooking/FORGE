//! The tool layer of a mesh editor: which tool is active, the brush settings, and the press, drag
//! and release steps that turn a pointer into `Editor` strokes. A caller turns its pointer into a
//! ray in the model's space (`Placement.ray` does it for a model stood somewhere in a world),
//! calls `press`, `drag` and `release`, sends buttons and keys as a `Command` to `run`, and
//! afterwards uploads what `editor.takeDirty` lists.
//!
//! It holds no window, no camera and no text. What a panel would show comes back as data: a
//! `Report` from each call, `hover` and `ring` for the brush cursor, `handles` for the gizmo.
//! Brush and falloff sizes are fractions of the model's `span`, so one setting suits a pebble and
//! a tower alike.
const std = @import("std");
const me = @import("mesh_edit.zig");
const Model = @import("forge_asset").Model;

pub const V = me.V;
pub const Error = me.Error;
pub const Ray = struct { origin: V, direction: V };

pub const Tool = enum {
    /// Press picks a vertex, face or edge; a drag selects under the brush.
    select,
    /// Press selects the whole connected piece under the pointer.
    island,
    /// Drag moves, turns or scales the selection, with a soft falloff round it.
    transform,
    /// Drag pulls the surface under the brush.
    grab,
    /// Drag builds the surface up along the brush's normal.
    draw,
    /// Drag puffs the surface out along each vertex's normal.
    inflate,
    /// Drag relaxes bumps.
    smooth,
    /// Drag paints vertex colour.
    paint,
    /// Drag sets the cel pen.
    pen,
    /// Press picks up the colour and pen under the pointer.
    sample,
    /// Drag a line: the second colour runs to the first along it.
    gradient,
    /// Drag paints how much the chosen joint moves the surface.
    weight,
    /// Drag one of 27 control points to bend the selection, or the whole mesh.
    lattice,

    /// Whether the tool works under a round brush, so a cursor ring is worth drawing.
    pub fn brushed(self: Tool) bool {
        return switch (self) {
            .select, .grab, .draw, .inflate, .smooth, .paint, .pen, .weight => true,
            .island, .transform, .sample, .gradient, .lattice => false,
        };
    }
};

pub const SelectMode = enum { vertex, face, edge };
pub const Gizmo = enum { move, rotate, scale };

/// Everything a panel sets. Lengths are fractions of the model's `span`.
pub const Options = struct {
    radius: f32 = 0.05,
    strength: f32 = 0.3,
    /// How far a transform fades out round the selection; 0 moves the selection alone.
    soft: f32 = 0.12,
    /// 0 is a soft airbrush edge; toward 1 the paint brush gets a hard round one.
    hardness: f32 = 0,
    color: V = .{ 0.85, 0.2, 0.18 },
    /// The far end of a gradient.
    color2: V = .{ 0.12, 0.12, 0.14 },
    /// A gradient drag fills outward from its start, not along its line.
    radial: bool = false,
    blend: me.Blend = .mix,
    pen: u8 = 0,
    /// Repeat every brush across the model's centre plane.
    mirror: bool = false,
    /// Leave alone what faces away from the pointer's ray.
    backface: bool = true,
    /// Brushes change selected vertices only.
    masked: bool = false,
    select_mode: SelectMode = .vertex,
    gizmo: Gizmo = .move,
    /// The rig joint the weight tool paints, its twin across the mirror, and how.
    weight_joint: u8 = 0,
    weight_twin: ?u8 = null,
    weight_op: me.WeightOp = .add,
    /// Colour steps for `Command.posterize`.
    bands: u8 = 4,
    /// How near a colour must be, per channel, for `Command.same_color`.
    similar: f32 = 0.02,
};

/// What a button or a key asks for.
pub const Command = enum {
    undo,
    redo,
    select_all,
    clear_selection,
    grow_selection,
    select_linked,
    invert_selection,
    /// Add everything coloured, or penned, like the first selected vertex.
    same_color,
    same_pen,
    /// Paint the selection the brush colour, or give it the brush's pen.
    fill_color,
    fill_pen,
    /// The second colour at the bottom to the first at the top.
    height_ramp,
    /// The second colour in cavities to the first on edges and ridges.
    edge_ramp,
    posterize,
    extrude,
    delete_faces,
    split_edge,
    collapse_edge,
};

/// What a call did, for a caller to word as it likes.
pub const Report = union(enum) {
    none,
    /// How many vertices are selected now.
    selected: usize,
    /// The sample tool picked these up; they are already the brush's.
    sampled: struct { color: V, pen: u8 },
    /// Undo or redo, and whether there was a step to take.
    stepped: bool,
    /// Faces extruded or deleted.
    faces: usize,
    /// The command wanted a selection and there was none.
    nothing_selected,
    /// The weight tool's joint drives no bone of this model, or the model has no skin.
    no_bone,
    done,
};

/// A model stood in a world: `world = base + turn_y(yaw) * (scale * model)`. Use it to bring a
/// world ray into the model's space before handing it to the workbench.
pub const Placement = struct {
    base: V = .{ 0, 0, 0 },
    yaw: f32 = 0,
    scale: f32 = 1,

    pub fn point(self: Placement, world: V) V {
        const d = sub(world, self.base);
        const c = @cos(-self.yaw);
        const s = @sin(-self.yaw);
        return me.scale(.{ c * d[0] + s * d[2], d[1], -s * d[0] + c * d[2] }, 1 / self.scale);
    }

    pub fn toWorld(self: Placement, model: V) V {
        const q = me.scale(model, self.scale);
        const c = @cos(self.yaw);
        const s = @sin(self.yaw);
        return me.add(self.base, .{ c * q[0] + s * q[2], q[1], -s * q[0] + c * q[2] });
    }

    pub fn ray(self: Placement, world: Ray) Ray {
        const origin = self.point(world.origin);
        const tip = self.point(me.add(world.origin, world.direction));
        return .{ .origin = origin, .direction = normalize(sub(tip, origin)) };
    }
};

/// Length of a gizmo handle and how near a ray must pass to grab one, as fractions of the span.
pub const handle_length: f32 = 0.16;
pub const handle_pick: f32 = 0.025;
/// How near a ray must pass a lattice control point to take hold of it.
pub const lattice_pick: f32 = 0.08;
/// How far `Command.extrude` lifts the new faces before the gizmo takes over.
pub const extrude_step: f32 = 0.04;

pub const Handles = struct {
    pivot: V,
    /// The ends of the x, y and z handles.
    tips: [3]V,
    /// The axis a drag in progress is held to.
    held: ?u2,
};

pub const Workbench = struct {
    editor: me.Editor,
    tool: Tool = .select,
    options: Options = .{},
    /// The point of the surface under the pointer, in the model's space.
    hover: ?V = null,

    dragging: bool = false,
    stroke_open: bool = false,
    /// The axis (0 x, 1 y, 2 z) a gizmo drag is held to, or null for a free drag.
    axis: ?u2 = null,
    pivot: V = .{ 0, 0, 0 },
    anchor: V = .{ 0, 0, 0 },
    start_vec: V = .{ 1, 0, 0 },
    last_angle: f32 = 0,
    last_factor: f32 = 1,
    last_param: f32 = 0,
    gradient_end: V = .{ 0, 0, 0 },
    /// Faces the pointer: drags that have no surface to follow slide across this plane.
    plane_normal: V = .{ 0, 0, 1 },
    view_dir: V = .{ 0, 0, -1 },
    lattice_point: ?u8 = null,
    lattice_start: V = .{ 0, 0, 0 },

    /// Edits `model` in place; the model must outlive the workbench and not move.
    pub fn init(allocator: std.mem.Allocator, model: *Model) Error!Workbench {
        return .{ .editor = try me.Editor.init(allocator, model) };
    }

    pub fn deinit(self: *Workbench) void {
        if (self.stroke_open) self.editor.end() catch {};
        self.editor.deinit();
        self.* = undefined;
    }

    /// The model's largest extent: the unit every option's length is a fraction of. It reads
    /// the model's stored bounds, which editing leaves alone so that sizes hold steady through a
    /// session; call `model.computeBounds()` before saving, or to take a new measure.
    pub fn span(self: *const Workbench) f32 {
        const lo = self.editor.model.bounds_min;
        const hi = self.editor.model.bounds_max;
        return @max(@max(hi[0] - lo[0], hi[1] - lo[1]), @max(hi[2] - lo[2], 1e-4));
    }

    /// The brush's cursor on the surface, when the tool has one and the pointer is over the mesh.
    pub fn ring(self: *const Workbench) ?struct { center: V, radius: f32 } {
        if (!self.tool.brushed()) return null;
        return .{ .center = self.hover orelse return null, .radius = self.options.radius * self.span() };
    }

    /// The gizmo to draw: present while the transform tool has a selection.
    pub fn handles(self: *const Workbench) ?Handles {
        if (self.tool != .transform) return null;
        const pivot = if (self.dragging) self.pivot else (self.editor.selectionBounds() orelse return null).center;
        const reach = handle_length * self.span();
        var tips: [3]V = undefined;
        for (&tips, 0..) |*tip, k| tip.* = me.add(pivot, me.scale(unitAxis(@intCast(k)), reach));
        return .{ .pivot = pivot, .tips = tips, .held = if (self.dragging) self.axis else null };
    }

    pub fn setTool(self: *Workbench, tool: Tool) Error!void {
        try self.release();
        self.tool = tool;
    }

    /// The pointer moved with no button down.
    pub fn hoverAt(self: *Workbench, ray: Ray) void {
        self.hover = if (self.editor.raycast(ray.origin, ray.direction)) |hit| hit.point else null;
    }

    /// The pointer went down. `extend` adds to the selection (a held shift).
    pub fn press(self: *Workbench, ray: Ray, extend: bool) Error!Report {
        try self.release();
        const e = &self.editor;
        const hit = e.raycast(ray.origin, ray.direction);
        self.hover = if (hit) |h| h.point else null;
        self.view_dir = ray.direction;
        self.plane_normal = me.scale(ray.direction, -1);
        self.dragging = true;
        errdefer self.abandon();
        switch (self.tool) {
            .select => {
                if (!extend) e.clearSelection();
                if (hit) |h| self.selectHit(h);
                self.dragging = hit != null;
                return .{ .selected = e.selectedCount() };
            },
            .island => {
                self.dragging = false;
                if (!extend) e.clearSelection();
                if (hit) |h| {
                    e.selectVertex(h.vertex, true);
                    try e.selectLinked();
                }
                return .{ .selected = e.selectedCount() };
            },
            .sample => {
                self.dragging = false;
                const h = hit orelse return .none;
                const got = e.sample(h.vertex);
                self.options.color = got.color;
                self.options.pen = got.pen;
                return .{ .sampled = .{ .color = got.color, .pen = got.pen } };
            },
            .gradient => {
                const h = hit orelse {
                    self.dragging = false;
                    return .none;
                };
                self.anchor = h.point;
                self.gradient_end = h.point;
            },
            .lattice => {
                self.beginStroke();
                e.latticeBegin() catch |err| {
                    self.abandon();
                    return if (err == error.EmptySelection) .nothing_selected else err;
                };
                // The control point the ray passes nearest, within reach.
                var best: ?u8 = null;
                var best_d = lattice_pick * self.span();
                for (0..27) |i| {
                    const d = pointRayDistance(ray, e.latticePoint(i).?);
                    if (d < best_d) {
                        best_d = d;
                        best = @intCast(i);
                    }
                }
                const i = best orelse {
                    self.abandon();
                    return .none;
                };
                self.lattice_point = i;
                self.lattice_start = e.latticePoint(i).?;
            },
            .transform => {
                if (e.selectedCount() == 0) if (hit) |h| self.selectHit(h);
                const bounds = e.selectionBounds() orelse {
                    self.dragging = false;
                    return .nothing_selected;
                };
                try e.prepareSoft(self.options.soft * self.span());
                self.pivot = bounds.center;
                self.axis = self.pickAxis(ray);
                self.anchor = if (hit) |h| h.point else bounds.center;
                switch (self.options.gizmo) {
                    .move => if (self.axis) |k| {
                        self.last_param = closestOnLine(self.pivot, unitAxis(k), ray);
                    },
                    .rotate => {
                        const n = if (self.axis) |k| unitAxis(k) else self.plane_normal;
                        self.start_vec = sub(planeHit(ray, self.pivot, n) orelse self.anchor, self.pivot);
                        self.last_angle = 0;
                    },
                    .scale => {
                        self.start_vec = sub(planeHit(ray, self.pivot, self.plane_normal) orelse self.anchor, self.pivot);
                        self.last_factor = 1;
                    },
                }
                self.beginStroke();
            },
            .grab => {
                const h = hit orelse {
                    self.dragging = false;
                    return .none;
                };
                e.prepareAround(h.point, self.options.radius * self.span());
                self.anchor = h.point;
                self.beginStroke();
            },
            .weight => {
                if (e.model.skin == null or e.boneForJoint(self.options.weight_joint) == null) {
                    self.dragging = false;
                    return .no_bone;
                }
                self.beginStroke();
                if (hit) |h| try self.dab(h.point);
            },
            .draw, .inflate, .smooth, .paint, .pen => {
                self.beginStroke();
                if (hit) |h| try self.dab(h.point);
            },
        }
        return .none;
    }

    /// The pointer moved with the button down (or up: then it only hovers).
    pub fn drag(self: *Workbench, ray: Ray) Error!void {
        if (!self.dragging) return self.hoverAt(ray);
        const e = &self.editor;
        self.view_dir = ray.direction;
        switch (self.tool) {
            .select => if (e.raycast(ray.origin, ray.direction)) |h| {
                self.hover = h.point;
                const reach = self.options.radius * self.span();
                if (self.options.select_mode == .face) e.selectFacesInSphere(h.point, reach, true) else e.selectSphere(h.point, reach, true);
            },
            .transform => try self.dragGizmo(ray),
            .lattice => if (self.lattice_point) |i| {
                const point = planeHit(ray, self.lattice_start, self.plane_normal) orelse return;
                try e.latticeSet(i, sub(point, e.latticeGrid(i)));
            },
            .grab => {
                const point = planeHit(ray, self.anchor, self.plane_normal) orelse return;
                try e.move(sub(point, self.anchor));
                self.anchor = point;
            },
            .draw, .inflate, .smooth, .paint, .pen, .weight => if (e.raycast(ray.origin, ray.direction)) |h| {
                self.hover = h.point;
                try self.dab(h.point);
            },
            .gradient => self.gradient_end = planeHit(ray, self.anchor, self.plane_normal) orelse return,
            .island, .sample => {},
        }
    }

    /// The pointer came up: the drag becomes one undo step. Safe to call when nothing is held.
    pub fn release(self: *Workbench) Error!void {
        const was_gradient = self.dragging and self.tool == .gradient;
        self.dragging = false;
        self.lattice_point = null;
        self.editor.latticeEnd();
        if (was_gradient) {
            self.beginStroke();
            self.applyGradient() catch |err| {
                self.endStroke() catch {};
                return err;
            };
        }
        try self.endStroke();
    }

    /// A button or a key. Any drag in progress is closed first.
    pub fn run(self: *Workbench, command: Command) Error!Report {
        try self.release();
        const e = &self.editor;
        switch (command) {
            .undo => return .{ .stepped = try e.undo() },
            .redo => return .{ .stepped = try e.redo() },
            .select_all => {
                e.clearSelection();
                e.invertSelection();
            },
            .clear_selection => e.clearSelection(),
            .grow_selection => try e.growSelection(),
            .select_linked => try e.selectLinked(),
            .invert_selection => e.invertSelection(),
            .same_color, .same_pen => {
                var it = e.selection.iterator(.{});
                const first = it.next() orelse return .nothing_selected;
                e.selectSimilar(@intCast(first), if (command == .same_pen) .pen else .color, self.options.similar);
            },
            .fill_color, .fill_pen => {
                if (e.selectedCount() == 0) return .nothing_selected;
                e.begin();
                errdefer e.end() catch {};
                if (command == .fill_color) try e.fillSelection(self.options.color) else try e.fillSelectionPen(self.options.pen);
                try e.end();
                return .done;
            },
            .height_ramp, .edge_ramp, .posterize => {
                const ramp = me.Ramp.two(self.options.color2, self.options.color);
                e.begin();
                errdefer e.end() catch {};
                switch (command) {
                    .height_ramp => try e.gradientFill(.height, ramp, self.options.strength),
                    .edge_ramp => try e.gradientFill(.{ .curvature = .{} }, ramp, 1),
                    else => try e.posterize(self.options.bands),
                }
                try e.end();
                return .done;
            },
            .extrude => {
                if (e.selectedFaceCount() == 0) return .nothing_selected;
                const n = try e.extrudeSelectedFaces(extrude_step * self.span());
                // The new cap is selected: hand it straight to the gizmo to pull.
                self.options.gizmo = .move;
                self.tool = .transform;
                return .{ .faces = n };
            },
            .delete_faces => {
                if (e.selectedFaceCount() == 0) return .nothing_selected;
                return .{ .faces = try e.deleteSelectedFaces() };
            },
            .split_edge => {
                try e.splitSelectedEdge();
                return .done;
            },
            .collapse_edge => {
                try e.collapseSelectedEdge();
                return .done;
            },
        }
        return .{ .selected = e.selectedCount() };
    }

    /// Copies the selected faces out as a model of their own (the caller owns it) and removes
    /// them here, as one undo step. `pivot`, when given, receives where the part's centre was.
    pub fn tearOff(self: *Workbench, allocator: std.mem.Allocator, pivot: ?*V) Error!Model {
        try self.release();
        const e = &self.editor;
        const part = try e.extract(allocator, pivot);
        errdefer part.deinit(allocator);
        e.begin();
        errdefer e.end() catch {};
        _ = try e.separate();
        try e.end();
        return part;
    }

    /// The gizmo handle the ray passes nearest, within the pick distance.
    pub fn pickAxis(self: *const Workbench, ray: Ray) ?u2 {
        const reach = handle_length * self.span();
        var best: ?u2 = null;
        var best_d = handle_pick * self.span();
        for (0..3) |k| {
            const dir = unitAxis(@intCast(k));
            // A handle seen end on cannot be dragged along; leave it to the free drag.
            if (@abs(dot(dir, ray.direction)) > 0.95) continue;
            // The inner quarter of every handle meets at the pivot; pressing there is a free drag.
            const d = raySegmentDistance(ray, me.add(self.pivot, me.scale(dir, reach * 0.25)), me.add(self.pivot, me.scale(dir, reach)));
            if (d < best_d) {
                best_d = d;
                best = @intCast(k);
            }
        }
        return best;
    }

    fn selectHit(self: *Workbench, h: me.Hit) void {
        const e = &self.editor;
        switch (self.options.select_mode) {
            .vertex => e.selectVertex(h.vertex, true),
            .face => e.selectFace(h.triangle, true),
            .edge => for (e.nearestEdge(h.triangle, h.point)) |v| e.selectVertex(v, true),
        }
    }

    fn dragGizmo(self: *Workbench, ray: Ray) Error!void {
        const e = &self.editor;
        switch (self.options.gizmo) {
            .move => if (self.axis) |k| {
                const param = closestOnLine(self.pivot, unitAxis(k), ray);
                try e.move(me.scale(unitAxis(k), param - self.last_param));
                self.last_param = param;
            } else {
                const point = planeHit(ray, self.anchor, self.plane_normal) orelse return;
                try e.move(sub(point, self.anchor));
                self.anchor = point;
            },
            .rotate => {
                const n = if (self.axis) |k| unitAxis(k) else self.plane_normal;
                const v = sub(planeHit(ray, self.pivot, n) orelse return, self.pivot);
                const angle = std.math.atan2(dot(cross(self.start_vec, v), n), dot(self.start_vec, v));
                try e.rotate(self.pivot, n, angle - self.last_angle);
                self.last_angle = angle;
            },
            .scale => {
                const p = planeHit(ray, self.pivot, self.plane_normal) orelse return;
                const start = @sqrt(dot(self.start_vec, self.start_vec));
                if (start < 1e-6) return;
                const factor = std.math.clamp(@sqrt(dot(sub(p, self.pivot), sub(p, self.pivot))) / start, 0.05, 20);
                const ratio = factor / self.last_factor;
                var f: V = .{ ratio, ratio, ratio };
                if (self.axis) |k| f = .{ if (k == 0) ratio else 1, if (k == 1) ratio else 1, if (k == 2) ratio else 1 };
                try e.scaleBy(self.pivot, f);
                self.last_factor = factor;
            },
        }
    }

    fn dab(self: *Workbench, center: V) Error!void {
        const e = &self.editor;
        const o = self.options;
        const facing: ?V = if (o.backface) self.view_dir else null;
        const radius = o.radius * self.span();
        if (self.tool == .weight) {
            return e.dabWeight(o.weight_joint, o.weight_twin, o.weight_op, 1, .{
                .center = center,
                .radius = radius,
                .strength = o.strength * 0.5,
                .hardness = o.hardness,
                .mirror = o.mirror,
                .masked = o.masked,
                .facing = facing,
            });
        }
        const brush: me.Brush = switch (self.tool) {
            .draw => .draw,
            .inflate => .inflate,
            .smooth => .smooth,
            .paint => .paint,
            .pen => .pen,
            else => return,
        };
        try e.dab(brush, .{
            .center = center,
            .radius = radius,
            // Shape brushes take small steps a dab; colour blends by the strength; a pen is whole.
            .strength = switch (brush) {
                .paint => o.strength,
                .pen => 1,
                else => o.strength * 0.25,
            },
            .color = o.color,
            .pen = o.pen,
            .masked = o.masked,
            .hardness = if (brush == .paint) o.hardness else 0,
            .blend = o.blend,
            .mirror = o.mirror,
            .facing = facing,
        });
    }

    fn applyGradient(self: *Workbench) Error!void {
        const along = sub(self.gradient_end, self.anchor);
        const length = @sqrt(dot(along, along));
        if (length < 1e-4 * self.span()) return;
        const ramp = me.Ramp.two(self.options.color2, self.options.color);
        const gradient: me.Gradient = if (self.options.radial)
            .{ .radial = .{ .center = self.anchor, .radius = length } }
        else
            .{ .linear = .{ .from = self.anchor, .to = self.gradient_end } };
        try self.editor.gradientFill(gradient, ramp, self.options.strength);
    }

    fn beginStroke(self: *Workbench) void {
        if (self.stroke_open) return;
        self.editor.begin();
        self.stroke_open = true;
    }

    fn endStroke(self: *Workbench) Error!void {
        if (!self.stroke_open) return;
        self.stroke_open = false;
        try self.editor.end();
    }

    /// Drops a drag that could not start, keeping whatever it had already changed undoable.
    fn abandon(self: *Workbench) void {
        self.dragging = false;
        self.lattice_point = null;
        self.editor.latticeEnd();
        self.endStroke() catch {};
    }
};

fn unitAxis(k: u2) V {
    return .{ if (k == 0) 1 else 0, if (k == 1) 1 else 0, if (k == 2) 1 else 0 };
}

fn sub(a: V, b: V) V {
    return .{ a[0] - b[0], a[1] - b[1], a[2] - b[2] };
}

fn dot(a: V, b: V) f32 {
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}

fn cross(a: V, b: V) V {
    return .{ a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0] };
}

fn normalize(a: V) V {
    const l = @sqrt(dot(a, a));
    return if (l > 1e-12) me.scale(a, 1 / l) else a;
}

/// Where the ray meets the plane through `point`, or null when it runs along the plane.
fn planeHit(ray: Ray, point: V, normal: V) ?V {
    const denom = dot(ray.direction, normal);
    if (@abs(denom) < 1e-6) return null;
    return me.add(ray.origin, me.scale(ray.direction, dot(sub(point, ray.origin), normal) / denom));
}

/// How far along the line `origin + s * dir` its nearest point to the ray lies.
fn closestOnLine(origin: V, dir: V, ray: Ray) f32 {
    const w = sub(origin, ray.origin);
    const b = dot(dir, ray.direction);
    const denom = 1 - b * b;
    if (@abs(denom) < 1e-6) return 0;
    return (b * dot(ray.direction, w) - dot(dir, w)) / denom;
}

/// Distance from `p` to the ray (to its origin when `p` is behind it).
fn pointRayDistance(ray: Ray, p: V) f32 {
    const t = @max(0, dot(sub(p, ray.origin), ray.direction));
    const q = sub(p, me.add(ray.origin, me.scale(ray.direction, t)));
    return @sqrt(dot(q, q));
}

fn raySegmentDistance(ray: Ray, a: V, b: V) f32 {
    const ab = sub(b, a);
    const len = @sqrt(dot(ab, ab));
    if (len < 1e-9) return std.math.inf(f32);
    const dir = me.scale(ab, 1 / len);
    const s = std.math.clamp(closestOnLine(a, dir, ray), 0, len);
    return pointRayDistance(ray, me.add(a, me.scale(dir, s)));
}

// ---- Tests -------------------------------------------------------------------------------------

const testing = std.testing;
const Mesh = @import("forge").mesh.Mesh;

/// A ray straight down the z axis toward the model, through (x, y).
fn toward(x: f32, y: f32) Ray {
    return .{ .origin = .{ x, y, 5 }, .direction = .{ 0, 0, -1 } };
}

fn down(x: f32, z: f32) Ray {
    return .{ .origin = .{ x, 5, z }, .direction = .{ 0, -1, 0 } };
}

/// The mesh's reach along an axis as it is now (a model's stored bounds wait for `computeBounds`).
fn highest(model: Model, axis: usize) f32 {
    var top = -std.math.inf(f32);
    for (model.mesh.vertices) |v| top = @max(top, v.position[axis]);
    return top;
}

fn orbModel() !Model {
    return Model.fromMesh(testing.allocator, try Mesh.orb(testing.allocator), .{});
}

test "workbench: a press selects, a drag sweeps the brush, and shift adds" {
    var model = try orbModel();
    defer model.deinit(testing.allocator);
    var bench = try Workbench.init(testing.allocator, &model);
    defer bench.deinit();
    try testing.expectApproxEqAbs(@as(f32, 1), bench.span(), 1e-5);

    const first = try bench.press(toward(0.02, 0.03), false);
    try testing.expect(first.selected >= 1);
    try testing.expect(bench.hover.?[2] > 0.45);
    try testing.expect(bench.ring().?.radius == bench.options.radius);
    // Sweeping a wide brush across the front takes in many more.
    bench.options.radius = 0.2;
    try bench.drag(toward(0.1, 0.05));
    try bench.drag(toward(0.2, 0.05));
    try bench.release();
    const swept = bench.editor.selectedCount();
    try testing.expect(swept >= first.selected + 3);

    // A plain press elsewhere starts again; a shifted one adds.
    const again = try bench.press(toward(-0.25, -0.2), false);
    try bench.release();
    try testing.expect(again.selected < swept);
    const added = try bench.press(toward(0.02, 0.03), true);
    try bench.release();
    try testing.expect(added.selected > again.selected);
    // A press on nothing clears and holds nothing.
    try testing.expectEqual(@as(usize, 0), (try bench.press(toward(3, 3), false)).selected);
    try testing.expect(!bench.dragging and bench.ring() == null);

    // Face mode takes whole triangles; selection never makes an undo step.
    bench.options.select_mode = .face;
    _ = try bench.press(toward(0.02, 0.03), false);
    try bench.release();
    try testing.expectEqual(@as(usize, 1), bench.editor.selectedFaceCount());
    try testing.expect(!bench.editor.canUndo());
}

test "workbench: a handle holds a move to its axis, and the drag is one undo step" {
    var model = try orbModel();
    defer model.deinit(testing.allocator);
    var bench = try Workbench.init(testing.allocator, &model);
    defer bench.deinit();
    bench.options.soft = 0;

    // Pick the vertex nearest the camera on the front of the orb.
    const picked = bench.editor.pick(.{ 0.02, 0.03, 5 }, .{ 0, 0, -1 }, false).?;
    const before = model.mesh.vertices[picked.vertex].position;
    try bench.setTool(.transform);
    const gizmo = bench.handles().?;
    try testing.expect(gizmo.held == null);

    // Press on the y handle, a little above the pivot, and pull up by 0.3.
    const grip = gizmo.pivot[1] + 0.1;
    try testing.expectEqual(Report.none, try bench.press(toward(gizmo.pivot[0], grip), false));
    try testing.expectEqual(@as(?u2, 1), bench.handles().?.held);
    try bench.drag(toward(gizmo.pivot[0] + 0.2, grip + 0.3));
    try bench.release();
    const after = model.mesh.vertices[picked.vertex].position;
    try testing.expectApproxEqAbs(before[0], after[0], 1e-6);
    try testing.expectApproxEqAbs(before[1] + 0.3, after[1], 1e-4);
    try testing.expectApproxEqAbs(before[2], after[2], 1e-6);
    try testing.expect(bench.editor.takeDirty().len > 0);

    try testing.expectEqual(Report{ .stepped = true }, try bench.run(.undo));
    try testing.expectEqual(before, model.mesh.vertices[picked.vertex].position);
    try testing.expectEqual(Report{ .stepped = false }, try bench.run(.undo));
    try testing.expectEqual(Report{ .stepped = true }, try bench.run(.redo));
    try testing.expectApproxEqAbs(before[1] + 0.3, model.mesh.vertices[picked.vertex].position[1], 1e-4);
}

test "workbench: free move, turn and scale follow the pointer across the view plane" {
    var model = try orbModel();
    defer model.deinit(testing.allocator);
    var bench = try Workbench.init(testing.allocator, &model);
    defer bench.deinit();
    bench.options.soft = 0;
    _ = try bench.run(.select_all);
    try bench.setTool(.transform);

    // Free move: away from every handle, the whole orb follows the pointer in x and y.
    _ = try bench.press(toward(0.3, -0.3), false);
    try testing.expect(bench.axis == null);
    try bench.drag(toward(0.5, -0.1));
    try bench.release();
    try testing.expectApproxEqAbs(@as(f32, 0.7), highest(model, 0), 1e-3);
    try testing.expectApproxEqAbs(@as(f32, 0.7), highest(model, 1), 1e-3);
    try testing.expectApproxEqAbs(@as(f32, 0.5), highest(model, 2), 1e-3);
    _ = try bench.run(.undo);

    // Scale: twice as far from the pivot doubles the orb.
    bench.options.gizmo = .scale;
    const centre = bench.handles().?.pivot;
    _ = try bench.press(toward(0.3, -0.3), false);
    try bench.drag(toward(0.6, -0.6));
    try bench.release();
    const factor = std.math.hypot(0.6 - centre[0], -0.6 - centre[1]) / std.math.hypot(0.3 - centre[0], -0.3 - centre[1]);
    try testing.expect(factor > 1.9 and factor < 2.1);
    try testing.expectApproxEqAbs(centre[1] + factor * (0.5 - centre[1]), highest(model, 1), 2e-3);
    try testing.expectApproxEqAbs(centre[2] + factor * (0.5 - centre[2]), highest(model, 2), 2e-3);
    _ = try bench.run(.undo);

    // Turn: a quarter turn round the view axis sends the top to the side and keeps the size.
    bench.options.gizmo = .rotate;
    var top: u32 = 0;
    for (model.mesh.vertices, 0..) |v, i| if (v.position[1] > model.mesh.vertices[top].position[1]) {
        top = @intCast(i);
    };
    _ = try bench.press(toward(0.3, 0), false);
    try bench.drag(toward(0, 0.3));
    try bench.release();
    try testing.expect(bench.axis == null);
    // The pointer went from due east of the pivot to north-north-west of it: a little over a
    // quarter turn, which carries the top of the orb over to the west and keeps the orb's size.
    try testing.expect(bench.last_angle > 1.5 and bench.last_angle < 1.7);
    const turned = sub(model.mesh.vertices[top].position, centre);
    try testing.expectApproxEqAbs(-0.5 * @sin(bench.last_angle), turned[0], 0.02);
    try testing.expectApproxEqAbs(@as(f32, 0.5), std.math.hypot(turned[0], turned[1]), 1e-3);
    try testing.expectApproxEqAbs(@as(f32, 0.5), highest(model, 2), 1e-3);
}

test "workbench: sculpt and paint brushes change what is under them, mirrored when asked" {
    var model = try orbModel();
    defer model.deinit(testing.allocator);
    var bench = try Workbench.init(testing.allocator, &model);
    defer bench.deinit();
    bench.options.radius = 0.2;
    bench.options.strength = 1;

    // Inflate the right side, seen from the front.
    try bench.setTool(.inflate);
    _ = try bench.press(toward(0.3, 0), false);
    try bench.drag(toward(0.32, 0.02));
    try bench.release();
    var puffed: usize = 0;
    for (model.mesh.vertices) |v| {
        const r = @sqrt(dot(v.position, v.position));
        if (r > 0.505) puffed += 1;
        // Only the front right swelled; nothing sank, and the back and the left are as they were.
        try testing.expect(r > 0.4999);
        if (v.position[2] < 0 or v.position[0] < 0) try testing.expectApproxEqAbs(@as(f32, 0.5), r, 1e-5);
    }
    try testing.expect(puffed > 0);
    _ = try bench.run(.undo);
    for (model.mesh.vertices) |v| try testing.expectApproxEqAbs(@as(f32, 0.5), @sqrt(dot(v.position, v.position)), 1e-5);

    // Paint the right side red with the mirror on: the left side turns red too.
    try bench.setTool(.paint);
    bench.options.mirror = true;
    bench.options.color = .{ 1, 0, 0 };
    _ = try bench.press(toward(0.3, 0), false);
    try bench.release();
    var right: usize = 0;
    var left: usize = 0;
    for (model.mesh.vertices) |v| if (v.color[1] < 0.5) {
        if (v.position[0] > 0.1) right += 1;
        if (v.position[0] < -0.1) left += 1;
        try testing.expect(v.position[2] > 0);
    };
    try testing.expect(right > 0 and right == left);

    // The sample tool picks the red back up after the brush colour has changed.
    bench.options.color = .{ 0, 0, 1 };
    try bench.setTool(.sample);
    const got = try bench.press(toward(0.3, 0), false);
    try testing.expect(got.sampled.color[0] > 0.99 and got.sampled.color[2] < 0.9);
    try testing.expectEqual(got.sampled.color, bench.options.color);
    try testing.expect(!bench.dragging);

    // A pen stroke gives the model pens; one undo takes the stroke back.
    try bench.setTool(.pen);
    bench.options.pen = 5;
    _ = try bench.press(toward(0, 0), false);
    try bench.release();
    const centre = bench.editor.raycast(.{ 0, 0, 5 }, .{ 0, 0, -1 }).?.vertex;
    try testing.expectEqual(@as(u8, 5), bench.editor.penOf(centre));
    _ = try bench.run(.undo);
    try testing.expectEqual(@as(u8, 0), bench.editor.penOf(centre));
}

test "workbench: grab pulls the surface, a gradient runs along its drag, a lattice bends the lot" {
    var model = try orbModel();
    defer model.deinit(testing.allocator);
    var bench = try Workbench.init(testing.allocator, &model);
    defer bench.deinit();

    try bench.setTool(.grab);
    bench.options.radius = 0.3;
    _ = try bench.press(down(0.02, 0.03), false);
    try testing.expect(bench.dragging);
    // Seen from above, the pointer slides the crown sideways across the view plane.
    try bench.drag(down(0.22, 0.03));
    try bench.release();
    try testing.expectApproxEqAbs(@as(f32, 0.5), highest(model, 1), 1e-4);
    var crown: V = .{ 0, -1, 0 };
    for (model.mesh.vertices) |v| if (v.position[1] > crown[1]) {
        crown = v.position;
    };
    // The crown sits just off the brush's centre, so it follows nearly all the way.
    try testing.expect(crown[0] > 0.17 and crown[0] <= 0.2001);
    _ = try bench.run(.undo);

    // A gradient dragged from the bottom of the front to the top: second colour to first.
    try bench.setTool(.gradient);
    bench.options.strength = 1;
    bench.options.color = .{ 1, 1, 1 };
    bench.options.color2 = .{ 0, 0, 0 };
    _ = try bench.press(toward(0, -0.45), false);
    try bench.drag(toward(0, 0.45));
    try testing.expect(!bench.editor.canUndo());
    try bench.release();
    try testing.expect(bench.editor.canUndo());
    for (model.mesh.vertices) |v| {
        if (v.position[1] > 0.47) try testing.expect(v.color[0] > 0.95);
        if (v.position[1] < -0.47) try testing.expect(v.color[0] < 0.05);
        if (@abs(v.position[1]) < 0.01) try testing.expectApproxEqAbs(@as(f32, 0.5), v.color[0], 0.1);
    }
    // A press that misses the mesh, or a drag that goes nowhere, fills nothing.
    try testing.expectEqual(Report.none, try bench.press(toward(3, 3), false));
    try bench.release();
    _ = try bench.press(toward(0, 0), false);
    try bench.release();
    _ = try bench.run(.undo);
    try testing.expect(!bench.editor.canUndo());

    // The lattice's top-centre control point, pulled up, raises the crown and not the base.
    try bench.setTool(.lattice);
    _ = try bench.press(toward(0, 0.5), false);
    try testing.expect(bench.lattice_point != null);
    try bench.drag(toward(0, 0.8));
    try bench.release();
    try testing.expect(highest(model, 1) > 0.52);
    var lowest: f32 = 0;
    for (model.mesh.vertices) |v| lowest = @min(lowest, v.position[1]);
    try testing.expectApproxEqAbs(@as(f32, -0.5), lowest, 1e-4);
    // Pressing away from every control point holds nothing and records nothing.
    _ = try bench.run(.undo);
    _ = try bench.press(toward(2, 2), false);
    try testing.expect(!bench.dragging and !bench.stroke_open);
}

test "workbench: commands fill, extrude and hand over to the gizmo, and a piece is torn off whole" {
    const allocator = testing.allocator;
    const asset = @import("forge_asset");
    const orb = try Mesh.orb(allocator);
    defer orb.deinit(allocator);
    const cube = try Mesh.cube(allocator);
    defer cube.deinit(allocator);
    var model = try asset.assemble(allocator, &.{
        .{ .mesh = orb, .material = .named("ball", .{ 1, 1, 1, 1 }) },
        .{ .mesh = cube, .material = .named("box", .{ 1, 1, 1, 1 }), .place = asset.placed(.{ 3, 0, 0 }, 0, .{ 1, 1, 1 }) },
    });
    defer model.deinit(allocator);
    var bench = try Workbench.init(allocator, &model);
    defer bench.deinit();

    // Nothing selected: the commands that need a selection say so and record nothing.
    try testing.expectEqual(Report.nothing_selected, try bench.run(.fill_color));
    try testing.expectEqual(Report.nothing_selected, try bench.run(.extrude));
    try testing.expectEqual(Report.nothing_selected, try bench.run(.same_color));
    try testing.expect(!bench.editor.canUndo());

    // The island tool takes the whole orb and none of the cube.
    try bench.setTool(.island);
    const piece = try bench.press(toward(0.02, 0.03), false);
    try testing.expectEqual(orb.vertices.len, piece.selected);
    bench.options.color = .{ 0, 1, 0 };
    try testing.expectEqual(Report.done, try bench.run(.fill_color));
    try testing.expectEqual([3]f32{ 0, 1, 0 }, model.mesh.vertices[0].color);
    try testing.expectEqual([3]f32{ 1, 1, 1 }, model.mesh.vertices[model.mesh.vertices.len - 1].color);
    // Everything coloured like it is the orb again, from a single vertex.
    _ = try bench.run(.clear_selection);
    bench.editor.selectVertex(0, true);
    try testing.expectEqual(Report{ .selected = orb.vertices.len }, try bench.run(.same_color));

    // Tear the orb off: it comes back as its own model, centred, and the cube stays behind.
    var pivot: V = undefined;
    const part = try bench.tearOff(allocator, &pivot);
    defer part.deinit(allocator);
    try testing.expectEqual(orb.indices.len, part.mesh.indices.len);
    try testing.expectApproxEqAbs(@as(f32, 0.5), part.bounds_max[1], 1e-4);
    const bytes = try part.encode(allocator);
    defer allocator.free(bytes);
    try testing.expect(bench.editor.raycast(.{ 0.02, 0.03, 5 }, .{ 0, 0, -1 }) == null);
    try testing.expectEqual(Report{ .stepped = true }, try bench.run(.undo));
    try testing.expect(bench.editor.raycast(.{ 0.02, 0.03, 5 }, .{ 0, 0, -1 }) != null);

    // Extrude one face of the cube: the tool becomes the gizmo, ready to pull the new cap.
    try bench.setTool(.select);
    bench.options.select_mode = .face;
    _ = try bench.press(toward(3.1, 0.2), false);
    const triangles = model.mesh.indices.len / 3;
    const extruded = try bench.run(.extrude);
    try testing.expectEqual(@as(usize, 1), extruded.faces);
    try testing.expect(model.mesh.indices.len / 3 > triangles);
    try testing.expectEqual(Tool.transform, bench.tool);
    try testing.expect(bench.handles() != null);
    _ = try bench.run(.undo);
    try testing.expectEqual(triangles, model.mesh.indices.len / 3);
}

test "workbench: the weight tool reports a model with no bone to paint, and a placement brings rays home" {
    var model = try orbModel();
    defer model.deinit(testing.allocator);
    var bench = try Workbench.init(testing.allocator, &model);
    defer bench.deinit();
    try bench.setTool(.weight);
    try testing.expectEqual(Report.no_bone, try bench.press(toward(0, 0), false));
    try testing.expect(!bench.dragging and !bench.stroke_open);

    // The model stands at (10, 0, 4), turned a quarter turn and doubled in size.
    const place: Placement = .{ .base = .{ 10, 0, 4 }, .yaw = std.math.pi / 2.0, .scale = 2 };
    const there = place.toWorld(.{ 0, 0.5, 0.25 });
    try testing.expectApproxEqAbs(@as(f32, 10.5), there[0], 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 1), there[1], 1e-5);
    const back = place.point(there);
    for (back, [3]f32{ 0, 0.5, 0.25 }) |got, want| try testing.expectApproxEqAbs(want, got, 1e-5);
    // A world ray dropped onto where the model stands lands on its crown.
    const ray = place.ray(.{ .origin = .{ 10, 9, 4 }, .direction = .{ 0, -1, 0 } });
    bench.hoverAt(ray);
    try testing.expectApproxEqAbs(@as(f32, 0.5), bench.hover.?[1], 1e-3);
}
