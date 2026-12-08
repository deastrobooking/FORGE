# Forge: features and plan

What the kit does today, the work that would make it stand out, in what order, and what "done" means for each step. The slices in [PLAN.md](PLAN.md) are the source of truth for scope and for the games' cutovers; this file adds the features around them and the order to take them in.

## 1. Available now

**Shapes from curves**
- Cubic Bézier, Catmull-Rom paths, spirals and sub-spans, all behind `evaluate(t)` and `tangent(t)`, so a game's own curve can drive a sweep.
- Rotation-minimising frames: a section follows a bend or a loop without twisting.
- Sweeps and lofts with taper, swell, ribs, ridges and twist. Superellipsoids from boxes to pillows.

**Panels, deformers and polynomials (slice 10)**
- Bézier curves of any degree, Bézier patches, and `Sheet`, the open-surface contract beside `Rings`, baked by `mesh.fromSheet`.
- Deformers (taper, bend, shear, a control lattice) run over rings or a sheet, with the normals turned to match.
- `poly`: Horner, the Chebyshev basis, harmonic heights, and `Polynomial` with exact derivatives. Compact terrain shapes: mounds, ranges, plateaus, ridges and crater rims.

**Solids as fields (`forge_field`)**
- Algebraic solids with exact gradients; union, intersection and difference, sharp and smooth.
- Normals, bracketed crossings and a Newton projection that says whether it landed. `bake` turns any field into a mesh by surface nets.

**Anatomy and creatures**
- Wings (arm, fingers, panels, flight feathers) and their membranes; jointed and muscled limbs; tails in several styles; horns and ram curls; feather blades.
- `Blueprint`: a whole creature as data, with measured height, reach and length, before anything is drawn.

**Terrain**
- Noise (hash, value, fbm, ridged, domain warp); island envelopes, terraces, volcano cones, river and canyon trenches, flat sites.
- `Grid`: a baked height field with sampling and slope. `biome.classify` sorts a climate into a niche.

**Routes and levels**
- Tracks (roads, grind rails, slides, loops, corkscrews, spiral ramps) with the frame and banking a rider needs.
- Ports that snap pieces together; `fit` says why two do not.
- Launch arithmetic for jumps, springs and cannons; `Network.reach` proves a level can be finished from its start.

**Mesh editing and the model format (`forge_edit`, `forge_asset`)**
- One mesh type for the whole kit (`forge.Mesh`): what rings, sheets and fields bake into is what the format saves and the editor edits. Everything the kit makes is wound to face outward: the stock solids, baked rings, sheets and fields.
- `Model` and the HWMS file format: materials, submeshes, bounds, skin and cel pens, with every count, range and float checked on load.
- `Editor`: picking, selection, soft transforms, sculpt and paint brushes, bone weights, a lattice, extrude, split, collapse and tearing off, each an undoable stroke. No window and no input; a game or the editor app supplies both.
- `Workbench`: the tool layer. Thirteen tools, brush options as fractions of the model's size, `press`, `drag` and `release` on a pointer ray, `run` for commands, and the gizmo, brush ring and a `Report` returned as data.
- `assemble`: a model from parts, each a mesh placed with a `Basis`, with a material, a tint and a cel pen; one submesh a material.

**Recipes and the `forge` command (`forge_recipe`, `src/editor/tool`)**
- A model as a text recipe: parts (stock solids, baked fields), then the editor's operations as steps, with named numbers a caller overrides. A wrong line fails with its number and the reason.
- `forge make`, `forge info`, `forge steps` from a terminal. The same recipe gives the same bytes on both compilers.

**Editor services (`forge_studio`)**
- Bounded undo and redo with coalesced gestures, a readout for "UNDO 3" labels, and the Z / Shift+Z rule.
- Knobs that drive several parameters, a smooth cage brush, mirror wording, an orbit camera with a rate per input device.

**Performance (`forge_perf`)**
- A benchmark harness (warm-up, repeats, best, median, worst, budget) on the caller's clock.
- Fixed pools with stale-safe handles, a spatial hash for "what is near" (non-finite points refused, huge coordinates clamped, a query of any radius costing no more than a walk over the points), and eight-lane SIMD batch loops that match the plain loops.

