# Forge: the shared design kit

**Status:** active, started 2026-12-06. Owner's direction: the design tools of NOVABOY and Heavy Water 3 move into this package so each game, and the next one in the series, builds them once.

## Why

Until now the two games shared design code by copying it. Ten NOVABOY files name Heavy Water 3 as their source: the HWMH heightmap decoder (`world/Heightmap.zig`), the Hawaiʻi coast (`world/IslandTerrain.zig`), the ocean swell (`nature/Swell.zig`, after `WaterMotion`), the crop table, the stadium sports, the toon shape language, the arcade cabinet drawing and three story files. Each copy starts drifting the day it lands.

Heavy Water 3 had already reached the same rule inside one game: tools that more than one editor uses live in `src/studio/` and name no subject ("Design tools are shared downward", owner, 2026-12-01). Forge applies that rule one level further down, across games.

## The shape of the package

One repository, several modules, each depending on `std` alone, so a game imports only what it needs:

| Module | Holds | State |
|---|---|---|
| `forge` | Maths, curves, sweeps, lofts, superquadrics, membranes, anatomy, meshes from rings, creature blueprints, terrain (noise, shapes, grid, biomes) | Built. Later slices add heightmaps, the swell, growth and rigs |
| `forge_studio` | Editor services that name no subject: undo history, knobs and presets, brushes, the mirror, the orbit view | Slice 2 |
| `forge_sound` | Chip synths, drums, effects, songs as text | Slice 6, optional |

## Rules every module keeps

1. **`std` only.** No Mach, no game module, no compatibility shim. Heavy Water's `enum_compat` is dropped from anything that moves in.
2. **Draws nothing, reads no device.** A module returns rings, heights, curves, documents and samples. Renderers, panels, menus and input routing stay in each game.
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

For release builds a game can pin a commit of https://github.com/deastrobooking/FORGE (`.url = "git+https://github.com/deastrobooking/FORGE#<commit>"` with its `.hash`, which `zig fetch --save` writes) instead of the sibling path, and record the kit commit it shipped with.

## Slices

| Slice | Work | From | Done when |
|---|---|---|---|
| **0. Split and wire** | Forge becomes its own repository with its history; both games take it as a path dependency | NOVABOY `forge/` | **Repository: built** (3 commits of history, 34 tests on both compilers). **Heavy Water: built** (`src/creature/Forge.zig`, its test, and the kit's tests in its test step). **NOVABOY: waiting**, see below |
| 1. Terrain copies | HWMH v1 heightmaps and the PGM importer into `forge.terrain`; NOVABOY's cut-down decoder deleted; the swell and `WaterMotion` merged | HW3 `procedural/terrain/Heightmap.zig` (359 lines, std only), `WaterMotion.zig`; NOVABOY `world/Heightmap.zig`, `nature/Swell.zig` | Both games read HWMH and the swell through the kit; no copy left |
| 2. `forge_studio` | Undo history, knob, brush, mirror, orbit view; Heavy Water's files become re-exports so no caller changes | HW3 `studio/History`, `Knob`, `Brush`, `Symmetry`, `OrbitView` (458 lines, std only) | NOVABOY has its first undo (the Sound Lab or the character studio) |
| 3. Growth | L-systems and space colonization as `forge.flora` | HW3 `procedural/flora/LSystem`, `SpaceColonization`, `procedural/Seed` (710 lines) | A NOVABOY plant grows from it (the nature-forge direction) |
| 4. Rigs | Quaternion and matrix on SIMD vectors; skeleton, two-bone IK and spring bones; Heavy Water's curve and loft merged with the kit's | HW3 `character/skeleton`, `ik`, `spring`, `curve`, `loft` | One creature in each game is posed through the kit |
| 5. Construction | Arches, masonry, terrain tiles, grade stamps, street sockets | NOVABOY `world/construction/` (398 lines; one import of `course/list.zig` to cut first) | Heavy Water's block building can use the pieces |
| 6. Sound (optional) | The Sound Lab engine and Heavy Water's Groovebox side by side, then merged where they agree | NOVABOY `music/` (about 2,900 std-only lines), HW3 `audio/Synth`, `Groovebox` | Decided before starting |

### NOVABOY's cutover (the rest of slice 0)

When the kit was split, another session had uncommitted work inside NOVABOY's `forge/` (Dawn Isle daylight, `terrain/daylight.zig`, and new land shapes in `terrain/shape.zig`). Moving the folder then would have stranded that work, so NOVABOY still builds its in-tree copy. Once that work is committed:

1. Bring the new commits across with their history: in a scratch clone of NOVABOY, `git filter-branch --subdirectory-filter forge -- main`, then in this repository `git pull <scratch clone> main` (old commits keep their ids, so only the new ones arrive; the docs commits here merge cleanly).
2. In NOVABOY: add `.forge = .{ .path = "../forge" }` to `build.zig.zon` and drop `"forge"` from its `paths`; make `forgeModule` return `b.dependency("forge", .{ .target = target, .optimize = optimize }).module("forge")`; `git rm -r forge`.
3. Run NOVABOY's `build test`, `build`, and `SHOT=isle build shots`; run this repository's tests on both compilers.
4. Point NOVABOY's docs at this repository (README, `docs/Developer/Architecture_guidelines.md`, `docs/Developer/forge_migration.md`).

From then on, new kit work happens here and never in a game's tree.

## What stays in the games

Renderers and shading (NOVABOY `render/Geometry`, `shade`, `Raster`; Heavy Water `character/toon`, `raster`, `render/`), panels and menus (Heavy Water's DESIGN MODE, NOVABOY's Sound Lab screen), game content (catalogs, pets, worlds, story) and whole game systems such as NOVABOY's strategy simulation. A system can become a package of its own later; it does not belong in a design kit.

## How a move is done

1. Copy the file into the kit, strip its game imports, convert its maths to the kit's vectors, keep its tests.
2. Leave the game's old file as a re-export of the kit's, so callers do not change (the pattern Heavy Water's `tools/split_decls.py` uses). Remove the copy in the other game.
3. Run the kit's tests on both compilers, then both games' test steps.
4. Commit in each repository; each message names the commit in the other.
