//! Forge Recipe: a model written down as steps, as its own module (`@import("forge_recipe")`).
//! A recipe is plain text, one step a line. The first steps place parts (stock solids and baked
//! fields, each with a material, a tint and a cel pen); the rest edit the assembled model with
//! the mesh editor's own operations (select, move, turn, scale, sculpt, paint, extrude). `run`
//! turns the text into a `Model`, so a model can be made, kept in a repository, compared between
//! versions and rebuilt with no window open.
//!
//!     # a lamp post
//!     set height 3
//!     material steel 0.55 0.58 0.65
//!     size 0.2 $height 0.2
//!     solid drum
//!     material glass 1 0.9 0.6
//!     at 0 $height 0
//!     size 0.6
//!     solid orb
//!     select sphere 0 $height 0 0.4
//!     color 1 0.8 0.3
//!     paint
//!
//! `set` names a number and `$name` uses it. A caller's `Setting`s win over the recipe's own
//! `set` lines, so one recipe makes a family of models. `#` starts a comment. `steps` at the end
//! of this file lists every step; a line that is not one of them fails with its line number.
//! The module reads no file: a caller hands it the text and saves the model it returns.
const std = @import("std");
const forge = @import("forge");
const field = @import("forge_field");
const asset = @import("forge_asset");
const edit = @import("forge_edit");

const Mesh = forge.mesh.Mesh;
const Model = asset.Model;
const V = [3]f32;

/// A named number handed in from outside the recipe.
pub const Setting = struct { name: []const u8, value: f32 };

pub const Problem = enum {
    none,
    /// The line's first word is not a step.
    unknown_step,
    /// A step needs more values than the line has.
    missing_value,
    /// The line has words left over.
    extra_value,
    /// A value is not a number, or not a finite one.
    bad_number,
    /// A number is outside what the step accepts (a negative radius, a pen past the last).
    out_of_range,
    /// `$name` was never set.
    unknown_variable,
    /// More than `max_variables` names.
    too_many_variables,
    /// No solid, field shape, selection or ramp has that name.
    unknown_name,
    /// A part was placed after editing began.
    part_after_edit,
    /// The recipe places no part.
    nothing_made,
    /// The parts could not be one model (too many materials, too many vertices, a flat size).
    cannot_assemble,
    /// The step needs selected faces and there are none.
    nothing_selected,
    /// The editor refused the step.
    refused,
};

/// Where and why a recipe stopped. Lines count from one.
pub const Diagnostic = struct { line: usize = 0, problem: Problem = .none };

pub const Error = error{ OutOfMemory, Invalid };

pub const max_variables = 32;
/// The most cells a `cells` step may ask for along each axis.
pub const max_cells = 96;

/// The step list, for a tool's help text.
pub const steps =
    \\set NAME N                     name a number; $NAME uses it
    \\material NAME R G B [A]        the material of the parts that follow
    \\tint R G B                     multiplies the colour of the parts that follow
    \\pen N                          the cel pen of the parts that follow
    \\at X Y Z                       where the next parts stand
    \\turn DEGREES                   their turn about y
    \\size S | size X Y Z            their size
    \\cells N                        how finely fields are baked (default 24)
    \\solid NAME                     cube block quarterPipe wheel tube orb drum spike vegetation
    \\field torus MAJOR MINOR        a baked ring
    \\field superellipsoid X Y Z E   a baked solid from ball (E 2) toward box (E 8 and up, even)
    \\field heart                    a baked heart
    \\select all|none|invert|grow|linked
    \\select sphere X Y Z R          replace the selection (add ... adds to it)
    \\select box X0 Y0 Z0 X1 Y1 Z1
    \\soft R                         how far move, rotate and scale fade out round the selection
    \\move X Y Z                     the selection, or everything when nothing is selected
    \\rotate AX AY AZ DEGREES        about the selection's centre
    \\scale S | scale X Y Z          about the selection's centre
    \\mirror on|off                  repeat dabs across the model's centre plane
    \\dab draw|inflate|smooth X Y Z RADIUS STRENGTH [TIMES]
    \\color R G B                    the colour paint and ramps end on
    \\color2 R G B                   the colour ramps start from
    \\paint                          fill the selection, or everything
    \\ink N                          give the selection, or everything, cel pen N
    \\ramp height | ramp edges | ramp linear X0 Y0 Z0 X1 Y1 Z1 | ramp radial X Y Z R
    \\posterize N                    snap colours to N steps
    \\extrude D                      lift the selected faces by D
    \\delete                         remove the selected faces
