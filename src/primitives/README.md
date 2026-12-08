# Primitives

What a game engine builds on. Everything here makes shapes, numbers or measurements and hands them back; nothing draws, reads a device, or knows about an editor.

| Module | Root | Folders |
|---|---|---|
| `forge` | `forge.zig` | `math`, `curves`, `surfaces`, `anatomy`, `mesh`, `creature`, `terrain`, `route` |
| `forge_field` | `field/field.zig` | `field` |
| `forge_perf` | `perf/perf.zig` | `perf` |

Rules for this tier, on top of the kit's own ([../../docs/PLAN.md](../../docs/PLAN.md)):

- Nothing here imports from `src/editor`. That is why the mesh type lives here (`mesh/Mesh.zig`): the bakers in this tier make it, and the editor tier above saves and edits the same one.
- Every mesh made here is wound to face outward (counter-clockwise seen from outside), with normals that agree. The editor tier rebuilds normals from the winding, so a new builder needs the test the stock solids have.
- `forge_field` and `forge_perf` take the kit's vectors and mesh from `@import("forge")`, never by a path into its folders.
- A new module gets its own folder with its root file inside, an entry in `build.zig`, and a line in `src/together.zig`.
