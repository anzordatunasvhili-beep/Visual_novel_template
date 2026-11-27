# Data Reference

All content lives in `res://data/`. JSON is loaded at startup by `DB` and checked by `DB.validate()`. The test suite fails if any reference is broken.

## Conditions (`"if"`, `"goal"`, `"requires"`, `"unlock"`, …)

A dictionary is true only when **every** key holds.

| Key | Example | Meaning |
|---|---|---|
| `flag` / `not_flag` | `"flag": ["a","b"]` | flags set / not set |
| `love` / `obedience` | `{"lirael": 30}` | minimum relationship |
| `stat` | `{"technique": 3}` | minimum effective stat |
| `money` | `50` | minimum coins |
| `item` | `{"moonpetal": 2}` | items in player inventory |
| `quest_active` / `quest_done` | `"main_price"` | quest state |
| `quest_stage` | `{"main_veil": 1}` | exact stage index |
| `hour` | `[20, 4]` | hour range, wraps past midnight |
| `day_min`, `day_mod` | `3`, `[2, 0]` | day ≥ 3, even days |
| `met` | `"jax"` | character introduced |
| `map` | `"town"` | current map |
| `dance_rank` | `"B"` | last dance was rank B or better |
| `wearing_style` | `{"char":"player","style":"elegant","min":2}` | clothing check |
| `any` / `all` / `not` | `[cond, cond]` / `cond` | logic |
| `hint` | `"Meet the prima first."` | text shown when the condition fails |

## Effects (`"effects"`, `"on_complete"`, `"rewards"`, `"use"`, …)

`love`, `obedience` (`{"char": delta}`), `money`, `give_item`, `take_item`, `set_flag`, `clear_flag`, `meet`, `stat_xp`, `stat` (levels), `stamina`, `mana`, `time` (hours), `start_quest`, `advance_quest`, `unlock_move`, `notify`, `scene`, `dance` (config), `warp` (`{"map","x","y"}`), `equip` (`{"char": "item"}`, adds and wears).

## Files

### `characters.json`
`name, race, title, model, color, skin, hair_color, personality, difficulty, portrait, iso_sprite`
Portrait options:
* `expressions {name: path}`: extra faces that scenes switch with `"face"`. A missing face falls back to `portrait`.
* `portrait_facing` (`"left"` or `"right"`): which way the art looks. Dialogue mirrors it so characters on the left and right face each other.
* `portrait_bust: true`: the art is a head-and-shoulders bust. Dialogue raises it so its bottom tucks just under the text box.
`relationship: {start_love, start_obedience, love_gain, love_loss, obedience_gain, obedience_loss}` sets how hard the character is to win over.
`inventory, equipped {slot: item}, presets {name: {slot: item}}, shop`
`appears_if` (condition), `routine: [{from, map, x, y, wander, if}]`. The latest entry whose `from` hour has passed applies; `"map": ""` means away.
`dance: {favorite_style, favorite_clothing_style, favorite_moves, disliked_moves, temperament {perfect, good, miss}, tempo, invite_if, invite_refuse, intro_lines, talk_lines, refuse_lines, reactions {grade: [...]}, move_reactions {move: {grade: [...]}}}`
`gifts {loved, liked, disliked}, gift_lines {loved, liked, neutral, disliked}`
`dress_up_if, dress_up_refuse`
`talk: [{scene, if, priority, once}]` (highest matching priority plays), `idle_lines`

### `tiles.json`
`color, shape, height, walkable, hazard, texture, terrain, overlay`. A tile with `"terrain": "<kind>"` is painted by the procedural ground shader instead of as a flat diamond, unless its `texture` file exists. `overlay` is a flat decal drawn on top of the terrain, for example railway track over gravel. Overlay art runs along the tile X axis (down-right). Runs along Y are mirrored automatically. When the image is missing, the tile's `shape` placeholder is drawn instead.

### `terrain.json` (procedural pixel-art ground)
The shader `res://shaders/terrain.gdshader` paints every terrain tile per art pixel. It draws clumpy cel-shaded grass with dithered bands, grass blades that sway in the wind, flowers, and dirt with organic, noise-warped edges, pebbles, and a shadow band where grass overhangs it. No textures are used.
* `pixel_size`: art pixel size in world units (2 means chunky pixels).
* `light_dir`: light direction in tile space. It sets which edges of clumps are lit and which road edges are shaded.
* `edge_warp`: how far borders between kinds wobble, in tiles.
* `clump_scale`: grass clump frequency (smaller gives bigger clumps).
* `dither`: ordered dithering between tones.
* `wind {speed, strength, gust_scale}`.
* `flower_colors`: 4 colors.
* `kinds` (max 15): `{type: grass|dirt|water, palette: [6 colors, dark to light], blades, blade_height, flowers, wind, pebbles, bank}`.
  * **Water** has rounded, noise-wobbled shores (a smoothed mask of the water tiles) and is darker towards the middle. It has drifting ripple lines, a breathing foam line, sparkles and shade under the bank. `bank` names a dirt kind drawn as a wet band around it. Width: `water.bank_width`.
