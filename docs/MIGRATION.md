# Moving a design tool onto Forge

This guide is for moving a game's design tool (a creature generator, a terrain editor, a character modeller, a level kit) onto Forge, or into it. [PLAN.md](PLAN.md) says which tools move next and why; [../README.md](../README.md) is the source of truth for the layout and a worked example.

## 1. What the kit gives you

The kit is in two tiers: primitives, which an engine builds on (`src/primitives`), and editor features on top of them (`src/editor`). A game imports modules by name and never needs the paths. Most of the primitives are reached from the one module, `@import("forge")`:

| Name | What it is |
|---|---|
| `V2`, `V3`, `Basis`, `vec` | Zig SIMD vectors; a Basis is three axes and an origin; `vec` has `dot`, `cross`, `length`, `unit`, `mix`, `scale`, `saturate`, `smoothstep`, `pi`, `tau` |
| `Bezier3`, `Path`, `Spiral`, `Span`/`span`, `transport`/`Frame` | Curves: cubic Bezier (`line`, `through`), Catmull-Rom through points, spirals, a stretch of a longer curve, and the rotation-minimising frame that carries a section along a curve |
| `sweep` (`Sweep`, `Sample`, `sweepRadius`) | One section along a curve: taper, swell, ribs, ridges, twist |
| `loft` (`LoftProfile`, `loftAt`) | A body through several sections |
| `Kit(rows, segments)` → `Tube`, `Body`, `Rings`, `superellipsoid` | The surfaces, sized once at compile time |
| `superquadric`, `membrane` (`Membrane`, `Patch`, `patch`), `rings` | Superellipsoids, wing skins, the ring store |
| `wing.wing`, `limb.limb`, `limb.muscled`, `tail.tailCurve`, `tail.tailSweep`, `horn.hornCurve`, `horn.curl`, `horn.hornSweep`, `feather.blade` | Anatomy: curves, joints and outlines, never drawing |
| `Bezier(count)`, `BezierPatch(across, along)`, `sheet`, `Kit(...).Sheet` and `surface` | Curves of any degree, patches on a grid of control points, and the open-surface store a patch or a game's own `at(u, v)` fills |
| `deform` (`Taper`, `Bend`, `Shear`, `Lattice`, `apply`) | Reshape rings or a sheet in place, with the normals turned to match |
| `poly` (`powi`, `horner`, `chebyshev`, `harmonic`, `Polynomial`) | Polynomial arithmetic, and any polynomial in x, y and z with exact derivatives |
| `Mesh`, `mesh.fromRings`, `mesh.fromSheet` | The one mesh type (vertices with position, normal, UV and colour; `Mesh.cube`, `orb`, `tube` and other stock solids), and rings or a sheet baked into one (takes an allocator) |
| `Blueprint` (`creature`) | A whole creature as data, with `height()`, `reach()` and `length()` |
| `terrain.noise`, `terrain.shape`, `terrain.Grid`, `terrain.biome` | `hash`, `value`, `fbm`, `ridged`, `warp`; `envelope`, `terrace`, `Cone`, `trench`, `shelf`, `disc`, `mound`, `range`, `plateau`, `ridge`, `craterRim`; a baked height field; `classify` a climate into a niche |

Two more primitive modules build on `forge`. `@import("forge_field")` is solids as fields: `Superellipsoid`, `Torus`, `Goursat`, `Heart`, `Barth`, `csg` to cut and blend them, `solve` for normals and landing a point on a skin, and `bake` to turn any field into a mesh. `@import("forge_perf")` is `bench`, `Pool`, `Grid` and `batch`.

The editor services are the editor tier's first module, `@import("forge_studio")`: `History(Command, capacity)`, `Snapshot(T)`, `Readout`, `Step` (undo and redo, and the Z key rule), `Knob`, `brush.pullStations`, `symmetry.label` and `message`, and `OrbitView`. A game draws their buttons and routes input to them itself. Beside it are `@import("forge_asset")`, with `Model` and the HWMS file format (`Model.decode`, `model.encode`, `Model.fromMesh`), and `@import("forge_edit")`, with `Editor`: mesh editing in place on a model, every change an undoable stroke. `forge_asset.assemble` makes a model from placed parts. `forge_edit.Workbench` is the tool layer a game's vertex tools sit on: hand it rays in the model's space (`Placement.ray` converts a world ray) through `press`, `drag` and `release`, send buttons as a `Command` to `run`, and draw `hover`, `ring` and `handles`. `@import("forge_recipe")` makes a model from a text recipe (`run`).