**Engineering properties**
- `std` only; draws nothing; reads no input; names no game subject.
- No allocator on a drawing path; ring capacities chosen at compile time with `Kit(rows, segments)`.
- Every file has a `//!` header and tests; builds on Zig 0.16.0-dev and 0.17.0. The pool, the undo history and the spatial grid are also driven by thousands of random operations against a plain model of what they should hold.
- Two tiers: `src/primitives` for what an engine builds on, `src/editor` for what an editor needs on top. Editor modules may import primitives, never the reverse, and modules reach each other by name only; `src/together.zig` builds all of them at once.

## 2. Review log

**2026-12-07, first pass**
- Fixed: `src/primitives/surfaces/rings.zig` had no tests (rule 6). Added one.
- Fixed: `src/primitives/perf/grid.zig` cast NaN, infinite and huge coordinates to integers, which is undefined behaviour and panics in safe builds. `insert` now refuses non-finite points, `query` returns nothing for a non-finite centre or radius, and cell indices clamp to the i32 range. Tests cover all three.
- Withdrawn: an earlier note said `History.push` merges into the wrong command after an undo. Rechecked: it merges into the command before the undone one, and the redo tail is dropped first, so the state is correct.
- Fixed in the cleanup pass (below): comments in `src/primitives/forge.zig` and `src/primitives/route/track.zig` named NOVABOY.
- Settled: `docs/Feature_notes.md` is a mathematics tutorial, not a feature list. Its worked examples became slice 10, and it stays as that slice's reference.
- Fixed in the cleanup pass: `query` on a huge radius looped over every cell in the range.

**2026-12-07, review at merge**
- Fixed with the move into tiers: `forge` and `forge_perf` could not be imported into the same build, because `perf/grid.zig` and `perf/batch.zig` imported `../math/vector.zig` by path and the compiler found that file in two modules. `forge_perf` now imports the `forge` module by name, as `forge_field` does, and `src/together.zig` is a test build that imports all four modules together.
- Fixed in the cleanup pass: a superellipsoid from `superquadric.rings`, baked with `mesh.fromRings`, came out with its triangles facing inward (168 of 190 in a check on a 9 by 12 ball), so a renderer that culls back faces hid it. Tubes baked facing outward.
- Fixed in the cleanup pass: `Grid.query` with a huge radius (first pass, above) no longer panicked after the clamp but walked every cell in range, which does not finish.

**2026-12-07, building the native tool**
- Fixed: the stock `orb` and `drum` were wound inside out (every triangle; the other seven solids were right). A renderer that draws both sides never shows it, but the mesh editor rebuilds normals from the winding, so the first sculpt stroke turned the normals inward and `inflate` pushed the surface in. Both are wound outward now and a test checks all nine. Heavy Water's copies still have it.
- Fixed in the cleanup pass: the editor rebuilt a vertex's normal from its own triangles only, not from its welded copies', so that a hard edge (a cube's corner) stays hard. On a smooth seam (the orb's back line, where the UVs wrap) the two copies got different normals after a sculpt stroke and the seam showed as a crease.
- Open: editing leaves a model's stored bounds alone, so brush sizes hold steady through a session. Whoever saves must call `model.computeBounds()` first; `forge_recipe.run` does. A save path in the workbench should do it too when one is written.
- Checked: `forge_recipe.run` was run with an allocation failing at every point in turn (assembling, selecting, moving, a ramp); nothing leaked and nothing was freed twice.

