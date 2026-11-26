# Willowmere Waltz — Game Design Document

*Working title. Isometric dance RPG / visual novel. Prototype: Chapter 1 (Willowmere + Ashen Orchard).*

## 1. Pitch

Theo, a quiet boy who always taps his foot to music no one else hears, steps off a train in **Willowmere** with 25 coins and a suitcase. The world is still recovering from the **Silent Collapse**: one night the world's rhythm broke. Songs fall flat, dances stumble, and corrupted regions spread from where the beat broke worst.

Theo finds out that **dancing is magic**. Old *resonance stones* once linked every town in one harmony. When he dances well, they wake up. Through work, friendship, love, clothing, and above all dancing, he restores the stones one region at a time. Each restored region brings back railway lines, dance traditions, and people.

Dancing is at the centre of the game. It drives relationships, progression, the economy, and the main plot.

## 2. Core loop

```
Explore town (isometric) ─► talk / work / shop / train ─► earn coins, stats, items
        ▲                                                        │
        │                                                        ▼
 restore regions ◄── rhythm magic ◄── story beats ◄── DANCE scenes (partners, rank, outfits)
```

* **Day cycle:** 1 real second = 1 game minute. NPCs follow daily routines, shops and jobs keep hours, and the Starlit Dew only appears at night.
* **Resources:** coins, stamina (restored by food and sleep) and magic (restored over time, by tea, and by sleep).
* **Long-term goals:** Love and Obedience with each character, unlocking dance moves, restoring regions.

## 3. The two visual modes

| Mode | When | What's on screen |
|---|---|---|
| **A. Isometric exploration** | Default | Tile map, circular character tokens, objects, HUD, menus |
| **B. Scene mode** | Dialogue, story events, dances | Full-screen background, layered portraits, dialogue box, dance UI |

