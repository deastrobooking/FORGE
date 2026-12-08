//! Forge: a procedural modelling kit in plain Zig, with no engine and no allocator in its path.
//! It makes creatures out of mathematics: curves for centre lines, a transported frame to carry a
//! section along them, sweeps and lofts and superquadrics for the volumes, and anatomy on top of
//! those (wings, limbs, tails, horns, feathers). Monster Forge is the first set of anatomy; the
//! same curves and surfaces serve characters, machines and plants.
//!
//! A game picks its ring capacity once with `Kit`, then draws the rings it gets back with its own
//! renderer, or asks `mesh.fromRings` for vertex and index buffers. See README.md beside this
//! package for the layout and a worked example.
const std = @import("std");

pub const vec = @import("math/vector.zig");
pub const V2 = vec.V2;
pub const V3 = vec.V3;
pub const Basis = vec.Basis;

/// Whole powers, Horner, the Chebyshev basis and `Polynomial`, any polynomial in x, y and z with
/// its exact derivatives.
pub const poly = @import("math/polynomial.zig");
pub const Polynomial = poly.Polynomial;
pub const Term = poly.Term;

pub const bezier = @import("curves/bezier.zig");
pub const Bezier3 = bezier.Bezier3;
pub const Bezier = bezier.Bezier;
pub const Path = @import("curves/catmull_rom.zig").Path;
pub const Spiral = @import("curves/spiral.zig").Spiral;
pub const Span = @import("curves/span.zig").Span;
pub const span = @import("curves/span.zig").span;
pub const transport = @import("curves/transport_frame.zig");
pub const Frame = transport.Frame;

pub const sweep = @import("surfaces/sweep.zig");
pub const Sweep = sweep.Sweep;
pub const Sample = sweep.Sample;
pub const loft = @import("surfaces/loft.zig");
pub const LoftProfile = loft.LoftProfile;
pub const superquadric = @import("surfaces/superquadric.zig");
pub const membrane = @import("surfaces/membrane.zig");
pub const Membrane = membrane.Membrane;
pub const Patch = membrane.Patch;
pub const rings = @import("surfaces/rings.zig");
/// Open surfaces: a sheet of points with normals, filled from anything with `at(u, v)`.
pub const sheet = @import("surfaces/sheet.zig");
pub const BezierPatch = @import("surfaces/bezier_patch.zig").BezierPatch;
/// Taper, bend, shear and the control lattice, and `deform.apply` to run one over a surface.
pub const deform = @import("surfaces/deform.zig");

pub const wing = @import("anatomy/wing.zig");
pub const limb = @import("anatomy/limb.zig");
pub const tail = @import("anatomy/tail.zig");
pub const horn = @import("anatomy/horn.zig");
pub const feather = @import("anatomy/feather.zig");

/// Baking rings and sheets into meshes, and `Mesh` itself: the one mesh type the kit's bakers
/// make, the asset format saves and the mesh editor edits.
pub const mesh = @import("mesh/indexed_mesh.zig");
pub const Mesh = mesh.Mesh;

/// A creature as data: body plan and proportions, for a game to draw with the kit.
pub const creature = @import("creature/blueprint.zig");
pub const Blueprint = creature.Blueprint;

/// Landscapes: noise, the shapes that make an island of it, a baked height field, and sorting
/// ground into biomes. Nothing here draws; a game samples heights and colours them itself.
pub const terrain = struct {
    pub const noise = @import("terrain/noise.zig");
    pub const shape = @import("terrain/shape.zig");
    pub const Grid = @import("terrain/grid.zig").Grid;
    pub const biome = @import("terrain/biome.zig");
};

/// Routes: the pieces a level is made of and the arithmetic of getting along them. Tracks (roads,
/// rails, slides, loops, corkscrews, spiral ramps) with the frame a rider needs; ports, where
/// pieces click together and `fit` says why they do not; launches, for jumps, springs and cannons;
/// and a network that says whether a rider can get everywhere from the start.
pub const route = struct {
    pub const track = @import("route/track.zig");
    pub const Track = track.Track;
    pub const port = @import("route/port.zig");
    pub const Port = port.Port;
    pub const fit = port.fit;
    pub const launch = @import("route/launch.zig");
    pub const Motion = launch.Motion;
    pub const network = @import("route/network.zig");
    pub const Network = network.Network;
    pub const Piece = network.Piece;
};