* `buildings`: how the ground meets building footprints (tiles with `"footprint": true`). `apron_kind` is a ring of that kind with ragged edges, `apron` sets its width in tiles, `contact_shade` darkens the ground at the foot of the walls, and `shadow`, `shadow_dir` and `shadow_length` set the cast shadow. The building sprite also darkens its own wall base.

The look is seeded per map from its id. Set `"terrain_seed"` in a map to reroll it.

### `buildings.json` (generated) and `building_styles.json`
`tools/blender/build_buildings.py` reads every connected footprint of `bld_*` tiles in a map and builds a matching building from the modular kit, then renders it. It writes `buildings.json`: `{map: [{id, tile, x, y, w, h, sprite, lights, anchor, size}]}`. The `anchor` is the sprite pixel of the footprint's first tile centre. In game the building replaces the placeholder blocks of its footprint. It is drawn as one strip per tile column, y-sorted so characters pass behind and in front correctly, with `shaders/building.gdshader` (ink outline, posterize and dither, rim light, night window glow from the `lights` mask). When a sprite is missing, the placeholder blocks come back.
Hovering a building makes its real entrance (`door_mask`, rendered by the generator) glow with a pulsing rim, and shows the building's name as a sign above the door. The name is taken from the map label inside the footprint; building labels only appear on hover. Clicking a building walks to its door. A building between the camera and the player turns see-through. The old placeholder door markers are hidden on buildings, and footprints have gravel underneath.
`building_styles.json` holds one style per `bld_*` tile: `storeys`, `ground` (`shop` = shop front plus tall ground floor, `house` = windows and a door), `dormers` (chance), `ledge`, `upper` (weighted module mix: `window_plain`, `window_balcony`, `window_arch`, `balcony_door`, `blank`), `palette {wall_ground, wall_upper, trim, stone, roof, glass, iron, accent}` and optional `palette_variants`. Every building gets its own seed, so the module mix, dormers, lit windows and a small colour jitter (`jitter {hue, sat, val}`) differ between buildings of the same type.

### `interiors.json` (generated) and furnished rooms
`tools/blender/build_interiors.py` writes `{furniture: {id: [{sprite, anchor, size, kit, rot}]}, tiles: {set: [variant images]}}`.
* **Tiles:** a tile with `"interior": "<set>"` is drawn with one of that set's images, picked per cell. Floors also get a soft shadow where they meet a wall.
* **Furniture:** any map object can show furniture with `"furniture": "<id>", "rot": n`. It gets an ink outline, a contact shadow and a warm glow on hover.
* **Doors:** use `door_x` (in the front-left wall) or `door_y`. They are drawn half see-through and turn solid while hovered.
* **Decor:** `{"type": "decor", "x", "y", "furniture"}` places furniture that blocks its tile but can't be hovered or used.

Rooms take `door_tile` for the doorway floor.
* Normal rooms use `wood_floor` / `stone_floor` / `hall_floor` / `carpet` / `stage` with `wall` and `wall_low`.
* The witch's shop uses `dungeon_floor`, `rune_floor`, `wall_dark` and `wall_dark_low`.

### `weather.json`
The `Weather` autoload runs it. Every in-game hour the weather keeps its kind with `persistence` chance, otherwise it picks a new one by `weights`. `kinds {id: {name, icon, rain, snowfall, wind, dark, lightning [min, max] s, cold}}` sets how heavy each kind is and how much it darkens the day. `rates` set how fast intensities blend and how fast the ground gets wet and dries, how fast snow builds up and melts, and how fast ice freezes and thaws.
All values reach the shaders as global uniforms (`[shader_globals]` in project.godot):
* Terrain: wet ground darkens, puddles form with rain rings, snow spreads as noise patches that grow and join, buries grass blades and flowers and sparkles, and ponds freeze from the shore inward.
* Buildings: snow settles on up-facing surfaces (the `data` mask) and walls darken in the wet.
* Trees: snow settles on top surfaces and they sway harder in wind.
* Screen overlay: rain, snow, leaves and lightning.
The effect `"weather": "<kind>"` sets the weather from scenes and quests. F6 cycles it.