When a scene starts, the world is hidden and its processing is paused rather than destroyed, so the location, NPC positions, enemies, quest state and relationships are exactly as they were when the player returns. Scenes can be stacked: a dialogue scene can start a dance and then continue based on how the dance went (for example, Morwen's lesson).

## 4. Dance system

### 4.1 Flow
1. Start a dance by inviting a partner, using a dance floor, choosing "Perform" at the tavern, or through a story scene.
2. Pick a **movement** from the list for the current **style**. A preview popup shows the movement's video or GIF (or a gray placeholder with its name), description, difficulty, stamina and magic cost, requirements, outfit bonus, and partner hints.
3. Choose **Perform**, **Different move**, **Change Style**, **Change Clothing**, **Talk**, or **End Dance**.
4. **Perform** starts a timing check. A marker sweeps across a bar, and the player presses SPACE or clicks inside the zone: gold is *Perfect*, green is *Good*, anything else is a *Miss*.
5. The partner reacts with a line specific to the character, the movement, and the grade. Harmony, stamina and the sequence chips update.
6. The dance ends on a **finisher**, at the maximum number of steps, when stamina runs out, or when the player ends it. The results screen shows the rank (D to S), Love and Obedience changes, XP, and pay for performances.

### 4.2 Scoring

* **Zone width** gets wider with Rhythm and with Technique above the requirement, and narrower with difficulty. **Marker speed** goes up with difficulty and the partner's tempo.
* **Score** = appeal × grade × (1 + outfit bonus) × flow × (1 + Expression × 4%)
* **Harmony** (0–100) determines the rank: Perfect +16, Good +6, Miss −10. Positive gains are multiplied by flow and outfit, and a perfect finisher adds +10. Dances with fewer than 3 movements are capped at C.
* **Flow:** a movement whose `flows_from` lists the previous movement's category gets ×1.2. Repeating the same movement gets ×0.6. An opener as the first step gets ×1.1.
* **Outfit bonus**, counted for both dancers: +5% per worn item made for this style (`dance_compat`), and +4% per item whose fashion style matches the movement's `clothing_styles`. The cap is +45%.
* **Relationships:** each move has a base `love` / `obedience` value, multiplied by the partner's **temperament** for the grade. For example, Lirael gives 1.4 for Perfect, 0.2 for Good and −1.0 for a Miss, while Borrik is forgiving. The value also goes up with the partner's favourite style, favourite moves, and favourite clothing style worn by either dancer. Disliked moves always reduce it.

### 4.3 Gating
Each movement can require stats, a minimum Love or Obedience with the partner, specific partners, a solo or partner dance, a minimum number of worn items of a clothing style, story conditions, or an unlock condition (for example, a quest done or a region restored). Locked moves show the reason, and the partner refuses in character ("You haven't earned that yet").

### 4.4 Rank flags
Each finished dance sets flags that quests and scenes can check, for example `danced_<style>_<R>`, `danced_with_<partner>_<style>_<R>` and `danced_at_<venue>_<R>`. A rank also sets every lower rank, so an A sets A, B, C and D.

### 4.5 Styles in the prototype
| Style | Fits clothing | Notes |
|---|---|---|
| Ballroom | elegant | Lirael's style. Turns need trust, dips need Love. |
| Street | street / casual | Jax battles. Solo-friendly. |
| Traditional | traditional | Borrik's harvest dances. Restoring the orchard unlocks *Blossom Circle*. |
| Resonant (magical) | magical | Costs magic. Unlocked by Morwen. *Harmonic Bloom* requires a magical garment. |

## 5. Characters & relationships

Each character has two independent values from 0 to 100:

* **Love:** affection, trust, emotional connection. It comes from gifts, talking, personal quests, and dancing well.
* **Obedience:** willingness to follow the player's lead. It mostly comes from successful *lead* movements (turns, lifts) and earned respect.

**Difficulty** comes from per-character multipliers (`love_gain`, `love_loss`, `obedience_gain`), dance temperament, and gates (who they'll dance with, whether they'll let you dress them, which moves they allow).

| Character | Race | Difficulty | Hook |
|---|---|---|---|
| **Lirael** | Elf | Hard (love ×0.6, misses hurt) | Proud prima who demands perfection. Quest: Technique 3 plus an A-rank waltz unlocks her *Moonlit Spin*. |
| **Borrik** | Giant | Easy (love ×1.3, forgiving) | Tavern keeper who has been afraid to dance for 30 years. Quest: secret traditional dances, then dress him in the old Harvest Mantle. |
| **Morwen** | Human witch | Medium | Everything costs something. Teaches rhythm magic for Moonpetals and Starlit Dew. |
| **Jax** | Human | Medium, Obedience hard | Street rival. Beat him with an A rank to earn his respect and the *Windmill Spin*. |
| **Sera** | Unknown | Very hard (×0.4) | Mysterious traveler from the train. Appears on the platform on even evenings, or every evening once the orchard is restored. |
| Hilda, Celine, Pim | Human | Easy | Townsfolk: baker (delivery quest), tailor, innkeeper. |

Talking gives +1 Love once per day. Gifts follow loved, liked, neutral and disliked lists, and a gifted piece of clothing goes into the character's wardrobe. Talk scenes are chosen by priority and conditions, so dialogue changes as the relationship grows.

## 6. Clothing

* Every character has a **base model** (`human_m_young`, `human_m`, `human_f`, `elf_f`, `giant_m`) that defines race, **body slots**, and portrait proportions.
* Clothing items are separate **layers** for these slots: hair, hat, upper, lower, shoes, accessory, outfit (a full dance outfit), and gear (weapon or defensive equipment). Giants have no hat or hair slot, and elves have no gear slot.
* Items declare which models they `fits` (by model id or fit group). An empty list means the item fits anyone.
* Clothing affects stats (`bonuses`), dance outfit bonuses, partner reactions, and some move requirements.
* The player can dress **other characters** once that character allows it (`dress_up_if`). Dressing them in their favourite style earns Love, and an item given this way becomes theirs.
* **Presets:** Everyday, Tavern, Formal Dance, Traditional, Magical and Adventure, plus any custom preset. Presets can be saved and applied from the wardrobe.
* Appearance updates immediately in both modes, on the isometric token and on the VN portrait.

## 7. Inventory & economy

Categories: clothing, dance gear, gear, food, consumables, gifts, magical items, materials, and quest items. Items stack and have rarity, value, use effects, and an icon. Shops have a keeper (closed when the keeper isn't present, following their routine), opening hours, conditional stock, and a sell rate.

**Jobs:** serving at the tavern, baking, deliveries, railway repairs, assisting dance lessons, and **performing** at the tavern (a solo dance whose pay depends on rank). **Training** in the yard, the hall and the meditation circle raises stats for time, stamina, and sometimes coins.

## 8. Stats

| Group | Stats | Used for |
|---|---|---|
| Physical | Stamina, Strength, Agility | Max stamina, lifts and dips, street moves, heavy jobs |
| Dance | Rhythm, Technique, Expression | Timing zone, move requirements, score |
| Social | Charisma, Reputation, Empathy | Pay, dialogue checks, performance |
| Magic | Magical Energy, Control, Resonance | Max magic, pulse radius and power, veils |

XP for a level is 10 + 8 × level. Clothing bonuses add to the effective value.

## 9. Magic & the Collapse

The **Resonance Pulse** (R) costs 10 magic. It:
* **reveals** hidden objects nearby,
* **dispels veils** if Resonance ≥ the veil's power (opens new areas),
* **damages and stuns** corrupted creatures,
* **wards** the player against hazard terrain (the orchard bog) for a few seconds,
* **wounds corruption sources**, but only once nearby guardians are defeated.

Each corrupted region has unique terrain, enemies, hidden treasure, a stronger inner veil, and a **source**. Clearing the source sets `restored_<region>`. The map then swaps corrupted tiles for healthy ones, enemies vanish, new pickups appear, the town gains a festival stage, a new dance move unlocks, the railway east opens, and Sera's story advances.

Enemies chase within an aggro radius and drain stamina on contact (reduced by Defense). At 0 stamina, Theo faints, loses 20% of his coins and 6 hours, and wakes at the inn.

## 10. Main story (prototype chapter)

1. **Prologue: the night train.** Theo meets Sera, who knows his name and vanishes.
2. **A New Beginning.** Rent a room (Pim), take a job, visit the Old Dance Hall.
3. **The Humming Stone.** Earn a B rank at the dance hall and the Resonance Stone glows. Morwen explains the Collapse.
4. **The Witch's Price.** Moonpetals from the market and Starlit Dew from the Moon Pond at night. In a magical dance lesson Theo learns the Pulse.
5. **Through the Silent Veil.** Break the East Road veil, cross the bog, defeat the guardians, and cleanse the Withered Heartwood.
6. **When the Rails Sing.** Sera reveals she is what remains of the music that once travelled the rail lines. The line to Glimmerreach opens (stub for chapter 2).

### Future chapters (design direction)
* **Glimmerreach:** a crystal city of glass-dancers. Mirror-based stealth, a "precision" dance style, a new romance.
* **Aurel, the Old Capital:** a grand ballroom kingdom stuck in a repeating final waltz. Jax's brother.
* Each region adds **a race, a dance tradition, a railway link, and 1–2 characters**. Sera regains memories with each stone.
* Endings depend on which bonds are strongest (Love versus Obedience versus both) and how many stones are restored.

## 11. Placeholder strategy

The game is fully playable without art.

| Missing asset | Placeholder |
|---|---|
| Character sprite | Colored circle token (body color = upper clothing, inner = character color, dots for hat, shoes and accessory) |
| Portrait | Procedural silhouette using model proportions and clothing colors (elf ears, giant width) |
| Tiles | Flat colored diamonds and prisms; trees and buildings drawn procedurally |
| Backgrounds | Neutral gray panel with an image icon, scene caption and expected path |
| Dance video/GIF | Gray panel with an image icon and the movement name |
| Item icons | Generated gray "image" icon |

Every asset reference already points at its final path under `res://assets/`. Drop a file at that path and it replaces the placeholder without any code change. See `assets/README.md`.

## 12. Technical architecture

```
autoload/
  events.gd   signal bus + input map
  db.gd       loads data/*.json, validates references
  assets.gd   asset lookup with placeholder fallback (images, .ogv video)
  rules.gd    data-driven conditions & effects
  game.gd     runtime state, clock, stats, inventories, clothing, relationships, quests, save/load
core/inventory.gd
world/        iso math, ground layer, blocks, actors, map objects, IsoWorld (pathfinding, routines, AI, pulse)
dance/dance_session.gd   pure dance rules (unit tested)
scenes/       vn_scene.gd, dance_scene.gd (mode B)
ui/           theme, HUD, panels (inventory, wardrobe, shop, stats/bonds/quests, choice menus), character art
main.gd       mode switching, scene stack, interaction routing, jobs/shops/travel/sleep
```

The code doesn't hardcode any content IDs except the starting quest flow inside the data itself. New characters, items, moves, maps, scenes, quests, jobs and shops are added through JSON only. See [DATA_REFERENCE.md](DATA_REFERENCE.md).