/// Everything that fills rings, sized for one game: `max_rows` rings along a surface and
/// `max_segments` points round each. A cel-shaded game that rebuilds its models every frame wants
/// these small (14 by 16 is enough for a creature); a game that bakes meshes once can ask for 64 by 32.
pub fn Kit(comptime max_rows: usize, comptime max_segments: usize) type {
    return struct {
        pub const Rings = rings.Rings(max_rows, max_segments);
        pub const Tube = sweep.Tube(max_rows, max_segments);
        pub const Body = loft.Body(max_rows, max_segments);
        pub const Sheet = sheet.Sheet(max_rows, max_segments);

        /// An open surface as a sheet: `source` is anything with `at(u, v)`, a `BezierPatch` or
        /// a game's own. See `sheet.sample`.
        pub fn surface(source: anytype, rows: usize, cols: usize) Sheet {
            return sheet.sample(Sheet, source, rows, cols);
        }

        /// A superellipsoid as rings: see `superquadric.rings`.
        pub fn superellipsoid(basis: Basis, radii: V3, e1: f32, e2: f32, rows: usize, segments: usize) Rings {
            return superquadric.rings(Rings, basis, radii, e1, e2, rows, segments);
        }
    };
}

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(terrain);
    std.testing.refAllDecls(route);
    _ = route.Network(8);
    _ = Kit(14, 16).Tube;
    _ = Kit(14, 16).Body;
    _ = Bezier(6);
    _ = BezierPatch(4, 4);
    _ = deform.Lattice(3, 3, 3);
}

test "forge: a plate is a patch, bent, laid on a sheet and baked" {
    const Small = Kit(14, 16);
    var plate: BezierPatch(4, 4) = .{ .points = undefined };
    for (0..4) |i| for (0..4) |j| {
        const inner = (i == 1 or i == 2) and (j == 1 or j == 2);
        plate.points[i][j] = .{ vec.float(i) / 3.0 - 0.5, if (inner) 0.3 else 0, vec.float(j) / 3.0 };
    };
    var skin = Small.surface(plate, 9, 9);
    try std.testing.expect(skin.position[4][4][1] > 0.15);
    // Rake its far end forward, as a shoulder guard flares.
    const flare: deform.Shear = .{ .slide = &.{ 0, 0, 0.4 } };
    deform.apply(flare, &skin);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5 + 0.4), skin.position[8][8][0], 0.0001);
    const baked = try mesh.fromSheet(std.testing.allocator, skin);
    defer baked.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(usize, 81), baked.vertices.len);
    try std.testing.expectEqual(@as(usize, 8 * 8 * 6), baked.indices.len);
}

test "forge: a whole creature is a few calls, whatever the ring capacity" {
    const Small = Kit(14, 16);
    const Large = Kit(64, 32);
    // A torso, a tail off the back of it, a horn and a wing.
    const spine: Bezier3 = .{ .p0 = .{ -0.6, 1, 0 }, .p1 = .{ -0.2, 1.1, 0 }, .p2 = .{ 0.2, 1.1, 0 }, .p3 = .{ 0.6, 1, 0 } };
    const torso = [_]LoftProfile{ .{ .t = 0, .width = 0.2, .height = 0.22 }, .{ .t = 0.3, .width = 0.3, .height = 0.34 }, .{ .t = 0.6, .width = 0.24, .height = 0.28 }, .{ .t = 1, .width = 0.3, .height = 0.36 } };
    const body = Small.Body.init(spine, &torso, 10, 12, .{ 0, 1, 0 }, 1);
    const rump = body.frameAt(0);
    const tail_tube = Small.Tube.init(tail.tailCurve(rump, .{ .length = 1.2 }), tail.tailSweep(.reptilian, 0.16, 9, 8), rump.y);
    try std.testing.expect(tail_tube.at(1, 0).position[0] < -1.5);
    const horn_tube = Large.Tube.init(horn.curl(.{ .o = .{ 0.7, 1.4, 0.2 } }, 0.3, 1.2), horn.hornSweep(.{ .growth_rings = 20, .base_radius = 0.08 }, 48, 24), .{ 0, 1, 0 });
    try std.testing.expectEqual(@as(usize, 42), horn_tube.rings.rows);
    const left = wing.wing(.{ .o = body.at(0.7, vec.pi / 2.0).position }, .{ .span = 1.6 });
    const skin = membrane.patch(left.panel(0)[0], left.panel(0)[1], -left.normal, .{});
    try std.testing.expect(skin.rows == 4 and skin.points[4][0][2] > 1.0);
    const baked = try mesh.fromRings(std.testing.allocator, body.rings);
    defer baked.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(usize, 12 * 13), baked.vertices.len);
}
