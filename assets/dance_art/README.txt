Dance animations - one folder per move id from data/dances.json (box_step, romantic_waltz, ...).
Every frame of every layer uses the SAME canvas size. Frames are numbered from 0.

  <move>/<char>_body_<n>.png          base body for frame n (player_body_0.png, lirael_body_0.png ...)
  <move>/<char>_<item_id>_<n>.png     clothing for that frame (lirael_lirael_skirt_0.png ...)
  <move>_miss/                        optional: played instead when the move is missed
  idle/                               loop shown between moves

Settings per move (optional) in data/config.json -> "dance_art": {"romantic_waltz": {"fps": 8, "order": ["lirael", "player"]}}
"order" is back to front. Default order: partner behind, player in front. Default fps: 6.
Missing clothing layers are skipped. Missing moves show the idle loop, or the blank stage.
