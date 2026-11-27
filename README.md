# Willowmere Waltz (working title)

An isometric fantasy dance RPG and visual novel, built with **Godot 4.7** and GDScript. A boy arrives by train in a small town after the *Silent Collapse*, and finds out that dancing is the magic that can put the world back in tune.

The prototype is a playable vertical slice. All art is placeholder, and every system is data-driven.

## Run
* **Editor:** open the folder in Godot 4.7 and press F5.
* **Command line:** `godot --path .`
* **Tests (headless):** `godot --headless --path . res://tests/test_runner.tscn`. The exit code is 0 when all tests pass.
* **Screenshots:** `godot --path . res://tests/capture.tscn -- <output_dir>`

## Controls
| Key | Action |
|---|---|
| WASD / arrows / left click | move (click-to-walk with pathfinding) |
| E or click on someone or something | interact |
| R | Resonance Pulse (after Morwen's lesson) |
| I / C / K / B / J | Bag / Wardrobe / Stats / Bonds / Quests |
| F5 / F9 | quick save / load |
| F6 | cycle the weather (testing) |
| Space / click | advance dialogue, hit the beat in dances |
| Esc | close a window / pause menu |

## What's in the prototype
* **Isometric town** (station, inn, tavern, bakery, boutique, magic shop, market, training yard, pond, dance hall) with 6 interiors and one corrupted region, the **Ashen Orchard**.
* **8 characters plus the protagonist**, with personalities, daily routines, gifts, talk scenes that change as the relationship grows, and separate **Love and Obedience** values with per-character difficulty.
* **Dance scenes:** movement selection with preview popups, a timing check, flow combos, outfit bonuses, partner reactions, style switching, clothing changes and conversation mid-dance, ranks D–S, and paid tavern performances. There are 4 styles and 22 movements.
* **Layered clothing** on 5 body models. The player can dress other characters, save and apply outfit presets, and appearance updates live in both modes.
* **Inventory, shops, jobs, training**, a day/night clock, and sleeping.
* **Rhythm magic:** reveal hidden items, dispel veils, ward against hazards, fight corrupted creatures, and cleanse a corruption source to restore the region (the map changes, the railway opens, new moves unlock).
* **Main story chapter** with 5 main quests and 4 personal quests. Save/load to JSON.

## Project layout
```
data/      all content (JSON): characters, items, dances, maps, scenes, quests, jobs, shops…
assets/    drop real art here (see assets/README.md); missing files fall back to placeholders
scripts/   autoload (Events, DB, Assets, Rules, Game), world, dance, scenes, ui, main.gd
tests/     headless test suite + screenshot capture
docs/      GAME_DESIGN.md, DATA_REFERENCE.md
```

Start with [docs/GAME_DESIGN.md](docs/GAME_DESIGN.md). To add content, see [docs/DATA_REFERENCE.md](docs/DATA_REFERENCE.md).