;

const solids = [_][]const u8{ "cube", "block", "quarterPipe", "wheel", "tube", "orb", "drum", "spike", "vegetation" };

const Words = std.mem.TokenIterator(u8, .any);

const Runner = struct {
    allocator: std.mem.Allocator,
    overrides: []const Setting,
    names: [max_variables][]const u8 = undefined,
    values: [max_variables]f32 = undefined,
    variable_count: usize = 0,
    problem: Problem = .none,

    // Parts.
    meshes: std.ArrayList(Mesh) = .empty,
    parts: std.ArrayList(asset.Part) = .empty,
    material: Model.Material = .{},
    tint: V = .{ 1, 1, 1 },
    pen: u8 = 0,
    at: V = .{ 0, 0, 0 },
    turn: f32 = 0,
    size: V = .{ 1, 1, 1 },
    cells: usize = 24,

    // Editing.
    model: ?Model = null,
    editor: ?edit.Editor = null,
    soft: f32 = 0,
    mirror: bool = false,
    color: V = .{ 1, 1, 1 },
    color2: V = .{ 0, 0, 0 },

    fn deinit(self: *Runner) void {
        if (self.editor) |*e| e.deinit();
        if (self.model) |m| m.deinit(self.allocator);
        for (self.meshes.items) |m| m.deinit(self.allocator);
        self.meshes.deinit(self.allocator);
        self.parts.deinit(self.allocator);
    }

    fn fail(self: *Runner, problem: Problem) Error {
        self.problem = problem;
        return error.Invalid;
    }

    fn lookup(self: *const Runner, name: []const u8) ?f32 {
        for (self.overrides) |o| if (std.mem.eql(u8, o.name, name)) return o.value;
        for (self.names[0..self.variable_count], self.values[0..self.variable_count]) |n, v| if (std.mem.eql(u8, n, name)) return v;
        return null;
    }

    fn number(self: *Runner, words: *Words) Error!f32 {
        const word = words.next() orelse return self.fail(.missing_value);
        if (word[0] == '$') return self.lookup(word[1..]) orelse self.fail(.unknown_variable);
        const value = std.fmt.parseFloat(f32, word) catch return self.fail(.bad_number);
        if (!std.math.isFinite(value)) return self.fail(.bad_number);
        return value;
    }

    fn triple(self: *Runner, words: *Words) Error!V {
        return .{ try self.number(words), try self.number(words), try self.number(words) };
    }

    /// One number for all three axes, or three.
    fn oneOrThree(self: *Runner, words: *Words) Error!V {
        const first = try self.number(words);
        if (words.peek() == null) return .{ first, first, first };
        return .{ first, try self.number(words), try self.number(words) };
    }

    fn whole(self: *Runner, words: *Words, lo: f32, hi: f32) Error!usize {
        const value = try self.number(words);
        if (value < lo or value > hi or value != @floor(value)) return self.fail(.out_of_range);
        return @intFromFloat(value);
    }

    fn positive(self: *Runner, words: *Words) Error!f32 {
        const value = try self.number(words);
        if (value <= 0) return self.fail(.out_of_range);
        return value;
    }

    fn colour(self: *Runner, words: *Words) Error!V {
        const c = try self.triple(words);
        for (c) |x| if (x < 0 or x > 1) return self.fail(.out_of_range);
        return c;
    }

    fn nextWord(self: *Runner, words: *Words) Error![]const u8 {
        return words.next() orelse self.fail(.missing_value);
    }

    // ---- Parts -----------------------------------------------------------------------------

    fn addPart(self: *Runner, made: Mesh) Error!void {
        {
            errdefer made.deinit(self.allocator);
            try self.meshes.append(self.allocator, made);
        }
        try self.parts.append(self.allocator, .{
            .mesh = made,
            .place = asset.placed(self.at, std.math.degreesToRadians(self.turn), self.size),
            .material = self.material,
            .tint = self.tint,
            .pen = self.pen,
        });
    }

    fn solid(self: *Runner, name: []const u8) Error!void {
        inline for (solids) |known| if (std.mem.eql(u8, name, known)) {
            return self.addPart(try @field(Mesh, known)(self.allocator));
        };
        return self.fail(.unknown_name);
    }

    fn bake(self: *Runner, shape: anytype, reach: V) Error!void {
        const box: field.Box = .{ .min = .{ -reach[0], -reach[1], -reach[2] }, .max = reach };
        const made = field.bake(self.allocator, shape, box, .{ .cells = @splat(self.cells) }) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return self.fail(.cannot_assemble),
        };
        if (made.indices.len == 0) {
            made.deinit(self.allocator);
            return self.fail(.cannot_assemble);
        }
        try self.addPart(made);
    }

    fn fieldStep(self: *Runner, words: *Words) Error!void {
        const name = try self.nextWord(words);
        if (std.mem.eql(u8, name, "torus")) {
            const major = try self.positive(words);
            const minor = try self.positive(words);
            if (minor >= major) return self.fail(.out_of_range);
            const wide = (major + minor) * 1.15;
            try self.bake(field.Torus{ .major = major, .minor = minor }, .{ wide, minor * 1.5, wide });
        } else if (std.mem.eql(u8, name, "superellipsoid")) {
            const radii: V = .{ try self.positive(words), try self.positive(words), try self.positive(words) };
            const exponent = try self.whole(words, 2, 32);
            if (exponent % 2 != 0) return self.fail(.out_of_range);
            try self.bake(field.Superellipsoid{ .radii = radii, .exponent = @intCast(exponent) }, .{ radii[0] * 1.15, radii[1] * 1.15, radii[2] * 1.15 });
        } else if (std.mem.eql(u8, name, "heart")) {
            try self.bake(field.Heart{}, .{ 1.5, 1.5, 0.9 });
        } else return self.fail(.unknown_name);
    }

    // ---- Editing ---------------------------------------------------------------------------

    /// The editor, assembling the parts into a model the first time an edit step asks for it.
    fn editing(self: *Runner) Error!*edit.Editor {
        if (self.editor == null) {
            if (self.parts.items.len == 0) return self.fail(.nothing_made);
            self.model = asset.assemble(self.allocator, self.parts.items) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return self.fail(.cannot_assemble),
            };
            self.editor = try self.guard(edit.Editor.init(self.allocator, &self.model.?));
        }
        return &self.editor.?;
    }

    /// An editor error as a recipe problem.
    fn guard(self: *Runner, result: anytype) Error!@typeInfo(@TypeOf(result)).error_union.payload {
        return result catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.EmptySelection => self.fail(.nothing_selected),
            error.InvalidMesh => self.fail(.refused),
        };
    }

    /// Runs `body` as one undo step over the selection, or over everything when nothing is
    /// selected (the selection is then left empty again).
    fn stroke(self: *Runner, context: anytype, comptime body: fn (@TypeOf(context), *Runner, *edit.Editor) Error!void) Error!void {
        const e = try self.editing();
        const everything = e.selectedCount() == 0;
        if (everything) e.invertSelection();
        defer if (everything) e.clearSelection();
        e.begin();
        body(context, self, e) catch |err| {
            e.end() catch {};
            return err;
        };
        try self.guard(e.end());
    }

    fn selectStep(self: *Runner, words: *Words, replace: bool) Error!void {
        const e = try self.editing();
        const what = try self.nextWord(words);
        if (std.mem.eql(u8, what, "sphere")) {
            const center = try self.triple(words);
            const radius = try self.positive(words);
            if (replace) e.clearSelection();
            e.selectSphere(center, radius, true);
        } else if (std.mem.eql(u8, what, "box")) {
            const a = try self.triple(words);
            const b = try self.triple(words);
            if (replace) e.clearSelection();
            for (e.model.mesh.vertices, 0..) |v, i| {
                var inside = true;
                for (v.position, a, b) |p, lo, hi| inside = inside and p >= @min(lo, hi) and p <= @max(lo, hi);
                if (inside) e.selectVertex(@intCast(i), true);
            }
        } else if (!replace) {
            return self.fail(.unknown_name);
        } else if (std.mem.eql(u8, what, "all")) {
            e.clearSelection();
            e.invertSelection();
        } else if (std.mem.eql(u8, what, "none")) {
            e.clearSelection();
        } else if (std.mem.eql(u8, what, "invert")) {
            e.invertSelection();
        } else if (std.mem.eql(u8, what, "grow")) {
            try self.guard(e.growSelection());
        } else if (std.mem.eql(u8, what, "linked")) {
            try self.guard(e.selectLinked());
        } else return self.fail(.unknown_name);
    }

    const Transform = union(enum) { move: V, rotate: struct { axis: V, angle: f32 }, scale: V };

    fn transform(how: Transform, self: *Runner, e: *edit.Editor) Error!void {
        try self.guard(e.prepareSoft(self.soft));
        const center = e.selectionBounds().?.center;
        try self.guard(switch (how) {
            .move => |delta| e.move(delta),
            .rotate => |r| e.rotate(center, r.axis, r.angle),
            .scale => |factor| e.scaleBy(center, factor),
        });
    }

    const Fill = union(enum) { paint, ink: u8, ramp: edit.Gradient, posterize: u8 };

    fn fill(how: Fill, self: *Runner, e: *edit.Editor) Error!void {
        try self.guard(switch (how) {
            .paint => e.fillSelection(self.color),
            .ink => |pen| e.fillSelectionPen(pen),
            .ramp => |gradient| e.gradientFill(gradient, edit.Ramp.two(self.color2, self.color), 1),
            .posterize => |levels| e.posterize(levels),
        });
    }

    fn rampStep(self: *Runner, words: *Words) Error!edit.Gradient {
        const what = try self.nextWord(words);
        if (std.mem.eql(u8, what, "height")) return .height;
        if (std.mem.eql(u8, what, "edges")) return .{ .curvature = .{} };
        if (std.mem.eql(u8, what, "linear")) return .{ .linear = .{ .from = try self.triple(words), .to = try self.triple(words) } };
        if (std.mem.eql(u8, what, "radial")) return .{ .radial = .{ .center = try self.triple(words), .radius = try self.positive(words) } };
        return self.fail(.unknown_name);
    }

    fn dabStep(self: *Runner, words: *Words) Error!void {
        const name = try self.nextWord(words);
        const brush: edit.Brush = if (std.mem.eql(u8, name, "draw"))
            .draw
        else if (std.mem.eql(u8, name, "inflate"))
            .inflate
        else if (std.mem.eql(u8, name, "smooth"))
            .smooth
        else
            return self.fail(.unknown_name);
        const center = try self.triple(words);
        const radius = try self.positive(words);
        const strength = try self.number(words);
        const times = if (words.peek() != null) try self.whole(words, 1, 1000) else 1;
        const e = try self.editing();
        e.begin();
        for (0..times) |_| e.dab(brush, .{ .center = center, .radius = radius, .strength = strength, .mirror = self.mirror, .masked = e.selectedCount() > 0 }) catch |err| {
            e.end() catch {};
            return self.guard(@as(edit.mesh.Error!void, err));
        };
        try self.guard(e.end());
    }

    // ---- One line --------------------------------------------------------------------------

    fn line(self: *Runner, text: []const u8) Error!void {
        const code = if (std.mem.indexOfScalar(u8, text, '#')) |hash| text[0..hash] else text;
        var words = std.mem.tokenizeAny(u8, code, " \t\r");
        const step = words.next() orelse return;
        const is = struct {
            fn is(a: []const u8, b: []const u8) bool {
                return std.mem.eql(u8, a, b);
            }
        }.is;

        if (is(step, "set")) {
            const name = try self.nextWord(&words);
            const value = try self.number(&words);
            const slot = for (self.names[0..self.variable_count], 0..) |known, i| {
                if (std.mem.eql(u8, known, name)) break i;
            } else self.variable_count;
            if (slot == max_variables) return self.fail(.too_many_variables);
            self.names[slot] = name;
            self.values[slot] = value;
            self.variable_count = @max(self.variable_count, slot + 1);
        } else if (is(step, "material") or is(step, "tint") or is(step, "pen") or is(step, "at") or is(step, "turn") or
            is(step, "size") or is(step, "cells") or is(step, "solid") or is(step, "field"))
        {
            if (self.editor != null) return self.fail(.part_after_edit);
            if (is(step, "material")) {
                const name = try self.nextWord(&words);
                const rgb = try self.colour(&words);
                const alpha = if (words.peek() != null) try self.number(&words) else 1;
                if (name.len > Model.name_len or alpha < 0 or alpha > 1) return self.fail(.out_of_range);
                self.material = .named(name, .{ rgb[0], rgb[1], rgb[2], alpha });
            } else if (is(step, "tint")) {
                self.tint = try self.colour(&words);
            } else if (is(step, "pen")) {
                self.pen = @intCast(try self.whole(&words, 0, Model.max_pens - 1));
            } else if (is(step, "at")) {
                self.at = try self.triple(&words);
            } else if (is(step, "turn")) {
                self.turn = try self.number(&words);
            } else if (is(step, "size")) {
                self.size = try self.oneOrThree(&words);
            } else if (is(step, "cells")) {
                self.cells = try self.whole(&words, 2, max_cells);
            } else if (is(step, "solid")) {
                try self.solid(try self.nextWord(&words));
            } else try self.fieldStep(&words);
        } else if (is(step, "select")) {
            try self.selectStep(&words, true);
        } else if (is(step, "add")) {
            try self.selectStep(&words, false);
        } else if (is(step, "soft")) {
            self.soft = try self.number(&words);
            if (self.soft < 0) return self.fail(.out_of_range);
        } else if (is(step, "move")) {
            try self.stroke(Transform{ .move = try self.triple(&words) }, transform);
        } else if (is(step, "rotate")) {
            const axis = try self.triple(&words);
            if (axis[0] == 0 and axis[1] == 0 and axis[2] == 0) return self.fail(.out_of_range);
            try self.stroke(Transform{ .rotate = .{ .axis = axis, .angle = std.math.degreesToRadians(try self.number(&words)) } }, transform);
        } else if (is(step, "scale")) {
            try self.stroke(Transform{ .scale = try self.oneOrThree(&words) }, transform);
        } else if (is(step, "mirror")) {
            const state = try self.nextWord(&words);
            if (!is(state, "on") and !is(state, "off")) return self.fail(.unknown_name);
            self.mirror = is(state, "on");
        } else if (is(step, "dab")) {
            try self.dabStep(&words);
        } else if (is(step, "color")) {
            self.color = try self.colour(&words);
        } else if (is(step, "color2")) {
            self.color2 = try self.colour(&words);
        } else if (is(step, "paint")) {
            try self.stroke(Fill{ .paint = {} }, fill);
        } else if (is(step, "ink")) {
            try self.stroke(Fill{ .ink = @intCast(try self.whole(&words, 0, Model.max_pens - 1)) }, fill);
        } else if (is(step, "ramp")) {
            try self.stroke(Fill{ .ramp = try self.rampStep(&words) }, fill);
        } else if (is(step, "posterize")) {
            try self.stroke(Fill{ .posterize = @intCast(try self.whole(&words, 2, 64)) }, fill);
        } else if (is(step, "extrude")) {
            const distance = try self.number(&words);
            const e = try self.editing();
            if (e.selectedFaceCount() == 0) return self.fail(.nothing_selected);
            _ = try self.guard(e.extrudeSelectedFaces(distance));
        } else if (is(step, "delete")) {
            const e = try self.editing();
            if (e.selectedFaceCount() == 0) return self.fail(.nothing_selected);
            _ = try self.guard(e.deleteSelectedFaces());
        } else return self.fail(.unknown_step);

        if (words.next() != null) return self.fail(.extra_value);
    }
};

