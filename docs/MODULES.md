# Forge modules: reference and research notes

Written for: engineers in the games and the Fable prototype session who need to know what each module does, what it is for, and what is still open.

**Status (2026-12-07):** the modules below marked *uncommitted* are in the working tree and are not yet in a commit. `zig build test` passes on 0.16.0-dev and 0.17.0 with them present. Their public names may still change while the prototype session works; treat them as a draft until they are committed.

## Map

| Module | Import | What it is | Status |
|---|---|---|---|
| kit | `@import("forge")` | Curves, sweeps, lofts, superquadrics, anatomy, meshes, blueprints, terrain, routes | Committed |
| studio | `@import("forge_studio")` | Undo, knobs, brushes, mirror wording, orbit camera | Committed |
| perf | `@import("forge_perf")` | Benchmark harness, pools, spatial grid, SIMD batch loops | Committed; batch additions uncommitted |
| field | `@import("forge_field")` | Solids as fields: algebraic shapes, boolean and smooth combinations, skin finding, surface-nets bake | Uncommitted |

Inside the kit, the new pieces are `forge.poly` (polynomials), `forge.bezier` (Bézier curves and surfaces), `forge.Sheet` and `forge.deform` (open surfaces and deformers).

## Polynomials (`src/math/polynomial.zig`, uncommitted)

- `powi` (repeated squaring), `horner` (nested evaluation), `chebyshev`, `harmonic` (n-fold ridges, the saddle family).
- `Polynomial`: any polynomial in x, y, z as a list of `Term`s, with exact derivatives. Its arithmetic is in f64 and returns f32 at the edge (`field`).
- **Why f64:** a sixteenth power uses up an f32's digits. **Keep inputs near -1..1** by dividing by the shape's size first; high powers stay well behaved only there.

## Bézier curves and patches (`src/curves/bezier.zig`, `src/surfaces/bezier_patch.zig`, uncommitted)

- `Bezier3`, `Bezier`, and `deCasteljau` for curves of any control count.
- `BezierPatch(across, along)`: a grid of control points giving `at(u, v)` and `normal`. Four by four is a bicubic panel (a plate, a visor); six by six adds room for a crease and a flare in one panel.
- A patch fills a `Sheet` with `sheet.sample`, and patches that share an edge row make a larger skin.

## Sheets (`src/surfaces/sheet.zig`, uncommitted)

- The open-surface contract, beside `Rings` (which is for closed volumes). `rows` by `cols` points with a normal at each.
- `u` runs across the columns, `v` along the rows, both 0..1. Normals follow the right-hand rule from `v` to `u`, so ground laid out with u along x and v along z faces up.
- `sample` fills a sheet from anything with `at(u, v)`; `facing` gives the normal, and a surface's own normal is used over the measured one when it has one.
- `Kit(rows, segments).surface(source, rows, cols)` is the kit-side constructor.

## Deformers (`src/surfaces/deform.zig`, uncommitted)

- `Taper` (widen or narrow by height), `Bend`, `Shear`, and `Lattice(nx, ny, nz)` (a handful of control points pushing a whole model about).
- Anything with `apply(point)` is a deformer. `apply(deformer, surface)` runs one over rings or a sheet and turns the normals with it. `normal` gives the turned normal for one point.
- Deformers work in the shape's own space, before a `Basis` places it: up is y, forward x, right z. Their polynomials list coefficients lowest power first.

## Solids as fields (`src/forge_field.zig` and `src/field/`, uncommitted)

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
- **Open question:** `README.md` still says signed-distance fields and marching cubes "belong to an editor… as a module of their own". This module is that module, so the README's "Not here yet" should be updated once it is committed. The plan's slice list does not yet name it.

## Batch maths (`src/perf/batch.zig`, uncommitted additions)

- `horner` over a whole row of x values, for a profile or height curve.
- `powi` on every lane.
- `superellipsoid` at many points, for sampling a solid at every grid corner, the hot loop of baking.
- Each has a plain-loop answer it must match; the perf tests compare them.

## Open questions for the owner

1. Should `forge_field` get its own slice in `PLAN.md`, and does it count as the "editor" module the plan defers?
2. Do deformers stay in `forge` (they act on rings and sheets, which are in `forge`), or move with `forge_field` once it is committed?
3. The polynomial's f64 arithmetic is the first use of f64 in the kit. Is that acceptable for both games' targets, or should it be opt-in?
4. Which of the uncommitted modules should land first, and as how many commits? The prototype session is still changing `forge.zig`, so that file is the one most likely to conflict.

## Verified

- `python3 tools/zig.py build test` passes on the pinned compiler with the uncommitted tree.
- `FORGE_ZIG=0.17.0 python3 tools/zig.py build test` passes on the next compiler.
- I did not run any game's test step against these modules.
