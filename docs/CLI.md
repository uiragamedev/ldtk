# LDtk command line tool

`ldtk-cli` inspects and edits LDtk projects without opening the editor. It runs LDtk's own code, so auto-layers and saved files are the same as if you had used the editor.

It requires [Node.js](https://nodejs.org).

## Setup

| From | Command |
|---|---|
| Source | `haxe cli.hxml`, then `app/extraFiles/cli/ldtk-cli` |
| macOS app | `LDtk.app/Contents/extraFiles/cli/ldtk-cli` |
| Windows / Linux app | `extraFiles/cli/ldtk-cli` in the app folder |

To use it from anywhere on macOS or Linux, link it to a folder of your `PATH`:

```sh
ln -s "/path/to/extraFiles/cli/ldtk-cli" ~/.local/bin/ldtk-cli
```

## Commands

```
ldtk-cli inspect <project> [--level ID]
ldtk-cli render-text <project> --level ID [--layer ID]
ldtk-cli apply <project> <ops.json | -> [--dry-run]
ldtk-cli rebuild <project> [--level ID] [--dry-run]
ldtk-cli validate <project>
```

- **inspect** lists layers, IntGrid values, entities and their fields, enums, tilesets and levels. With `--level`, it describes one level and its entities.
- **render-text** prints a level as text. IntGrid values from 1 to 9 are printed as digits.
- **apply** runs operations from a JSON file, or from standard input with `-`.
- **rebuild** recalculates auto-layers.
- **validate** reports missing or invalid values. It exits with 1 if there are any.

Results are JSON on standard output, except for `render-text`. Errors are JSON on standard error: `{"ok":false,"error":"ops[2] (paintIntGrid): ..."}`.

Exit codes: `0` success, `1` failure (nothing was saved), `2` wrong usage.

## Operations

```json
{"ops": [
  {"op": "createLevel", "id": "Cave_1", "x": 512, "y": 0, "width": 256, "height": 128},
  {"op": "paintIntGrid", "level": "Cave_1", "layer": "Collisions", "at": [0, 6],
   "rows": ["################", "#..............#"], "legend": {"#": "walls", ".": 0}},
  {"op": "addEntity", "level": "Cave_1", "entity": "Player", "cell": [2, 5], "ref": "hero", "fields": {"life": 3}}
]}
```

Operations run in order, in memory. If one fails, nothing is saved.

Levels, layers and worlds are named by identifier or IID.

### Levels

| Operation | Required | Optional |
|---|---|---|
| `createLevel` | `x`, `y` (pixels) | `id`, `width`, `height`, `depth`, `bgColor`, `after`, `world` |
| `updateLevel` | `level` | `id` (new name), `x`, `y`, `depth`, `width`, `height`, `bgColor` |
| `duplicateLevel` | `level`, `x`, `y` | `id`, `depth` |
| `deleteLevel` | `level` | |
| `setLevelFields` | `level`, `fields` | |

- In linear worlds, `x` and `y` are ignored. Use `after` to choose where a new level goes.
- In GridVania worlds, positions and sizes must be multiples of the world grid.
- Resizing keeps the top-left corner in place. Entities left outside are deleted, with a warning.
- `world` is required only when the project has several worlds.
- LDtk renumbers auto-named levels (such as `Level_3`) when others are added or removed. Within a batch, names keep the meaning they had in the file, and renamed levels are listed in `warnings`.

### Cells

| Operation | Required | Optional |
|---|---|---|
| `paintIntGrid` | `level`, `layer`, cells, `value` or `legend` | `at` |
| `paintTiles` | `level`, `layer`, cells, `tile` or `legend` | `at`, `flipX`, `flipY`, `stack` |
| `eraseTiles` | `level`, `layer`, `cells` or `rect` | |

Choose cells with one of:

- `cells`: `[[x, y], ...]`
- `rect`: `[x, y, width, height]`
- `rows` and `legend`: text rows placed at `at` (default `[0, 0]`). Spaces leave cells unchanged, unless the legend defines them.

An IntGrid value is its number or identifier. `0` or `null` erases.
A tile is its ID or its `[column, row]` in the tileset. In a legend, `null` erases.

### Entities

| Operation | Required | Optional |
|---|---|---|
| `addEntity` | `level`, `entity`, `cell` or `px` | `layer`, `width`, `height`, `fields`, `ref` |
| `updateEntity` | `iid` or `ref` | `cell` or `px`, `width`, `height`, `fields` |
| `deleteEntity` | `iid` or `ref` | |

- `cell` snaps to the grid like the editor does. `px` is the exact position of the pivot.
- `layer` is required only when several layers accept the entity.
- `ref` names an entity so that later operations of the same batch can use it. The result lists the IID of each one in `refs`.

### Field values

| Type | Value |
|---|---|
| Int, Float, Bool, String, Multilines, FilePath | JSON number, boolean or string |
| Enum | Value name |
| Color | `"#ff8800"` |
| Point | `[cellX, cellY]` |
| Tile | `[x, y, width, height]` in tileset pixels |
| EntityRef | IID or `ref` name |
| Array | JSON array of the above |

`null` restores the default value.

## Good to know

- Only level content can be edited. Define layers, entities, enums, tilesets and rules in the editor.
- PNG, Tiled and Simplified exports are not updated, and custom commands are not run. Save the project in LDtk to refresh them.
- The project must use the same format version as the tool. Open and save older projects in LDtk first.
- Backups are made if they are enabled in the project.
- If the project is open in LDtk, the editor offers to reload it.
- Each file is replaced safely, but with separate level files, a crash in the middle of saving could leave some files updated and others not.

## Development

The tool is made of `src/cli` and the `data` package of the editor. `src/cli` also contains small replacements for the few UI classes used by `data`. Run the tests with `npm run test-cli` from `app`.