/// Runs `text` and returns the model it makes; the caller owns it. `overrides` replace the
/// recipe's own `set` lines of the same name. When the recipe is wrong the error is `Invalid` and
/// `diagnostic`, if given, says which line and why.
pub fn run(allocator: std.mem.Allocator, text: []const u8, overrides: []const Setting, diagnostic: ?*Diagnostic) Error!Model {
    var runner: Runner = .{ .allocator = allocator, .overrides = overrides };
    defer runner.deinit();
    var line_number: usize = 0;
    errdefer if (diagnostic) |d| {
        d.* = .{ .line = line_number, .problem = runner.problem };
    };
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        line_number += 1;
        try runner.line(line);
    }
    // A recipe of parts alone is assembled here; an edited one already is.
    line_number += 1;
    _ = try runner.editing();
    line_number -= 1;
    runner.editor.?.deinit();
    runner.editor = null;
    var model = runner.model.?;
    runner.model = null;
    model.computeBounds();
    if (diagnostic) |d| d.* = .{};
    return model;
}

// ---- Tests -------------------------------------------------------------------------------------

const testing = std.testing;

/// The example that ships beside this file.
const lamp = @embedFile("examples/lamp.recipe");

test "recipe: parts are placed, assembled and edited, and a setting from outside changes the family" {
    const allocator = testing.allocator;
    const model = try run(allocator, lamp, &.{}, null);
    defer model.deinit(allocator);
    try testing.expectEqual(@as(usize, 2), model.materials.len);
    try testing.expectEqualStrings("steel", std.mem.sliceTo(&model.materials[0].name, 0));
    try testing.expectEqual(@as(f32, 0.5), model.materials[1].base_color[3]);
    // The post stands on the ground and the globe sits on top of it.
    try testing.expectApproxEqAbs(@as(f32, 0), model.bounds_min[1], 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 3.3), model.bounds_max[1], 1e-4);
    // The globe was painted and carries its pen; the post was not and does not.
    const last = model.mesh.vertices.len - 1;
    try testing.expectEqual(V{ 1, 0.8, 0.3 }, model.mesh.vertices[last].color);
    try testing.expectEqual(V{ 1, 1, 1 }, model.mesh.vertices[0].color);
    try testing.expectEqual(@as(u8, 2), model.pens.?[last]);
    try testing.expectEqual(@as(u8, 0), model.pens.?[0]);

    // The same recipe, taller: only the height moved.
    const tall = try run(allocator, lamp, &.{.{ .name = "height", .value = 5 }}, null);
    defer tall.deinit(allocator);
    try testing.expectApproxEqAbs(@as(f32, 5.3), tall.bounds_max[1], 1e-4);
    try testing.expectEqual(model.mesh.vertices.len, tall.mesh.vertices.len);
    try testing.expectEqual(model.bounds_max[0], tall.bounds_max[0]);
    try testing.expectEqual(V{ 1, 0.8, 0.3 }, tall.mesh.vertices[last].color);

    // What a recipe makes is a file the format accepts, and the same text makes the same bytes.
    const bytes = try model.encode(allocator);
    defer allocator.free(bytes);
    const again = try run(allocator, lamp, &.{}, null);
    defer again.deinit(allocator);
    const bytes_again = try again.encode(allocator);
    defer allocator.free(bytes_again);
    try testing.expectEqualSlices(u8, bytes, bytes_again);
    const back = try Model.decode(allocator, bytes);
    defer back.deinit(allocator);
    try testing.expectEqual(model.mesh.indices.len, back.mesh.indices.len);
}

