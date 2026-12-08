# Forge: next features, from best-in-class engines and tools

Written for: the owner and the engineers in NOVABOY, Heavy Water 3 and the Fable prototype session, deciding what the kit builds next.

This is the research behind the next features. It names what the best tools in each area do, what Forge already has, and the feature each gap suggests. It is a sibling of [FEATURES.md](FEATURES.md) (what exists and the phase plan) and [MODULES.md](MODULES.md) (the modules as they are now). Where the research came up thin, the document says so.

**Since this was written (2026-12-07):** the model format and the mesh editor are in the kit (`forge_asset`, `forge_edit`, slices 8 and 9), and F2 has a first form as `forge_recipe`: steps that place whole parts and edit them, with named numbers a caller overrides. Question 1 of section 6 is answered by that: recipes are in the kit, and a node graph over them stays with the editor app. Steps for curves, sweeps and lofts, and F1 and F3 to F9, are still open. [PLAN.md](PLAN.md) has the current state.

## 1. What the best tools do

**Procedural modelling (Houdini, Blender Geometry Nodes).** Both build geometry as a graph of nodes. In Houdini the wires carry geometry, and every point, primitive and vertex carries named attributes that later nodes read and write. Developers in forums repeatedly describe attributes as the thing that makes the system bearable: a value follows the geometry through every operation. Blender's Geometry Nodes add simulation and repeat zones in recent versions. Sources: [Blender devtalk, Geometry Nodes](https://devtalk.blender.org/t/geometry-nodes/16108/1484), [Houdini vs Blender comparison, Tripo](https://www.tripo3d.ai/blog/houdini-vs-blender), [SideFX SOP documentation](https://www.sidefx.com/docs/houdini/nodes/sop/).

**Level-scale generation (Unreal PCG).** Unreal's Procedural Content Generation framework runs a Procedural Node Graph on a component, placed in a volume. Graph parameters are user-created values that a level can override, the same way material parameters work. Sources: [Unreal PCG overview](https://dev.epicgames.com/documentation/unreal-engine/procedural-content-generation-overview-for-unreal-engine), [Unreal PCG tutorial](https://www.gamedevcore.com/blog/ue5-pcg-tutorial-procedural-generation).

