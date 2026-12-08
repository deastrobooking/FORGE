# Forge modules: reference and research notes

Written for: engineers in the games and the Fable prototype session who need to know what each module does, what it is for, and what is still open.

**Status (2026-12-07):** everything below is committed. The polynomial, patch, sheet, deformer and field modules are slice 10 in [PLAN.md](PLAN.md); the mesh, the model format and the mesh editor are slices 8 and 9; the native tool is slice 11. `zig build test` passes on 0.16.0-dev and 0.17.0. No game uses the modules of slices 8 to 11 yet, so their public names can still change without a rename in the games.

## Map

| Module | Import | What it is | Status |
|---|---|---|---|
| kit (primitives) | `@import("forge")` | Curves, sweeps, lofts, superquadrics, anatomy, meshes, blueprints, terrain, routes | Committed |
| asset (editor) | `@import("forge_asset")` | `Model` and the HWMS file format; `assemble`, a model from placed parts; names the kit's `Mesh` too | Committed (slices 8 and 11); Heavy Water keeps its own copy of the format |
| edit (editor) | `@import("forge_edit")` | `Editor`: mesh editing as undoable operations on a model. `Workbench`: tools, brush options and press, drag, release on pointer rays | Committed (slices 9 and 11); Heavy Water keeps its own copy of the editor |
| recipe (editor) | `@import("forge_recipe")` | A model from a text recipe: parts, then editor operations as steps, with overridable named numbers | Committed (slice 11) |
| the `forge` command | none: `src/editor/tool/main.zig` | `make`, `info`, `steps` from a terminal | Committed (slice 11) |
| studio (editor) | `@import("forge_studio")` | Undo, knobs, brushes, mirror wording, orbit camera | Committed |
| perf (primitives) | `@import("forge_perf")` | Benchmark harness, pools, spatial grid, SIMD batch loops | Committed |
| field (primitives) | `@import("forge_field")` | Solids as fields: algebraic shapes, boolean and smooth combinations, skin finding, surface-nets bake | Committed (slice 10); no game bakes with it yet |

The source is in two tiers: `src/primitives` (what an engine builds on) and `src/editor` (what an editor needs on top: `forge_studio`, `forge_asset`, `forge_edit`, `forge_recipe` and the `forge` command). Editor modules may import primitives, never the reverse, and every module reaches another by name. `field` and `perf` both import the kit.

Inside the kit, the new pieces are `forge.poly` (polynomials), `forge.Bezier` and `forge.BezierPatch` (Bézier curves and patches), `forge.sheet` and `forge.deform` (open surfaces and deformers).

## Polynomials (`src/primitives/math/polynomial.zig`)

- `powi` (repeated squaring), `horner` (nested evaluation), `chebyshev`, `harmonic` (n-fold ridges, the saddle family).
- `Polynomial`: any polynomial in x, y, z as a list of `Term`s, with exact derivatives. Its arithmetic is in f64 and returns f32 at the edge (`field`).
- **Why f64:** a sixteenth power uses up an f32's digits. **Keep inputs near -1..1** by dividing by the shape's size first; high powers stay well behaved only there.

## Bézier curves and patches (`src/primitives/curves/bezier.zig`, `src/primitives/surfaces/bezier_patch.zig`)

- `Bezier3`, `Bezier`, and `deCasteljau` for curves of any control count.
- `BezierPatch(across, along)`: a grid of control points giving `at(u, v)` and `normal`. Four by four is a bicubic panel (a plate, a visor); six by six adds room for a crease and a flare in one panel.
- A patch fills a `Sheet` with `sheet.sample`, and patches that share an edge row make a larger skin.

## Sheets (`src/primitives/surfaces/sheet.zig`)

- The open-surface contract, beside `Rings` (which is for closed volumes). `rows` by `cols` points with a normal at each.
- `u` runs across the columns, `v` along the rows, both 0..1. Normals follow the right-hand rule from `v` to `u`, so ground laid out with u along x and v along z faces up.
- `sample` fills a sheet from anything with `at(u, v)`; `facing` gives the normal, and a surface's own normal is used over the measured one when it has one.
- `Kit(rows, segments).surface(source, rows, cols)` is the kit-side constructor.

## Deformers (`src/primitives/surfaces/deform.zig`)

- `Taper` (widen or narrow by height), `Bend`, `Shear`, and `Lattice(nx, ny, nz)` (a handful of control points pushing a whole model about).
- Anything with `apply(point)` is a deformer. `apply(deformer, surface)` runs one over rings or a sheet and turns the normals with it. `normal` gives the turned normal for one point.
- Deformers work in the shape's own space, before a `Basis` places it: up is y, forward x, right z. Their polynomials list coefficients lowest power first.

## Solids as fields (`src/primitives/field/`, root `field.zig`)

A field gives each point a number: negative inside, zero on the skin, positive outside. The module is split four ways:

- `shape`: algebraic solids (`Superellipsoid`, `Torus`, `Goursat`, `Heart`, `Barth`), and `moved` to place one elsewhere. They have exact gradients.
- `csg`: `unite`, `intersect`, `subtract`, `complement`, and smooth versions of the three over a band `k`.
- `solve`: `gradient`, `normal`, `distance` (a first estimate, good near the skin only), `crossing`, `bracket`, and `project` (landing a loose point on the skin).
- `isosurface`: `bake` takes a `Box` and `Options`, samples the field at cell corners, and returns a `forge.mesh.Mesh`.

Only `bake` takes an allocator. Do not call it per frame.

### Research notes on the field module

