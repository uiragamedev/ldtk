---
name: ldtk-levels
description: Create and edit levels in LDtk projects (.ldtk, .ldtkl files) with the ldtk-cli command. Use when asked to build, generate, change, populate, resize, inspect or check LDtk levels, or whenever a task would modify a .ldtk or .ldtkl file.
---

# Editing LDtk levels

Use `ldtk-cli` for every change. **Never edit `.ldtk` or `.ldtkl` files by hand or with your own script**: auto-layer tiles, neighbours and cached values would become wrong.

If `ldtk-cli` isn't found, look for it in the LDtk app: `LDtk.app/Contents/extraFiles/cli/ldtk-cli` on macOS (in `/Applications` or `~/Applications`), or `extraFiles/cli/ldtk-cli` in the app folder. It requires Node.js.

## Workflow

1. **Learn the project.** `ldtk-cli inspect game.ldtk` lists the exact layer, entity, field, enum and level names. Don't guess them.
2. **Look at existing levels** before designing: `ldtk-cli render-text game.ldtk --level Level_0`. Match their scale and style.
3. **Write the operations** to a JSON file.
4. **Check them:** `ldtk-cli apply game.ldtk ops.json --dry-run`. Fix errors, read `warnings`.
5. **Apply:** same command without `--dry-run`.
6. **Verify:** `render-text` on each changed level, and `ldtk-cli validate game.ldtk`. Validate can also report problems that were there before.

A failed `apply` saves nothing, so fix the operations and run the whole file again. After a successful one, don't run the same file again: it would create duplicates.

## Example

```json
{"ops": [
  {"op": "createLevel", "id": "Cave_1", "x": 512, "y": 0, "width": 256, "height": 128},
  {"op": "paintIntGrid", "level": "Cave_1", "layer": "Collisions",
   "rows": [
     "################",
     "#..............#",
     "#..............#",
     "#.....==.......#",
     "#..............#",
     "#..............#",
     "################",
     "################"],
   "legend": {"#": "walls", "=": "platform", ".": 0}},
  {"op": "addEntity", "level": "Cave_1", "entity": "Door", "cell": [14, 5], "ref": "exit"},
  {"op": "addEntity", "level": "Cave_1", "entity": "Button", "cell": [3, 5], "fields": {"targets": ["exit"]}}
]}
```

## Operations

| Operation | Properties (`?` = optional) |
|---|---|
| `createLevel` | `x`, `y`, `id?`, `width?`, `height?`, `depth?`, `bgColor?`, `after?`, `world?` |
| `updateLevel` | `level`, `id?`, `x?`, `y?`, `depth?`, `width?`, `height?`, `bgColor?` |
| `duplicateLevel` | `level`, `x`, `y`, `id?`, `depth?` |
| `deleteLevel` | `level` |
| `setLevelFields` | `level`, `fields` |
| `paintIntGrid` | `level`, `layer`, then `cells` or `rect` with `value`, or `rows` with `legend` and `at?` |
| `paintTiles` | same with `tile` instead of `value`, plus `flipX?`, `flipY?`, `stack?` |
| `eraseTiles` | `level`, `layer`, `cells` or `rect` |
| `addEntity` | `level`, `entity`, `cell` or `px`, `layer?`, `width?`, `height?`, `fields?`, `ref?` |
| `updateEntity` | `iid` or `ref`, then any of `cell`, `px`, `width`, `height`, `fields` |
| `deleteEntity` | `iid` or `ref` |

**Field values:** enum = value name, color = `"#ff8800"`, point = `[cellX, cellY]`, tile = `[x, y, width, height]` in pixels, entity reference = IID or `ref` name, array = JSON array, `null` = default.

## Coordinates

- Level `x`, `y`, `width` and `height` are in **pixels**. Cells are in **grid units**: divide pixels by the layer's `gridSize`.
- Cell `[0, 0]` is the top-left corner, and y goes down.
- `cell` for an entity is the cell it stands in. For something standing on the floor, use the empty cell just above the floor.
- Every row in `rows` should have width / gridSize characters. Count them.
- A space in `rows` leaves the cell unchanged. Use a legend entry with `0` to erase.

## Pitfalls

- **Auto-layers are automatic.** Only paint the IntGrid they depend on, never their tiles.
- **GridVania worlds:** level positions and sizes must be multiples of `worldGrid`.
- **Linear worlds:** `x` and `y` are ignored. Use `after`.
- **Auto-named levels** are renumbered when levels are added or removed. Give new levels an `id`, and read `warnings`.
- **Entity limits:** if an entity is unique, move the existing one with `updateEntity` instead of adding another.
- **Not possible here:** new layers, entities, enums, tilesets or rules, and PNG or Tiled exports. Ask the user to do it in the LDtk editor.
- **"Older format" error:** ask the user to open and save the project in LDtk first.
- If the project is open in LDtk, the editor offers to reload it. Tell the user to save their own changes before you apply yours.