**Geometry at scale (Unreal Nanite, meshoptimizer).** Nanite streams a hierarchy of clusters so high-detail meshes cost little. meshoptimizer provides meshlet building, simplification with error bounds, and attribute-aware simplification; gltfpack and the glTF extension EXT_meshopt_compression carry the same tools into asset files. Sources: [Unreal Engine 5 overview](https://www.unrealengine.com/en-US/ue5), [meshoptimizer on DeepWiki](https://deepwiki.com/nxddsnc/gltf-to-3dtiles/4.2-mesh-optimization-(meshoptimizer)), [Nanite-style LOD notes](https://jglrxavpok.github.io/2024/01/19/recreating-nanite-lod-generation.html).

**Engine architecture (Godot's servers, Unity's ECS).** Godot separates the scene tree from a RenderingServer that can be called without any nodes; the server owns the data and the scene is a client of it. Unity's Entities package stores components in archetypes, grouped by which components an entity has, so iterating over one kind of data is a linear scan. Sources: [Godot RenderingServer, 4.4](https://docs.godotengine.org/en/4.4/classes/class_renderingserver.html), [Unity Entities overview](https://docs.unity3d.com/Packages/com.unity.entities@1.0/manual/index.html).

**Implicit surfaces (dual contouring, surface nets).** Marching cubes places vertices on cell edges. Surface nets places one vertex per cell and connects them by sign. Dual contouring uses gradients (Hermite data) to place vertices, which lets it recover sharp features that surface nets and marching cubes round off. Sources: [Dual Contouring of Signed Distance Data](https://www.cs.columbia.edu/~silviasellan/pdf/papers/dcsdd.pdf), [Contouring Signed Distance Fields by Approximating Gradients](https://onlinelibrary.wiley.com/doi/full/10.1111/cgf.70373).

**Zig game tooling (Mach).** Mach describes itself as experimental and not ready for production, and its maintainers have focused on standalone libraries. Sources: [Mach documentation](https://machengine.org/docs/), [Mach v0.4 page](https://machengine.org/v0.4).

## 2. What that means for Forge

| Lesson | Where Forge stands | Gap |
|---|---|---|
| Geometry flows with named attributes | Rings and sheets carry positions and normals only | No per-vertex attributes (colour, weight, a cel band, a material id) that survive a deform |
| A pipeline is data a level can override | `Blueprint` is data; a generator is hand-written code | No serialisable recipe with named, overridable parameters |
| Measure everything, budget it | `forge_perf` has the harness | No published numbers, and no hot loop yet measured against it in a game |
| Level-scale placement is a graph in a volume | `route` checks connectivity | No scatter, no placement by volume, no graph |
| Separate data from the thing that draws | Kit draws nothing | Already right; keep it and say so |
| Clusters and LOD for big meshes | `mesh.fromRings` makes one resolution | No decimation, no LOD levels, no error bound |
| Sharp features | Surface nets rounds them | No dual contouring option |
| Compressed, streamable assets | Asset format is planned (slice 8) | Spec does not yet name compression or LOD |

## 3. Proposed features

Ordered by how much they strengthen the kit without breaking its rules (`std` only, draws nothing, no allocator on a drawing path, names no game subject). Each has an exit test in the same style as [FEATURES.md](FEATURES.md).

### F1. Per-vertex attributes on rings and sheets
A fixed number of named float channels (`uv2`, `weight`, `band`, `id`) carried through sweeps, loft, deformers and baking. A deformer must leave attributes alone; `fromRings` must write them into the vertex buffer.
- **Why:** this is the Houdini lesson. Cel bands, skin weights for rigs, and material ids all need to survive shaping.
- **Exit test:** a deformed body keeps its attributes at every vertex; the baked mesh's vertex count and attribute layout match the rings.
- **Rule check:** capacity is a compile-time constant; no allocator in `Kit`.

### F2. Recipes: serialisable generators with overridable parameters
A `forge.recipe` value is a list of steps (curve, sweep, loft, deform, combine) with named parameters, one seed, and no code. A game overrides parameters per instance, as Unreal's graph parameters do. It is data, so it can be saved, diffed and validated.
- **Why:** this makes a creature catalogue a file rather than a set of hand-written functions, and it is what the editor app needs to edit.
- **Exit test:** the same recipe and seed yield identical rings on both compilers; a recipe with one parameter changed differs only where that parameter acts.
- **Note:** the recipe is the data format; the node-graph editor stays in the editor app (PLAN: a node graph belongs to an editor).

### F3. Seeded randomness everywhere
One `Seed` type, split into named streams, used by growth (slice 3), scatter, noise and recipes. A bug report names a seed.
- **Why:** reproducibility is what makes generated content debuggable, and both games need it for their worlds.
- **Exit test:** two streams from one seed never share a value; the same seed reproduces a plant on both compilers.

### F4. Scatter and placement by volume
A `forge.scatter` that places points inside a field (`forge_field`) or a sheet by a density function, with minimum spacing from `forge_perf.Grid`, and returns positions and a frame per point. It draws nothing.
- **Why:** this is Unreal PCG's core job, and both games place trees, props and creatures this way. It is the missing piece between terrain and levels.
- **Exit test:** no two points closer than the spacing; the count matches the density integral within a stated tolerance; the same seed gives the same points.

### F5. Decimation and LOD for baked meshes
Quadric error decimation of an indexed mesh, returning a level with a reported maximum error, plus a chain of levels picked by camera distance. Attribute-aware (uses F1).
- **Why:** `fromRings` makes one resolution. Big creatures and terrain need several, and meshoptimizer shows the method is well understood.
- **Exit test:** each level's reported error bounds the measured deviation from the source; triangle count falls to the target; attributes stay within their ranges.
- **Risk:** Godot's own note that LOD generation can introduce artifacts on skinned meshes ([Godot mesh LOD](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html)). Test skinned meshes before claiming support.

### F6. Dual contouring as a second bake
Add dual contouring to `src/primitives/field/isosurface.zig` using the field's gradients, as an option beside surface nets. Keep surface nets as the default.
- **Why:** the field module's own header says sharp creases come out eased. Dual contouring recovers them when the field supplies gradients, and the algebraic shapes do.
- **Exit test:** a box or a cut torus keeps its edge within one cell width of the true edge; a smooth shape gives the same result either way within tolerance.

### F7. Clusters for large static meshes (later)
Split a baked mesh into small clusters with bounds and an error per cluster, so a game can cull and pick detail per cluster. This is the Nanite idea at kit scale, without the streaming.
- **Why:** it is how one large landmark stays cheap. It depends on F5.
- **Exit test:** clusters cover every triangle exactly once; the cluster bounds contain their triangles.

### F8. Asset format with compression and LOD in the spec (slice 8)
Fold F1 and F5 into the `forge_asset` spec, and name a compressed form in the spec (the way glTF uses EXT_meshopt_compression) so the format can be streamed later without a version change.
- **Why:** the format is the product's long-lived promise. Adding LOD and compression later means a new version; naming them now costs nothing.
- **Exit test:** a file with two LOD levels and one attribute round-trips through the reader and writer.

### F9. Structure-of-arrays batch loops as a published pattern
`forge_perf.batch` already has eight-lane loops. Add a short guide (in the perf module's header) on laying out components as columns, which is what Unity's archetypes do implicitly, and measure one hot loop in each game with `bench`.
- **Why:** the owner's slice 7 is done in the kit but not yet used by either game. This closes that gap without an ECS.
- **Exit test:** one hot loop per game is timed before and after, with numbers in the README.

### F10. Keep the engine-agnostic line
Do not add a renderer, a window or an engine to the kit. Mach is still experimental, and the kit's independence from it is an advantage for both games.
- **Why:** the research says the best-in-class tools separate data from the thing that draws; that is already Forge's rule 2.
- **Exit test:** `grep -r "mach" src` finds nothing, and the rule stays in [PLAN.md](PLAN.md).

## 4. Order

1. **F3 seeds** and **F1 attributes**: small, and F2, F4, F5 and F8 all depend on them.
2. **F2 recipes** and **F4 scatter**: this is where the kit starts to feel like a product.
3. **F5 decimation**, then **F6 dual contouring**: quality for baked meshes.
4. **F7 clusters** and **F8 format** after the above are stable.
5. **F9** runs alongside everything, as measurement.

## 5. Research gaps

- Blender Geometry Nodes and Houdini SDF volume workflows: the search returned no primary documentation. Check SideFX and Blender release notes before relying on any claim about them.
- glTF 2.0 skinning and animation extensions: not covered by the search. Check the Khronos glTF specification before writing F8.
- Unity DOTS and Godot architecture: the results were documentation pages from several versions, so the descriptions above are general, not version-specific.
- Recent 2026 feature lists for all of the above: thin. Treat the claims in this document as direction, not as a current feature list.

## 6. Open questions for the owner

1. Is F2 (recipes) in the kit or in the editor app? The plan puts node graphs in the editor; a serialisable recipe is data, and the proposal says it belongs in the kit. Confirm.
2. Does F5 (decimation) need a licence check if it follows meshoptimizer's method? The method is published; the code is not used here. Confirm the kit writes its own.