- **Surface nets, not marching cubes.** `isosurface.zig` places one vertex per cell the skin passes through and joins them with quads. The header gives the reasons: no lookup tables, quads that follow the shape, and one vertex a cell. The cost is that a sharp crease comes out eased by the cell size.
- **Detail finer than a cell is lost.** This is a property of the method, not a bug. A caller that needs fine detail should shrink the box or raise the cell count, and pay for it in bake time.
- **Algebraic fields are not distances.** Smooth blends use the field's own values, so `k` must be tuned by eye, or each value divided by its gradient length first (`solve.distance`). This is why the module keeps `distance` separate from `value`.
- **Gradients are exact where the shape supplies them,** and measured otherwise (`solve.measured`). Normals are as exact as the field, which is the point of baking from fields rather than from triangles.
- **Settled:** the README used to defer fields and marching cubes to "a module of their own". This is that module. It is slice 10 in the plan, and the README's "Not here yet" now lists only what is still missing.

## Batch maths (`src/primitives/perf/batch.zig`)

- `horner` over a whole row of x values, for a profile or height curve.
- `superellipsoid` at many points, for sampling a solid at every grid corner, the hot loop of baking.
- Each has a plain-loop answer it must match; the perf tests compare them.

## Mesh, model and mesh editor (`src/primitives/mesh/Mesh.zig`, `src/editor/asset/Model.zig`, `src/editor/edit/mesh_edit.zig`)

- `Mesh`: vertices (position, normal, UV, colour; 44 bytes, fixed layout) and `u32` indices. The file is the type. **Winding:** a triangle's corners run counter-clockwise seen from outside, and everything the kit makes follows it: the nine stock solids, `fromRings` (which winds by the rings' normals), `fromSheet` and `forge_field.bake`. The editor relies on it when it rebuilds normals.
- `Model`: a mesh cut into submeshes, each with a material, plus bounds, an optional skin (four weighted bones a vertex) and an optional cel pen a vertex. `encode` and `decode` are the HWMS format; versions 1 to 5 load, and what is written is 3, 4 or 5 by what the model carries. `decode` checks every count, index and float before it returns.
- `Editor`: works in place on a model it does not own. A stroke (`begin` to `end`) is one undo step; face operations (extrude, delete, split, collapse) are steps of their own and must not sit inside a stroke. Vertices at the same place are a welded group and move together.
- **Normals after an edit:** rebuilt from the triangles round each vertex. Welded copies that face alike (`smooth_weld`, about 25 degrees) share one normal, so a seam in a smooth skin stays invisible; copies that face apart are a hard edge and keep their own.
- **Bounds:** editing does not refresh a model's stored bounds, so sizes taken from them hold steady through a session. Call `model.computeBounds()` before saving.
- **The mirror:** Heavy Water builds its own copies of these three. Files written by either load in the other. The kit's differ in the field name `rig_joint`, the outward orb and drum, and the shared normals above.

## The native tool (`src/editor/asset/assembly.zig`, `src/editor/edit/workbench.zig`, `src/editor/recipe/`, `src/editor/tool/`)

- `assemble(allocator, parts)`: each `Part` borrows a mesh and carries a `Basis`, a `Material`, a tint and a pen. Parts with the same material share a submesh. A basis may stretch or mirror: normals are carried by the cofactors of the basis, and a mirrored part has its triangles turned. Refuses an empty list, a flat basis, a bad index and a seventeenth material.
- `Workbench`: `init(allocator, &model)`, then `press(ray, extend)`, `drag(ray)`, `release()`, `run(command)`, `tearOff`. Rays are in the model's space. Lengths in `Options` are fractions of `span()`, the model's largest extent. A drag is one undo step; selection is never one. `run` closes any drag first, because the editor's face operations are steps of their own.
- **Why data and not text:** the workbench returns a `Report` (`selected`, `sampled`, `stepped`, `faces`, `nothing_selected`, `no_bone`) and leaves the words to whoever draws the panel, so the kit names no language and no game.
- `forge_recipe.run(allocator, text, settings, ?*Diagnostic)`: parts first, then edits; the model is assembled when the first edit step arrives, and a part after that is an error. A step with nothing selected works on everything (as the editor's fills do), except `extrude` and `delete`, which need faces. `steps` is the list a tool prints.
- **Limits:** 32 named numbers, 96 cells an axis for a baked field, and the format's own (16 materials, about a million vertices).
- The `forge` command exits 1 with `file:line: reason` on a bad recipe and 2 on bad usage.

## Open questions for the owner

1. Do deformers stay in `forge` (they act on rings and sheets, which are in `forge`), or move into `forge_field`?
2. The polynomial's f64 arithmetic is the first use of f64 in the kit. Is that acceptable for both games' targets, or should it be opt-in?
3. The `forge` command made the kit's first executable, as an exception to rule 2 that no module imports. Does it stay here, or move to the editor app's repository when that exists?

Answered since: recipes live in the kit, as `forge_recipe` (the owner's direction of 2026-12-07 for a native asset tool); a node graph over them still belongs to the editor app.

## Verified

- `python3 tools/zig.py build test` passes on the pinned compiler: 151 tests in nine test builds (`forge` 66, `forge_field` 14, `forge_perf` 9, `forge_studio` 10, `forge_asset` 12, `forge_edit` 32, `forge_recipe` 5, the command 2, all together 1).
- `FORGE_ZIG=0.17.0 python3 tools/zig.py build test` passes on the next compiler, the same 151.
- `zig fmt --check src build.zig` is clean on both.
- Heavy Water 3's `build test -Dtest-filter=forge` passes with these modules in the kit. NOVABOY builds its in-tree copy until its cutover, so its tests say nothing about them yet.