test "recipe: baked fields are parts like any other, and edits reshape and colour them" {
    const allocator = testing.allocator;
    const model = try run(allocator,
        \\cells 20
        \\material rubber 0.9 0.3 0.3
        \\field torus 1 0.3
        \\at 0 1.2 0
        \\field superellipsoid 0.4 0.4 0.4 6
        \\at 3 0 0
        \\field heart
        \\select box -1.4 -0.4 -1.4 1.4 0.4 1.4     # the ring alone
        \\scale 2 1 2
        \\rotate 1 0 0 90
        \\select none
        \\color2 0 0 0.4
        \\color 1 1 1
        \\ramp height
        \\posterize 4
    , &.{}, null);
    defer model.deinit(allocator);
    try testing.expectEqual(@as(usize, 1), model.submeshes.len);
    // The ring was doubled, then stood on edge: it now reaches about 2.6 up and down, and the
    // heart, untouched, still ends near x = 4.3.
    try testing.expect(model.bounds_max[1] > 2.4 and model.bounds_max[1] < 2.8);
    try testing.expect(model.bounds_min[1] < -2.4);
    try testing.expect(model.bounds_max[0] > 4.1 and model.bounds_max[0] < 4.5);
    // The ramp ran bottom to top over everything, in four steps of blue.
    var seen: [4]bool = @splat(false);
    for (model.mesh.vertices) |v| {
        const step = v.color[0] * 3;
        try testing.expectApproxEqAbs(@round(step), step, 1e-3);
        seen[@intFromFloat(@round(step))] = true;
        try testing.expect(v.color[2] >= v.color[0]);
    }
    for (seen) |s| try testing.expect(s);
}

