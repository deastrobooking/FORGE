# Forge

A procedural modelling kit in plain Zig, and the home of the design tools shared by the games of one series. It shapes creatures (and anything else with a centre line and a cross-section) out of curves, sweeps and lofts, and land out of noise and shapes. It has no engine, no allocator in its drawing path, and no dependency but `std`.

## At a glance

- **Curves into creatures.** Sweeps, lofts and superquadrics follow any curve with a frame that does not twist, so a tail, a horn or a torso comes out clean on a bend.
- **Anatomy as data.** Wings, limbs, tails, horns and feathers return curves and outlines. A `Blueprint` describes a whole creature in numbers, with its height and reach measured before anything is drawn.
- **Land from noise and shape.** Islands, terraces, volcanoes, rivers and biomes from one seed, baked into a height field a game can sample.
- **Panels and solids.** Bézier patches for plates and visors, deformers that taper, bend and reshape what is already made, and solids as fields that are cut, blended and baked into a mesh.
- **Levels that connect.** Track pieces snap at open ports, and a reachability check proves a level can be finished.
- **Editors that behave alike.** Undo and redo, knobs, brushes and an orbit camera that every design tool can share, in a tier of their own that a game can leave out.
- **A mesh editor with no window.** Pick, select, sculpt, paint, weight, extrude, split and tear off, each one undoable step on a model, with a file format that checks what it loads. A game or an editor app supplies the screen and the input.
- **Assets from a terminal.** A model is assembled from parts, or written down as a recipe of steps, and the `forge` command turns the recipe into a model file an engine loads. No window, no engine.
- **Fast and bounded.** No allocator on any drawing path, capacities fixed at compile time, `std` only, and a benchmark harness that times the same way in every game.

The full list, the order of the work that comes next, and what each step must prove before it counts as done are in [docs/FEATURES.md](docs/FEATURES.md).

**Status:** the kit's tests pass on Zig 0.16.0-dev and 0.17.0. Heavy Water 3 imports it; NOVABOY's cutover to the shared copy is still to come ([docs/PLAN.md](docs/PLAN.md), slice 0). The mesh, the model format and the mesh editor came from Heavy Water 3, which keeps its own copies as a mirror (same document); the kit's are the ones that now move forward, with a tool layer, recipes and a command of their own.

Two games take it as a package:

- **NOVABOY** (`../NOVABOY`). Its pets are drawn through the kit, and Dawn Isle's land is `terrain` and its 67 creatures are `Blueprint`s. The designs the kit grew from are NOVABOY's `docs/feature/Monster_designer.md` and `docs/feature/nature_forge.md`.
- **Heavy Water 3** (`../Heavy-Water-3`). It imports the kit through `src/creature/Forge.zig`, which maps its `Vec3` and axes onto the kit's.

Forge was split out of NOVABOY on 2026-12-06 with its history; it lives at https://github.com/deastrobooking/FORGE. What moves in next, and the rules that keep it shareable, are in [docs/PLAN.md](docs/PLAN.md). Moving a game's tool onto the kit: [docs/MIGRATION.md](docs/MIGRATION.md). Rules for anyone (or any agent) editing it: [AGENTS.md](AGENTS.md).

## What is in it

The source is in two tiers, by who builds on it. Editor modules may import primitives and primitives never import editor modules, so a game that wants no editor compiles none of it. Every module is imported by name; none reaches into another's folder.

**Primitives (`src/primitives`)**: what a game engine builds on. `forge.zig` here is the root of the `forge` module, which spans the first eight folders.

