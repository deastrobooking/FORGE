# Forge: the shared design kit

**Status:** active, started 2026-12-06. Owner's direction: the design tools of NOVABOY and Heavy Water 3 move into this package so each game, and the next one in the series, builds them once.

## Why

Until now the two games shared design code by copying it. Ten NOVABOY files name Heavy Water 3 as their source: the HWMH heightmap decoder (`world/Heightmap.zig`), the Hawaiʻi coast (`world/IslandTerrain.zig`), the ocean swell (`nature/Swell.zig`, after `WaterMotion`), the crop table, the stadium sports, the toon shape language, the arcade cabinet drawing and three story files. Each copy starts drifting the day it lands.

Heavy Water 3 had already reached the same rule inside one game: tools that more than one editor uses live in `src/studio/` and name no subject ("Design tools are shared downward", owner, 2026-12-01). Forge applies that rule one level further down, across games.

## The shape of the package

One repository, several modules, each depending on `std` alone (and, where the table says so, on the `forge` module beside it), so a game imports only what it needs:

| Module | Holds | State |
|---|---|---|
| `forge` | Maths, polynomials, curves (Bézier of any degree), sweeps, lofts, superquadrics, membranes, Bézier patches and sheets, deformers, anatomy, meshes from rings and sheets, creature blueprints, terrain (noise, shapes, grid, biomes) | Built. Later slices add heightmaps, the swell, growth and rigs |
| `forge` (`route`) | Tracks (roads, rails, slides, loops, corkscrews, spiral ramps), ports and joins, jump and launch arcs, and the reachability check over a level's pieces | Built (slice 5a) |
| `forge_studio` | Editor services that name no subject: undo history, knobs, the cage brush, the mirror's wording, the orbit view | Built (slice 2, Heavy Water side). Presets and more brushes later |
| `forge_sound` | Chip synths, drums, effects, songs as text | Slice 6, optional |
| `forge_field` | Solids as fields (negative inside): algebraic shapes with exact gradients, union, intersection and difference with smooth forms, landing a point on a skin, and baking any field into a mesh. Imports `forge` | Built in the kit (slice 10); no game bakes with it yet |
| `forge_perf` | Measuring and fast paths in plain `std`: a benchmark harness both games run with the same budgets, fixed pools, a spatial hash grid, SIMD batch maths. Imports `forge` for its vectors | Built in the kit (slice 7); no game measures with it yet |
| `forge_asset` | The asset format the editor saves and the engines load: mesh, skeleton and skin, clips, materials and cel settings, sockets, logic hooks with stable string ids, versions, checks, a written spec. Imports `forge` | `Model`, the HWMS format and `assemble` (a model from placed, coloured parts) built; the rest of slice 8 to come |
| `forge_edit` | Mesh editing as operations on a document: select, sculpt, extrude, split, paint, optimise. Imports `forge` and `forge_asset` | The mesh editor and `Workbench`, its tool layer (tools, brush options, press, drag and release on pointer rays), built; `MeshOptimize` waits for rigs |
| `forge_recipe` | A model written down as steps of text: parts placed, then edited with the mesh editor's operations, with named numbers a caller can override. Imports `forge`, `forge_field`, `forge_asset` and `forge_edit` | Built (slice 11) |
| the `forge` command | `src/editor/tool`, an executable and not a module: runs a recipe into a model file and describes a model file, from a terminal | Built (slice 11) |

### Two tiers (owner, 2026-12-07)

The source is split by who builds on it, so that engines inherit the primitives and the editor grows beside them:

- `src/primitives` is what a game engine builds on: `forge` (root `src/primitives/forge.zig`, spanning `math`, `curves`, `surfaces`, `anatomy`, `mesh`, `creature`, `terrain` and `route`), `forge_field` (`field/`) and `forge_perf` (`perf/`). `forge_sound` would join them.
- `src/editor` is what an editor needs on top: `forge_studio` (`studio/`), `forge_asset` (`asset/`), `forge_edit` (`edit/`) and `forge_recipe` (`recipe/`), the `forge` command (`tool/`), and new editor modules as they are wanted.

A mesh editor on `std` alone is the aim of the editor tier. Mach has none, nothing serves iOS, and Heavy Water 3 already has the operations (`asset/MeshEdit.zig` imports only `std`, its mesh and its model). The tier still draws nothing: the window, the panels and the input belong to the editor app and the games.

Module names did not change with the move, so no game's imports did. Each module's root file sits in its own folder. `src/together.zig` is a test that imports every module in one build, as a game does.

## Rules every module keeps