### `vegetation.json` and `props.json` (generated)
Tiles with `"prop": "tree" | "fruit_tree" | "dead_tree"` get a pre-rendered tree from `props.json`, which `tools/blender/build_props.py` generates.
* **Seeded per tile:** species and rotation (never the same as a neighbour), mirroring, `scale`, an offset up to `jitter` tiles, and a canopy colour from `canopy`.
* **Fruit trees:** use the `canopy.fruit` palette, with `fruit_colors` dots.
* **Dead trees:** bare trunks.
* **Scattered trees:** `scatter` adds trees in open meadows, only where all 8 neighbours are free grass.
* **Street lamps:** `lamps` places them beside `road_tiles` with the lantern over the road, at most `max`, `spacing` tiles apart. At night they light the ground in banded pools of `radius` tiles.
* **Ground contact:** trees cast soft shadows, and grass tufts grow over trunk and lamp bases.

### `models.json`
`race, fit (group used by items' "fits"), slots [...], portrait {width, height, head, ears, hair}, token_radius`

### `items.json`
`name, category, description, icon, rarity, value, max_stack, color (placeholder tint)`
Clothing: `slot, style, fits [...], dance_compat [styles], bonuses {stat|defense|pulse_power}, portrait_layer / portrait_layers {model: path}, iso_layer / iso_layers, hat_shape`
Usable: `use (effects), use_label, use_text, use_if, consumed`
Quest delivery: `deliver_to, deliver_line, on_deliver`

### `dances.json`
`styles: {id: {name, description, clothing_styles, if}}`
`moves: {id: {name, style, category (opener|step|turn|lift|expressive|magic|finisher), difficulty 1-5, stamina, mana, appeal, love, obedience, req {stat: n}, rel_req {love, obedience}, partners [...], solo, solo_only, requires (condition), requires_clothing {style, min}, clothing_styles, flows_from [categories], unlock (condition), unlock_hint, secret, preview (asset), description, reactions {grade: [...]}}}`
Leaving out `unlock` means the move is known from the start.

### `maps/*.json`
Either `rows` + `legend` (char → tile id) + `fill`, or `room: {w, h, floor, wall, front_wall, door_tile, patches [{tile, rect}]}` for generated interiors.
`name, indoor, tint, scene_background, labels [{text, x, y, lift}]`
`objects: [{id, type, x, y, label, if, solid, color, glyph, asset, asset_anchor, asset_flip, …}]`. Without `asset_anchor`, an `asset` is drawn bottom-aligned to the tile. With `asset_anchor: [px, py]`, that pixel of the image sits on the tile centre. Use it for big sprites such as the train wagon. `asset_flip` mirrors the image around the anchor.. Types:
`door/exit {target, tx, ty, if_enter, locked_text}` · `shop {shop}` · `job {jobs}` · `bed {price}` · `wardrobe` · `pickup {item, qty, hidden, effects}` · `sign {text}` · `dance_floor` · `train` · `inspect {text, scenes [{if, scene}]}` · `barrier {power, on_break}` · `source {hp, guard_radius, on_cleared}`
`roads: [{tile, points [[x,y] | "object_id", ...], wander 0-1, widen 0-1, over [tile ids], if}]`: algorithmic roads. Consecutive points are joined by A* over a noise cost field, so roads meander, avoid solid tiles, cross walkable non-grass tiles (bog, sand) without overwriting them, and merge into existing roads. `over` defaults to every flat grass-type terrain tile. The result is deterministic per map. Roads are carved before restoration swaps are applied.
`triggers: [{id, if, scene, effects, area [x,y,w,h]}]` fire once per `id`. Without an `area` they fire on map entry. They set the flag `trigger_<id>`.
`enemies: [{type, x, y, radius, count}]`
`restored_if` (condition) + `restore {tile: tile}` swaps tiles and removes enemies once the region is restored.

### `scenes/*.json`
`{scene_id: {background, caption, on_end, steps: [...]}}`. Step types: `say` + `text`, `show` + `at` (left/center/right), `hide`, `bg` + `caption`, `choice: [{text, if, require, effects, goto}]`, `effects`, `label`, `goto`, `dance` (config, then resume), `end`. Any step may have `if`. A `show` or `say` step may carry `"face": "<expression>"` to switch that character's expression (or use `{"who": id, "face": ...}` on its own). The face stays until it is changed, and `"default"` returns to the main portrait. `{player}` is replaced with the player's name. Finishing a scene sets `seen_<id>`.

### Others
* `quests.json`: `{title, main, description, stages [{text, goal, on_complete, manual}], rewards}`
* `jobs.json`: `{name, type (work|training|dance), description, hours, open [from,to], pay, pay_stat, cost, stamina, requires, xp, items, effects, result_text, dance {max_steps, intro, pay_per_rank}}`
* `shops.json`: `{name, keeper, greeting, hours, buys, sell_rate, stock {item: price | {price, if}}}`
* `enemies.json`: `{name, hp, speed, damage, aggro, radius, color, xp, drops {item: chance}}`
* `destinations.json`: `{name, description, if, locked_text, price, hours, map, x, y, scene}`
* `config.json`: start state, stat names and groups, relationship tiers, gift values, outfit preset names, UI labels, crowd reactions.