test "recipe: sculpting and face steps run through the editor" {
    const allocator = testing.allocator;
    const plain = try run(allocator, "solid orb", &.{}, null);
    defer plain.deinit(allocator);
    const model = try run(allocator,
        \\solid orb
        \\mirror on
        \\dab inflate 0.354 0 0.354 0.3 0.5 4
        \\soft 0.3
        \\select sphere 0 0.5 0 0.05
        \\move 0 0.4 0
        \\select sphere 0 -0.5 0 0.2
        \\extrude 0.25
    , &.{}, null);
    defer model.deinit(allocator);
    // Both sides puffed out alike, the crown was drawn up with its neighbours following, and the
    // base grew a foot.
    try testing.expect(model.bounds_max[0] > 0.52 and model.bounds_max[2] > 0.52);
    try testing.expectApproxEqAbs(model.bounds_max[0], -model.bounds_min[0], 1e-3);
    try testing.expectApproxEqAbs(@as(f32, -0.5), model.bounds_min[2], 1e-5);
    try testing.expectApproxEqAbs(@as(f32, 0.9), model.bounds_max[1], 1e-4);
    try testing.expect(model.bounds_min[1] < -0.6);
    try testing.expect(model.mesh.indices.len > plain.mesh.indices.len);
    // Deleting the top cap leaves fewer triangles than the orb began with.
    const open = try run(allocator, "solid orb\nselect sphere 0 0.5 0 0.2\ndelete\n", &.{}, null);
    defer open.deinit(allocator);
    try testing.expect(open.mesh.indices.len < plain.mesh.indices.len);
}