1. **`std` only.** No Mach, no game module, no compatibility shim. Heavy Water's `enum_compat` is dropped from anything that moves in.
2. **Draws nothing, reads no device.** A module returns rings, heights, curves, documents and samples. Renderers, panels, menus and input routing stay in each game. The one exception is not a module: the `forge` command (`src/editor/tool`) reads its arguments and files, and nothing imports it.
3. **Names no game subject.** No rangers, pets, worlds or cities. A tool works on what it is handed.
4. **No allocator while drawing.** Sizes are chosen at compile time (`Kit(max_rows, max_segments)`); a baking step may take an allocator (`mesh.fromRings`).
5. **Builds on every compiler a game uses.** Today that is the pinned 0.16.0-dev.3142 and Heavy Water's next compiler, 0.17.0. `python3 tools/zig.py build test` and `FORGE_ZIG=0.17.0 python3 tools/zig.py build test` both pass before a change is done.
6. **Tests beside the code.** Every file carries its own `test` blocks, and every file starts with a `//!` header.
7. **One adapter per game.** Each game keeps a single translation file (NOVABOY `src/render/Forge.zig`, Heavy Water `src/creature/Forge.zig`). Conventions are converted there, never inside the kit.

## Conventions, and the two games' differences

The kit works on Zig SIMD vectors (`V2`, `V3`) and poses parts with a `Basis`: x forward, y up, z to the right. NOVABOY already uses SIMD vectors. Heavy Water uses `extern struct` `Vec3`, `Quat` and column-major `Mat4`, +Y up, a character facing +Z with its left at +X. Its adapter converts at the edge (`toForge`, `fromForge`) and builds a Basis from a position and a facing (`facing`), so neither game changes its world axes. When rigs move in (slice 4) the kit gains its own quaternion and matrix on SIMD vectors, and the adapter converts those too.

## How the games take it

Both games list it as a path dependency on a sibling checkout:

```zig
// build.zig.zon
.forge = .{ .path = "../forge" },
// build.zig
const forge = b.dependency("forge", .{ .target = target, .optimize = optimize }).module("forge");
```

So both always build against the working copy of the kit. A change made from one game can break the other's next build. The guards are the kit's own tests, each game running the kit's tests inside its own test step, and rule 8 below.

8. **A public name changes in both games in the same session,** or the old name stays as an alias marked `// old name, remove once <game> has moved` until both have moved.

The tiers add two more:

9. **Editor modules may import primitives; primitives never import editor modules.** A game that wants no editor compiles none of it.
10. **A module reaches another by name, never by path.** `@import("forge")`, with the import declared in `build.zig`, not `@import("../math/vector.zig")`. A file two modules both reach by path belongs to both, and the compiler refuses any build that imports the two together; `forge_perf` did this until the move, and `src/together.zig` now catches it.

For release builds a game can pin a commit of https://github.com/deastrobooking/FORGE (`.url = "git+https://github.com/deastrobooking/FORGE#<commit>"` with its `.hash`, which `zig fetch --save` writes) instead of the sibling path, and record the kit commit it shipped with.

## Slices

