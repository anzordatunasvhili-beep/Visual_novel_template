# Character kit

Builds visual novel characters as MPFB (MakeHuman) 3D models and renders them
so they look hand-painted. Every character shares one style, set in `style.json`.

## Requirements

- Blender 5.1 with the **MPFB** extension (extensions.blender.org, id `mpfb`).
- The MakeHuman CC0 system asset pack, unzipped into MPFB's user data folder:
  `%APPDATA%/Blender Foundation/Blender/5.1/extensions/.user/user_default/mpfb/data`.

## Use

```
blender -b CharacterWorkspace.blend --python tools/blender/character/build_character.py -- tools/blender/character/specs/<id>.json
blender -b CharacterWorkspace.blend --python tools/blender/character/render_character.py -- <id> <out_dir> bust face full
```

`build_character.py` (re)builds collection `CHR_<id>` in the workspace and
saves the file. `render_character.py` renders the presets with a transparent
background.

## Files

| File | What it is |
|---|---|
| `style.json` | House style: face stylisation targets, toon thresholds, hatching, skin / eye tints, line width, key light. |
| `specs/<id>.json` | One character: MPFB body sliders, extra shape targets, skin tone / blush / freckles / lips, iris colours, brow / lash / hair assets and colours. |
| `charkit.py` | The library: MPFB build, landmarks, the shared `CK_Toon` shader group, materials, line art, camera framing, poses. |
| `eyekit.py` | Drawn eye details: traces the lid outline by ray casting from the front, then builds liner, wing, lashes, lower line and lid crease as ink geometry on the face. Sizes are in `style.json` under `eye_ink`. |
| `hairkit.py` | Drawn-style hair from a few parameters (spec `hair.style`): part locks, crown, under-layer, face-framing side locks, bangs and strays grown over the real head, plus a hairline cap. Locks are tapered ribbons with strand lines and highlight streaks. |

## How the look works

- **`CK_Toon` node group.** Every material uses this one group, so changing it
  restyles the whole cast. It reads light from the key sun (Shader to RGB, so
  cast shadows count) times ambient occlusion. It turns that into lit, shadow
  and deep-shadow tones, adds a warm terminator line where light meets shadow,
  and draws screen-space pencil hatching in the shadows.
- **Skin details.** Blush, freckles and lip colour are procedural, placed from
  face landmarks. They read a rest-position attribute (`ck_rest`), so they stay
  on the skin when the character is posed.
- **Eyes.** The iris and sclera are painted by code in the MakeHuman eye UV
  layout. The cornea shell is made transparent.
- **Hair style keys.** `part`, `length` (end height above the clavicles),
  `offset`, `volume`, `width`, `part_roots`, `back_locks`, `under_locks`,
  `side_locks`, `bangs`, `bang_length`, `bang_spread`, `bang_gap`, `flip`,
  `messy`, `strays`, `seed`. Defaults are in `hairkit.DEFAULT_STYLE`.
- **Lines.** Grease Pencil Line Art over the character collection. Line width
  is set in pixels for each camera preset.