test "recipe: a wrong line is named with its number and the reason" {
    const allocator = testing.allocator;
    const cases = [_]struct { text: []const u8, line: usize, problem: Problem }{
        .{ .text = "solid orb\nwobble 3", .line = 2, .problem = .unknown_step },
        .{ .text = "at 1 2", .line = 1, .problem = .missing_value },
        .{ .text = "solid orb extra", .line = 1, .problem = .extra_value },
        .{ .text = "\n\nsize one", .line = 3, .problem = .bad_number },
        .{ .text = "size nan", .line = 1, .problem = .bad_number },
        .{ .text = "size $width\nsolid cube", .line = 1, .problem = .unknown_variable },
        .{ .text = "solid teapot", .line = 1, .problem = .unknown_name },
        .{ .text = "field cone 1 2", .line = 1, .problem = .unknown_name },
        .{ .text = "field torus 0.2 1", .line = 1, .problem = .out_of_range },
        .{ .text = "field superellipsoid 1 1 1 3", .line = 1, .problem = .out_of_range },
        .{ .text = "pen 64", .line = 1, .problem = .out_of_range },
        .{ .text = "tint 2 0 0", .line = 1, .problem = .out_of_range },
        .{ .text = "cells 4096", .line = 1, .problem = .out_of_range },
        .{ .text = "solid orb\nselect all\nsolid cube", .line = 3, .problem = .part_after_edit },
        .{ .text = "# nothing here\n", .line = 3, .problem = .nothing_made },
        .{ .text = "select all", .line = 1, .problem = .nothing_made },
        .{ .text = "size 1 0 1\nsolid cube", .line = 3, .problem = .cannot_assemble },
        .{ .text = "solid orb\nextrude 0.1", .line = 2, .problem = .nothing_selected },
        .{ .text = "solid orb\nadd all", .line = 2, .problem = .unknown_name },
        .{ .text = "solid orb\nrotate 0 0 0 90", .line = 2, .problem = .out_of_range },
        .{ .text = "solid orb\ndab paint 0 0 0 1 1", .line = 2, .problem = .unknown_name },
    };
    for (cases) |case| {
        var diagnostic: Diagnostic = .{};
        try testing.expectError(error.Invalid, run(allocator, case.text, &.{}, &diagnostic));
        errdefer std.debug.print("recipe: {s}\n", .{case.text});
        try testing.expectEqual(case.problem, diagnostic.problem);
        try testing.expectEqual(case.line, diagnostic.line);
    }
    // A recipe that runs leaves the diagnostic clear.
    var diagnostic: Diagnostic = .{ .line = 9, .problem = .refused };
    const model = try run(allocator, "solid cube\r\n", &.{}, &diagnostic);
    defer model.deinit(allocator);
    try testing.expectEqual(Diagnostic{}, diagnostic);

    // More names than the table holds is refused; setting one name again and again is not.
    var text: std.Io.Writer.Allocating = .init(allocator);
    defer text.deinit();
    for (0..max_variables) |i| try text.writer.print("set v{d} 1\nset v{d} 2\n", .{ i, i });
    try text.writer.writeAll("solid cube\n");
    const full = try run(allocator, text.written(), &.{}, null);
    full.deinit(allocator);
    try text.writer.writeAll("set one_more 1\n");
    try testing.expectError(error.Invalid, run(allocator, text.written(), &.{}, &diagnostic));
    try testing.expectEqual(Problem.too_many_variables, diagnostic.problem);
}

test "recipe: running out of memory at any point frees everything" {
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn attempt(allocator: std.mem.Allocator) !void {
            const model = try run(allocator, "material a 1 0 0\nsolid cube\nmaterial b 0 1 0\nat 2 0 0\nsolid spike\nselect all\nmove 0 1 0\nramp height\n", &.{}, null);
            model.deinit(allocator);
        }
    }.attempt, .{});
}