| Slice | Work | From | Done when |
|---|---|---|---|
| **0. Split and wire** | Forge becomes its own repository with its history; both games take it as a path dependency | NOVABOY `forge/` | **Repository: built** (3 commits of history, 34 tests on both compilers). **Heavy Water: built** (`src/creature/Forge.zig`, its test, and the kit's tests in its test step). **NOVABOY: waiting**, see below |
| 1. Terrain copies | HWMH v1 heightmaps and the PGM importer into `forge.terrain`; NOVABOY's cut-down decoder deleted; the swell and `WaterMotion` merged | HW3 `procedural/terrain/Heightmap.zig` (359 lines, std only), `WaterMotion.zig`; NOVABOY `world/Heightmap.zig`, `nature/Swell.zig` | Both games read HWMH and the swell through the kit; no copy left |
| 2. `forge_studio` | Undo history, knob, brush, mirror, orbit view | HW3 `studio/History`, `Knob`, `Brush`, `Symmetry`, `OrbitView` (458 lines, std only) | **Heavy Water: built 2026-12-06** (`src/studio/` copies deleted; its 19 callers import `forge_studio`; 9 tests here on both compilers). **NOVABOY: open**, done when it has its first undo (the Sound Lab or the character studio) |
| 3. Growth | L-systems and space colonization as `forge.flora` | HW3 `procedural/flora/LSystem`, `SpaceColonization`, `procedural/Seed` (710 lines) | A NOVABOY plant grows from it (the nature-forge direction) |
| 4. Rigs | Quaternion and matrix on SIMD vectors; skeleton, two-bone IK and spring bones; Heavy Water's curve and loft merged with the kit's | HW3 `character/skeleton`, `ik`, `spring`, `curve`, `loft` | One creature in each game is posed through the kit |
| 5. Construction | Arches, masonry, terrain tiles, grade stamps, street sockets | NOVABOY `world/construction/` (398 lines; one import of `course/list.zig` to cut first) | Heavy Water's block building can use the pieces |
| **5a. Routes** (owner, 2026-12-07) | Tracks, ports and joins, launch arcs and the reachability network as `forge.route`, so a level builder snaps pieces at open ports and refuses a gap nobody can cross, and a test proves a level connects | NOVABOY `world/course/pieces.zig` (`Track`), `world/route/Port.zig`, `joins.zig`, the jump arithmetic in `player/Player.zig` | **Kit: built 2026-12-07** (`src/primitives/route/`, 10 tests on both compilers; geometry only, NOVABOY's copy stays until its cutover). Done when Heavy Water's piece builder places pieces through it and NOVABOY's course pieces hold a `forge.route.Track` |
| 6. Sound (optional) | The Sound Lab engine and Heavy Water's Groovebox side by side, then merged where they agree | NOVABOY `music/` (about 2,900 std-only lines), HW3 `audio/Synth`, `Groovebox` | Decided before starting |
| 7. `forge_perf` (owner, 2026-12-07) | First the benchmark harness (a timed loop with warm-up, repeats and a budget, reporting the median and worst), then fixed pools, a spatial hash grid and SIMD batch maths where the harness shows they pay | New | **Kit: built 2026-12-07** (`src/primitives/perf/`: `bench` with warm-up, up to 64 repeats, best, median, worst and a budget on the monotonic clock from the caller's `std.Io`; `Pool` with stale handles; `Grid`, a spatial hash; `batch.nearest` and `batch.integrate` on eight lanes, equal to their plain loops; 7 tests on both compilers). Done when both games time the same kit calls with it and one hot loop in each is measured before and after |
| 8. `forge_asset` (owner, 2026-12-07) | Heavy Water's `render/Mesh`, `asset/Model` (HWMS), `Guid`, `Meta` and `Pack` with a written spec; then skeleton, skin and clips (with slice 4); then materials, lighting and logic hooks as data | HW3 `render/Mesh.zig` (std only), `asset/Model.zig`, `Guid.zig`; `Meta` and `Pack` after slice 1 (they need the heightmap) | **Kit: `Mesh` and `Model` built 2026-12-07** (`src/primitives/mesh/Mesh.zig`, `src/editor/asset/`; 12 tests on both compilers; the kit reads three of Heavy Water's shipped model files and writes back the same bytes). `Guid`, `Meta`, `Pack` and the written spec are still to come. Done when a NOVABOY test loads an HWMS file, and Heavy Water either imports its mesh format from the kit or is kept as a mirror by the owner's choice (below) |
| 9. `forge_edit` | `MeshEdit` first (needs only `Mesh` and `Model`); `MeshOptimize` once rigs are in (it imports the skeleton) | HW3 `asset/MeshEdit.zig` (1,832 lines), `MeshOptimize.zig` | **Kit: `MeshEdit` built 2026-12-07** (`src/editor/edit/`, 24 tests on both compilers, the game's own tests among them). `MeshOptimize` waits for rigs. Done when the editor app drives these operations through `Workbench`; Heavy Water's vertex tools join them only if the cutover is asked for (below) |
| 10. Polynomial shapes and fields (owner, 2026-12-07) | The worked examples of [Feature_notes.md](Feature_notes.md) as kit code, in the kit's conventions (y up, SIMD vectors, compile-time capacities). In `forge`: `poly` (whole powers, Horner, Chebyshev, harmonic heights, `Polynomial` with exact derivatives in f64), `Bezier(count)` and `deCasteljau`, `BezierPatch`, the `Sheet` contract for open surfaces with `mesh.fromSheet`, `deform` (taper, bend, shear, the control lattice, and normals that turn with the skin), and compact terrain shapes (`mound`, `range`, `plateau`, `ridge`, `craterRim`). In `forge_field`: superellipsoid, torus, Goursat, heart and Barth fields, `csg`, `solve` (gradient, normal, distance estimate, `bracket`, `project` with a landed flag) and `bake` by surface nets. In `forge_perf`: `batch.horner` and `batch.superellipsoid` | New, from the notes | **Kit: built 2026-12-07** (30 tests on both compilers). Done when one panel or solid in each game is made through it, and the bake is timed with `forge_perf` |
| 11. Native tool and framework (owner, 2026-12-07) | Forge's own way to make and edit assets, with no game and no window: a model assembled from parts, the tool layer a window will drive, models as recipes of text, and a command that runs them | New, on slices 8 to 10; the tool layer follows the shape of HW3 `studio/MeshTools.zig` without its game parts | **Kit: built 2026-12-07.** `forge_asset.assemble` (3 tests), `forge_edit.Workbench` (7 tests), `forge_recipe` (5 tests, one of them running out of memory at every allocation), the `forge` command (2 tests; `make`, `info`, `steps`; the same recipe gives the same bytes on both compilers). Done when the editor app's window drives `Workbench`, and one shipped model in a game is built from a recipe |

Left for later from the same notes, in the order they pay: B-splines and NURBS (local control, exact circles), curvature from the Hessian to place cells and rows where a shape turns, dual contouring for hard creases (surface nets ease them), and the equation editor (lexer, parser, derivative compiler). The editable asset that stores an expression and its modifiers in place of a mesh belongs to `forge_asset` (slice 8); the graphing panels belong to the editor app.

### The editor and the asset format (owner, 2026-12-07)

The design tools become a second product, an editor app in its own repository with a licence the owner chooses, built on this kit. The app holds what a library must not: the Mach window, the viewport, panels, file dialogs and a preview in the games' look. Forge holds what the app and the engines must agree on, in `src/editor`: the asset format (`forge_asset`) and the editing operations (`forge_edit`), so an asset saved by the editor loads in a game with nothing converted and nothing lost. Heavy Water's in-game DESIGN MODE stays and runs on the same code. NOVABOY and Heavy Water stay separate games; NOVABOY's heroes Six and Genova cross into Heavy Water, and the format is how characters and pets will cross both ways.

glTF stays out of the kit's `std`-only rule by taking images already decoded from its caller; the games and the app keep the image decoder. The format may keep fixed-layout `extern struct`s on disk and convert to `V3` only where it calls the shape code.

Order, as it stands: the kit's side of 8 (mesh and model) and 9 (`MeshEdit`) is built, and slice 11 put a tool layer, recipes and a command on top. Still to come: slice 1 (terrain, which `Meta` and `Pack` need), the rest of 8, then 4 (rigs, with `MeshOptimize` and clips), then the editor repository (open a GLB, edit it, save HWMS, see it in Heavy Water unchanged), then glTF in and out.

**One mesh type (settled 2026-12-07).** There were two: the kit's own, plain vertices and indices, and Heavy Water's `render/Mesh`, which `MeshEdit` works on and the HWMS format stores. Heavy Water's is now the kit's, in the primitives tier (`src/primitives/mesh/Mesh.zig`, `forge.Mesh`), because primitives cannot import the editor tier and the bakers live there. So what `fromRings`, `fromSheet` and `forge_field.bake` make is what `forge_asset` saves and `forge_edit` edits, with nothing converted. A vertex gained a colour, white unless painted, and a fixed layout.

### Forge's own tool and framework (owner, 2026-12-07)

The owner's direction after the mesh editor moved in: Heavy Water may simply keep its copy (a mirror), and Forge grows a native mesh editing and asset creating tool and framework of its own. So the kit's copy is now the one that moves forward, and it no longer waits on Heavy Water's cutover. Slice 11 is the first of it:

- **Making.** `forge_asset.assemble` turns parts (any `forge.Mesh`, placed with a `Basis`, with a material, a tint and a cel pen) into one `Model`, one submesh a material.
- **Editing by hand.** `forge_edit.Workbench` is the tool layer: thirteen tools, the brush options, and `press`, `drag` and `release` on a ray in the model's space, with `run` for buttons and keys. What a panel shows comes back as data (`Report`, `hover`, `ring`, `handles`). The editor app's window, or a game's, drives it.
- **Editing by text.** `forge_recipe.run` makes a model from a recipe: parts, then the same editor operations as steps. A recipe is a file that can be kept, compared and rebuilt, and a caller's settings override its named numbers, so one recipe makes a family. This is the first form of the serialisable recipe proposed in [Forge_next_features.md](Forge_next_features.md) (F2), at the level of whole parts; steps for curves, sweeps and lofts are still to add.
- **The command.** `zig build` installs `forge`: `forge make <recipe> <model.hwmesh> [name=value ...]`, `forge info <model.hwmesh>`, `forge steps`.

Next, in the order that pays: recipe steps for the forged shapes (tubes, bodies, patches) and for cutting fields against each other; a second file kind that keeps the recipe beside the baked model, so an asset stays editable; the workbench's own save and load of a session; then the window, in the editor app.

### Heavy Water's copy (a mirror, or a cutover)

The mesh, the model format and the mesh editor are in the kit, and Heavy Water still builds its own copies of them (`src/render/Mesh.zig`, `src/asset/Model.zig`, `src/asset/MeshEdit.zig` and `MeshEditTests.zig`, as of its commit `9097920`). The owner may leave it so. While it is a mirror, two things hold: a file either side writes must still load on the other (the format's version and layout change only together), and a fix found on one side is offered to the other. One is owed to Heavy Water now: its `Mesh.orb` and `Mesh.drum` are wound inside out, which its renderer never shows because it draws both sides, but the mesh editor rebuilds normals from the winding, so the first sculpt stroke on either turns its normals inward. The kit's are fixed (`src/primitives/mesh/Mesh.zig`, with a test over every stock solid). The kit's editor has also gained one behaviour the mirror lacks: welded copies that face alike share a rebuilt normal, so a smooth seam does not crease after a sculpt stroke (`mesh_edit.smooth_weld`).

If the cutover is wanted instead, it touches about 140 of Heavy Water's files and wants a quiet tree:

1. In its `build.zig`, take `forge_asset` and `forge_edit` from the package and add them to the app, the tests and the kit-tests loop. The host-side `asset-compiler` imports `Model` too, so it needs the kit's modules built for the host (`b.dependency("forge", .{ .target = b.graph.host, ... })`).
2. All three files are imported as types or namespaces by path, so point their callers at the kit: `const Mesh = @import("forge").Mesh;` (about 95 files), `const Model = @import("forge_asset").Model;` (about 50) and `const MeshEdit = @import("forge_edit").mesh;` (6).
3. Rename the field `ranger_joint` to `rig_joint` (73 uses in 21 files). The kit names no game subject, and a field cannot keep an alias.
4. Delete the four files. `MeshOptimize.zig` stays in the game until rigs move (slice 4), importing the kit's types.
5. Run its `build` and `build test`, and this repository's tests on both compilers. Commit in each repository, each message naming the other's commit.

### NOVABOY's cutover (the rest of slice 0)

When the kit was split, another session had uncommitted work inside NOVABOY's `forge/` (Dawn Isle daylight, `terrain/daylight.zig`, and new land shapes in `terrain/shape.zig`). Moving the folder then would have stranded that work, so NOVABOY still builds its in-tree copy. Once that work is committed:

1. Bring the new commits across with their history: in a scratch clone of NOVABOY, `git filter-branch --subdirectory-filter forge -- main`, then in this repository `git pull <scratch clone> main` (old commits keep their ids, so only the new ones arrive; the docs commits here merge cleanly). The kit's files have since moved under `src/primitives` and `src/editor`: git follows the move for files that existed, and a file new in NOVABOY's copy (`terrain/daylight.zig`) arrives under the old `src/` path and is moved to `src/primitives/` in the merge commit.
2. In NOVABOY: add `.forge = .{ .path = "../forge" }` to `build.zig.zon` and drop `"forge"` from its `paths`; make `forgeModule` return `b.dependency("forge", .{ .target = target, .optimize = optimize }).module("forge")`; `git rm -r forge`.
3. Run NOVABOY's `build test`, `build`, and `SHOT=isle build shots`; run this repository's tests on both compilers.
4. Point NOVABOY's docs at this repository (README, `docs/Developer/Architecture_guidelines.md`, `docs/Developer/forge_migration.md`).

From then on, new kit work happens here and never in a game's tree.

## What stays in the games

Renderers and shading (NOVABOY `render/Geometry`, `shade`, `Raster`; Heavy Water `character/toon`, `raster`, `render/`), panels and menus (Heavy Water's DESIGN MODE, NOVABOY's Sound Lab screen), game content (catalogs, pets, worlds, story) and whole game systems such as NOVABOY's strategy simulation. A system can become a package of its own later; it does not belong in a design kit.

## How a move is done

1. Copy the file into the kit, under `src/primitives` if an engine builds on it or `src/editor` if only an editor does, strip its game imports, convert its maths to the kit's vectors, keep its tests.
2. Leave the game's old file as a re-export of the kit's, so callers do not change (the pattern Heavy Water's `tools/split_decls.py` uses), or, when the file is itself a type (a Zig file with fields cannot be re-exported), point its callers at the kit and delete it, as slice 2 did. Remove the copy in the other game.
3. Run the kit's tests on both compilers, then both games' test steps.
4. Commit in each repository; each message names the commit in the other.