**2026-12-07, cleanup pass (after `3db315f`)**
- Fixed: `mesh.fromRings` now winds its triangles to agree with the rings' normals. Generators run their rings round different ways (a sweep one way, a superellipsoid the other, a mirrored basis the other again) and the contract only promises outward normals, so the baker measures and turns the lot when they disagree. Tubes are unchanged; superellipsoids now face outward. A game that drew a baked superellipsoid with back faces culled sees it appear; one that drew both sides sees no change.
- Fixed: `Grid.query` answers a circle that covers more cells than the grid holds points by walking the points, so no radius costs more than that. The answer is the same ids either way (a test sorts and compares them); the order was never promised and the comment now says so.
- Fixed: when the editor rebuilds normals, welded copies that face alike (within about 25 degrees, `mesh_edit.smooth_weld`) share one normal, and copies that face apart keep their own. A smooth seam and a pole stay smooth through a sculpt; a box's corner stays three faces. This is a behaviour the kit's editor has and Heavy Water's copy does not; files are unaffected.
- Fixed: the two comments that named a game (rule 3). `src` now names no game.
- Added: random-operation tests for `Pool`, `History` and `Grid` (Phase A's last item). Each drives thousands of operations from a fixed seed and checks the structure against what a plain model says it should hold. None found a fault.
- Checked: `zig fmt --check` is clean on both compilers, every source file has a `//!` header and at least one test.
- Still open: editing leaves a model's stored bounds alone (above). No other known defect is open in the kit.

## 3. Plan

Each phase names its exit test. A phase is done when its test passes on both compilers and, where the phase says so, in the games.

### Phase A: make the kit trustworthy (done 2026-12-07)
Cheap, no public change, and everything after depends on it.
- Done: the two NOVABOY comments reworded (rule 3). `grep -rn NOVABOY src` finds nothing.
- Done: `query`'s cost is stated in `grid.zig` and bounded in code, and tests cover radii far larger than the grid.
- Done: random-operation tests on `Grid`, `Pool` and `History` run in `build test` on both compilers.

### Phase B: heightmaps (slice 1)
- Read HWMH v1 and PGM into `terrain.Grid`; write HWMH. **Done when:** a round trip is byte-identical, and NOVABOY reads the same file through the kit with its copy deleted.
- Why first: it is the first thing a second user asks for, and `forge_asset`'s `Meta` and `Pack` need it.

### Phase C: seeded growth (slice 3)
- L-systems and space colonisation as `forge.flora`, all driven by one `Seed`. **Done when:** the same seed gives the same plant on both compilers, and a NOVABOY plant grows from it.
- Why: reproducible output is what makes generated content debuggable. A bug report can name a seed.

### Phase D: rigs (slice 4)
- Quaternion and matrix on SIMD vectors; skeleton; two-bone IK; spring bones. **Done when:** one creature in each game is posed through the kit, and a test checks IK reaches its target within tolerance.
- Open question: whether the matrix type stays column-major to match Heavy Water's `Mat4`, or the adapter converts. The plan says the adapter converts; keep that.

### Phase E: asset format (slice 8)
- Started 2026-12-07: `Mesh` and `Model` (HWMS) are in the kit and read Heavy Water's shipped files byte for byte, and `assemble` makes a model from parts. The rest of the format remains; Heavy Water keeps its own copy as a mirror unless the owner asks for the cutover ([PLAN.md](PLAN.md)).
- `forge_asset`: mesh, skin, clips, materials, sockets, versioned, with a written spec and checks. **Done when:** Heavy Water imports its mesh format from the kit, and a NOVABOY test loads an HWMS file.
- Why: this is what turns the kit into a product other people can use. It needs phases B and D first.

### Phase F: editing as operations (slice 9)
- Started 2026-12-07: the mesh editor is in the kit with its tests, with `Workbench` (the tool layer) over it and `forge_recipe` running its operations from text. `MeshOptimize` (after rigs) remains, and the window, which belongs to the editor app.
- `forge_edit`: select, extrude, split, paint, optimise, each an undoable operation on a document. **Done when:** the editor app and Heavy Water's vertex tools call the same operations.

### Phase G: levels and interchange
- Construction pieces (slice 5): arches, masonry, terrain tiles, street sockets on `route.Port`. **Done when:** a level builder refuses an impossible join before the game runs.
- glTF in and out, with images decoded by the caller so the kit stays `std` only. **Done when:** a glTF exported from the editor opens in a third-party viewer with its normals intact.

### Phase H: tooling outside the kit
- A preview program that renders a `Blueprint` or `Body` to a PNG contact sheet. It draws, so it lives in its own repository. **Done when:** a designer can render every creature in a game's catalogue without launching the game.
- `Blueprint.validate()`, returning named problems ("tail longer than reach allows"). **Done when:** the games' catalogues validate clean and a deliberately bad creature is refused with its reason.
- Published `forge_perf` numbers for each module on a stated machine, to inform ring-capacity choices. **Done when:** the README links the table.

## 4. Decisions and risks

- **Public names.** Any rename in Phases B to G lands in both games in the same session, or leaves an alias (rule 8).
- **Compiler drift.** Both compilers run in every phase's exit test. A feature that works on only one is not done.
- **Scope creep into drawing.** Previews, panels and renderers stay in games or in their own repositories. A request to draw inside `forge` is a request to change rule 2, which needs the owner.
- **Pushing and releases** are the owner's to approve (AGENTS.md). Nothing in this plan pushes or tags.

## 5. What to start with

Phase A is done. Two lines of work are open, and they do not block each other: Phase B (heightmaps), the first feature a second user will notice; and the native tool's next steps in [PLAN.md](PLAN.md) (recipe steps for forged shapes and for cutting fields, then a file that keeps the recipe beside the baked model).
