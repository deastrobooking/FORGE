# Editor features

What an editor needs on top of the primitives: the services and operations every design tool should share, so each game's editors and the editor app keep the same rules. They still draw nothing and read no device. A game or the app supplies the window, the panels and the input, and decides what an edit means.

| Module | Root | Holds |
|---|---|---|
| `forge_studio` | `studio/studio.zig` | Undo and redo, knobs, the cage brush, the mirror's wording, the orbit view |
| `forge_asset` | `asset/` (slice 8) | The asset format the editor saves and the engines load |
| `forge_edit` | `edit/` (slice 9) | Mesh editing as operations on a document: select, sculpt, extrude, split, paint, optimise |

Rules for this tier, on top of the kit's own ([../../docs/PLAN.md](../../docs/PLAN.md)):

- An editor module may import primitives (`@import("forge")`, declared in `build.zig`). Primitives never import an editor module, so a game that wants no editor compiles none of this.
- Modules reach each other by name, never by path.
- A new module gets its own folder with its root file inside, an entry in `build.zig`, and a line in `src/together.zig`.
