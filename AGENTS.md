# Working in Forge

Forge is the design kit shared by NOVABOY (`../NOVABOY`) and Heavy Water 3 (`../Heavy-Water-3`). Both games build against this working copy through a path dependency, so a change here reaches both the next time either builds. The plan, the slices and the rules are in [docs/PLAN.md](docs/PLAN.md); read its "Rules every module keeps" before changing anything.

## Before saying a change is done

```
python3 tools/zig.py build test                   # pinned compiler
FORGE_ZIG=0.17.0 python3 tools/zig.py build test  # next compiler
```

Then, if a public name or behaviour changed, run each game's tests that touch the kit:

- NOVABOY: `python3 tools/zig.py build test` (the kit's tests and the pets' and Dawn Isle's tests run in it).
- Heavy Water 3: `python3 tools/zig.py build test -Dtest-filter=forge` (its adapter `src/creature/Forge.zig` and the kit's own tests).

## Rules in short

- `std` only. No Mach, no game module, no `enum_compat`.
- Nothing here draws, reads input or names a game's subject. The `forge` command (`src/editor/tool`) alone reads arguments and files, and no module imports it.
- No allocator while a surface is made; capacities are compile-time (`Kit`).
- Every file has a `//!` header and its own tests.
- Primitives (what an engine builds on) live in `src/primitives`; editor features live in `src/editor`. Editor modules may import primitives, never the reverse.
- A module reaches another by name (`@import("forge")`), never by a path into its folder. `src/together.zig` builds every module at once to prove it; add a new module to it and to `build.zig`.
- A public rename lands in both games in the same session, or the old name stays as a marked alias until both have moved.
- Kit work happens in this repository, never in a copy inside a game.
- The games' working trees are shared with other sessions: edit a game only through its adapter and build files, and leave uncommitted changes you did not make alone.
- Pushing, creating a remote and tagging releases are the owner's to approve.
