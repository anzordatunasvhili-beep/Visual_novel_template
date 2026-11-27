# Assets

The game currently runs entirely on placeholders. Every asset path in the data points to a file in this folder. When a file is missing, a placeholder is drawn instead. To replace a placeholder, put a file at the exact path the data expects. No code changes are needed.

| Kind | Data field | Example path | Placeholder when missing |
|---|---|---|---|
| VN / dance backgrounds | scene `background`, map `scene_background` | `backgrounds/dance_hall.png` (1280×720 or 16:9) | gray panel with an image icon and caption |
| Title art | `config.title_background` | `backgrounds/title.png` | gray panel |
| Dance previews | move `preview` | `dances/romantic_waltz.ogv` | gray panel with an image icon and the move name |
| Character portrait (base body) | character `portrait` | `characters/lirael/portrait.png` | procedural silhouette |
| Clothing portrait layer | item `portrait_layer` or `portrait_layers.{model}` | `clothing/elf_f/elven_silk_gown.png` | clothing color drawn on the silhouette |
| Isometric character sprite | character `iso_sprite` | `characters/theo/iso.png` | colored circle token |
| Clothing iso layer | item `iso_layer` / `iso_layers` | `clothing/iso/silk_vest.png` | colored rings and dots on the token |
| Item icons | item `icon` | `items/moonpetal.png` | generated gray image icon |
| Tiles | tile `texture` | `tiles/grass.png` (64×32 diamond, bottom-aligned) | procedural pixel-art terrain for tiles with `terrain` (see `data/terrain.json`), otherwise a flat colored diamond / prism |
| Tile overlays | tile `overlay` | `tiles/rail.png` (64 wide, diamond in the bottom 32 rows, runs down-right) | the tile's placeholder shape |
| Map objects | object `asset` | `objects/train.png` | simple shapes |

## Rules for layered characters
* Portrait layers for a model must use the **same canvas size and anchor** as that model's base portrait. They are stacked in the order base, hair, lower, shoes, upper, outfit, accessory, gear, hat.
* Clothing that fits several models should use `portrait_layers` with one image per model.
* Portraits are bottom-centered and scaled to fit their slot, so the dialogue layout stays the same when art is added.

## Portrait expression sheets
`characters/source/*_sheet.png` are 2×2 expression sheets on a transparent background. `tools/blender/split_portraits.py` cuts each sheet into separate faces on one shared canvas. Every face is bottom-centred, so switching faces never makes the character jump, and slivers of neighbouring cells are removed. List the names in reading order; `portrait` is the default face:
```
blender -b --disable-autoexec --python tools/blender/split_portraits.py -- sheet <abs sheet.png> <abs out dir> portrait annoyed pensive shout
```
* Morwen: `portrait`, `annoyed`, `pensive`, `shout`.
* Theo, the player: `portrait`, `stern`, `sad`, `smug`.

The script's `evening` mode makes a dusk-graded copy of a background with violet shadows, a sunset sky and lamps that keep their glow. `backgrounds/station_evening.png` was made from `backgrounds/station.png`:
```
blender -b --disable-autoexec --python tools/blender/split_portraits.py -- evening <abs src.png> <abs out.png>
```

## Converting isometric renders into tiles
`tools/iso_strip_to_tile.gd` converts a 2:1 isometric render of a repeating strip on a transparent background, such as a length of track rising to the right, into a seamless tile. It finds the strip's corners and repeat period, fits a whole number of repeats into one tile, and can mirror the result.
```
godot --headless --path . -s res://tools/iso_strip_to_tile.gd -- <abs src.png> <abs out.png> [width_frac=0.8] [flip]
```
`tiles/rail.png` was made from `tiles/source/rail_track.png` with `0.8 flip`.

## Fitting isometric object renders
`tools/fit_iso_sprite.gd` crops a render, scales it, optionally mirrors it, and prints the `asset_anchor` to use:
```
godot --headless --path . -s res://tools/fit_iso_sprite.gd -- <abs src.png> <abs out.png> <scale> <anchor_x> <anchor_y> [flip]
```
The anchor is given in source pixels: the ground point at the middle of the object. `objects/train_wagon.png` was made from `objects/source/train_wagon.png` with `0.72 178 164 flip`. Use the same 0.72 scale for other renders from that camera. The printed anchor was then nudged 3 px (to [62, 88]) so the wagon sits on the centre of the track.

## Buildings (pre-rendered from Blender)
`buildings/<map>_<type>_<x>_<y>.png` and `..._lights.png` are generated. Don't edit them by hand; change `data/building_styles.json` or the map, then rebuild:
```
blender -b --disable-autoexec "<path>/IsometricTemp2_aligned.blend" --python tools/blender/build_buildings.py -- <project dir> town
```
The .blend is the building kit aligned to the 0.816 iso cube (one module = one tile). `tools/blender/align_building_kit.py` produced it. Renders are made at 256 px per tile and downsampled to 64 px with a hard alpha edge. Before shipping, check the licence of the source kit (`wip-grachtenhuis-modular-asset-kit`).

## Trees and street lamps (pre-rendered from Blender)
`props/tree_*.png`, `props/dead_*.png`, `props/lamp_x.png` and `props/lamp_y.png` are generated together with their `_data.png` images (R = canopy, G = up-facing surfaces, B = lantern glass):
```
blender -b --disable-autoexec "<path>/IsometricTemp3.blend" --python tools/blender/build_props.py -- <project dir>
```
Canopies are rendered light grey so each tree can be tinted in the game. The renders use the same camera and 64 px tile scale as the buildings.

## Interiors: furniture, doors, floors and walls (pre-rendered from Blender)
`interior/*.png` and `data/interiors.json` are generated from the furniture pack and the castle dungeon kit in IsometricTemp3.blend:
```
blender -b --disable-autoexec "<path>/IsometricTemp3.blend" --python tools/blender/build_interiors.py -- <project dir> "<path>/stylized-medieval-castle-room/textures" "<path>/Models/Texture/Cartoon Color.png"
```
* **Texture fixes:** `tools/blender/interior_textures.py` repairs the kits' texture links before rendering. The dungeon materials get their `dungeon_UV_<material>_BaseColor` maps, and the furniture materials that pointed at a missing .psd use the pack palette. The fixed scene is also saved as `IsometricTemp3_textured.blend`.
* **Cel shading:** materials are cel-shaded (texture × 3-band toon ramp; candles and potions keep their glow). Purple palette parts are recoloured to wood or iron.
* **Tile fit:** furniture is shrunk to fit one tile.
* **Floors** are exact 64×32 diamonds with several variants. **Walls** are one-tile blocks with panel variants (plaster with wood trim, or dungeon stone with arched niches).

Before shipping, check the licences of both kits.

## Video
Godot plays **Ogg Theora (`.ogv`)** natively and loops it. GIFs are not supported by Godot. Convert them, for example with `ffmpeg -i move.gif -q:v 7 move.ogv`, or use a `.png` still.

Godot imports files the first time the editor opens the project, or when you run `godot --headless --import`.