Anything with `evaluate(t)` and `tangent(t)` is a curve, so `Tube.init` sweeps a game's own curves too.

## 2. What the game supplies

- **One adapter file.** It imports `forge`, picks the ring capacity, and converts conventions. NOVABOY's is `src/render/Forge.zig` (rings to cel-shaded quads); Heavy Water's is `src/creature/Forge.zig` (`Vec3` to `V3`, its +Z facing to a Basis).
- **The renderer.** Walk `Rings` and emit quads, or bake them with `mesh.fromRings`.
- **The data-to-draw step.** A `Blueprint` or `Sweep` is numbers; the game reads it, calls the kit, and draws what comes back.
- **The build wiring.** A path dependency on the sibling checkout (see the README, "Using it in a game"), the import in every module that needs it, and the kit's tests added to the game's test step:

```zig
const forge = b.dependency("forge", .{ .target = target, .optimize = optimize }).module("forge");
const forge_tests = b.addTest(.{ .root_module = forge });
test_step.dependOn(&b.addRunArtifact(forge_tests).step);
```

## 3. Conventions

- A `Basis` has x forward, y up, z to the right. Lengths given to anatomy are in the basis's units, so a scaled basis scales the part. Mirror a part by negating the basis's z.
- Sweep radii are in the units of the curve's points.
- A mesh triangle's corners run counter-clockwise seen from outside. Everything the kit bakes or builds follows it, so a renderer may cull back faces, and the mesh editor rebuilds normals from it.
- `Rings` are fixed-size arrays sized by `Kit`; nothing allocates while a surface is made.
- Data types (`Blueprint`, `Sweep`, `LoftProfile`) carry no rendering state.
- A game whose axes differ converts in its adapter, never in the kit. Heavy Water faces +Z with its left at +X, so its `facing(origin, forward)` sets x to the facing and z to `cross(forward, up)`, which is -X.

## 4. Moving a tool

Using the kit from a game is section 2. Moving a tool *into* the kit is the recipe in [PLAN.md](PLAN.md#how-a-move-is-done): copy it in (under `src/primitives` if an engine builds on it, `src/editor` if only an editor does), strip game imports (including `enum_compat`), convert its maths to `V3`, keep its tests, leave the game's old file as a re-export, run the kit's tests on both compilers and both games' tests.

What each kind of tool can build on today:

- **Creature generator.** Read a `Blueprint` and turn each choice into kit calls: `Body` for the torso, `Tube` for tail and neck, `wing.wing`, `horn.curl`, `limb.limb`. Its measurements give hit boxes and camera distances without drawing anything.
- **Terrain editor.** Heights from `terrain.noise` and `terrain.shape`, baked into a `terrain.Grid` for sampling and slope, sorted into biomes with `terrain.biome.classify`. Heightmap files (HWMH) arrive in slice 1.
- **Character modeller.** A spine as a `Bezier3` or `Path`, the torso as a `Body`, limbs as `Tube`s. Skeletons, IK and spring bones arrive in slice 4; until then they stay in the game.
- **Level kit.** Lay pieces as `route.Track`s and decks, snap each to the last one's open `route.Port`, check gaps with `route.launch.cross`, and prove the level connects with `route.Network.reach`. Rails and road centre lines as `Tube`s, props from `Body` and `superellipsoid`, scatter by `noise.fbm`, static geometry baked with `mesh.fromRings`. NOVABOY's construction pieces arrive in slice 5.

## 5. Not in the kit

Anything that draws or reads a device: the window, the viewport, panels, file dialogs and previews belong to a game or to the editor app. The kit's editor tier is the half without a screen: undo and knobs (`forge_studio`), the model format (`forge_asset`), mesh editing and its tool layer (`forge_edit`), and recipes (`forge_recipe`). A node graph over recipes belongs to the editor app. Skeletons and clips, heightmap files and plant growth are still in the games until their slices move them ([PLAN.md](PLAN.md)).

A new feature comes in as a module of its own, under `src/primitives` if an engine builds on it or `src/editor` if only an editor does, imported by name and added to `build.zig` and `src/together.zig`.
