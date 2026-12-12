# Scratch Rocket: main menu + workshop UI (drop-in folder)

Everything is already laid out to match your repo: `Assets/ Data/ Scene/ Script/`
(plus an optional `Tools/`). Drag the folders in; nothing here overwrites your existing files
(it only adds new files inside your existing folders).

## 1. What goes where
| Folder | New contents |
|---|---|
| `Assets/Parts/` | 22 part icons + sprites (placeholder art) |
| `Assets/UI/` | icons, robot, astronaut, blueprint ghost, `theme.tres` |
| `Assets/UI/Backgrounds/` | menu / workshop / flight backgrounds |
| `Assets/UI/Fonts/` | LilitaOne-Regular.ttf (SIL OFL) |
| `Data/Parts/` | 22 `PartData` `.tres` files (one per part) |
| `Scene/MainMenu/` | `main_menu.tscn` |
| `Scene/Workshop/` | `workshop.tscn`, `part_card.tscn`, `step_tracker.tscn` |
| `Scene/Shared/` | `rocket_view.tscn`, `currency_bar.tscn` |
| `Scene/Flight/` | `flight_placeholder.tscn` (stub; delete once you have a real one) |
| `Script/Core/` | `game_state.gd`, `scene_router.gd`, `part_data.gd`, `rocket_blueprint.gd`, `rocket_view.gd`, `currency_bar.gd` |
| `Script/MainMenu/`, `Script/Workshop/`, `Script/Flight/` | the scene scripts |
| `Tools/` | optional dev helpers (art generator, scene builder, screenshot capture) |

## 2. Edit YOUR project.godot (not included on purpose)
Add the two autoloads (merge into your existing `[autoload]` section if you have one):
```
[autoload]
GameState="*res://Script/Core/game_state.gd"
SceneRouter="*res://Script/Core/scene_router.gd"
```
Display settings the UI is laid out for (Project Settings > Display > Window):
```
[display]
window/size/viewport_width=1920
window/size/viewport_height=1080
window/stretch/mode="canvas_items"
window/stretch/aspect="expand"

[input_devices]
pointing/emulate_mouse_from_touch=true
```
To start on the menu: `run/main_scene="res://Scene/MainMenu/main_menu.tscn"`.

## 3. Things to check before committing
- **Name clashes:** if you already have `GameState`, `PartData` or `SceneRouter`, rename one. Your `Data/sfs_parts.json` may overlap with `Data/Parts/*.tres`; the `.tres` set is only the workshop sample, so merge or replace later.
- **FLY / TEST FLY** go to `res://Scene/Flight/flight_placeholder.tscn`. Change `FLIGHT_SCENE` in `Script/MainMenu/main_menu.gd` and `Script/Workshop/workshop.gd` to your real flight scene.
- **Hangar / Planets / Badges** buttons show "Coming soon!" until `Scene/Hangar/hangar.tscn`, `Scene/Planets/planets_map.tscn`, `Scene/Badges/badges.tscn` exist (paths are constants at the top of `main_menu.gd`).
- Folder names are case-sensitive on Linux/GitHub Actions: keep `Assets`, `Scene`, `Script`, `Data` capitalised as in your repo.
- No `.godot/` or `.import` files are included. Godot regenerates them on first open. Make sure your `.gitignore` has `.godot/`.

## 4. GitHub web upload tip
The web uploader accepts about 100 files per drop. Upload in 3 batches:
1. `Assets/Parts`  2. `Assets/UI`  3. `Data`, `Scene`, `Script`, `Tools`, then commit.
(Or use `git add . && git commit` from your clone and skip the limit.)

## 5. Tested
Opened in Godot 4.3 with this exact layout: fresh import, menu + workshop + flight stub load with zero script errors; drop validation, purchasing and undo checked by script.
