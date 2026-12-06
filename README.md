# Forge

A procedural modelling kit in plain Zig. It shapes creatures (and anything else with a centre line and a cross-section) out of curves, sweeps and lofts. It has no engine, no allocator in its drawing path, and no dependency but `std`, so any game can take this folder as it stands.

NOVABOY's pets are its first user. The design it grew from is [docs/feature/Monster_designer.md](../docs/feature/Monster_designer.md).

## What is in it

| Folder | What it gives you |
|---|---|
| `src/math` | `V2`, `V3` (Zig SIMD vectors, so a game's own points pass straight in) and `Basis`, three axes and an origin. |
| `src/curves` | `Bezier3`, `Path` (Catmull-Rom through points), `Spiral`, `span` (a stretch of a longer curve), and the rotation-minimising frame that carries a section along any of them without flipping. |
| `src/surfaces` | `Sweep` and `Tube` (one section along a curve: taper, swell, ribs, ridges, twist), `LoftProfile` and `Body` (a torso through several sections), superellipsoids, and wing membranes. |
| `src/anatomy` | Wings (arm, fingers, panels, flight feathers), jointed limbs, tails by style, horns and ram curls, feather blades. These return curves, joints and outlines; they draw nothing. |
| `src/mesh` | `fromRings`: any forged surface as vertex and index buffers with normals and UVs. |

Anything with `evaluate(t)` and `tangent(t)` is a curve, so a game can sweep along its own.

## Using it in a game

Add the module in `build.zig`:

```zig
const forge = b.createModule(.{ .root_source_file = b.path("forge/src/forge.zig"), .target = target, .optimize = optimize });
exe.root_module.addImport("forge", forge);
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

- **Immediate mode.** Walk the rings and emit quads with your own shading. NOVABOY does this in [src/render/Forge.zig](../src/render/Forge.zig), about 150 lines that are the whole of its side of the kit.
- **Baked meshes.** `forge.mesh.fromRings(allocator, torso.rings)` returns vertices and indices for a GPU buffer.

A `Tube` and a `Body` keep their frames, so `at(t, theta)` gives a point on the skin to stand a spike, a leg or a wing on.

## Conventions

- A `Basis` has x forward, y up, z to the right. Lengths passed to anatomy are in the basis's own units, so a scaled basis scales the part.
- Sweep radii are in the units of the curve's points.
- Mirror a wing by negating the basis's z.

## Tests

```
zig build test          # in this folder
```

NOVABOY's own `build test` runs them too.

## Not here yet

The feature doc also describes signed-distance fields, marching cubes, a node graph, skeletons with skin weights and sculpt brushes. Those belong to an editor that bakes meshes, and nothing in the kit needs them yet.
