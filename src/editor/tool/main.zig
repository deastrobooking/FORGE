//! The `forge` command: models made and inspected from a terminal, with no window and no engine.
//!
//!     forge make <recipe> <model.hwmesh> [name=value ...]   run a recipe and save the model
//!     forge info <model.hwmesh>                             what a model file holds
//!     forge steps                                           every step a recipe may use
//!
//! This is the one place in the kit that reads arguments and files. The work is the modules':
//! `forge_recipe` runs the steps and `forge_asset` writes and checks the file, so what this
//! command saves is what the editor saves and an engine loads. Nothing imports this file.
const std = @import("std");
const asset = @import("forge_asset");
const recipe = @import("forge_recipe");

const Model = asset.Model;

const usage =
    \\usage:
    \\  forge make <recipe> <model.hwmesh> [name=value ...]
    \\  forge info <model.hwmesh>
    \\  forge steps
    \\
;

/// The largest file the command will read.
const max_file = 256 << 20;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const io = init.io;
    const gpa = init.gpa;
    const out = std.Io.File.stdout();

    if (args.len == 2 and std.mem.eql(u8, args[1], "steps")) {
        try out.writeStreamingAll(io, recipe.steps ++ "\n");
        return;
    }
    if (args.len == 3 and std.mem.eql(u8, args[1], "info")) {
        const bytes = std.Io.Dir.cwd().readFileAlloc(io, args[2], gpa, .limited(max_file)) catch |err| fatal("cannot read {s}: {s}", .{ args[2], @errorName(err) });
        defer gpa.free(bytes);
        const model = Model.decode(gpa, bytes) catch |err| fatal("{s} is not a model this kit can load: {s}", .{ args[2], @errorName(err) });
        defer model.deinit(gpa);
        const text = try describe(gpa, model);
        defer gpa.free(text);
        try out.writeStreamingAll(io, text);
        return;
    }
    if (args.len >= 4 and std.mem.eql(u8, args[1], "make")) {
        var settings: std.ArrayList(recipe.Setting) = .empty;
        defer settings.deinit(gpa);
        for (args[4..]) |arg| try settings.append(gpa, setting(arg) orelse fatal("{s} is not name=number", .{arg}));
        const text = std.Io.Dir.cwd().readFileAlloc(io, args[2], gpa, .limited(max_file)) catch |err| fatal("cannot read {s}: {s}", .{ args[2], @errorName(err) });
        defer gpa.free(text);

        var diagnostic: recipe.Diagnostic = .{};
        const model = recipe.run(gpa, text, settings.items, &diagnostic) catch |err| switch (err) {
            error.OutOfMemory => return err,
            error.Invalid => fatal("{s}:{d}: {s}", .{ args[2], diagnostic.line, explain(diagnostic.problem) }),
        };
        defer model.deinit(gpa);
        const bytes = try model.encode(gpa);
        defer gpa.free(bytes);
        if (std.fs.path.dirname(args[3])) |parent| try std.Io.Dir.cwd().createDirPath(io, parent);
        std.Io.Dir.cwd().writeFile(io, .{ .sub_path = args[3], .data = bytes }) catch |err| fatal("cannot write {s}: {s}", .{ args[3], @errorName(err) });

        const summary = try std.fmt.allocPrint(gpa, "{s}: {d} vertices, {d} triangles, {d} bytes\n", .{ args[3], model.mesh.vertices.len, model.mesh.indices.len / 3, bytes.len });
        defer gpa.free(summary);
        try out.writeStreamingAll(io, summary);
        return;
    }
    std.debug.print("{s}", .{usage});
    std.process.exit(2);
}

fn fatal(comptime format: []const u8, args: anytype) noreturn {
    std.debug.print("forge: " ++ format ++ "\n", args);
    std.process.exit(1);
}

/// `name=number` from the command line.
fn setting(arg: []const u8) ?recipe.Setting {
    const equals = std.mem.indexOfScalar(u8, arg, '=') orelse return null;
    if (equals == 0) return null;
    const value = std.fmt.parseFloat(f32, arg[equals + 1 ..]) catch return null;
    if (!std.math.isFinite(value)) return null;
    return .{ .name = arg[0..equals], .value = value };
}

fn explain(problem: recipe.Problem) []const u8 {
    return switch (problem) {
        .none => "no problem",
        .unknown_step => "not a step (see: forge steps)",
        .missing_value => "the step needs more values",
        .extra_value => "the line has words left over",
        .bad_number => "not a number",
        .out_of_range => "a value is outside what the step accepts",
        .unknown_variable => "a $name that was never set",
        .too_many_variables => "too many names",
        .unknown_name => "no solid, field, selection or ramp has that name",
        .part_after_edit => "a part was placed after editing began",
        .nothing_made => "the recipe places no part",
        .cannot_assemble => "the parts cannot be one model (too many materials or vertices, or a flat size)",
        .nothing_selected => "the step needs selected faces and there are none",
        .refused => "the editor refused the step",
    };
}

/// What a model holds, as lines of text. The caller frees it.
fn describe(allocator: std.mem.Allocator, model: Model) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    defer out.deinit();
    const w = &out.writer;
    try w.print("vertices {d}, triangles {d}\n", .{ model.mesh.vertices.len, model.mesh.indices.len / 3 });
    for ("xyz", model.bounds_min, model.bounds_max) |axis, lo, hi| try w.print("{c} {d:.3} to {d:.3}\n", .{ axis, lo, hi });
    for (model.materials, 0..) |material, index| {
        var triangles: usize = 0;
        for (model.submeshes) |submesh| if (submesh.material == index) {
            triangles += submesh.index_count / 3;
        };
        const c = material.base_color;
        try w.print("material \"{s}\" colour {d:.2} {d:.2} {d:.2} {d:.2}, {d} triangles\n", .{ std.mem.sliceTo(&material.name, 0), c[0], c[1], c[2], c[3], triangles });
    }
    if (model.skin) |skin| try w.print("skin with {d} bones\n", .{skin.bones.len}) else try w.writeAll("no skin\n");
    try w.writeAll(if (model.pens != null) "cel pens\n" else "no cel pens\n");
    return out.toOwnedSlice();
}

test "tool: a setting is name=number and nothing else" {
    const height = setting("height=4.5").?;
    try std.testing.expectEqualStrings("height", height.name);
    try std.testing.expectEqual(@as(f32, 4.5), height.value);
    try std.testing.expect(setting("height") == null);
    try std.testing.expect(setting("=3") == null);
    try std.testing.expect(setting("height=tall") == null);
    try std.testing.expect(setting("height=inf") == null);
}

test "tool: a model is described by its counts, its box and its materials" {
    const allocator = std.testing.allocator;
    const model = try recipe.run(allocator, "material steel 0.5 0.5 0.5\nsolid cube\nmaterial glass 1 1 1 0.5\nat 2 0 0\npen 1\nsolid block\n", &.{}, null);
    defer model.deinit(allocator);
    const text = try describe(allocator, model);
    defer allocator.free(text);
    try std.testing.expectEqualStrings(
        \\vertices 48, triangles 24
        \\x -0.500 to 2.500
        \\y -0.500 to 2.000
        \\z -0.500 to 0.500
        \\material "steel" colour 0.50 0.50 0.50 1.00, 12 triangles
        \\material "glass" colour 1.00 1.00 1.00 0.50, 12 triangles
        \\no skin
        \\cel pens
        \\
    , text);
    // Every problem has its own words, and `main` is compiled with the tests.
    for (std.enums.values(recipe.Problem)) |problem| try std.testing.expect(explain(problem).len > 0);
    _ = &main;
}