| Folder | What it gives you |
|---|---|
| `math` | `V2`, `V3` (Zig SIMD vectors, so a game's own points pass straight in) and `Basis`, three axes and an origin. `poly`: whole powers, Horner, the Chebyshev basis, and `Polynomial`, any polynomial in x, y and z with exact derivatives. |
| `curves` | `Bezier3`, `Bezier(count)` (any degree), `Path` (Catmull-Rom through points), `Spiral`, `span` (a stretch of a longer curve), and the rotation-minimising frame that carries a section along any of them without flipping. |
| `surfaces` | `Sweep` and `Tube` (one section along a curve: taper, swell, ribs, ridges, twist), `LoftProfile` and `Body` (a torso through several sections), superellipsoids, and wing membranes. Open surfaces: `BezierPatch`, the `Sheet` a patch or a game's own `at(u, v)` fills, and `deform` (taper, bend, shear and a control lattice, run over rings or a sheet with the normals turned to match). |
| `anatomy` | Wings (arm, fingers, panels, flight feathers), jointed limbs, tails by style, horns and ram curls, feather blades. These return curves, joints and outlines; they draw nothing. |
| `mesh` | `Mesh`, the one mesh type everything here makes, saves and edits (position, normal, UV and colour per vertex), with stock solids to block a level out with: cube, block, quarter pipe, wheel, tube, orb, drum, spike, shrub. Every one is wound to face outward. `fromRings`: any forged surface as a `Mesh` with normals and UVs, wound to face the way the rings' normals do. `fromSheet` does the same for an open panel. |
| `creature` | `Blueprint`: a whole creature as numbers and choices (body plan, head, horns, back, tail, wings, weapon, markings) with its measured height, reach and length. It draws nothing; a game writes one builder that reads it. |
| `terrain` | `noise` (hash, value, fbm, ridged, warp), `shape` (island envelope, terraces, volcano cone, river and canyon trenches, flat sites, and compact hills, ranges, plateaus, ridges and crater rims), `Grid` (a baked height field with sampling and slope) and `biome` (pick a niche from a climate). |
| `route` | `route.Track` (roads, grind rails, slides, loops and corkscrews, spiral ramps, with the frame and banking a rider needs), `route.Port` and `fit` (where pieces click together, and why they do not), `route.launch` (jump reach, crossing a gap, aiming a spring or cannon) and `route.Network` (can a rider get everywhere from the start, and where the dead ends are). |
| `field` | A fourth module, `forge_field`, which imports `forge`: solids as fields that are negative inside. Algebraic shapes (`Superellipsoid`, `Torus`, `Goursat`, `Heart`, `Barth`), `csg` (union, intersection and difference, sharp and smooth), `solve` (normals, crossings, landing a point on a skin) and `bake`, which turns any field into a mesh. Only `bake` takes an allocator. |
| `perf` | A third module, `forge_perf`, which imports `forge` for its vectors: `bench` (the timing harness both games use: warm-up, repeats, best, median, worst and a budget, on the clock from the caller's `std.Io`), `Pool` (fixed slots with handles that go stale), `Grid` (a spatial hash for "what is near") and `batch` (eight-lane SIMD loops that give the plain loop's answers). |

**Editor features (`src/editor`)**: what an editor needs on top of the primitives. They still draw nothing and read no device; a game or the editor app supplies the window, the panels and the input.

| Folder | What it gives you |
|---|---|
| `studio` | The `forge_studio` module: bounded undo and redo (`History`, `Snapshot`, the `Readout` a panel shows, the Z key rule), `Knob` (one slider driving several parameters), `brush` (a smooth pull on a control cage), `symmetry` (what the mirror toggle says) and `OrbitView` (the orbit camera of a 3D editor, one rate per input device). |
| `asset` | The `forge_asset` module, which imports `forge`: `Model`, a mesh with its materials, submeshes, bounds, skin and cel pens, and the HWMS file format (`Model.decode` checks a file end to end before returning it; `model.encode` writes one). `assemble` makes a model from parts: any mesh, placed with a `Basis`, with a material, a tint and a cel pen. |
| `edit` | The `forge_edit` module, which imports `forge` and `forge_asset`: `Editor`, mesh editing in place on a `Model`. Picking by ray, vertex, face and island selection, soft move, rotate and scale, sculpt and paint brushes with blend modes and mirroring, gradients, bone weights, cel pens, a lattice, extrude, split, collapse, delete, and tearing a selection off as its own model. Every change is an undoable stroke, and the touched vertices are queued for a partial upload. `Workbench` is the tool layer over it: thirteen tools, the brush options, and `press`, `drag` and `release` on a pointer ray, with `run` for buttons and keys and the gizmo, the brush ring and a `Report` coming back as data. |
| `recipe` | The `forge_recipe` module, which imports `forge`, `forge_field`, `forge_asset` and `forge_edit`: `run` turns a recipe, plain text with one step a line, into a `Model`. Parts first (stock solids, baked fields), then the editor's operations as steps; `set` names a number and a caller's settings override it. A wrong line fails with its number and the reason. |
| `tool` | Not a module: the `forge` command. `forge make <recipe> <model.hwmesh> [name=value ...]`, `forge info <model.hwmesh>`, `forge steps`. |

## Making a model from a terminal

```
python3 tools/zig.py build                      # installs zig-out/bin/forge
zig-out/bin/forge make src/editor/recipe/examples/lamp.recipe lamp.hwmesh
zig-out/bin/forge make src/editor/recipe/examples/lamp.recipe tall.hwmesh height=5
zig-out/bin/forge info tall.hwmesh
zig-out/bin/forge steps                         # every step a recipe may use
```

A recipe is text, one step a line: place parts, then edit them.

```
set height 3
material steel 0.55 0.58 0.65
size 0.2 $height 0.2
solid drum
material glass 1 0.9 0.6 0.5
at 0 $height 0
size 0.6
solid orb
select sphere 0 $height 0 0.4
color 1 0.8 0.3
paint
```

The same recipe gives the same bytes on every compiler the kit builds with. In code it is `forge_recipe.run(allocator, text, settings, &diagnostic)`; by hand, on a pointer, it is `forge_edit.Workbench`.

Anything with `evaluate(t)` and `tangent(t)` is a curve, so a game can sweep along its own.

## Using it in a game

Check this repository out beside the game, then name it in the game's `build.zig.zon`:

```zig
.dependencies = .{
    .forge = .{ .path = "../forge" },
},
```

and import its module in `build.zig`:

```zig
const forge = b.dependency("forge", .{ .target = target, .optimize = optimize }).module("forge");
exe.root_module.addImport("forge", forge);
// Editors that want undo, knobs or the orbit camera also take the second module:
exe.root_module.addImport("forge_studio", b.dependency("forge", .{ .target = target, .optimize = optimize }).module("forge_studio"));
```

Choose a ring capacity once, then make shapes:

```zig
const forge = @import("forge");
const Kit = forge.Kit(14, 16); // rings along a surface, points round each

const spine = forge.Bezier3.line(.{ -0.6, 1, 0 }, .{ 0.6, 1, 0 });
const sections = [_]forge.LoftProfile{
    .{ .t = 0, .width = 0.2, .height = 0.22 },
    .{ .t = 0.7, .width = 0.3, .height = 0.34 },
    .{ .t = 1, .width = 0.22, .height = 0.26 },
};
const torso = Kit.Body.init(spine, &sections, 8, 10, .{ 0, 1, 0 }, 1);

const rump = torso.frameAt(0);
const tail = Kit.Tube.init(forge.tail.tailCurve(rump, .{ .length = 1.2 }), forge.tail.tailSweep(.reptilian, 0.16, 9, 8), rump.y);
```

`torso.rings` and `tail.rings` hold positions and outward normals, row by row. Draw them two ways:

- **Immediate mode.** Walk the rings and emit quads with your own shading. NOVABOY does this in its `src/render/Forge.zig`, under 200 lines that are the whole of its side of the kit.
- **Baked meshes.** `forge.mesh.fromRings(allocator, torso.rings)` returns vertices and indices for a GPU buffer.

Land and creatures as data:

```zig
const noise = forge.terrain.noise;
const shape = forge.terrain.shape;

fn height(p: forge.V2) f32 {
    const r = @sqrt(p[0] * p[0] + p[1] * p[1]) / 1000; // 0 at the middle, 1 at the coast
    const hills = noise.fbm(.{ p[0] / 140, p[1] / 140 }, 7, .{});
    return shape.envelope(r, 2.8, 0.85) * (10 + 30 * hills);
}

const raptor: forge.Blueprint = .{ .plan = .theropod, .long = 1.2, .leg = 0.9, .head = .jaw, .tail = .whip, .tail_long = 1.4 };
```

A `Tube` and a `Body` keep their frames, so `at(t, theta)` gives a point on the skin to stand a spike, a leg or a wing on.

## Conventions

- A `Basis` has x forward, y up, z to the right. Lengths passed to anatomy are in the basis's own units, so a scaled basis scales the part.
- Sweep radii are in the units of the curve's points.
- Mirror a wing by negating the basis's z.

## Tests

```
python3 tools/zig.py build test                   # the pinned compiler (0.16.0-dev.3142)
FORGE_ZIG=0.17.0 python3 tools/zig.py build test  # the next one: the kit must build on both
```

`tools/zig.py` borrows the compiler from a sibling game's `.tools/` (Heavy Water 3, then NOVABOY) and downloads the pinned one if neither has it. Each game's own test run includes the kit's tests too.

## Not here yet

Heightmap files, plant growth, skeletons with IK and construction pieces are on their way from the two games into `src/primitives`, and the rest of the asset format (skeletons, clips, materials, a written spec) and mesh optimising into `src/editor`, in the order [docs/PLAN.md](docs/PLAN.md) gives. B-splines and NURBS, dual contouring for hard creases and an equation editor are what the polynomial work (slice 10) leaves for later. A node graph and sculpt brushes still belong to an editor that bakes meshes. Module-by-module notes, with status and open questions, are in [docs/MODULES.md](docs/MODULES.md).

## License

Apache License 2.0, see [LICENSE](LICENSE).
